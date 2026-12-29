local capacity_http = require("capacity_http")
local endpoints = require("endpoints")
local redaction = require("credential_redaction")
-- Google API transport: the driven adapter the service layer depends on. It
-- owns the two outbound ports — the token source (a kickside.oauth connection)
-- and HTTP (the http_client module) — behind a small functional surface. A
-- service resolves a connection with transport.connect, then issues calls with
-- transport.get/post/put/delete/get_raw; it never touches http_client or the
-- component/oauth contracts itself.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local component = require("component")
local google_types = require("types")

local transport = {}

local DEFAULT_TIMEOUT = "30s"
local DEFAULT_MAX_RESPONSE_BODY = 10 * 1024 * 1024
local MAX_ERROR_BODY_BYTES = 1024

-- Percent-encode for query values and path segments. http_client sends the URL
-- as given, so anything outside the unreserved set must be encoded (Drive query
-- values carry spaces and quotes: q=mimeType='...' and trashed=false).
local function encode_segment(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end
transport.encode_segment = encode_segment

-- Validate and percent-encode a single URL path segment. Rejects empty values,
-- path traversal (., ..), path/query delimiters, backslashes, and control bytes.
-- Calendar IDs may legitimately include '#' (e.g. holiday calendars), which is
-- allowed when opts.allow_hash is true and then percent-encoded.
local function path_segment(value: any, name: string, opts: { allow_hash: boolean? }?): (string?, string?)
    if type(value) ~= "string" or value == "" then
        return nil, name .. " is required"
    end
    if value == "." or value == ".." or value:find("..", 1, true) then
        return nil, name .. " contains invalid path traversal sequence"
    end
    if value:find("%c") then
        return nil, name .. " contains control characters"
    end
    local allow_hash = type(opts) == "table" and opts.allow_hash == true
    local pattern = allow_hash and "[/%?\\]" or "[/%?#\\]"
    if value:find(pattern) then
        return nil, name .. " contains reserved path characters"
    end
    return encode_segment(value), nil
end
transport.path_segment = path_segment

-- Append an encoded query string to an endpoint. Keys are assumed safe.
local function build_url(endpoint: string, query: { [string]: any }?): string
    if query and next(query) then
        local params: { string } = {}
        for k, v in pairs(query) do
            params[#params + 1] = k .. "=" .. encode_segment(tostring(v))
        end
        endpoint = endpoint .. "?" .. table.concat(params, "&")
    end
    return endpoint
end
transport.build_url = build_url

local function scrub_text(s: string, redact: any?, extra_secrets: { string }?): string
    local out = redact and redact.text(s) or s
    if type(extra_secrets) == "table" then
        for _, secret in ipairs(extra_secrets) do
            if type(secret) == "string" and #secret >= 4 then
                local esc = secret:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
                out = out:gsub(esc, "[redacted]")
            end
        end
    end
    out = out:gsub("([Bb][Ee][Aa][Rr][Ee][Rr]%s+)[%w%-%_%.~%+/=]+", "%1[redacted]")
    out = out:gsub("([Dd][Ee][Vv][Ee][Ll][Oo][Pp][Ee][Rr][%-_][Tt][Oo][Kk][Ee][Nn]%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[redacted]")
    out = out:gsub("ya29%.[%w%-%_%.]+", "[redacted]")
    out = out:gsub("(access_token=)[^&%s\"']+", "%1[redacted]")
    out = out:gsub("(refresh_token=)[^&%s\"']+", "%1[redacted]")
    out = out:gsub("(client_secret=)[^&%s\"']+", "%1[redacted]")
    return out
end

local function scrub_value(v: any, redact: any?, extra_secrets: { string }?): any
    local cleaned = redact and redact.value(v) or v
    if type(cleaned) == "string" then return scrub_text(cleaned, nil, extra_secrets) end
    if type(cleaned) ~= "table" then return cleaned end
    local copy: any = {}
    for k, item in pairs(cleaned) do
        copy[type(k) == "string" and scrub_text(k, nil, extra_secrets) or k] = scrub_value(item, nil, extra_secrets)
    end
    return copy
end

local function cap_text(s: string, limit: number): string
    if #s <= limit then return s end
    return s:sub(1, limit) .. "... [truncated]"
end

-- Pull a clean message (redacted/bounded JSON error.message, else a generic
-- HTTP status message without echoing raw non-JSON/5xx bodies), the HTTP status,
-- and the redacted JSON error body on non-5xx responses.
local function extract_error(response: any, redact: any?, extra_secrets: { string }?): (string, number, any)
    local status_code: number = (response and response.status_code or 0) :: number
    local fallback = status_code > 0
        and ("Google API rejected request (HTTP " .. tostring(status_code) .. ")")
        or "request failed"
    local error_text = fallback
    local data: any = nil
    if response and response.body and response.body ~= "" then
        local body: string = response.body :: string
        local parsed: any = json.decode(body)
        if type(parsed) == "table" then
            local cleaned = scrub_value(parsed, redact, extra_secrets)
            if type(cleaned.error) == "table" and type(cleaned.error.message) == "string" and cleaned.error.message ~= "" then
                error_text = cap_text(cleaned.error.message, MAX_ERROR_BODY_BYTES)
            end
            if status_code < 500 then
                data = cleaned
            end
        end
    end
    return error_text, status_code, data
end
transport.extract_error = extract_error

local function safe_retry_after(response: any): integer
    local ok_delay, delay = pcall(capacity_http.retry_after, response, 60000)
    if ok_delay and type(delay) == "number" then return delay :: integer end
    return 60000
end

local function failure_result(response: any, redact: any?, extra_secrets: { string }?): google_types.Result
    local message, code, body = extract_error(response, redact, extra_secrets)
    local throttled = code == 429
    local remote = code == 403 and type(body) == "table" and body.error or nil
    if type(remote) == "table" and type(remote.errors) == "table" then
        for _, item in ipairs(remote.errors) do
            if type(item) == "table" and (item.reason == "rateLimitExceeded" or item.reason == "userRateLimitExceeded") then
                throttled = true
                break
            end
        end
    end
    return {success = false, error = message, status_code = code, data = body,
        error_kind = throttled and "rate_limited" or nil,
        retry_after_ms = throttled and safe_retry_after(response) or nil}
end

-- Resolve the OAuth connection (token source). With a component_id, open that
-- specific connection; without one, auto-discover the actor's Google connection.
-- A write needs the actor's WRITE on the connection, a read needs READ.
function transport.connect(component_id: string?, write: boolean?): (google_types.Connection?, error?)
    local access_mask = write and component.ACCESS.WRITE or component.ACCESS.READ
    local conn, err
    if component_id and component_id ~= "" then
        conn, err = component.open(component_id :: string, access_mask, google_types.OAUTH_CONTRACT)
    else
        conn, err = component.open_by_meta({
            class = google_types.CONNECTION_CLASS,
            provider = google_types.PROVIDER,
        }, access_mask, google_types.OAUTH_CONTRACT)
    end
    if err then return nil, err end
    return conn :: google_types.Connection, nil
end

local function connection_id(conn: google_types.Connection): (string?, error?)
    if conn.component_id then return conn.component_id, nil end
    if not conn.get_info then return nil, nil end
    local info, info_err = (conn :: google_types.ConnectionWithInfo):get_info({})
    if info_err then return nil, info_err end
    if type(info) ~= "table" or type(info.component_id) ~= "string" or info.component_id == "" then
        return nil, errors.new({kind = errors.INTERNAL, retryable = false,
            message = "Google connection metadata requires a component identity",
            details = {code = "google_connection_identity_required"}})
    end
    return info.component_id, nil
end

-- A token the connection cannot produce asks for a reconnect when the
-- connection's state is needs_reauth, the state the Connections screen shows.
local function token_failure(conn: google_types.Connection, message: string): error
    if not conn.get_info then return errors.new({ kind = errors.UNAVAILABLE, message = message }) end
    local info, info_err = (conn :: google_types.ConnectionWithInfo):get_info({})
    if info_err then
        return errors.new({ kind = errors.UNAVAILABLE, message = message .. "; connection state unavailable: " .. tostring(info_err) })
    end
    if info and info.connection_state == google_types.NEEDS_REAUTH_STATE then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = "The Google connection needs a reconnect; reconnect the Google account" })
    end
    return errors.new({ kind = errors.UNAVAILABLE, message = message })
end

-- Build the Bearer header from the connection, surfacing token errors.
local function authorization(conn: google_types.Connection, request: google_types.TokenRequest?): (string?, error?, string?)
    local raw, err = conn:get_access_token(request)
    if err then return nil, err end
    if type(raw) ~= "table" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Google connection token retrieval returned no token data" })
    end
    local result = raw :: google_types.AccessToken
    if result.success == false then
        return nil, token_failure(conn, tostring(result.error or "token retrieval failed"))
    end
    if result.is_expired then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Google connection token is expired; reconnect the Google account" })
    end
    local access_token = result.access_token
    if type(access_token) ~= "string" or access_token == "" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Google connection is missing an access token; reconnect the Google account" })
    end
    local token_type = result.token_type
    if type(token_type) ~= "string" or token_type == "" then
        token_type = google_types.DEFAULT_TOKEN_TYPE
    end
    return token_type .. " " .. access_token, nil, access_token
end
transport.authorization = authorization

local function send(conn: google_types.Connection, method: string, endpoint: string, body: any?,
        max_response_body: number?, request_options: google_types.RequestOptions?): (any, error?, any?)
    local deadline
    if request_options and request_options.deadline ~= nil then
        deadline = time.parse(time.RFC3339, request_options.deadline)
        if not deadline then return nil, errors.new({kind = errors.INVALID, message = "Invalid caller deadline"}) end
    end
    local base_timeout = (request_options and type(request_options.timeout) == "string" and request_options.timeout ~= "")
        and request_options.timeout
        or DEFAULT_TIMEOUT
    local extra_secrets = request_options and request_options.redact_secrets or nil
    local headers: { [string]: string } = {["Content-Type"] = "application/json"}
    if request_options and type(request_options.headers) == "table" then
        for k, v in pairs(request_options.headers) do
            if type(k) == "string" and type(v) == "string" and string.lower(k) ~= "authorization" then
                headers[k] = v
            end
        end
    end
    local options: any = {
        headers = headers,
        max_response_body = max_response_body or DEFAULT_MAX_RESPONSE_BODY,
        timeout = base_timeout,
    }
    if body ~= nil then
        local encoded, encode_err = json.encode(body)
        if encode_err then return nil, errors.wrap(encode_err, "Google request body is not serializable") end
        options.body = encoded
    end
    local access_token: string? = nil
    for attempt = 1, 2 do
        if deadline and not time.now():before(deadline) then
            return nil, errors.new({kind = errors.TIMEOUT, message = "Google request deadline elapsed"})
        end
        local auth, err, token = authorization(conn, access_token and {rejected_access_token = access_token} or nil)
        if err then return nil, err end
        access_token = token
        if deadline then
            local remaining = deadline:sub(time.now()):milliseconds()
            if remaining < 1 then return nil, errors.new({kind = errors.TIMEOUT, message = "Google request deadline elapsed"}) end
            options.timeout = tostring(math.floor(remaining)) .. "ms"
        else
            options.timeout = base_timeout
        end
        options.headers.Authorization = auth
        local redact = redaction.new(access_token)
        local response, request_err = http_client.request(method, endpoint, options)
        if request_err then
            local wrapped = redact.wrap(request_err, "Google " .. method .. " request failed")
            if type(extra_secrets) == "table" and #extra_secrets > 0 then
                local raw_msg = tostring(wrapped)
                local scrubbed_msg = scrub_text(raw_msg, redact, extra_secrets)
                local orig_details: any = nil
                if type(request_err) == "userdata" and request_err.details then
                    local ok_d, d = pcall(function() return request_err:details() end)
                    if ok_d and type(d) == "table" then orig_details = d end
                end
                local scrubbed_details = orig_details and scrub_value(orig_details, redact, extra_secrets) or nil
                local details_changed = false
                if orig_details and scrubbed_details then
                    local enc_orig = json.encode(orig_details)
                    local enc_clean = json.encode(scrubbed_details)
                    details_changed = enc_orig ~= enc_clean
                end
                if scrubbed_msg ~= raw_msg or details_changed then
                    local orig_kind: any = errors.UNAVAILABLE
                    if type(request_err) == "userdata" and request_err.kind then
                        local ok_k, k = pcall(function() return request_err:kind() end)
                        if ok_k and k ~= nil then orig_kind = k end
                    elseif type(wrapped) == "userdata" and wrapped.kind then
                        local ok_k, k = pcall(function() return wrapped:kind() end)
                        if ok_k and k ~= nil then orig_kind = k end
                    end
                    local orig_retryable: boolean? = nil
                    if type(request_err) == "userdata" and request_err.retryable then
                        local ok_r, r = pcall(function() return request_err:retryable() end)
                        if ok_r and (r == true or r == false) then orig_retryable = r end
                    end
                    local spec: { [string]: any } = { kind = orig_kind, message = scrubbed_msg }
                    if orig_retryable ~= nil then spec.retryable = orig_retryable end
                    if scrubbed_details ~= nil then spec.details = scrubbed_details end
                    return nil, errors.new(spec)
                end
            end
            return nil, wrapped
        end
        if not response or response.status_code ~= 401 or attempt == 2 then
            return response, nil, redact
        end
    end
    return nil, nil, nil
end

-- A Google answer is a Result (a failed answer carries Google's message, HTTP
-- status and error body); a request that cannot be authorized or sent is a typed
-- error. request_json decodes the body into `data`.
transport.request_json = capacity_http.wrap(function(conn: google_types.Connection, method: string, endpoint: string, body: any?, query: { [string]: any }?, options: google_types.RequestOptions?): (google_types.Result?, error?)
    local cap = (options and options.max_response_body) or DEFAULT_MAX_RESPONSE_BODY
    local extra_secrets = options and options.redact_secrets or nil
    local response, err, redact = send(conn, method, build_url(endpoint, query), body, cap, options)
    if err then return nil, err end

    if response and response.status_code >= 200 and response.status_code < 300 then
        local data: any = nil
        if response.body and response.body ~= "" then
            local raw_body: string = response.body :: string
            local decoded: any, decode_err: any = json.decode(raw_body)
            local trimmed = raw_body:match("^%s*(.-)%s*$")
            if decode_err ~= nil or (decoded == nil and trimmed ~= "null") then
                return {
                    success = false,
                    error = "Google API returned malformed JSON response",
                    status_code = response.status_code,
                    error_kind = "invalid_response",
                }
            end
            data = decoded
        end
        return { success = true, data = data, status_code = response.status_code }
    end

    return failure_result(response, redact, extra_secrets)
end, connection_id)

-- Raw-text request for endpoints returning non-JSON bodies (Drive export to
-- text/plain or CSV). Returns a Result whose data is { text }.
transport.request_raw = capacity_http.wrap(function(conn: google_types.Connection, method: string, endpoint: string,
        query: { [string]: any }?, max_response_body: number?): (google_types.Result?, error?)
    local response, err, redact = send(conn, method, build_url(endpoint, query), nil, max_response_body)
    if err then return nil, err end

    if response and response.status_code >= 200 and response.status_code < 300 then
        return { success = true, data = { text = response.body or "" } }
    end

    return failure_result(response, redact)
end, connection_id)

function transport.get(conn: google_types.Connection, endpoint: string, query: { [string]: any }?): (google_types.Result?, error?)
    return transport.request_json(conn, "GET", endpoint, nil, query)
end

function transport.post(conn: google_types.Connection, endpoint: string, body: any?, query: { [string]: any }?): (google_types.Result?, error?)
    return transport.request_json(conn, "POST", endpoint, body, query)
end

function transport.put(conn: google_types.Connection, endpoint: string, body: any?, query: { [string]: any }?): (google_types.Result?, error?)
    return transport.request_json(conn, "PUT", endpoint, body, query)
end

function transport.patch(conn: google_types.Connection, endpoint: string, body: any?, query: { [string]: any }?): (google_types.Result?, error?)
    return transport.request_json(conn, "PATCH", endpoint, body, query)
end

function transport.delete(conn: google_types.Connection, endpoint: string, query: { [string]: any }?): (google_types.Result?, error?)
    return transport.request_json(conn, "DELETE", endpoint, nil, query)
end

function transport.get_raw(conn: google_types.Connection, endpoint: string, query: { [string]: any }?,
        max_response_body: number?): (google_types.Result?, error?)
    return transport.request_raw(conn, "GET", endpoint, query, max_response_body)
end

function transport.user_info(conn: google_types.Connection): (google_types.Result?, error?)
    return transport.get(conn, endpoints.get("kickside.google:endpoints", "userinfo"))
end

return transport

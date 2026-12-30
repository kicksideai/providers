-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- DocuSign eSignature REST API v2.1 HTTP transport with strict HTTPS:443 origin
-- pinning, 10 MiB body cap, deadline clamping, response.url origin+path parity,
-- 3xx refusal, fail-closed malformed 2xx JSON, complete 5xx body suppression,
-- capacity_http.wrap (honoring Retry-After and X-RateLimit-Reset), single 401
-- OAuth token refresh retry, and secret/Bearer/JWT redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client
M._capacity_http = capacity_http

M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024
M.MAX_RETRY_AFTER_MS = 300000

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function query_string(params: { [string]: string? }?): string
    if type(params) ~= "table" then return "" end
    local parts: { string } = {}
    for k, v in pairs(params :: { [string]: string? }) do
        if type(v) == "string" and v ~= "" then
            parts[#parts + 1] = url_guard.encode_component(k) .. "=" .. url_guard.encode_component(v)
        end
    end
    table.sort(parts)
    return table.concat(parts, "&")
end

local function collect_secrets(conn: any, extra_secrets: { string }?): { string }
    local out: { string } = {}
    if type(conn) == "table" then
        if type(conn.access_token) == "string" and conn.access_token ~= "" then
            out[#out + 1] = conn.access_token
        end
        if type(conn.connect_hmac_key) == "string" and conn.connect_hmac_key ~= "" then
            out[#out + 1] = conn.connect_hmac_key
        end
    end
    if type(extra_secrets) == "table" then
        for _, s in ipairs(extra_secrets) do
            if type(s) == "string" and s ~= "" then
                out[#out + 1] = s
            end
        end
    end
    return out
end

local function header_value(headers: any, target: string): string?
    if type(headers) ~= "table" then return nil end
    local want = target:lower()
    for k, v in pairs(headers :: { [string]: any }) do
        if type(k) == "string" and k:lower() == want then
            if type(v) == "string" then return v end
            if type(v) == "table" and type((v :: { any })[1]) == "string" then
                return (v :: { any })[1] :: string
            end
        end
    end
    return nil
end

function M.parse_retry_after_ms(headers: any, now_unix_sec: number?): number?
    local raw_ra = header_value(headers, "retry-after")
    if raw_ra then
        local trimmed = trim(raw_ra)
        local sec = tonumber(trimmed)
        if sec and sec == sec and sec >= 0 and sec < math.huge then
            return math.min(M.MAX_RETRY_AFTER_MS, math.ceil(sec * 1000))
        end
        local parsed, p_err = time.parse(time.RFC1123, trimmed)
        if not p_err and parsed then
            local delta_ms = math.ceil(parsed:sub(time.now()):milliseconds())
            return math.min(M.MAX_RETRY_AFTER_MS, math.max(0, delta_ms))
        end
    end
    local raw_reset = header_value(headers, "x-ratelimit-reset")
    if raw_reset then
        local reset_sec = tonumber(trim(raw_reset))
        if reset_sec and reset_sec == reset_sec and reset_sec > 0 and reset_sec < math.huge then
            local now_s = now_unix_sec or time.now():unix()
            local delta_s = math.max(0, reset_sec - now_s)
            return math.min(M.MAX_RETRY_AFTER_MS, math.ceil(delta_s * 1000))
        end
    end
    return nil
end

local function resolve_timeout(conn: any, deadline: string?): (string?, error?)
    local configured, t_err = url_guard.validate_timeout_seconds(type(conn) == "table" and conn.timeout_seconds or nil)
    if not configured then return nil, t_err end
    if type(deadline) ~= "string" or deadline == "" then
        return tostring(configured) .. "s", nil
    end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then
        return nil, errors.new({ kind = errors.INVALID, message = "Invalid caller deadline" })
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then
        return nil, errors.new({ kind = errors.TIMEOUT, message = "DocuSign request deadline elapsed", retryable = true })
    end
    local bounded = math.max(1, math.min(configured :: number, math.floor(rem)))
    return tostring(bounded) .. "s", nil
end

local function refresh_oauth_token(conn: any, rejected_token: string): (string?, error?)
    if type(conn) ~= "table" or not conn.oauth then
        return nil, nil
    end
    local res, err = conn.oauth:get_access_token({ rejected_access_token = rejected_token })
    if err then
        if errors.is(err, errors.UNAVAILABLE) or errors.is(err, errors.TIMEOUT) or errors.is(err, errors.INTERNAL) then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "DocuSign OAuth token refresh temporarily unavailable",
                retryable = true,
            })
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "DocuSign OAuth token refresh failed; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if type(res) ~= "table" or res.success ~= true or res.is_expired == true
        or type(res.access_token) ~= "string" or res.access_token == "" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "DocuSign OAuth token refresh failed; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    conn.access_token = res.access_token
    return res.access_token, nil
end

local function send_once(
    conn: any,
    method: string,
    safe_url: string,
    body: any?,
    deadline: string?,
    extra_secrets: { string }?,
    allow_empty_2xx: boolean?,
    unrepeatable: boolean?
): (any?, error?)
    -- An unrepeatable write is not retryable once the request is sent: it may have been applied.
    local retry_safe = unrepeatable ~= true
    local encoded_body: string? = nil
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode DocuSign request JSON" })
        end
        encoded_body = enc
    end

    for attempt = 1, 2 do
        local token = type(conn) == "table" and type(conn.access_token) == "string" and conn.access_token or ""
        if token == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "DocuSign connection is missing an access token" })
        end

        local timeout, t_err = resolve_timeout(conn, deadline)
        if not timeout then return nil, t_err end

        local secrets = collect_secrets(conn, extra_secrets)
        local headers: { [string]: string } = {
            ["Authorization"] = "Bearer " .. token,
            ["Accept"] = "application/json",
            ["User-Agent"] = "kickside-docusign-provider",
        }
        local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
            headers = headers,
            timeout = timeout :: string,
            max_response_body = M.MAX_RESPONSE_BYTES,
        }
        if encoded_body ~= nil then
            opts.body = encoded_body
            headers["Content-Type"] = "application/json"
        end

        local reply, req_err = M._http.request(method, safe_url, opts)
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "DocuSign request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "DocuSign transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = retry_safe,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "DocuSign returned no response", retryable = retry_safe })
        end

        local status = math.floor(tonumber(reply.status_code) or 0)
        -- Refuse 3xx redirects completely so Bearer Authorization never leaks across hosts.
        if status >= 300 and status < 400 then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "DocuSign API redirects are not permitted" })
        end
        -- Verify response.url presence, same-origin, and exact path parity (fail closed if missing).
        if not url_guard.response_url_matches(safe_url, reply.url) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "DocuSign API response URL missing or violated origin/path parity" })
        end

        -- Single 401 retry on OAuth connections via rejected_access_token refresh.
        if status == 401 and attempt == 1 and type(conn) == "table" and conn.oauth then
            local refreshed, r_err = refresh_oauth_token(conn, token)
            if r_err then return nil, r_err end
            if refreshed and refreshed ~= "" then
                -- Loop to attempt 2 with the refreshed token
            else
                return {
                    success = false,
                    status_code = 401,
                    error_kind = "unauthorized",
                    error = "DocuSign API unauthorized (HTTP 401)",
                    retryable = false,
                }, nil
            end
        else
            local raw = type(reply.body) == "string" and (reply.body :: string) or ""

            -- Complete 5xx body suppression (prevent leaking HTML traces, internal errors, or tokens).
            if status >= 500 then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "server_error",
                    error = "DocuSign API server error (HTTP " .. tostring(status) .. ")",
                    details = "[5xx response body redacted]",
                    retryable = retry_safe,
                }, nil
            end

            local parsed: any = nil
            local decode_err: any = nil
            if raw ~= "" then
                local decoded, d_err = json.decode(raw)
                if d_err then
                    decode_err = d_err
                else
                    parsed = decoded
                end
            end

            if status >= 200 and status < 300 then
                if allow_empty_2xx == true and trim(raw) == "" then
                    return { success = true, status_code = status, data = nil }, nil
                end
                if decode_err or trim(raw) == "" or type(parsed) ~= "table" then
                    local msg = trim(raw) == ""
                        and "DocuSign returned empty response body"
                        or "DocuSign returned malformed JSON response"
                    return {
                        success = false,
                        status_code = status,
                        error_code = "invalid_response",
                        error_kind = "invalid_response",
                        error = msg,
                        message = msg,
                        retryable = retry_safe,
                    }, nil
                end
                return { success = true, status_code = status, data = parsed }, nil
            end

            local safe_raw = url_guard.redact(raw, secrets)
            local err_msg = "DocuSign API error (HTTP " .. tostring(status) .. ")"
            local err_code: string? = nil
            if type(parsed) == "table" then
                local pt = parsed :: { [string]: any }
                if type(pt.errorCode) == "string" and pt.errorCode ~= "" then
                    err_code = pt.errorCode
                elseif type(pt.error) == "string" and pt.error ~= "" then
                    err_code = pt.error
                end
                if type(pt.message) == "string" and pt.message ~= "" then
                    err_msg = err_msg .. ": " .. url_guard.redact(pt.message, secrets)
                elseif type(pt.error_description) == "string" and pt.error_description ~= "" then
                    err_msg = err_msg .. ": " .. url_guard.redact(pt.error_description, secrets)
                end
            elseif safe_raw ~= "" then
                err_msg = err_msg .. ": " .. safe_raw:sub(1, 240)
            end

            local retry_after_ms = status == 429 and M.parse_retry_after_ms(reply.headers) or nil
            local error_kind = "request_failed"
            if status == 401 then
                error_kind = "unauthorized"
            elseif status == 403 then
                error_kind = "forbidden"
            elseif status == 404 then
                error_kind = "not_found"
            elseif status == 429 then
                error_kind = "rate_limited"
            end

            return {
                success = false,
                status_code = status,
                error_code = err_code,
                error_kind = error_kind,
                error = err_msg,
                details = safe_raw:sub(1, 400),
                retryable = status == 429,
                retry_after_ms = retry_after_ms,
            }, nil
        end
    end

    return nil, errors.new({ kind = errors.INTERNAL, message = "DocuSign authentication retry exhausted" })
end

-- Wrap outbound requests through kickside.connection:capacity_http.wrap so
-- 429 / Retry-After / X-RateLimit-Reset capacity gates are enforced per component_id.
local function send_request(
    conn: any,
    method: string,
    safe_url: string,
    body: any?,
    deadline: string?,
    extra_secrets: { string }?,
    allow_empty_2xx: boolean?,
    unrepeatable: boolean?
): (any?, error?)
    local wrapped = M._capacity_http.wrap(function(c: any): (any?, error?)
        return send_once(c, method, safe_url, body, deadline, extra_secrets, allow_empty_2xx, unrepeatable)
    end, function(c: any): (string?, error?)
        if type(c) == "table" and type(c.component_id) == "string" and c.component_id ~= "" then
            return c.component_id, nil
        end
        return nil, nil
    end)
    return wrapped(conn)
end

function M.get_userinfo(conn: any, deadline: string?): (any?, error?)
    local raw_url = url_guard.userinfo_url(type(conn) == "table" and conn.environment or "production")
    local safe_url, err = url_guard.validate_userinfo_url(raw_url)
    if not safe_url then return nil, err end
    return send_request(conn, "GET", safe_url :: string, nil, deadline, nil, false)
end

function M.get_account(conn: any, deadline: string?): (any?, error?)
    local safe_url, err = url_guard.build_account_url(conn.base_uri, conn.account_id, "", nil)
    if not safe_url then return nil, err end
    return send_request(conn, "GET", safe_url :: string, nil, deadline, nil, false)
end

function M.list_templates(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if o.count ~= nil then params.count = tostring(math.floor(tonumber(o.count) or 25)) end
    if o.start_position ~= nil then params.start_position = tostring(math.floor(tonumber(o.start_position) or 0)) end
    if type(o.search_text) == "string" and o.search_text ~= "" then params.search_text = o.search_text end
    if type(o.folder_ids) == "string" and o.folder_ids ~= "" then params.folder_ids = o.folder_ids end
    if type(o.from_date) == "string" and o.from_date ~= "" then params.from_date = o.from_date end
    if type(o.order) == "string" and o.order ~= "" then params.order = o.order end
    if type(o.order_by) == "string" and o.order_by ~= "" then params.order_by = o.order_by end
    local qs = query_string(params)
    local safe_url, err = url_guard.build_account_url(conn.base_uri, conn.account_id, "/templates", qs ~= "" and qs or nil)
    if not safe_url then return nil, err end
    return send_request(conn, "GET", safe_url :: string, nil, deadline, nil, false)
end

function M.get_template(conn: any, template_id: string, deadline: string?): (any?, error?)
    local tid, t_err = url_guard.validate_id(template_id, "template_id")
    if not tid then return nil, t_err end
    local safe_url, err = url_guard.build_account_url(conn.base_uri, conn.account_id, "/templates/" .. url_guard.encode_component(tid :: string), nil)
    if not safe_url then return nil, err end
    return send_request(conn, "GET", safe_url :: string, nil, deadline, nil, false)
end

function M.list_envelopes(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if type(o.from_date) == "string" and o.from_date ~= "" then params.from_date = o.from_date end
    if type(o.to_date) == "string" and o.to_date ~= "" then params.to_date = o.to_date end
    if type(o.status) == "string" and o.status ~= "" then params.status = o.status end
    if type(o.search_text) == "string" and o.search_text ~= "" then params.search_text = o.search_text end
    if type(o.folder_ids) == "string" and o.folder_ids ~= "" then params.folder_ids = o.folder_ids end
    if type(o.include) == "string" and o.include ~= "" then params.include = o.include end
    if o.count ~= nil then params.count = tostring(math.floor(tonumber(o.count) or 25)) end
    if o.start_position ~= nil then params.start_position = tostring(math.floor(tonumber(o.start_position) or 0)) end
    if type(o.order) == "string" and o.order ~= "" then params.order = o.order end
    if type(o.order_by) == "string" and o.order_by ~= "" then params.order_by = o.order_by end
    local qs = query_string(params)
    local safe_url, err = url_guard.build_account_url(conn.base_uri, conn.account_id, "/envelopes", qs ~= "" and qs or nil)
    if not safe_url then return nil, err end
    return send_request(conn, "GET", safe_url :: string, nil, deadline, nil, false)
end

function M.get_envelope(conn: any, envelope_id: string, deadline: string?): (any?, error?)
    local eid, e_err = url_guard.validate_id(envelope_id, "envelope_id")
    if not eid then return nil, e_err end
    local safe_url, err = url_guard.build_account_url(conn.base_uri, conn.account_id, "/envelopes/" .. url_guard.encode_component(eid :: string), nil)
    if not safe_url then return nil, err end
    return send_request(conn, "GET", safe_url :: string, nil, deadline, nil, false)
end

function M.list_recipients(conn: any, envelope_id: string, deadline: string?): (any?, error?)
    local eid, e_err = url_guard.validate_id(envelope_id, "envelope_id")
    if not eid then return nil, e_err end
    local safe_url, err = url_guard.build_account_url(conn.base_uri, conn.account_id, "/envelopes/" .. url_guard.encode_component(eid :: string) .. "/recipients", nil)
    if not safe_url then return nil, err end
    return send_request(conn, "GET", safe_url :: string, nil, deadline, nil, false)
end

function M.list_documents(conn: any, envelope_id: string, deadline: string?): (any?, error?)
    local eid, e_err = url_guard.validate_id(envelope_id, "envelope_id")
    if not eid then return nil, e_err end
    local safe_url, err = url_guard.build_account_url(conn.base_uri, conn.account_id, "/envelopes/" .. url_guard.encode_component(eid :: string) .. "/documents", nil)
    if not safe_url then return nil, err end
    return send_request(conn, "GET", safe_url :: string, nil, deadline, nil, false)
end

function M.create_envelope_from_template(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    local safe_url, err = url_guard.build_account_url(conn.base_uri, conn.account_id, "/envelopes", nil)
    if not safe_url then return nil, err end
    return send_request(conn, "POST", safe_url :: string, payload, deadline, nil, false, true)
end

function M.update_envelope(conn: any, envelope_id: string, payload: { [string]: any }, query: string?, deadline: string?): (any?, error?)
    local eid, e_err = url_guard.validate_id(envelope_id, "envelope_id")
    if not eid then return nil, e_err end
    local safe_url, err = url_guard.build_account_url(conn.base_uri, conn.account_id, "/envelopes/" .. url_guard.encode_component(eid :: string), query)
    if not safe_url then return nil, err end
    return send_request(conn, "PUT", safe_url :: string, payload, deadline, nil, true)
end

return M

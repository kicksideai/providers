-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Meta WhatsApp Business Cloud API HTTP transport client enforcing strict HTTPS:443
-- origin & /v<major>.<minor>/ path pinning, Bearer auth, bounded timeout honoring
-- conn.deadline (default 30s), 10 MiB max_response_body, fail-closed response.url
-- same-origin parity + 3xx refusal, fail-closed malformed 2xx JSON validation,
-- complete 5xx body suppression, capacity_http.wrap with pcall-guarded retry_after,
-- and strict secret redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client
M._capacity = nil :: any

M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 30
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M.DEFAULT_RATE_LIMIT_MS = 1000
M.MAX_RETRY_AFTER_MS = 86400000

-- Meta Graph API error codes indicating rate limiting / throttling.
local META_RATE_LIMIT_CODES: { [number]: boolean } = {
    [4] = true,      -- App request limit reached
    [17] = true,     -- User request limit reached
    [80007] = true,  -- WABA rate limit issues
    [130429] = true, -- Cloud API throughput limit hit
    [131048] = true, -- Spam rate limit hit
    [131056] = true, -- Pair rate limit hit
}

local function clamp_timeout_seconds(v: any): number
    local n = tonumber(v)
    if not n or n ~= n then return M.DEFAULT_TIMEOUT_SECONDS end
    if n < M.MIN_TIMEOUT_SECONDS then return M.MIN_TIMEOUT_SECONDS end
    if n > M.MAX_TIMEOUT_SECONDS then return M.MAX_TIMEOUT_SECONDS end
    return math.floor(n)
end

local function resolve_timeout(conn: any, deadline: string?): string?
    local configured = clamp_timeout_seconds(type(conn) == "table" and conn.timeout_seconds or nil)
    local eff_deadline = deadline
    if (type(eff_deadline) ~= "string" or eff_deadline == "") and type(conn) == "table" and type(conn.deadline) == "string" then
        eff_deadline = conn.deadline
    end
    if type(eff_deadline) ~= "string" or eff_deadline == "" then
        return tostring(configured) .. "s"
    end
    local parsed, err = time.parse(time.RFC3339, eff_deadline)
    if err or not parsed then
        return tostring(configured) .. "s"
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then return nil end
    local bounded = math.max(1, math.min(configured, math.floor(rem)))
    return tostring(bounded) .. "s"
end

local function header_ci(headers: any, target: string): string?
    if type(headers) ~= "table" then return nil end
    local want = string.lower(target)
    for k, v in pairs(headers :: { [string]: any }) do
        if type(k) == "string" and string.lower(k) == want then
            if type(v) == "string" then return v end
            if type(v) == "table" and type((v :: { any })[1]) == "string" then
                return (v :: { string })[1]
            end
        end
    end
    return nil
end

function M.parse_retry_after_ms(headers: any): number?
    local ra = header_ci(headers, "retry-after")
    if not ra or ra == "" then return nil end
    local ok, delay = pcall(capacity_http.retry_after, {
        headers = { ["Retry-After"] = ra },
    }, M.DEFAULT_RATE_LIMIT_MS)
    if ok and type(delay) == "number" and delay == delay and delay >= 0 and delay < math.huge then
        if delay > M.MAX_RETRY_AFTER_MS then
            return M.MAX_RETRY_AFTER_MS
        end
        return math.floor(delay)
    end
    return M.DEFAULT_RATE_LIMIT_MS
end

local function collect_secrets(conn: any): { string }
    local out: { string } = {}
    if type(conn) == "table" then
        for _, field in ipairs({ "access_token", "app_secret", "webhook_verify_token" }) do
            local v = (conn :: { [string]: any })[field]
            if type(v) == "string" and v ~= "" then
                out[#out + 1] = v
            end
        end
    end
    return out
end

local function query_string(pairs_list: { { string } }?): string
    if type(pairs_list) ~= "table" or #pairs_list == 0 then return "" end
    local parts: { string } = {}
    for _, kv in ipairs(pairs_list) do
        local k = kv[1]
        local v = kv[2]
        if type(k) == "string" and k ~= "" and type(v) == "string" then
            parts[#parts + 1] = url_guard.encode_component(k) .. "=" .. url_guard.encode_component(v)
        end
    end
    return table.concat(parts, "&")
end

local function origin_key(url: string): string?
    local scheme, authority = url:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://([^/%?#]+)")
    if not scheme or not authority then return nil end
    local s = string.lower(scheme)
    local a = string.lower(authority)
    local host: string
    local port: string?
    if a:sub(1, 1) == "[" then
        local h, p = a:match("^(%[[^%]]+%]):?(%d*)$")
        if not h then return nil end
        host = h
        port = p ~= "" and p or nil
    else
        local h, p = a:match("^([^:]+):(%d+)$")
        if h then
            host = h
            port = p
        else
            host = a
            port = nil
        end
    end
    local eff_port = port or (s == "https" and "443" or (s == "http" and "80" or ""))
    return s .. "://" .. host .. ":" .. eff_port
end

local function api_version_of(conn: any): (string?, error?)
    local raw = type(conn) == "table" and (conn :: { [string]: any }).api_version or nil
    return url_guard.validate_api_version(raw)
end

local function raw_send_request(
    conn: any,
    method: string,
    path: string,
    query_pairs: { { string } }?,
    body: any?,
    deadline: string?
): (any?, error?)
    local origin, o_err = url_guard.resolve_origin()
    if not origin then return nil, o_err end

    local qs = query_string(query_pairs)
    local safe_url, u_err = url_guard.build_api_url(origin :: string, path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local token = type(conn) == "table" and type(conn.access_token) == "string" and conn.access_token or ""
    if token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "WhatsApp connection is missing an access_token" })
    end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "WhatsApp request deadline elapsed", retryable = true })
    end

    local secrets = collect_secrets(conn)
    -- A failed write may have reached Meta, so only reads are retryable.
    local read = method == "GET"
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. token,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-whatsapp-provider",
    }

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err or type(enc) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode WhatsApp request JSON body" })
        end
        opts.body = enc :: string
        headers["Content-Type"] = "application/json"
    end

    local reply, req_err = M._http.request(method, safe_url :: string, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "WhatsApp request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "WhatsApp transport failed: " .. url_guard.redact(tostring(req_err), secrets),
            retryable = read,
        })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "WhatsApp Cloud API returned no response", retryable = read })
    end

    local final_url = type(reply.url) == "string" and (reply.url:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    if final_url == "" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Response URL missing; refusing unverified redirect target",
        })
    end
    local expected_origin = origin_key(safe_url :: string)
    local final_origin = origin_key(final_url)
    if not expected_origin or not final_origin or final_origin ~= expected_origin then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "WhatsApp request redirected to a different origin",
        })
    end
    local valid_final, _vf_err = url_guard.validate_url(final_url)
    if not valid_final then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "WhatsApp request redirected to a disallowed path or URL",
        })
    end

    local status = tonumber(reply.status_code) or 0
    if status >= 300 and status < 400 then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "WhatsApp Cloud API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
        })
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""

    if status >= 500 then
        local err_msg, safe_details = url_guard.redact_5xx_error(status)
        return {
            success = false,
            status_code = status,
            error = err_msg,
            details = safe_details,
            retryable = read,
        }, nil
    end

    if status >= 200 and status < 300 then
        local trimmed_raw = (raw:gsub("^%s+", ""):gsub("%s+$", ""))
        if trimmed_raw == "" or trimmed_raw:sub(1, 1) ~= "{" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "WhatsApp Cloud API returned non-object or empty JSON response (HTTP " .. tostring(status) .. ")",
                retryable = read,
            }, nil
        end
        local decoded, d_err = json.decode(trimmed_raw)
        if d_err or type(decoded) ~= "table" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "WhatsApp Cloud API returned malformed JSON response (HTTP " .. tostring(status) .. ")",
                retryable = read,
            }, nil
        end
        return {
            success = true,
            status_code = status,
            data = decoded,
        }, nil
    end

    local parsed: any = nil
    if raw ~= "" then
        local decoded, d_err = json.decode(raw)
        if not d_err and type(decoded) == "table" then
            parsed = decoded
        end
    end

    local safe_raw = url_guard.redact(raw, secrets)
    local err_msg = "WhatsApp Cloud API error (HTTP " .. tostring(status) .. ")"
    local provider_code: string? = nil
    local meta_code_num: number? = nil
    local is_auth_expired = status == 401

    if type(parsed) == "table" and type((parsed :: { [string]: any }).error) == "table" then
        local ge = (parsed :: { [string]: any }).error :: { [string]: any }
        if type(ge.code) == "number" then
            meta_code_num = ge.code
            provider_code = tostring(math.floor(ge.code))
            if ge.code == 190 then
                is_auth_expired = true
            end
        elseif type(ge.code) == "string" and ge.code ~= "" then
            provider_code = ge.code
        end
        if type(ge.message) == "string" and ge.message ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(ge.message, secrets)
        end
        if type(ge.error_user_msg) == "string" and ge.error_user_msg ~= "" then
            err_msg = err_msg .. " (" .. url_guard.redact(ge.error_user_msg, secrets) .. ")"
        end
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 200)
    end

    local is_rate_limited = status == 429 or (meta_code_num ~= nil and META_RATE_LIMIT_CODES[meta_code_num :: number] == true)
    local out: { [string]: any } = {
        success = false,
        status_code = status,
        error = err_msg,
        details = safe_raw:sub(1, 300),
        provider_code = provider_code,
        auth_expired = is_auth_expired,
        retryable = is_rate_limited,
    }
    if is_rate_limited then
        out.error_kind = "rate_limited"
        out.retry_after_ms = M.parse_retry_after_ms(reply.headers) or M.DEFAULT_RATE_LIMIT_MS
    end
    return out, nil
end

local wrapped_request = capacity_http.wrap(raw_send_request, function(conn: any): (string?, error?)
    if type(conn) == "table" then
        local cid = conn.component_id or conn.connection_id
        if type(cid) == "string" and cid ~= "" then
            return cid, nil
        end
    end
    return nil, nil
end)

local function send_request(
    conn: any,
    method: string,
    path: string,
    query_pairs: { { string } }?,
    body: any?,
    deadline: string?
): (any?, error?)
    if M._capacity ~= nil then
        local cid: string? = nil
        if type(conn) == "table" then
            local raw_cid = conn.component_id or conn.connection_id
            if type(raw_cid) == "string" and raw_cid ~= "" then
                cid = raw_cid
            end
        end
        return M._capacity.invoke(cid, function()
            return raw_send_request(conn, method, path, query_pairs, body, deadline)
        end)
    end
    return wrapped_request(conn, method, path, query_pairs, body, deadline)
end

-- GET /{api_version}/{phone_number_id}?fields=...
function M.get_phone_number(conn: any, fields: string?, deadline: string?): (any?, error?)
    local ver, v_err = api_version_of(conn)
    if not ver then return nil, v_err end
    local pid, p_err = url_guard.validate_numeric_id(type(conn) == "table" and conn.phone_number_id or nil, "phone_number_id")
    if not pid then return nil, p_err end
    local q: { { string } } = {
        { "fields", (type(fields) == "string" and fields ~= "") and fields or "id,display_phone_number,verified_name,quality_rating" },
    }
    return send_request(conn, "GET", "/" .. (ver :: string) .. "/" .. (pid :: string), q, nil, deadline)
end

-- GET /{api_version}/{phone_number_id}/whatsapp_business_profile?fields=...
function M.get_business_profile(conn: any, deadline: string?): (any?, error?)
    local ver, v_err = api_version_of(conn)
    if not ver then return nil, v_err end
    local pid, p_err = url_guard.validate_numeric_id(type(conn) == "table" and conn.phone_number_id or nil, "phone_number_id")
    if not pid then return nil, p_err end
    local q: { { string } } = {
        { "fields", "about,address,description,email,profile_picture_url,websites,vertical" },
    }
    return send_request(conn, "GET", "/" .. (ver :: string) .. "/" .. (pid :: string) .. "/whatsapp_business_profile", q, nil, deadline)
end

-- GET /{api_version}/{waba_id}/phone_numbers
function M.list_phone_numbers(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local ver, v_err = api_version_of(conn)
    if not ver then return nil, v_err end
    local wid, w_err = url_guard.validate_numeric_id(type(conn) == "table" and conn.waba_id or nil, "waba_id")
    if not wid then return nil, w_err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {
        { "fields", "id,display_phone_number,verified_name,quality_rating,code_verification_status,status,platform_type" },
    }
    if type(o.limit) == "number" and o.limit >= 1 then
        q[#q + 1] = { "limit", tostring(math.floor(o.limit)) }
    end
    if type(o.after) == "string" and o.after ~= "" then
        q[#q + 1] = { "after", o.after }
    end
    return send_request(conn, "GET", "/" .. (ver :: string) .. "/" .. (wid :: string) .. "/phone_numbers", q, nil, deadline)
end

-- GET /{api_version}/{waba_id}/message_templates
function M.list_templates(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local ver, v_err = api_version_of(conn)
    if not ver then return nil, v_err end
    local wid, w_err = url_guard.validate_numeric_id(type(conn) == "table" and conn.waba_id or nil, "waba_id")
    if not wid then return nil, w_err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {
        { "fields", "id,name,status,category,language,components,rejected_reason" },
    }
    if type(o.status) == "string" and o.status ~= "" then
        q[#q + 1] = { "status", o.status }
    end
    if type(o.category) == "string" and o.category ~= "" then
        q[#q + 1] = { "category", o.category }
    end
    if type(o.language) == "string" and o.language ~= "" then
        q[#q + 1] = { "language", o.language }
    end
    if type(o.name) == "string" and o.name ~= "" then
        q[#q + 1] = { "name", o.name }
    end
    if type(o.limit) == "number" and o.limit >= 1 then
        q[#q + 1] = { "limit", tostring(math.floor(o.limit)) }
    end
    if type(o.after) == "string" and o.after ~= "" then
        q[#q + 1] = { "after", o.after }
    end
    return send_request(conn, "GET", "/" .. (ver :: string) .. "/" .. (wid :: string) .. "/message_templates", q, nil, deadline)
end

-- GET /{api_version}/{template_id}
function M.get_template(conn: any, template_id: string, deadline: string?): (any?, error?)
    local ver, v_err = api_version_of(conn)
    if not ver then return nil, v_err end
    local tid, t_err = url_guard.validate_numeric_id(template_id, "template_id")
    if not tid then return nil, t_err end
    local q: { { string } } = {
        { "fields", "id,name,status,category,language,components,rejected_reason" },
    }
    return send_request(conn, "GET", "/" .. (ver :: string) .. "/" .. (tid :: string), q, nil, deadline)
end

-- GET /{api_version}/{media_id}?fields=id,messaging_product,mime_type,sha256,file_size
-- Intentionally omits the temporary download url field.
function M.get_media_metadata(conn: any, media_id: string, deadline: string?): (any?, error?)
    local ver, v_err = api_version_of(conn)
    if not ver then return nil, v_err end
    local mid, m_err = url_guard.validate_numeric_id(media_id, "media_id")
    if not mid then return nil, m_err end
    local q: { { string } } = {
        { "fields", "id,messaging_product,mime_type,sha256,file_size" },
    }
    return send_request(conn, "GET", "/" .. (ver :: string) .. "/" .. (mid :: string), q, nil, deadline)
end

-- POST /{api_version}/{phone_number_id}/messages
function M.send_message(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    local ver, v_err = api_version_of(conn)
    if not ver then return nil, v_err end
    local pid, p_err = url_guard.validate_numeric_id(type(conn) == "table" and conn.phone_number_id or nil, "phone_number_id")
    if not pid then return nil, p_err end
    return send_request(conn, "POST", "/" .. (ver :: string) .. "/" .. (pid :: string) .. "/messages", nil, payload, deadline)
end

return M

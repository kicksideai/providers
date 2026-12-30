-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Hardened Intercom REST API v2.11 HTTP transport with regional HTTPS:443
-- pinning, capacity_http pacing (Retry-After + X-RateLimit-Reset), 10 MiB body
-- cap, deadline clamping, 3xx refusal, response URL origin+path parity,
-- fail-closed malformed 2xx JSON, complete 5xx body suppression, and
-- secret/Bearer/JWT redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client

M.INTERCOM_VERSION = "2.11"
M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024 -- 10 MiB
M.DEFAULT_TIMEOUT_SECONDS = 15
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M.MAX_RETRY_AFTER_MS = 300000

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function resolve_timeout(conn: any, deadline: string?): (string?, error?)
    local raw_timeout = type(conn) == "table" and conn.timeout_seconds or nil
    local configured, t_err = url_guard.validate_timeout_seconds(raw_timeout)
    if not configured then return nil, t_err end
    if type(deadline) ~= "string" or deadline == "" then
        return tostring(configured) .. "s", nil
    end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then
        return tostring(configured) .. "s", nil
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Intercom request deadline elapsed", retryable = true })
    end
    local bounded = math.max(1, math.min(configured :: number, math.floor(rem)))
    return tostring(bounded) .. "s", nil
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
        if type(conn.client_secret) == "string" and conn.client_secret ~= "" then
            out[#out + 1] = conn.client_secret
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

-- Honors Retry-After (seconds or RFC1123 date) and Intercom's X-RateLimit-Reset
-- (Unix epoch seconds), bounded strictly within [1000, MAX_RETRY_AFTER_MS].
function M.parse_retry_after_ms(headers: any): number
    local retry_after = header_value(headers, "retry-after")
    if retry_after then
        local trimmed = trim(retry_after)
        local sec = tonumber(trimmed)
        if sec and sec == sec and sec >= 0 and sec < math.huge then
            return math.max(1000, math.min(M.MAX_RETRY_AFTER_MS, math.ceil(sec * 1000)))
        end
        local ok, ms = pcall(capacity_http.retry_after, { headers = { ["Retry-After"] = trimmed } }, 1000)
        if ok and type(ms) == "number" and ms >= 0 then
            return math.max(1000, math.min(M.MAX_RETRY_AFTER_MS, math.floor(ms)))
        end
    end
    local reset_raw = header_value(headers, "x-ratelimit-reset")
    if reset_raw then
        local reset_sec = tonumber(trim(reset_raw))
        if reset_sec and reset_sec == reset_sec and reset_sec > 0 then
            local delta_ms = math.ceil((reset_sec - time.now():unix()) * 1000)
            if delta_ms > 0 then
                return math.max(1000, math.min(M.MAX_RETRY_AFTER_MS, delta_ms))
            end
        end
    end
    return 1000
end

local function raw_request(
    conn: any,
    method: string,
    path: string,
    params: { [string]: string? }?,
    body: any?,
    deadline: string?,
    extra_secrets: { string }?,
    allow_empty_2xx: boolean?
): (any?, error?)
    local region = type(conn) == "table" and conn.region or "us"
    local qs = query_string(params)
    local safe_url, u_err = url_guard.build_url(region, path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local token = type(conn) == "table" and type(conn.access_token) == "string" and conn.access_token or ""
    if token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Intercom connection is missing an access_token" })
    end

    local timeout, t_err = resolve_timeout(conn, deadline)
    if not timeout then return nil, t_err end

    local secrets = collect_secrets(conn, extra_secrets)
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. token,
        ["Intercom-Version"] = M.INTERCOM_VERSION,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-intercom-provider",
    }
    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout :: string,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Intercom request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    -- A failed write may have reached Intercom, so only reads are retryable.
    local read = method == "GET" or path:sub(-7) == "/search"

    local reply, req_err = M._http.request(method, safe_url :: string, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Intercom request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "Intercom transport failed: " .. url_guard.redact(tostring(req_err), secrets),
            retryable = read,
        })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Intercom returned no response", retryable = read })
    end

    local status = math.floor(tonumber(reply.status_code) or 0)
    -- Refuse all 3xx redirects so Bearer credentials never cross origins or paths.
    if status >= 300 and status < 400 then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Intercom API redirects are not permitted" })
    end
    -- Fail closed if final response URL is missing/empty or violates origin+path parity.
    local final_url = type(reply.url) == "string" and trim(reply.url) or ""
    if final_url == "" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Intercom API response URL missing; refusing unverified redirect target",
        })
    end
    if not url_guard.same_origin_and_path(safe_url, final_url) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Intercom API response URL origin or path mismatch",
        })
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""
    if #raw > M.MAX_RESPONSE_BYTES then
        return {
            success = false,
            status_code = status,
            error_code = "response_too_large",
            error_kind = "invalid_response",
            error = "Intercom response body exceeds 10 MiB limit",
            retryable = read,
        }, nil
    end

    -- Complete 5xx body suppression: never echo upstream 5xx bodies or traces.
    if status >= 500 then
        return {
            success = false,
            status_code = status,
            error_kind = "server_error",
            error = "Intercom API server error (HTTP " .. tostring(status) .. ")",
            details = "[5xx response body redacted]",
            retryable = read,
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
                and "Intercom returned empty response body"
                or "Intercom returned malformed JSON response"
            return {
                success = false,
                status_code = status,
                error_code = "invalid_response",
                error_kind = "invalid_response",
                error = msg,
                message = msg,
                retryable = read,
            }, nil
        end
        return { success = true, status_code = status, data = parsed }, nil
    end

    local safe_raw = url_guard.redact(raw, secrets)
    local err_msg = "Intercom API error (HTTP " .. tostring(status) .. ")"
    local err_code: string? = nil
    if type(parsed) == "table" then
        local pt = parsed :: { [string]: any }
        if type(pt.errors) == "table" and type((pt.errors :: { any })[1]) == "table" then
            local first = (pt.errors :: { any })[1] :: { [string]: any }
            if type(first.code) == "string" and first.code ~= "" then
                err_code = first.code
            end
            if type(first.message) == "string" and first.message ~= "" then
                err_msg = err_msg .. ": " .. url_guard.redact(first.message, secrets)
            end
        elseif type(pt.message) == "string" and pt.message ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(pt.message, secrets)
        elseif type(pt.error) == "string" and pt.error ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(pt.error, secrets)
        end
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 240)
    end

    local retry_after_ms: number? = nil
    if status == 429 then
        retry_after_ms = M.parse_retry_after_ms(reply.headers)
    end
    local error_kind = "request_failed"
    if status == 401 then
        error_kind = "unauthorized"
    elseif status == 403 then
        error_kind = "forbidden"
    elseif status == 404 then
        error_kind = "not_found"
    elseif status == 409 then
        error_kind = "conflict"
    elseif status == 422 then
        error_kind = "unprocessable"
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

local send_request = capacity_http.wrap(raw_request, function(conn: any): (string?, error?)
    if type(conn) == "table" and type(conn.component_id) == "string" and conn.component_id ~= "" then
        return conn.component_id, nil
    end
    return nil, nil
end)

M.request = send_request

function M.get_me(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/me", nil, nil, deadline, nil, false)
end

function M.list_admins(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/admins", nil, nil, deadline, nil, false)
end

function M.list_teams(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/teams", nil, nil, deadline, nil, false)
end

function M.list_tags(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/tags", nil, nil, deadline, nil, false)
end

function M.list_collections(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if o.page ~= nil then params.page = tostring(math.floor(tonumber(o.page) or 1)) end
    if o.per_page ~= nil then params.per_page = tostring(math.floor(tonumber(o.per_page) or 50)) end
    return send_request(conn, "GET", "/help_center/collections", params, nil, deadline, nil, false)
end

function M.list_conversations(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if o.per_page ~= nil then params.per_page = tostring(math.floor(tonumber(o.per_page) or 20)) end
    if type(o.starting_after) == "string" and o.starting_after ~= "" then params.starting_after = o.starting_after end
    return send_request(conn, "GET", "/conversations", params, nil, deadline, nil, false)
end

function M.get_conversation(conn: any, conversation_id: string, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local cid, err = url_guard.validate_id(conversation_id, "conversation_id")
    if not cid then return nil, err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if type(o.display_as) == "string" and o.display_as ~= "" then params.display_as = o.display_as end
    return send_request(conn, "GET", "/conversations/" .. url_guard.encode_component(cid :: string), params, nil, deadline, nil, false)
end

function M.search_conversations(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/conversations/search", nil, payload, deadline, nil, false)
end

function M.reply_conversation(conn: any, conversation_id: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local cid, err = url_guard.validate_id(conversation_id, "conversation_id")
    if not cid then return nil, err end
    return send_request(conn, "POST", "/conversations/" .. url_guard.encode_component(cid :: string) .. "/reply", nil, payload, deadline, nil, false)
end

function M.update_conversation_parts(conn: any, conversation_id: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local cid, err = url_guard.validate_id(conversation_id, "conversation_id")
    if not cid then return nil, err end
    return send_request(conn, "POST", "/conversations/" .. url_guard.encode_component(cid :: string) .. "/parts", nil, payload, deadline, nil, false)
end

function M.attach_conversation_tag(conn: any, conversation_id: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local cid, err = url_guard.validate_id(conversation_id, "conversation_id")
    if not cid then return nil, err end
    return send_request(conn, "POST", "/conversations/" .. url_guard.encode_component(cid :: string) .. "/tags", nil, payload, deadline, nil, false)
end

function M.detach_conversation_tag(conn: any, conversation_id: string, tag_id: string, admin_id: string, deadline: string?): (any?, error?)
    local cid, c_err = url_guard.validate_id(conversation_id, "conversation_id")
    if not cid then return nil, c_err end
    local tid, t_err = url_guard.validate_id(tag_id, "tag_id")
    if not tid then return nil, t_err end
    local aid, a_err = url_guard.validate_id(admin_id, "admin_id")
    if not aid then return nil, a_err end
    local path = "/conversations/" .. url_guard.encode_component(cid :: string)
        .. "/tags/" .. url_guard.encode_component(tid :: string)
    return send_request(conn, "DELETE", path, nil, { admin_id = aid }, deadline, nil, true)
end

function M.list_contacts(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if o.per_page ~= nil then params.per_page = tostring(math.floor(tonumber(o.per_page) or 20)) end
    if type(o.starting_after) == "string" and o.starting_after ~= "" then params.starting_after = o.starting_after end
    return send_request(conn, "GET", "/contacts", params, nil, deadline, nil, false)
end

function M.get_contact(conn: any, contact_id: string, deadline: string?): (any?, error?)
    local cid, err = url_guard.validate_id(contact_id, "contact_id")
    if not cid then return nil, err end
    return send_request(conn, "GET", "/contacts/" .. url_guard.encode_component(cid :: string), nil, nil, deadline, nil, false)
end

function M.search_contacts(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/contacts/search", nil, payload, deadline, nil, false)
end

function M.create_contact(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/contacts", nil, payload, deadline, nil, false)
end

function M.update_contact(conn: any, contact_id: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local cid, err = url_guard.validate_id(contact_id, "contact_id")
    if not cid then return nil, err end
    return send_request(conn, "PUT", "/contacts/" .. url_guard.encode_component(cid :: string), nil, payload, deadline, nil, false)
end

function M.list_companies(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if o.page ~= nil then params.page = tostring(math.floor(tonumber(o.page) or 1)) end
    if o.per_page ~= nil then params.per_page = tostring(math.floor(tonumber(o.per_page) or 20)) end
    if type(o.name) == "string" and o.name ~= "" then params.name = o.name end
    if type(o.company_id) == "string" and o.company_id ~= "" then params.company_id = o.company_id end
    return send_request(conn, "GET", "/companies", params, nil, deadline, nil, false)
end

function M.list_articles(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if o.page ~= nil then params.page = tostring(math.floor(tonumber(o.page) or 1)) end
    if o.per_page ~= nil then params.per_page = tostring(math.floor(tonumber(o.per_page) or 20)) end
    return send_request(conn, "GET", "/articles", params, nil, deadline, nil, false)
end

return M

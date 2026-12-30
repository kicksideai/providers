-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Zoom REST API v2 HTTP transport client enforcing strict HTTPS:443
-- https://api.zoom.us/v2/ origin & path pinning, canonical kickside/oauth
-- persisted token retrieval and single-retry 401 refresh via
-- get_access_token({ rejected_access_token = ... }), bounded 5..120s timeout
-- honoring deadline, 10 MiB max_response_body, fail-closed response.url
-- same-origin AND path parity, 3xx redirect refusal, fail-closed malformed 2xx
-- JSON validation (with explicit 204 No Content support for PATCH/DELETE),
-- complete 5xx body suppression, capacity_http.wrap honoring Retry-After,
-- X-RateLimit-Retry-After, and X-RateLimit-Reset, and prose-safe redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client
M._capacity_wrap = capacity_http.wrap
M._now_epoch = function(): number
    return math.floor(time.now():unix_nano() / 1000000000)
end

M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 30
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M.DEFAULT_RATE_LIMIT_MS = 1000
M.MAX_RETRY_AFTER_MS = 86400000

type RequestOpts = {
    allow_empty_204?: boolean,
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

local function clamp_delay_ms(ms: number): number
    if ms ~= ms or ms < 0 then return 0 end
    if ms > M.MAX_RETRY_AFTER_MS then return M.MAX_RETRY_AFTER_MS end
    return math.floor(ms)
end

-- Honors Retry-After, Zoom X-RateLimit-Retry-After, and X-RateLimit-Reset
-- (Unix epoch seconds or RFC1123/numeric delay), clamped to [0, MAX_RETRY_AFTER_MS].
function M.parse_retry_after_ms(headers: any): number?
    local ra = header_ci(headers, "retry-after")
    if ra == nil or ra == "" then
        ra = header_ci(headers, "x-ratelimit-retry-after")
    end
    if ra ~= nil and ra ~= "" then
        local ok, delay = pcall(capacity_http.retry_after, {
            headers = { ["Retry-After"] = ra },
        }, M.DEFAULT_RATE_LIMIT_MS)
        if ok and type(delay) == "number" and delay == delay and delay >= 0 and delay < math.huge then
            return clamp_delay_ms(delay)
        end
        return M.DEFAULT_RATE_LIMIT_MS
    end
    local reset_hdr = header_ci(headers, "x-ratelimit-reset")
    if reset_hdr ~= nil and reset_hdr ~= "" then
        local reset_sec = tonumber(reset_hdr)
        if reset_sec ~= nil and reset_sec == reset_sec and reset_sec > 0 and reset_sec < math.huge then
            local now_sec = M._now_epoch()
            local delta_ms = (reset_sec - now_sec) * 1000
            if delta_ms > 0 then
                return clamp_delay_ms(math.ceil(delta_ms))
            end
            return M.DEFAULT_RATE_LIMIT_MS
        end
    end
    return nil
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

-- Parses scheme://authority and path using RFC 3986 split ^([^/%?#]+)(.*)$.
local function split_origin_and_path(url: string): (string?, string?)
    local scheme, rest = url:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil, nil end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or not tail then return nil, nil end
    local s = string.lower(scheme)
    local a = string.lower(authority)
    local host: string
    local port: string?
    if a:sub(1, 1) == "[" then
        local h, p = a:match("^(%[[^%]]+%]):?(%d*)$")
        if not h then return nil, nil end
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
    local path_part = (tail :: string):match("^([^%?#]*)") or ""
    return s .. "://" .. host .. ":" .. eff_port, path_part
end

-- Fails closed on missing/empty/whitespace reply.url, checks BOTH same-origin
-- AND exact path parity (rejecting silent redirects to different endpoints),
-- and refuses 3xx responses.
local function verify_reply_origin_path_and_redirect(reply: any, expected_url: string): error?
    local final_url = type(reply.url) == "string" and (reply.url:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    if final_url == "" then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zoom API response URL missing; refusing unverified redirect target",
        })
    end
    local expected_origin, expected_path = split_origin_and_path(expected_url)
    local final_origin, final_path = split_origin_and_path(final_url)
    if not expected_origin or not final_origin or final_origin ~= expected_origin then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zoom API request redirected to a different origin",
        })
    end
    if not expected_path or not final_path or final_path ~= expected_path then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zoom API request redirected to an unexpected path",
        })
    end
    local status = tonumber(reply.status_code) or 0
    if status >= 300 and status < 400 then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zoom API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
        })
    end
    return nil
end

local function safe_token(v: any): string?
    if type(v) ~= "string" or v == "" or v:find("[%c%s]") then
        return nil
    end
    return v
end

local function acquire_token(conn: any, rejected: string?, secrets: { string }): (string?, string?, error?)
    if type(conn) ~= "table" then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Zoom connection handle is required" })
    end
    if conn.oauth ~= nil then
        local req = rejected and { rejected_access_token = rejected } or {}
        local res, err = conn.oauth:get_access_token(req)
        if err then
            return nil, "Zoom OAuth token retrieval failed: " .. url_guard.redact(tostring(err), secrets), nil
        end
        if type(res) ~= "table" then
            return nil, "Zoom OAuth connection returned an invalid token payload; reconnect Zoom", nil
        end
        local rt = res :: { [string]: any }
        if rt.success ~= true or rt.is_expired == true then
            local reason = type(rt.error) == "string" and rt.error ~= "" and url_guard.redact(rt.error, secrets) or "token expired or revoked"
            return nil, "Zoom OAuth authorization required (" .. reason .. ")", nil
        end
        local tok = safe_token(rt.access_token)
        if not tok then
            return nil, "Zoom OAuth connection returned an empty or malformed access_token", nil
        end
        secrets[#secrets + 1] = tok
        return tok, nil, nil
    end
    if rejected ~= nil then
        return nil, nil, nil
    end
    local tok = safe_token(conn.access_token)
    if not tok then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Zoom connection is missing a valid access_token" })
    end
    secrets[#secrets + 1] = tok
    return tok, nil, nil
end

local function parse_zoom_error(parsed: any, secrets: { string }): (string?, string?)
    if type(parsed) ~= "table" then return nil, nil end
    local pt = parsed :: { [string]: any }
    local pcode: string? = nil
    if type(pt.code) == "number" then
        pcode = tostring(math.floor(pt.code))
    elseif type(pt.code) == "string" and pt.code ~= "" then
        pcode = pt.code
    end
    local msg = type(pt.message) == "string" and pt.message or (type(pt.reason) == "string" and pt.reason or nil)
    if type(msg) == "string" and msg ~= "" then
        return url_guard.redact(msg, secrets), pcode
    end
    local detail = pt.error_description or (type(pt.error) == "string" and pt.error or nil)
    if type(detail) == "string" and detail ~= "" then
        return url_guard.redact(detail, secrets), pcode
    end
    return nil, pcode
end

local function execute_request(
    conn: any,
    method: string,
    sub_path: string,
    query_pairs: { { string } }?,
    body: any?,
    deadline: string?,
    req_opts: RequestOpts?
): (any?, error?)
    local safe_url, u_err = url_guard.build_api_url(sub_path, query_string(query_pairs))
    if not safe_url then return nil, u_err end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Zoom request deadline elapsed", retryable = true })
    end

    local secrets: { string } = {}
    local ro = req_opts or {}

    local encoded_body: string? = nil
    if body ~= nil then
        if type(body) == "string" then
            encoded_body = body :: string
        else
            local enc, enc_err = json.encode(body)
            if enc_err or type(enc) ~= "string" then
                return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Zoom request JSON body" })
            end
            encoded_body = enc
        end
    end

    local function build_opts(token: string): { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string }
        local headers: { [string]: string } = {
            ["Authorization"] = "Bearer " .. token,
            ["Accept"] = "application/json",
            ["User-Agent"] = "kickside-zoom-provider",
        }
        if encoded_body ~= nil then
            headers["Content-Type"] = "application/json"
        end
        local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
            headers = headers,
            timeout = timeout :: string,
            max_response_body = M.MAX_RESPONSE_BYTES,
        }
        if encoded_body ~= nil then
            opts.body = encoded_body
        end
        return opts
    end

    -- A failed write may have reached Zoom, so only reads are retryable.
    local read = method == "GET"

    local function dispatch_once(token: string): (any?, error?)
        local reply, req_err = M._http.request(method, safe_url :: string, build_opts(token))
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Zoom request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "Zoom transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = read,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Zoom returned no response", retryable = read })
        end
        local sec_err = verify_reply_origin_path_and_redirect(reply, safe_url :: string)
        if sec_err then return nil, sec_err end
        return reply, nil
    end

    local token, auth_fail_msg, tok_err = acquire_token(conn, nil, secrets)
    if tok_err then return nil, tok_err end
    if not token then
        return {
            success = false,
            status_code = 401,
            error_kind = "needs_reauth",
            error = auth_fail_msg or "Zoom OAuth authorization required",
            retryable = false,
        }, nil
    end

    local reply, d_err = dispatch_once(token :: string)
    if not reply then return nil, d_err end

    local status = tonumber(reply.status_code) or 0
    -- Single-retry 401 refresh via kickside.oauth:oauth_connection_contract
    if status == 401 and conn.oauth ~= nil then
        local refreshed, refresh_msg, refresh_err = acquire_token(conn, token, secrets)
        if refresh_err then return nil, refresh_err end
        if not refreshed then
            return {
                success = false,
                status_code = 401,
                error_kind = "needs_reauth",
                error = refresh_msg or "Zoom OAuth token refresh failed; reconnect Zoom",
                retryable = false,
            }, nil
        end
        reply, d_err = dispatch_once(refreshed :: string)
        if not reply then return nil, d_err end
        status = tonumber(reply.status_code) or 0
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
        local trimmed = (raw:gsub("^%s+", ""):gsub("%s+$", ""))
        if status == 204 and ro.allow_empty_204 == true and trimmed == "" then
            return {
                success = true,
                status_code = 204,
                data = {},
            }, nil
        end
        if trimmed == "" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Zoom API returned an empty response body (HTTP " .. tostring(status) .. ")",
                retryable = read,
            }, nil
        end
        if trimmed:sub(1, 1) ~= "{" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Zoom API returned non-object JSON response (HTTP " .. tostring(status) .. ")",
                retryable = read,
            }, nil
        end
        local decoded, dec_err = json.decode(trimmed)
        if dec_err or type(decoded) ~= "table" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Zoom API returned malformed JSON response (HTTP " .. tostring(status) .. ")",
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
        local decoded, dec_err = json.decode(raw)
        if not dec_err then parsed = decoded end
    end
    local safe_raw = url_guard.redact(raw, secrets)
    local detail_msg, provider_code = parse_zoom_error(parsed, secrets)
    local err_msg = "Zoom API error (HTTP " .. tostring(status) .. ")"
    if detail_msg and detail_msg ~= "" then
        err_msg = err_msg .. ": " .. detail_msg
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 200)
    end

    local out: { [string]: any } = {
        success = false,
        status_code = status,
        error = err_msg,
        details = safe_raw:sub(1, 300),
        provider_code = provider_code,
        retryable = status == 429,
    }
    if status == 429 then
        out.error_kind = "rate_limited"
        out.retry_after_ms = M.parse_retry_after_ms(reply.headers) or M.DEFAULT_RATE_LIMIT_MS
    end
    return out, nil
end

local function connection_identity(conn: any): (string?, error?)
    if type(conn) == "table" then
        local raw_cid = conn.component_id or conn.connection_id
        if type(raw_cid) == "string" and raw_cid ~= "" then
            return raw_cid, nil
        end
    end
    return nil, nil
end

function M.request(
    conn: any,
    method: string,
    sub_path: string,
    query_pairs: { { string } }?,
    body: any?,
    deadline: string?,
    req_opts: RequestOpts?
): (any?, error?)
    local wrapped = M._capacity_wrap(execute_request, connection_identity)
    return wrapped(conn, method, sub_path, query_pairs, body, deadline, req_opts)
end

-- ─── Zoom REST API v2 resource methods ──────────────────────────────────

function M.get_user(conn: any, user_id: string, deadline: string?): (any?, error?)
    local uid, err = url_guard.validate_user_id(user_id, "user_id")
    if not uid then return nil, err end
    return M.request(conn, "GET", "users/" .. url_guard.encode_component(uid :: string), nil, nil, deadline)
end

function M.list_users(conn: any, params: { { string } }?, deadline: string?): (any?, error?)
    return M.request(conn, "GET", "users", params, nil, deadline)
end

function M.list_meetings(conn: any, user_id: string, params: { { string } }?, deadline: string?): (any?, error?)
    local uid, err = url_guard.validate_user_id(user_id, "user_id")
    if not uid then return nil, err end
    return M.request(conn, "GET", "users/" .. url_guard.encode_component(uid :: string) .. "/meetings", params, nil, deadline)
end

function M.get_meeting(conn: any, meeting_id: any, params: { { string } }?, deadline: string?): (any?, error?)
    local mid, err = url_guard.validate_numeric_meeting_id(meeting_id, "meeting_id")
    if not mid then return nil, err end
    return M.request(conn, "GET", "meetings/" .. (mid :: string), params, nil, deadline)
end

function M.list_recordings(conn: any, user_id: string, params: { { string } }?, deadline: string?): (any?, error?)
    local uid, err = url_guard.validate_user_id(user_id, "user_id")
    if not uid then return nil, err end
    return M.request(conn, "GET", "users/" .. url_guard.encode_component(uid :: string) .. "/recordings", params, nil, deadline)
end

function M.get_recording(conn: any, meeting_id: any, params: { { string } }?, deadline: string?): (any?, error?)
    local mid, err = url_guard.validate_meeting_id_or_uuid(meeting_id, "meeting_id")
    if not mid then return nil, err end
    local encoded = url_guard.encode_meeting_path_id(mid :: string)
    return M.request(conn, "GET", "meetings/" .. encoded .. "/recordings", params, nil, deadline)
end

function M.list_past_participants(conn: any, meeting_id: any, params: { { string } }?, deadline: string?): (any?, error?)
    local mid, err = url_guard.validate_meeting_id_or_uuid(meeting_id, "meeting_id")
    if not mid then return nil, err end
    local encoded = url_guard.encode_meeting_path_id(mid :: string)
    return M.request(conn, "GET", "past_meetings/" .. encoded .. "/participants", params, nil, deadline)
end

function M.list_webinars(conn: any, user_id: string, params: { { string } }?, deadline: string?): (any?, error?)
    local uid, err = url_guard.validate_user_id(user_id, "user_id")
    if not uid then return nil, err end
    return M.request(conn, "GET", "users/" .. url_guard.encode_component(uid :: string) .. "/webinars", params, nil, deadline)
end

function M.create_meeting(conn: any, user_id: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local uid, err = url_guard.validate_user_id(user_id, "user_id")
    if not uid then return nil, err end
    return M.request(conn, "POST", "users/" .. url_guard.encode_component(uid :: string) .. "/meetings", nil, payload, deadline)
end

function M.update_meeting(conn: any, meeting_id: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    local mid, err = url_guard.validate_numeric_meeting_id(meeting_id, "meeting_id")
    if not mid then return nil, err end
    return M.request(conn, "PATCH", "meetings/" .. (mid :: string), nil, payload, deadline, { allow_empty_204 = true })
end

function M.delete_meeting(conn: any, meeting_id: any, params: { { string } }?, deadline: string?): (any?, error?)
    local mid, err = url_guard.validate_numeric_meeting_id(meeting_id, "meeting_id")
    if not mid then return nil, err end
    return M.request(conn, "DELETE", "meetings/" .. (mid :: string), params, nil, deadline, { allow_empty_204 = true })
end

function M.add_meeting_registrant(conn: any, meeting_id: any, payload: { [string]: any }, params: { { string } }?, deadline: string?): (any?, error?)
    local mid, err = url_guard.validate_numeric_meeting_id(meeting_id, "meeting_id")
    if not mid then return nil, err end
    return M.request(conn, "POST", "meetings/" .. (mid :: string) .. "/registrants", params, payload, deadline)
end

return M

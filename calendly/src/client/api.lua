-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Calendly REST API v2 HTTP transport client enforcing strict HTTPS:443
-- api.calendly.com origin & path pinning, canonical kickside/oauth persisted
-- token retrieval and single-retry 401 refresh via get_access_token({
-- rejected_access_token = ... }), bounded timeout honoring deadline, 10 MiB
-- max_response_body, fail-closed reply.url same-origin + path parity, 3xx
-- redirect refusal, fail-closed malformed 2xx JSON validation, complete 5xx
-- body suppression, capacity_http.wrap honoring Retry-After and
-- X-RateLimit-Reset, and prose-safe secret redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client

M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 30
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M.DEFAULT_RATE_LIMIT_MS = 1000
M.MAX_RETRY_AFTER_MS = 86400000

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

-- Honors Retry-After (seconds or RFC1123 date) and falls back to
-- X-RateLimit-Reset / X-Rate-Limit-Reset (Unix epoch seconds or delta seconds)
-- even when Retry-After is present but malformed/unparseable.
function M.parse_retry_after_ms(headers: any, now_unix_override: number?): number?
    local saw_header = false
    local ra = header_ci(headers, "retry-after")
    if ra and ra ~= "" then
        saw_header = true
        local ok, delay = pcall(capacity_http.retry_after, {
            headers = { ["Retry-After"] = ra },
        }, M.DEFAULT_RATE_LIMIT_MS)
        if ok and type(delay) == "number" and delay == delay and delay >= 0 and delay < math.huge then
            if delay > M.MAX_RETRY_AFTER_MS then
                return M.MAX_RETRY_AFTER_MS
            end
            return math.floor(delay)
        end
    end

    local reset = header_ci(headers, "x-ratelimit-reset") or header_ci(headers, "x-rate-limit-reset")
    if reset and reset ~= "" then
        saw_header = true
        local trimmed = (reset:gsub("^%s+", ""):gsub("%s+$", ""))
        local n = tonumber(trimmed)
        if n and n == n and n >= 0 and n < math.huge then
            local delay_ms: number
            if n > 1000000000 then
                local now_sec = now_unix_override or time.now():unix()
                delay_ms = math.max(0, math.ceil((n - now_sec) * 1000))
            else
                delay_ms = math.ceil(n * 1000)
            end
            if delay_ms > M.MAX_RETRY_AFTER_MS then
                return M.MAX_RETRY_AFTER_MS
            end
            return math.floor(delay_ms)
        end
    end
    if saw_header then
        return M.DEFAULT_RATE_LIMIT_MS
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

local function split_origin_and_path(url: string): (string?, string?)
    local scheme, rest = url:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil, nil end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or not tail then return nil, nil end
    local s = string.lower(scheme)
    local a = string.lower(authority :: string)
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
    if path_part == "" then path_part = "/" end
    return s .. "://" .. host .. ":" .. eff_port, path_part
end

-- Fail-closed verification on reply.url: rejects missing/empty/whitespace
-- reply.url, enforces same-origin AND exact path parity, and refuses 3xx.
local function verify_reply_origin_and_redirect(reply: any, expected_url: string): error?
    local final_url = type(reply.url) == "string" and (reply.url:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    if final_url == "" then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Calendly API response URL missing; refusing unverified redirect target",
        })
    end
    local expected_origin, expected_path = split_origin_and_path(expected_url)
    local final_origin, final_path = split_origin_and_path(final_url)
    if not expected_origin or not final_origin or final_origin ~= expected_origin then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Calendly API request redirected to a different origin",
        })
    end
    if not expected_path or not final_path or final_path ~= expected_path then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Calendly API request redirected to a different path",
        })
    end
    local status = tonumber(reply.status_code) or 0
    if status >= 300 and status < 400 then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Calendly API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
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
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Calendly connection handle is required" })
    end
    if conn.oauth ~= nil then
        local req = rejected and { rejected_access_token = rejected } or {}
        local res, err = conn.oauth:get_access_token(req)
        if err then
            return nil, "Calendly OAuth token retrieval failed: " .. url_guard.redact(tostring(err), secrets), nil
        end
        if type(res) ~= "table" then
            return nil, "Calendly OAuth connection returned an invalid token payload; reconnect Calendly", nil
        end
        local rt = res :: { [string]: any }
        if rt.success ~= true or rt.is_expired == true then
            local reason = type(rt.error) == "string" and rt.error ~= "" and url_guard.redact(rt.error, secrets) or "token expired or revoked"
            return nil, "Calendly OAuth authorization required (" .. reason .. ")", nil
        end
        local tok = safe_token(rt.access_token)
        if not tok then
            return nil, "Calendly OAuth connection returned an empty or malformed access_token", nil
        end
        secrets[#secrets + 1] = tok
        return tok, nil, nil
    end
    if rejected ~= nil then
        return nil, nil, nil
    end
    local tok = safe_token(conn.access_token)
    if not tok then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Calendly connection is missing a valid access_token" })
    end
    secrets[#secrets + 1] = tok
    return tok, nil, nil
end

local function parse_calendly_error(parsed: any, secrets: { string }): (string?, string?)
    if type(parsed) ~= "table" then return nil, nil end
    local pt = parsed :: { [string]: any }
    local title = type(pt.title) == "string" and pt.title or ""
    local message = type(pt.message) == "string" and pt.message or ""
    local pcode = type(pt.title) == "string" and pt.title ~= "" and pt.title or nil
    if type(pt.details) == "table" and #(pt.details :: { any }) > 0 then
        local d1 = (pt.details :: { any })[1]
        if type(d1) == "table" then
            local dt = d1 :: { [string]: any }
            if type(dt.code) == "string" and dt.code ~= "" then
                pcode = dt.code
            end
            if type(dt.message) == "string" and dt.message ~= "" then
                local param = type(dt.parameter) == "string" and dt.parameter ~= "" and (dt.parameter .. ": ") or ""
                if message == "" then
                    message = param .. dt.message
                else
                    message = message .. " (" .. param .. dt.message .. ")"
                end
            end
        end
    end
    local combined = message ~= "" and message or title
    if combined ~= "" then
        return url_guard.redact(combined, secrets), pcode
    end
    local fallback = pt.error_description or (type(pt.error) == "string" and pt.error or nil)
    if type(fallback) == "string" and fallback ~= "" then
        return url_guard.redact(fallback, secrets), pcode
    end
    return nil, pcode
end

local function send_request_inner(
    conn: any,
    method: string,
    path: string,
    query_pairs: { { string } }?,
    body: any?,
    deadline: string?
): (any?, error?)
    local safe_url, u_err = url_guard.build_api_url(path, query_string(query_pairs))
    if not safe_url then return nil, u_err end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Calendly request deadline elapsed", retryable = true })
    end

    local secrets: { string } = {}
    local encoded_body: string? = nil
    if body ~= nil then
        if type(body) == "string" then
            encoded_body = body :: string
        else
            local enc, enc_err = json.encode(body)
            if enc_err or type(enc) ~= "string" then
                return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Calendly request JSON body" })
            end
            encoded_body = enc
        end
    end

    local function build_opts(token: string): { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string }
        local headers: { [string]: string } = {
            ["Authorization"] = "Bearer " .. token,
            ["Accept"] = "application/json",
            ["User-Agent"] = "kickside-calendly-provider",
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

    -- A failed write may have reached Calendly, so only reads are retryable.
    local read = string.upper(method) == "GET"

    local function dispatch_once(token: string): (any?, error?)
        local reply, req_err = M._http.request(method, safe_url :: string, build_opts(token))
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Calendly request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "Calendly transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = read,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Calendly returned no response", retryable = read })
        end
        local sec_err = verify_reply_origin_and_redirect(reply, safe_url :: string)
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
            error = auth_fail_msg or "Calendly OAuth authorization required",
            retryable = false,
        }, nil
    end

    local reply, d_err = dispatch_once(token :: string)
    if not reply then return nil, d_err end

    local status = tonumber(reply.status_code) or 0
    -- Single 401 OAuth refresh retry via kickside.oauth:oauth_connection_contract.
    if status == 401 and conn.oauth ~= nil then
        local refreshed, refresh_msg, refresh_err = acquire_token(conn, token, secrets)
        if refresh_err then return nil, refresh_err end
        if not refreshed then
            return {
                success = false,
                status_code = 401,
                error_kind = "needs_reauth",
                error = refresh_msg or "Calendly OAuth token refresh failed; reconnect Calendly",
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
        if trimmed == "" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Calendly API returned an empty response body (HTTP " .. tostring(status) .. ")",
                retryable = read,
            }, nil
        end
        if trimmed:sub(1, 1) ~= "{" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Calendly API returned non-object JSON response (HTTP " .. tostring(status) .. ")",
                retryable = read,
            }, nil
        end
        local decoded, dec_err = json.decode(trimmed)
        if dec_err or type(decoded) ~= "table" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Calendly API returned malformed JSON response (HTTP " .. tostring(status) .. ")",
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
    local detail_msg, provider_code = parse_calendly_error(parsed, secrets)
    local err_msg = "Calendly API error (HTTP " .. tostring(status) .. ")"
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

local function extract_component_id(conn: any): (string?, error?)
    if type(conn) ~= "table" then return nil, nil end
    local cid = conn.component_id or conn.connection_id
    if type(cid) == "string" and cid ~= "" then
        return cid, nil
    end
    return nil, nil
end

-- Wrap transport with canonical capacity_http.wrap for per-connection rate-limit floor enforcement.
M._send_raw = send_request_inner
M._request = capacity_http.wrap(send_request_inner, extract_component_id)

function M.request(
    conn: any,
    method: string,
    path: string,
    query_pairs: { { string } }?,
    body: any?,
    deadline: string?
): (any?, error?)
    return M._request(conn, method, path, query_pairs, body, deadline)
end

function M.get_current_user(conn: any, deadline: string?): (any?, error?)
    return M.request(conn, "GET", "/users/me", nil, nil, deadline)
end

function M.list_event_types(conn: any, query_pairs: { { string } }, deadline: string?): (any?, error?)
    return M.request(conn, "GET", "/event_types", query_pairs, nil, deadline)
end

function M.get_event_type(conn: any, uuid: string, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_uuid(uuid, "event_type_uuid")
    if not id then return nil, err end
    return M.request(conn, "GET", "/event_types/" .. (id :: string), nil, nil, deadline)
end

function M.list_scheduled_events(conn: any, query_pairs: { { string } }, deadline: string?): (any?, error?)
    return M.request(conn, "GET", "/scheduled_events", query_pairs, nil, deadline)
end

function M.get_scheduled_event(conn: any, uuid: string, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_uuid(uuid, "event_uuid")
    if not id then return nil, err end
    return M.request(conn, "GET", "/scheduled_events/" .. (id :: string), nil, nil, deadline)
end

function M.list_event_invitees(conn: any, event_uuid: string, query_pairs: { { string } }?, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_uuid(event_uuid, "event_uuid")
    if not id then return nil, err end
    return M.request(conn, "GET", "/scheduled_events/" .. (id :: string) .. "/invitees", query_pairs, nil, deadline)
end

function M.list_available_times(conn: any, query_pairs: { { string } }, deadline: string?): (any?, error?)
    return M.request(conn, "GET", "/event_type_available_times", query_pairs, nil, deadline)
end

function M.list_organization_memberships(conn: any, query_pairs: { { string } }, deadline: string?): (any?, error?)
    return M.request(conn, "GET", "/organization_memberships", query_pairs, nil, deadline)
end

function M.create_scheduling_link(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return M.request(conn, "POST", "/scheduling_links", nil, payload, deadline)
end

function M.cancel_event(conn: any, event_uuid: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_uuid(event_uuid, "event_uuid")
    if not id then return nil, err end
    return M.request(conn, "POST", "/scheduled_events/" .. (id :: string) .. "/cancellation", nil, payload, deadline)
end

function M.mark_invitee_no_show(conn: any, invitee_uri: string, deadline: string?): (any?, error?)
    local uri, _, err = url_guard.validate_calendly_uri(invitee_uri, "invitee")
    if not uri then return nil, err end
    return M.request(conn, "POST", "/invitee_no_shows", nil, { invitee = uri :: string }, deadline)
end

return M

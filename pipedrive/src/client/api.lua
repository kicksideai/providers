-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Hardened HTTP transport for Pipedrive REST API v2 & v1:
--   * Canonical kickside.contract:credential_redaction for ALL secret redaction
--   * Strict HTTPS:443 ([a-z0-9-].)?pipedrive.com/api/v[12]/ via url_guard
--   * Personal API token sent exclusively via x-api-token header (never query string)
--   * OAuth 2.0 Bearer token with single 401 refresh retry
--   * 10 MiB max response body cap
--   * Strict timeout_seconds validation + caller deadline clamping
--   * Unconditional 3xx refusal + fail-closed response.url origin/path parity check
--   * Complete 5xx body suppression
--   * Non-retryable post-2xx mutation failures (retryable = false for direct callers,
--     ambiguous_mutation = true so at_most_once sink transitions cleanly to UNCERTAIN)
--   * capacity_http.wrap honoring Retry-After and X-RateLimit-Reset

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local capacity_http = require("capacity_http")
local redaction = require("credential_redaction")
local url_guard = require("url_guard")

local M = {}

M._http = http_client
M.MAX_RESPONSE_BYTES = 10 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 30
M.MAX_RETRY_AFTER_MS = 300000

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function is_read_method(method: string): boolean
    local m = method:upper()
    return m == "GET" or m == "HEAD"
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

local function header_nonneg_number(headers: any, name: string): number?
    local raw = header_value(headers, name)
    if not raw then return nil end
    local cleaned = trim(raw)
    if not cleaned:match("^%d+%.?%d*$") then return nil end
    local n = tonumber(cleaned)
    if not n or n ~= n or n < 0 then return nil end
    return n
end

-- Parses Retry-After or X-RateLimit-Reset (Pipedrive seconds-to-reset header).
function M.parse_retry_after_ms(headers: any): integer?
    local raw = header_value(headers, "retry-after")
    if raw then
        local ok_ra, ms = pcall(capacity_http.retry_after, { headers = { ["Retry-After"] = raw } }, 1000)
        if ok_ra and type(ms) == "number" and ms >= 0 then
            return math.min(M.MAX_RETRY_AFTER_MS, math.floor(ms)) :: integer
        end
        return 1000
    end
    local reset_sec = header_nonneg_number(headers, "x-ratelimit-reset")
    if reset_sec ~= nil then
        local ms = math.floor(reset_sec * 1000)
        if ms <= 0 then ms = 1000 end
        return math.min(M.MAX_RETRY_AFTER_MS, ms) :: integer
    end
    local remaining = header_nonneg_number(headers, "x-ratelimit-remaining")
    if remaining == 0 then
        return 2000
    end
    return nil
end

local function resolve_timeout(conn: any, deadline: string?): (string?, error?)
    local configured, t_err = url_guard.validate_timeout_seconds(
        type(conn) == "table" and conn.timeout_seconds or nil,
        M.DEFAULT_TIMEOUT_SECONDS
    )
    if t_err or not configured then
        return nil, t_err
    end
    if type(deadline) ~= "string" or deadline == "" then
        return tostring(configured) .. "s", nil
    end
    local parsed, p_err = time.parse(time.RFC3339, deadline)
    if p_err or not parsed then
        return nil, errors.new({ kind = errors.INVALID, message = "Invalid caller deadline" })
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Pipedrive request deadline elapsed", retryable = true })
    end
    local bounded = math.max(1, math.min(configured, math.floor(rem)))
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

local function build_redactor(conn: any, active_token: string?, extra_secrets: { string }?): any
    local secrets: { string } = {}
    if type(active_token) == "string" and active_token ~= "" then
        secrets[#secrets + 1] = active_token
    end
    if type(conn) == "table" and type(conn.api_token) == "string" and conn.api_token ~= "" then
        secrets[#secrets + 1] = conn.api_token
    end
    if type(extra_secrets) == "table" then
        for _, s in ipairs(extra_secrets) do
            if type(s) == "string" and s ~= "" then
                secrets[#secrets + 1] = s
            end
        end
    end
    return redaction.new(table.unpack(secrets))
end

local function resolve_credential(conn: any, rejected_token: string?): (string?, error?)
    if type(conn) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "Pipedrive connection is required" })
    end
    if conn.auth_mode == "api_token" then
        if rejected_token ~= nil then
            return nil, nil
        end
        local tok = type(conn.api_token) == "string" and trim(conn.api_token) or ""
        if tok == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "Pipedrive connection is missing an api_token" })
        end
        return tok, nil
    end
    if conn.auth_mode == "oauth" then
        local oauth_conn = conn.oauth_conn
        if not oauth_conn then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Pipedrive OAuth connection is not open; reconnect the account",
                details = { code = "needs_reauth" },
            })
        end
        local dto: { [string]: any } = {}
        if type(rejected_token) == "string" and rejected_token ~= "" then
            dto.rejected_access_token = rejected_token
        end
        local raw, tok_err = oauth_conn:get_access_token(dto)
        if tok_err then
            local redact = build_redactor(conn, rejected_token, nil)
            if errors.is(tok_err, errors.UNAVAILABLE)
                or errors.is(tok_err, errors.TIMEOUT)
                or errors.is(tok_err, errors.INTERNAL) then
                return nil, redact.wrap(tok_err, "Pipedrive OAuth token service temporarily unavailable")
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Pipedrive OAuth token retrieval failed; reconnect the account",
                details = { code = "needs_reauth" },
            })
        end
        if type(raw) ~= "table" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Pipedrive OAuth token retrieval returned invalid payload",
                details = { code = "needs_reauth" },
            })
        end
        local res = raw :: { success: boolean?, is_expired: boolean?, access_token: string?, error: string? }
        if res.success == false or res.is_expired == true then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Pipedrive OAuth token expired or refresh failed; reconnect the account",
                details = { code = "needs_reauth" },
            })
        end
        local tok = type(res.access_token) == "string" and trim(res.access_token) or ""
        if tok == "" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Pipedrive OAuth connection returned an empty access token",
                details = { code = "needs_reauth" },
            })
        end
        return tok, nil
    end
    return nil, errors.new({ kind = errors.INVALID, message = "Unsupported Pipedrive auth_mode" })
end

local function extract_pipedrive_error(parsed: any, status: number, safe_raw: string, redact: any): (string, string?)
    local err_msg = "Pipedrive API error (HTTP " .. tostring(status) .. ")"
    local err_code: string? = nil
    if type(parsed) == "table" then
        local pt = parsed :: { [string]: any }
        if type(pt.error_code) == "string" or type(pt.error_code) == "number" then
            err_code = tostring(pt.error_code)
        elseif type(pt.code) == "string" or type(pt.code) == "number" then
            err_code = tostring(pt.code)
        end
        local detail = pt.error or pt.message or pt.error_info
        if type(detail) == "string" and trim(detail) ~= "" then
            err_msg = err_msg .. ": " .. tostring(redact.text(trim(detail)))
        end
        if type(pt.error_info) == "string" and trim(pt.error_info) ~= "" and pt.error_info ~= detail then
            err_msg = err_msg .. " (" .. tostring(redact.text(trim(pt.error_info))) .. ")"
        end
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 240)
    end
    return err_msg, err_code
end

local function execute_once(
    conn: any,
    method: string,
    safe_url: string,
    token: string,
    body: any?,
    deadline: string?,
    extra_secrets: { string }?
): (any?, error?)
    local timeout, to_err = resolve_timeout(conn, deadline)
    if to_err or not timeout then
        return nil, to_err
    end

    local headers: { [string]: string } = {
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-pipedrive-provider",
    }
    if conn.auth_mode == "api_token" then
        headers["x-api-token"] = token
    else
        headers["Authorization"] = "Bearer " .. token
    end

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Pipedrive request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local redact = build_redactor(conn, token, extra_secrets)
    local reply, req_err = M._http.request(method, safe_url, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive request blocked by outbound security policy" })
        end
        return nil, redact.wrap(req_err, "Pipedrive transport failed")
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Pipedrive returned no response", retryable = is_read_method(method) })
    end

    local status = math.floor(tonumber(reply.status_code) or 0)
    -- Fail-closed response.url same-origin and path parity check (missing/empty/whitespace
    -- reply.url is refused unconditionally so silent redirects cannot bypass parity).
    local final_url = type(reply.url) == "string" and trim(reply.url) or ""
    if final_url == "" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Pipedrive API response URL missing; refusing unverified redirect target",
        })
    end
    if not url_guard.same_origin_and_path(safe_url, final_url) then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive API redirected to a different origin or path" })
    end
    -- Refuse all 3xx redirects unconditionally so x-api-token and Bearer tokens never leak.
    if status >= 300 and status < 400 then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive API redirects are not permitted" })
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""

    -- Complete 5xx body suppression.
    if status >= 500 then
        return {
            success = false,
            status_code = status,
            error_kind = "server_error",
            error = "Pipedrive API server error (HTTP " .. tostring(status) .. ")",
            details = "[5xx response body redacted]",
            retryable = is_read_method(method),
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

    local read_op = is_read_method(method)
    if status >= 200 and status < 300 then
        if decode_err or trim(raw) == "" or type(parsed) ~= "table" then
            local msg = trim(raw) == ""
                and "Pipedrive returned empty 2xx response body"
                or "Pipedrive returned malformed 2xx JSON response"
            return {
                success = false,
                status_code = status,
                error_code = "invalid_response",
                error_kind = "invalid_response",
                error = msg,
                message = msg,
                retryable = read_op,
                ambiguous_mutation = (not read_op),
            }, nil
        end
        local pt = parsed :: { [string]: any }
        if pt.success == false then
            local safe_raw = tostring(redact.text(raw))
            local err_msg, err_code = extract_pipedrive_error(pt, status, safe_raw, redact)
            return {
                success = false,
                status_code = status,
                error_code = err_code or "api_error",
                error_kind = "api_error",
                error = err_msg,
                details = safe_raw:sub(1, 400),
                retryable = false,
                ambiguous_mutation = false,
            }, nil
        end
        return {
            success = true,
            status_code = status,
            data = pt.data,
            additional_data = type(pt.additional_data) == "table" and pt.additional_data or nil,
            raw = pt,
        }, nil
    end

    local safe_raw = tostring(redact.text(raw))
    local err_msg, err_code = extract_pipedrive_error(parsed, status, safe_raw, redact)
    local retry_after_ms: integer? = nil
    local error_kind = "request_failed"
    if status == 401 then
        error_kind = "unauthorized"
    elseif status == 403 then
        error_kind = "forbidden"
    elseif status == 404 then
        error_kind = "not_found"
    elseif status == 429 then
        error_kind = "rate_limited"
        retry_after_ms = M.parse_retry_after_ms(reply.headers) or 1000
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

function M.raw_request(
    conn: any,
    method: string,
    path: string,
    params: { [string]: string? }?,
    body: any?,
    deadline: string?,
    extra_secrets: { string }?
): (any?, error?)
    local token, tok_err = resolve_credential(conn, nil)
    if tok_err or not token then return nil, tok_err end

    local origin = type(conn) == "table" and conn.api_origin or nil
    local qs = query_string(params)
    local safe_url, u_err = url_guard.build_url(origin, path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local res, err = execute_once(conn, method, safe_url, token, body, deadline, extra_secrets)
    if err then return nil, err end

    -- Single 401 retry for OAuth connections via get_access_token({ rejected_access_token = token }).
    if type(res) == "table" and res.success == false and res.status_code == 401 and conn.auth_mode == "oauth" then
        local new_token, r_err = resolve_credential(conn, token)
        if r_err then
            return nil, r_err
        end
        if new_token and new_token ~= token then
            local retry_secrets: { string } = { token }
            if type(extra_secrets) == "table" then
                for _, s in ipairs(extra_secrets) do
                    retry_secrets[#retry_secrets + 1] = s
                end
            end
            return execute_once(conn, method, safe_url, new_token, body, deadline, retry_secrets)
        end
    end

    return res, nil
end

-- Wrap all outbound Pipedrive API requests in kickside.connection:capacity_http so
-- 429 rate-limit windows are shared across concurrent requests for the same component_id.
M.request = capacity_http.wrap(M.raw_request)

function M.get(conn: any, path: string, params: { [string]: string? }?, deadline: string?): (any?, error?)
    return M.request(conn, "GET", path, params, nil, deadline, nil)
end

function M.post(conn: any, path: string, body: any, params: { [string]: string? }?, deadline: string?): (any?, error?)
    return M.request(conn, "POST", path, params, body, deadline, nil)
end

function M.patch(conn: any, path: string, body: any, params: { [string]: string? }?, deadline: string?): (any?, error?)
    return M.request(conn, "PATCH", path, params, body, deadline, nil)
end

return M

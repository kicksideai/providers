-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Hardened HTTP transport for Asana REST API v1.0:
--   * Strict HTTPS:443 app.asana.com (/api/1.0/) via url_guard
--   * 10 MiB max response body cap
--   * Strict timeout_seconds validation + caller deadline clamping
--   * 3xx redirect refusal + fail-closed response.url origin & path parity check
--   * Complete 5xx body suppression + secret/Bearer/JWT redaction
--   * capacity_http.wrap honoring Retry-After headers
--   * Single 401 retry via oauth:get_access_token({ rejected_access_token = token })
--   * Non-retryable post-2xx mutation failures (retryable = false, post_2xx_ambiguous = true)

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local capacity_http = require("capacity_http")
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

function M.parse_retry_after_ms(headers: any): integer?
    local raw = header_value(headers, "retry-after")
    if not raw then return nil end
    local ok_ra, ms = pcall(capacity_http.retry_after, { headers = { ["Retry-After"] = raw } }, 1000)
    if ok_ra and type(ms) == "number" and ms >= 0 then
        return math.min(M.MAX_RETRY_AFTER_MS, math.floor(ms)) :: integer
    end
    return 1000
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
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Asana request deadline elapsed", retryable = true })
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

local function collect_secrets(conn: any, active_token: string?, extra_secrets: { string }?): { string }
    local out: { string } = {}
    if type(active_token) == "string" and active_token ~= "" then
        out[#out + 1] = active_token
    end
    if type(conn) == "table" then
        if type(conn.access_token) == "string" and conn.access_token ~= "" then
            out[#out + 1] = conn.access_token
        end
        if type(conn.webhook_secret) == "string" and conn.webhook_secret ~= "" then
            out[#out + 1] = conn.webhook_secret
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

local function resolve_bearer_token(conn: any, rejected_token: string?): (string?, error?)
    if type(conn) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "Asana connection is required" })
    end
    if conn.auth_mode == "pat" then
        if rejected_token ~= nil then
            return nil, nil
        end
        local tok = type(conn.access_token) == "string" and trim(conn.access_token) or ""
        if tok == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "Asana connection is missing an access_token" })
        end
        return tok, nil
    end
    if conn.auth_mode == "oauth" then
        local oauth_conn = conn.oauth_conn
        if not oauth_conn then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana OAuth connection is not open; reconnect the account",
                details = { code = "needs_reauth" },
            })
        end
        local dto: { [string]: any } = {}
        if type(rejected_token) == "string" and rejected_token ~= "" then
            dto.rejected_access_token = rejected_token
        end
        local raw, tok_err = oauth_conn:get_access_token(dto)
        if tok_err then
            if errors.is(tok_err, errors.UNAVAILABLE)
                or errors.is(tok_err, errors.TIMEOUT)
                or errors.is(tok_err, errors.INTERNAL) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Asana OAuth token service temporarily unavailable: "
                        .. url_guard.redact(tostring(tok_err), collect_secrets(conn, rejected_token, nil)),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana OAuth token retrieval failed; reconnect the account",
                details = { code = "needs_reauth" },
            })
        end
        if type(raw) ~= "table" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana OAuth token retrieval returned invalid payload",
                details = { code = "needs_reauth" },
            })
        end
        local res = raw :: { success: boolean?, is_expired: boolean?, access_token: string?, error: string? }
        if res.success == false or res.is_expired == true then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana OAuth token expired or refresh failed; reconnect the account",
                details = { code = "needs_reauth" },
            })
        end
        local tok = type(res.access_token) == "string" and trim(res.access_token) or ""
        if tok == "" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana OAuth connection returned an empty access token",
                details = { code = "needs_reauth" },
            })
        end
        return tok, nil
    end
    return nil, errors.new({ kind = errors.INVALID, message = "Unsupported Asana auth_mode" })
end

local function extract_asana_error(parsed: any, status: number, safe_raw: string, secrets: { string }): (string, string?)
    local err_msg = "Asana API error (HTTP " .. tostring(status) .. ")"
    local err_code: string? = nil
    if type(parsed) == "table" then
        local pt = parsed :: { [string]: any }
        if type(pt.errors) == "table" and type((pt.errors :: { any })[1]) == "table" then
            local first = (pt.errors :: { any })[1] :: { [string]: any }
            if type(first.message) == "string" and trim(first.message) ~= "" then
                err_msg = err_msg .. ": " .. url_guard.redact(trim(first.message), secrets)
            end
            if type(first.phrase) == "string" and trim(first.phrase) ~= "" then
                err_code = trim(first.phrase)
            end
        elseif type(pt.message) == "string" and trim(pt.message) ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(trim(pt.message), secrets)
        elseif type(pt.error) == "string" and trim(pt.error) ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(trim(pt.error), secrets)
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
    extra_headers: { [string]: string }?,
    deadline: string?,
    extra_secrets: { string }?
): (any?, error?)
    local timeout, to_err = resolve_timeout(conn, deadline)
    if to_err or not timeout then
        return nil, to_err
    end

    local is_mutation = (method ~= "GET" and method ~= "HEAD")
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. token,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-asana-provider",
    }
    if type(extra_headers) == "table" then
        for k, v in pairs(extra_headers :: { [string]: string }) do
            if type(k) == "string" and type(v) == "string" and v ~= "" then
                headers[k] = v
            end
        end
    end

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Asana request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local secrets = collect_secrets(conn, token, extra_secrets)
    local reply, req_err = M._http.request(method, safe_url, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Asana request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "Asana transport failed: " .. url_guard.redact(tostring(req_err), secrets),
            retryable = not is_mutation,
        })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Asana returned no response", retryable = not is_mutation })
    end

    local status = math.floor(tonumber(reply.status_code) or 0)
    -- Verify final response URL matches both origin AND path parity (fail closed).
    if type(reply.url) == "string" and reply.url ~= "" then
        if not url_guard.same_origin_and_path(safe_url, reply.url) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Asana API redirected to a different origin or path" })
        end
    end
    -- Refuse all 3xx redirects unconditionally so Bearer tokens never leak.
    if status >= 300 and status < 400 then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Asana API redirects are not permitted" })
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""

    -- Complete 5xx body suppression.
    if status >= 500 then
        return {
            success = false,
            status_code = status,
            error_kind = "server_error",
            error = "Asana API server error (HTTP " .. tostring(status) .. ")",
            details = "[5xx response body redacted]",
            retryable = not is_mutation,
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
        if decode_err or trim(raw) == "" or type(parsed) ~= "table" then
            local msg = trim(raw) == ""
                and "Asana returned empty 2xx response body"
                or "Asana returned malformed 2xx JSON response"
            return {
                success = false,
                status_code = status,
                error_code = "invalid_response",
                error_kind = "invalid_response",
                error = msg,
                message = msg,
                post_2xx_ambiguous = is_mutation,
                retryable = not is_mutation,
            }, nil
        end
        return {
            success = true,
            status_code = status,
            data = parsed,
        }, nil
    end

    local safe_raw = url_guard.redact(raw, secrets)
    local err_msg, err_code = extract_asana_error(parsed, status, safe_raw, secrets)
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
    extra_headers: { [string]: string }?,
    deadline: string?,
    extra_secrets: { string }?
): (any?, error?)
    local qs = query_string(params)
    local safe_url, u_err = url_guard.build_url(path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local token, tok_err = resolve_bearer_token(conn, nil)
    if tok_err or not token then return nil, tok_err end

    local res, err = execute_once(conn, method, safe_url, token, body, extra_headers, deadline, extra_secrets)
    if err then return nil, err end

    -- Single 401 retry for OAuth connections via get_access_token({ rejected_access_token = token }).
    if type(res) == "table" and res.success == false and res.status_code == 401 and conn.auth_mode == "oauth" then
        local refreshed_token, r_err = resolve_bearer_token(conn, token)
        if r_err then
            return nil, r_err
        end
        if refreshed_token and refreshed_token ~= token then
            return execute_once(conn, method, safe_url, refreshed_token, body, extra_headers, deadline, extra_secrets)
        end
    end

    return res, nil
end

-- Wrap all outbound Asana API requests in kickside.connection:capacity_http so
-- 429 Retry-After windows are shared across concurrent requests for the same component_id.
M.request = capacity_http.wrap(M.raw_request)

function M.get(conn: any, path: string, params: { [string]: string? }?, deadline: string?): (any?, error?)
    return M.request(conn, "GET", path, params, nil, nil, deadline, nil)
end

function M.post(conn: any, path: string, body: any, params: { [string]: string? }?, deadline: string?): (any?, error?)
    return M.request(conn, "POST", path, params, body, nil, deadline, nil)
end

function M.put(conn: any, path: string, body: any, params: { [string]: string? }?, deadline: string?): (any?, error?)
    return M.request(conn, "PUT", path, params, body, nil, deadline, nil)
end

return M

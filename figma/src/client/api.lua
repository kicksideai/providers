-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Figma REST API v1 HTTP transport client enforcing:
--   - Strict HTTPS:443 api.figma.com/v(1|2)/... origin & path pinning
--   - Dual auth headers:
--       OAuth 2.0 -> Authorization: Bearer <access_token> (+ single 401 refresh via kickside/oauth)
--       PAT       -> X-Figma-Token: <pat> (never sends Authorization: Bearer; never refreshes)
--   - capacity_http.wrap honoring Retry-After, X-Figma-Plan-Tier, X-Figma-Rate-Limit-Type
--   - Bounded timeout (5..120s, default 30s) honoring deadline
--   - 10 MiB max_response_body
--   - Fail-closed reply.url check (non-empty, same-origin AND exact path parity, 3xx refusal)
--   - Complete 5xx body suppression & fail-closed malformed 2xx JSON validation
--   - Prose-safe redaction including figd_/figu_/figr_ and Bearer/X-Figma-Token headers.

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

type RequestOpts = {
    allow_empty_2xx?: boolean,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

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

local function origin_and_path(url: string): (string?, string?)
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
    local path_only = (tail :: string):match("^([^%?#]*)") or ""
    return s .. "://" .. host .. ":" .. eff_port, path_only
end

local function verify_reply_origin_path_and_redirect(reply: any, expected_url: string): error?
    local final_url = type(reply.url) == "string" and trim(reply.url) or ""
    if final_url == "" then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Figma API response URL missing; refusing unverified redirect target",
        })
    end
    local expected_origin, expected_path = origin_and_path(expected_url)
    local final_origin, final_path = origin_and_path(final_url)
    if not expected_origin or not final_origin or final_origin ~= expected_origin then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Figma API request redirected to a different origin",
        })
    end
    if not expected_path or not final_path or final_path ~= expected_path then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Figma API request redirected to a different path",
        })
    end
    local status = tonumber(reply.status_code) or 0
    if status >= 300 and status < 400 then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Figma API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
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

-- Resolves credentials and auth mode:
--   OAuth connection -> ("oauth", bearer_token)
--   PAT connection   -> ("pat", pat_token)
local function acquire_credentials(conn: any, rejected: string?, secrets: { string }): (string?, string?, string?, error?)
    if type(conn) ~= "table" then
        return nil, nil, nil, errors.new({ kind = errors.INVALID, message = "Figma connection handle is required" })
    end
    if conn.oauth ~= nil then
        local req = rejected and { rejected_access_token = rejected } or {}
        local res, err = conn.oauth:get_access_token(req)
        if err then
            return nil, nil, "Figma OAuth token retrieval failed: " .. url_guard.redact(tostring(err), secrets), nil
        end
        if type(res) ~= "table" then
            return nil, nil, "Figma OAuth connection returned an invalid token payload; reconnect Figma", nil
        end
        local rt = res :: { [string]: any }
        if rt.success ~= true or rt.is_expired == true then
            local reason = type(rt.error) == "string" and rt.error ~= "" and url_guard.redact(rt.error, secrets) or "token expired or revoked"
            return nil, nil, "Figma OAuth authorization required (" .. reason .. ")", nil
        end
        local tok = safe_token(rt.access_token)
        if not tok then
            return nil, nil, "Figma OAuth connection returned an empty or malformed access_token", nil
        end
        secrets[#secrets + 1] = tok
        return "oauth", tok, nil, nil
    end
    if rejected ~= nil then
        return nil, nil, nil, nil
    end
    local tok = safe_token(conn.access_token)
    if not tok then
        return nil, nil, nil, errors.new({ kind = errors.INVALID, message = "Figma connection is missing a valid Personal Access Token" })
    end
    secrets[#secrets + 1] = tok
    return "pat", tok, nil, nil
end

local function parse_figma_error(parsed: any, secrets: { string }): (string?, string?)
    if type(parsed) ~= "table" then return nil, nil end
    local pt = parsed :: { [string]: any }
    local err_msg = type(pt.err) == "string" and pt.err
        or (type(pt.message) == "string" and pt.message
        or (type(pt.error_description) == "string" and pt.error_description
        or (type(pt.error) == "string" and pt.error or nil)))
    local pcode = pt.status ~= nil and tostring(pt.status) or (type(pt.code) == "string" and pt.code or nil)
    if type(err_msg) == "string" and err_msg ~= "" then
        return url_guard.redact(err_msg, secrets), pcode
    end
    return nil, pcode
end

local function resolve_capacity_id(conn: any): (string?, error?)
    if type(conn) ~= "table" then return nil, nil end
    local raw = conn.component_id or conn.connection_id
    if type(raw) == "string" and raw ~= "" then
        return raw, nil
    end
    return nil, nil
end

local function execute_raw_http(
    conn: any,
    method: string,
    safe_url: string,
    encoded_body: string?,
    timeout: string,
    allow_empty_2xx: boolean
): (any?, error?)
    local secrets: { string } = {}

    local function build_opts(auth_kind: string, token: string): { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string }
        local headers: { [string]: string } = {
            ["Accept"] = "application/json",
            ["User-Agent"] = "kickside-figma-provider",
        }
        if auth_kind == "oauth" then
            headers["Authorization"] = "Bearer " .. token
        else
            headers["X-Figma-Token"] = token
        end
        if encoded_body ~= nil then
            headers["Content-Type"] = "application/json"
        end
        local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
            headers = headers,
            timeout = timeout,
            max_response_body = M.MAX_RESPONSE_BYTES,
        }
        if encoded_body ~= nil then
            opts.body = encoded_body
        end
        return opts
    end

    -- A write whose outcome is unknown may have happened, so only a read is retryable.
    local idempotent = method == "GET"

    local function dispatch_once(auth_kind: string, token: string): (any?, error?)
        local reply, req_err = M._http.request(method, safe_url, build_opts(auth_kind, token))
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Figma request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "Figma transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = idempotent,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Figma returned no response", retryable = idempotent })
        end
        local sec_err = verify_reply_origin_path_and_redirect(reply, safe_url)
        if sec_err then return nil, sec_err end
        return reply, nil
    end

    local auth_kind, token, auth_fail_msg, tok_err = acquire_credentials(conn, nil, secrets)
    if tok_err then return nil, tok_err end
    if not token or not auth_kind then
        return {
            success = false,
            status_code = 401,
            error_kind = "needs_reauth",
            error = auth_fail_msg or "Figma OAuth authorization required",
            retryable = false,
        }, nil
    end

    local reply, d_err = dispatch_once(auth_kind, token)
    if not reply then return nil, d_err end

    local status = tonumber(reply.status_code) or 0
    -- Single-retry OAuth 2.0 token refresh via kickside/oauth (NEVER for PAT).
    if status == 401 and auth_kind == "oauth" and conn.oauth ~= nil then
        local ref_kind, refreshed, refresh_msg, refresh_err = acquire_credentials(conn, token, secrets)
        if refresh_err then return nil, refresh_err end
        if not refreshed or not ref_kind then
            return {
                success = false,
                status_code = 401,
                error_kind = "needs_reauth",
                error = refresh_msg or "Figma OAuth token refresh failed; reconnect Figma",
                retryable = false,
            }, nil
        end
        reply, d_err = dispatch_once(ref_kind, refreshed)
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
            retryable = idempotent,
        }, nil
    end

    if status >= 200 and status < 300 then
        local trimmed = trim(raw)
        if trimmed == "" then
            if allow_empty_2xx or status == 204 then
                return {
                    success = true,
                    status_code = status,
                    data = {},
                }, nil
            end
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Figma API returned an empty response body (HTTP " .. tostring(status) .. ")",
                retryable = idempotent,
            }, nil
        end
        if trimmed:sub(1, 1) ~= "{" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Figma API returned non-object JSON response (HTTP " .. tostring(status) .. ")",
                retryable = idempotent,
            }, nil
        end
        local decoded, dec_err = json.decode(trimmed)
        if dec_err or type(decoded) ~= "table" then
            return {
                success = false,
                status_code = status,
                error_kind = "invalid_response",
                error = "Figma API returned malformed JSON response (HTTP " .. tostring(status) .. ")",
                retryable = idempotent,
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
    local detail_msg, provider_code = parse_figma_error(parsed, secrets)
    local err_msg = "Figma API error (HTTP " .. tostring(status) .. ")"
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
        local plan_tier = header_ci(reply.headers, "x-figma-plan-tier")
        local rl_type = header_ci(reply.headers, "x-figma-rate-limit-type")
        if plan_tier and plan_tier ~= "" then
            out.plan_tier = url_guard.redact(plan_tier, secrets)
        end
        if rl_type and rl_type ~= "" then
            out.rate_limit_type = url_guard.redact(rl_type, secrets)
        end
        if out.plan_tier or out.rate_limit_type then
            out.error = out.error
                .. " (plan_tier=" .. tostring(out.plan_tier or "unknown")
                .. ", rate_limit_type=" .. tostring(out.rate_limit_type or "unknown") .. ")"
        end
    end
    return out, nil
end

-- Wrapped with canonical capacity_http.wrap so shared connection retry floors
-- are checked before dispatch and updated on 429 responses.
M._wrapped_execute = capacity_http.wrap(execute_raw_http, resolve_capacity_id)

local function send_request(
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
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Figma request deadline elapsed", retryable = true })
    end

    local encoded_body: string? = nil
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err or type(enc) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Figma request JSON body" })
        end
        encoded_body = enc
    end

    local allow_empty = type(req_opts) == "table" and (req_opts :: RequestOpts).allow_empty_2xx == true
    return M._wrapped_execute(conn, method, safe_url :: string, encoded_body, timeout :: string, allow_empty)
end

-- ─── Figma REST API v1 endpoints ────────────────────────────────────────

function M.get_me(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/v1/me", nil, nil, deadline)
end

function M.list_team_projects(conn: any, team_id: any, deadline: string?): (any?, error?)
    local tid, err = url_guard.validate_team_id(team_id)
    if not tid then return nil, err end
    return send_request(conn, "GET", "/v1/teams/" .. (tid :: string) .. "/projects", nil, nil, deadline)
end

function M.list_project_files(conn: any, project_id: any, branch_data: boolean?, deadline: string?): (any?, error?)
    local pid, err = url_guard.validate_project_id(project_id)
    if not pid then return nil, err end
    local q: { { string } } = {}
    if branch_data == true then
        q[#q + 1] = { "branch_data", "true" }
    end
    return send_request(conn, "GET", "/v1/projects/" .. (pid :: string) .. "/files", q, nil, deadline)
end

function M.get_file(conn: any, file_key: any, params: { { string } }?, deadline: string?): (any?, error?)
    local fk, err = url_guard.validate_file_key(file_key)
    if not fk then return nil, err end
    return send_request(conn, "GET", "/v1/files/" .. (fk :: string), params, nil, deadline)
end

function M.get_file_nodes(conn: any, file_key: any, params: { { string } }?, deadline: string?): (any?, error?)
    local fk, err = url_guard.validate_file_key(file_key)
    if not fk then return nil, err end
    return send_request(conn, "GET", "/v1/files/" .. (fk :: string) .. "/nodes", params, nil, deadline)
end

function M.get_file_metadata(conn: any, file_key: any, deadline: string?): (any?, error?)
    local fk, err = url_guard.validate_file_key(file_key)
    if not fk then return nil, err end
    return send_request(conn, "GET", "/v1/files/" .. (fk :: string) .. "/meta", nil, nil, deadline)
end

function M.list_file_comments(conn: any, file_key: any, as_md: boolean?, deadline: string?): (any?, error?)
    local fk, err = url_guard.validate_file_key(file_key)
    if not fk then return nil, err end
    local q: { { string } } = {}
    if as_md == true then
        q[#q + 1] = { "as_md", "true" }
    end
    return send_request(conn, "GET", "/v1/files/" .. (fk :: string) .. "/comments", q, nil, deadline)
end

function M.list_file_versions(conn: any, file_key: any, params: { { string } }?, deadline: string?): (any?, error?)
    local fk, err = url_guard.validate_file_key(file_key)
    if not fk then return nil, err end
    return send_request(conn, "GET", "/v1/files/" .. (fk :: string) .. "/versions", params, nil, deadline)
end

function M.list_team_components(conn: any, team_id: any, params: { { string } }?, deadline: string?): (any?, error?)
    local tid, err = url_guard.validate_team_id(team_id)
    if not tid then return nil, err end
    return send_request(conn, "GET", "/v1/teams/" .. (tid :: string) .. "/components", params, nil, deadline)
end

function M.get_file_images(conn: any, file_key: any, params: { { string } }?, deadline: string?): (any?, error?)
    local fk, err = url_guard.validate_file_key(file_key)
    if not fk then return nil, err end
    return send_request(conn, "GET", "/v1/images/" .. (fk :: string), params, nil, deadline)
end

function M.post_comment(conn: any, file_key: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    local fk, err = url_guard.validate_file_key(file_key)
    if not fk then return nil, err end
    return send_request(conn, "POST", "/v1/files/" .. (fk :: string) .. "/comments", nil, payload, deadline)
end

function M.delete_comment(conn: any, file_key: any, comment_id: any, deadline: string?): (any?, error?)
    local fk, f_err = url_guard.validate_file_key(file_key)
    if not fk then return nil, f_err end
    local cid, c_err = url_guard.validate_comment_id(comment_id)
    if not cid then return nil, c_err end
    return send_request(conn, "DELETE", "/v1/files/" .. (fk :: string) .. "/comments/" .. (cid :: string), nil, nil, deadline, {
        allow_empty_2xx = true,
    })
end

function M.add_comment_reaction(conn: any, file_key: any, comment_id: any, emoji: string, deadline: string?): (any?, error?)
    local fk, f_err = url_guard.validate_file_key(file_key)
    if not fk then return nil, f_err end
    local cid, c_err = url_guard.validate_comment_id(comment_id)
    if not cid then return nil, c_err end
    local em, e_err = url_guard.validate_emoji(emoji)
    if not em then return nil, e_err end
    return send_request(
        conn,
        "POST",
        "/v1/files/" .. (fk :: string) .. "/comments/" .. (cid :: string) .. "/reactions",
        nil,
        { emoji = em :: string },
        deadline,
        { allow_empty_2xx = true }
    )
end

return M

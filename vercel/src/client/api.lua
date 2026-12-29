-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Vercel REST API transport client (https://api.vercel.com) with strict
-- HTTPS:443 origin allowlist, cross-host redirect refusal, Bearer/secret
-- redaction, 5xx body redaction, bounded responses, and constant-time
-- HMAC-SHA1 webhook signature verification.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local hash = require("hash")
local url_guard = require("url_guard")

local M = {}
M._http = http_client

M.MAX_RESPONSE_BYTES = 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 15
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M.MAX_RETRY_AFTER_MS = 300000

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
    if type(deadline) ~= "string" or deadline == "" then
        return tostring(configured) .. "s"
    end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then
        return tostring(configured) .. "s"
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then return nil end
    local bounded = math.max(1, math.min(configured, math.floor(rem)))
    return tostring(bounded) .. "s"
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
        if type(conn.token) == "string" and conn.token ~= "" then
            out[#out + 1] = conn.token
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

local function parse_retry_after_ms(headers: any): number?
    local raw = header_value(headers, "retry-after")
    if not raw then return nil end
    local sec = tonumber(trim(raw))
    if sec and sec == sec and sec > 0 then
        return math.min(M.MAX_RETRY_AFTER_MS, math.floor(sec * 1000))
    end
    return nil
end

local function send_request(
    conn: any,
    method: string,
    path: string,
    params: { [string]: string? }?,
    body: any?,
    include_team: boolean,
    deadline: string?,
    extra_secrets: { string }?,
    allow_empty_2xx: boolean?
): (any?, error?)
    local q: { [string]: string? } = {}
    if type(params) == "table" then
        for k, v in pairs(params :: { [string]: string? }) do
            q[k] = v
        end
    end
    if include_team and type(conn) == "table" and type(conn.team_id) == "string" and conn.team_id ~= "" then
        q.teamId = conn.team_id
    end
    local qs = query_string(q)
    local safe_url, u_err = url_guard.build_url(path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local token = type(conn) == "table" and type(conn.token) == "string" and conn.token or ""
    if token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Vercel connection is missing an API token" })
    end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Vercel request deadline elapsed", retryable = true })
    end

    local secrets = collect_secrets(conn, extra_secrets)
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. token,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-vercel-provider",
    }
    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Vercel request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local reply, req_err = M._http.request(method, safe_url :: string, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Vercel request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "Vercel transport failed: " .. url_guard.redact(tostring(req_err), secrets),
            retryable = true,
        })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Vercel returned no response", retryable = true })
    end

    local status = math.floor(tonumber(reply.status_code) or 0)
    -- Never follow or trust cross-host redirects where Bearer Authorization could leak.
    if status >= 300 and status < 400 then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Vercel API redirects are not permitted" })
    end
    if type(reply.url) == "string" and reply.url ~= "" then
        local expected_origin = url_guard.origin_of(safe_url)
        local final_origin = url_guard.origin_of(reply.url)
        if not expected_origin or not final_origin or final_origin ~= expected_origin then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Vercel API redirected to a different origin" })
        end
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""

    -- Hard redaction of 5xx upstream response bodies (prevent leaking HTML traces or secrets).
    if status >= 500 then
        return {
            success = false,
            status_code = status,
            error_kind = "server_error",
            error = "Vercel API server error (HTTP " .. tostring(status) .. ")",
            details = "[5xx response body redacted]",
            retryable = true,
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
                and "Vercel returned empty response body"
                or "Vercel returned malformed JSON response"
            return {
                success = false,
                status_code = status,
                error_code = "invalid_response",
                error_kind = "invalid_response",
                error = msg,
                message = msg,
                retryable = true,
            }, nil
        end
        return { success = true, status_code = status, data = parsed }, nil
    end

    local safe_raw = url_guard.redact(raw, secrets)
    local err_msg = "Vercel API error (HTTP " .. tostring(status) .. ")"
    local err_code: string? = nil
    if type(parsed) == "table" then
        local pt = parsed :: { [string]: any }
        local err_obj = pt.error
        if type(err_obj) == "table" then
            local et = err_obj :: { [string]: any }
            if type(et.code) == "string" and et.code ~= "" then
                err_code = et.code
            end
            if type(et.message) == "string" and et.message ~= "" then
                err_msg = err_msg .. ": " .. url_guard.redact(et.message, secrets)
            end
        elseif type(err_obj) == "string" and err_obj ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(err_obj, secrets)
        elseif type(pt.message) == "string" and pt.message ~= "" then
            err_msg = err_msg .. ": " .. url_guard.redact(pt.message, secrets)
        end
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 240)
    end

    local retry_after_ms = status == 429 and parse_retry_after_ms(reply.headers) or nil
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

function M.get_user(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/v2/user", nil, nil, false, deadline, nil)
end

function M.get_team(conn: any, team_id: string, deadline: string?): (any?, error?)
    local tid, err = url_guard.validate_id(team_id, "team_id")
    if not tid then return nil, err end
    return send_request(conn, "GET", "/v2/teams/" .. url_guard.encode_component(tid :: string), nil, nil, false, deadline, nil)
end

function M.list_projects(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if o.limit ~= nil then params.limit = tostring(math.floor(tonumber(o.limit) or 20)) end
    if o.until_ts ~= nil and tostring(o.until_ts) ~= "" then params["until"] = tostring(o.until_ts) end
    if type(o.search) == "string" and trim(o.search) ~= "" then params.search = trim(o.search) end
    return send_request(conn, "GET", "/v9/projects", params, nil, true, deadline, nil)
end

function M.get_project(conn: any, project_ref: string, deadline: string?): (any?, error?)
    local ref, err = url_guard.validate_project_ref(project_ref, "project_id")
    if not ref then return nil, err end
    return send_request(conn, "GET", "/v9/projects/" .. url_guard.encode_component(ref :: string), nil, nil, true, deadline, nil)
end

function M.list_deployments(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if type(o.project_id) == "string" and trim(o.project_id) ~= "" then
        local ref, err = url_guard.validate_project_ref(o.project_id, "project_id")
        if not ref then return nil, err end
        params.projectId = ref
    end
    if type(o.state) == "string" and trim(o.state) ~= "" then params.state = trim(o.state) end
    if type(o.target) == "string" and trim(o.target) ~= "" then params.target = trim(o.target) end
    if o.limit ~= nil then params.limit = tostring(math.floor(tonumber(o.limit) or 20)) end
    if o.until_ts ~= nil and tostring(o.until_ts) ~= "" then params["until"] = tostring(o.until_ts) end
    if o.since_ts ~= nil and tostring(o.since_ts) ~= "" then params.since = tostring(o.since_ts) end
    return send_request(conn, "GET", "/v6/deployments", params, nil, true, deadline, nil)
end

function M.get_deployment(conn: any, deployment_ref: string, deadline: string?): (any?, error?)
    local ref, err = url_guard.validate_deployment_ref(deployment_ref, "deployment_id")
    if not ref then return nil, err end
    return send_request(conn, "GET", "/v13/deployments/" .. url_guard.encode_component(ref :: string), nil, nil, true, deadline, nil)
end

function M.get_deployment_events(conn: any, deployment_ref: string, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local ref, err = url_guard.validate_deployment_ref(deployment_ref, "deployment_id")
    if not ref then return nil, err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if o.limit ~= nil then params.limit = tostring(math.floor(tonumber(o.limit) or 100)) end
    if type(o.direction) == "string" and (o.direction == "forward" or o.direction == "backward") then
        params.direction = o.direction
    end
    if o.builds == true then params.builds = "1" end
    return send_request(conn, "GET", "/v3/deployments/" .. url_guard.encode_component(ref :: string) .. "/events", params, nil, true, deadline, nil)
end

function M.list_domains(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if o.limit ~= nil then params.limit = tostring(math.floor(tonumber(o.limit) or 20)) end
    if o.until_ts ~= nil and tostring(o.until_ts) ~= "" then params["until"] = tostring(o.until_ts) end
    if type(o.project_id) == "string" and trim(o.project_id) ~= "" then
        local ref, err = url_guard.validate_project_ref(o.project_id, "project_id")
        if not ref then return nil, err end
        return send_request(conn, "GET", "/v9/projects/" .. url_guard.encode_component(ref :: string) .. "/domains", params, nil, true, deadline, nil)
    end
    return send_request(conn, "GET", "/v5/domains", params, nil, true, deadline, nil)
end

function M.list_env_vars(conn: any, project_ref: string, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local ref, err = url_guard.validate_project_ref(project_ref, "project_id")
    if not ref then return nil, err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local params: { [string]: string? } = {}
    if type(o.git_branch) == "string" and trim(o.git_branch) ~= "" then params.gitBranch = trim(o.git_branch) end
    return send_request(conn, "GET", "/v9/projects/" .. url_guard.encode_component(ref :: string) .. "/env", params, nil, true, deadline, nil)
end

function M.redeploy(conn: any, payload: { [string]: any }, force_new: boolean?, deadline: string?): (any?, error?)
    local params: { [string]: string? } = {}
    if force_new == true then params.forceNew = "1" end
    return send_request(conn, "POST", "/v13/deployments", params, payload, true, deadline, nil)
end

function M.promote_deployment(conn: any, project_ref: string, deployment_id: string, deadline: string?): (any?, error?)
    local pref, p_err = url_guard.validate_project_ref(project_ref, "project_id")
    if not pref then return nil, p_err end
    local did, d_err = url_guard.validate_id(deployment_id, "deployment_id")
    if not did then return nil, d_err end
    local path = "/v10/projects/" .. url_guard.encode_component(pref :: string) .. "/promote/" .. url_guard.encode_component(did :: string)
    return send_request(conn, "POST", path, nil, {}, true, deadline, nil, true)
end

function M.rollback_deployment(conn: any, project_ref: string, deployment_id: string, deadline: string?): (any?, error?)
    local pref, p_err = url_guard.validate_project_ref(project_ref, "project_id")
    if not pref then return nil, p_err end
    local did, d_err = url_guard.validate_id(deployment_id, "deployment_id")
    if not did then return nil, d_err end
    local path = "/v9/projects/" .. url_guard.encode_component(pref :: string) .. "/rollback/" .. url_guard.encode_component(did :: string)
    return send_request(conn, "POST", path, nil, {}, true, deadline, nil, true)
end

function M.cancel_deployment(conn: any, deployment_id: string, deadline: string?): (any?, error?)
    local did, d_err = url_guard.validate_id(deployment_id, "deployment_id")
    if not did then return nil, d_err end
    local path = "/v12/deployments/" .. url_guard.encode_component(did :: string) .. "/cancel"
    return send_request(conn, "PATCH", path, nil, {}, true, deadline, nil)
end

function M.upsert_env_var(conn: any, project_ref: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local pref, p_err = url_guard.validate_project_ref(project_ref, "project_id")
    if not pref then return nil, p_err end
    local extra: { string } = {}
    if type(payload.value) == "string" and payload.value ~= "" then
        extra[#extra + 1] = payload.value
    end
    local path = "/v10/projects/" .. url_guard.encode_component(pref :: string) .. "/env"
    return send_request(conn, "POST", path, { upsert = "true" }, payload, true, deadline, extra)
end

-- Constant-time string comparison to prevent timing side-channels on HMAC tags.
function M.constant_time_eq(a: string, b: string): boolean
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if #a ~= #b then return false end
    local diff = 0
    for i = 1, #a do
        local x = string.byte(a, i)
        local y = string.byte(b, i)
        if x ~= y then diff = 1 end
    end
    return diff == 0
end

-- Constant-time HMAC-SHA1 verification for Vercel webhook x-vercel-signature.
function M.verify_webhook_signature(secret: string, payload: string, signature: string): (boolean, error?)
    if type(secret) ~= "string" or secret == "" then
        return false, errors.new({ kind = errors.INVALID, message = "Vercel webhook_secret is required" })
    end
    if type(payload) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "Webhook payload must be a string" })
    end
    local provided = trim(signature):lower()
    if #provided ~= 40 or not provided:match("^[0-9a-f]+$") then
        return false, nil
    end
    local expected, h_err = hash.hmac_sha1(payload, secret)
    if h_err or type(expected) ~= "string" then
        return false, errors.new({ kind = errors.INTERNAL, message = "Failed to compute HMAC-SHA1 webhook signature" })
    end
    return M.constant_time_eq((expected :: string):lower(), provided), nil
end

return M

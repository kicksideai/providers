-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Sentry REST API v0 HTTP transport client enforcing strict HTTPS:443 origin
-- allowlist, bounded responses, configurable timeouts, fail-closed JSON array/object
-- shape verification, Link header cursor extraction, Retry-After handling,
-- and token + 5xx body redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client
M._capacity = capacity_http.new()

M.MAX_RESPONSE_BYTES = 2 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 15
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M.DEFAULT_RATE_LIMIT_MS = 1000
M.MAX_RETRY_AFTER_MS = 86400000

type RequestOpts = {
    expect_array?: boolean,
    expect_object?: boolean,
    allow_encoded_slash?: boolean,
    raw_json_body?: string,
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

-- Parses Sentry's Link header for rel="next" with results="true" and returns cursor.
function M.parse_next_cursor(headers: any): string?
    local link = header_ci(headers, "link")
    if not link or link == "" then return nil end
    for segment in link:gmatch("[^,]+") do
        local is_next = segment:find('rel="next"', 1, true) ~= nil
        local has_results = segment:find('results="true"', 1, true) ~= nil
        if is_next and has_results then
            local cur = segment:match('cursor="([^"]+)"')
            if cur and cur ~= "" then return cur end
        end
    end
    return nil
end

-- Parses both numeric-seconds and RFC 1123 HTTP-date Retry-After headers via
-- shared kickside.connection:capacity_http. Clamps finite delays to MAX_RETRY_AFTER_MS
-- and falls back cleanly to DEFAULT_RATE_LIMIT_MS on invalid or non-finite values.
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
        if type(conn.auth_token) == "string" and conn.auth_token ~= "" then
            out[#out + 1] = conn.auth_token
        end
        if type(conn.webhook_secret) == "string" and conn.webhook_secret ~= "" then
            out[#out + 1] = conn.webhook_secret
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

local function send_request(
    conn: any,
    method: string,
    path: string,
    query_pairs: { { string } }?,
    body: any?,
    deadline: string?,
    req_opts: RequestOpts?
): (any?, error?)
    local origin, o_err = url_guard.resolve_origin(type(conn) == "table" and conn.region_url or nil)
    if not origin then return nil, o_err end

    local ro = req_opts or {}
    local qs = query_string(query_pairs)
    local safe_url, u_err = url_guard.build_api_url(
        origin :: string,
        path,
        qs ~= "" and qs or nil,
        ro.allow_encoded_slash and { allow_encoded_slash = true } or nil
    )
    if not safe_url then return nil, u_err end

    local auth_token = type(conn) == "table" and type(conn.auth_token) == "string" and conn.auth_token or ""
    if auth_token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Sentry connection is missing an auth_token" })
    end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Sentry request deadline elapsed", retryable = true })
    end

    local secrets = collect_secrets(conn)
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. auth_token,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-sentry-provider",
    }
    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if type(ro.raw_json_body) == "string" then
        opts.body = ro.raw_json_body
        headers["Content-Type"] = "application/json"
    elseif body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Sentry request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local comp_id: string? = nil
    if type(conn) == "table" then
        local raw_cid = conn.component_id or conn.connection_id
        if type(raw_cid) == "string" and raw_cid ~= "" then
            comp_id = raw_cid
        end
    end

    -- A write whose outcome is unknown may have happened, so only a read is retryable.
    local idempotent = method == "GET"

    local function execute_http(): (any?, error?)
        local reply, req_err = M._http.request(method, safe_url :: string, opts)
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Sentry request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "Sentry transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = idempotent,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Sentry returned no response", retryable = idempotent })
        end

        -- Fail closed if response URL is missing/empty or redirected across origin/subdomain/port.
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
                message = "Sentry request redirected to a different origin",
            })
        end

        local status = tonumber(reply.status_code) or 0
        if status >= 300 and status < 400 then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Sentry API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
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
                retryable = idempotent,
            }, nil
        end

        if status == 204 then
            return {
                success = true,
                status_code = status,
                data = nil,
                next_cursor = nil,
            }, nil
        end

        if status >= 200 and status < 300 then
            local trimmed_raw = (raw:gsub("^%s+", ""):gsub("%s+$", ""))
            if trimmed_raw == "" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Sentry API returned an empty response body (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            local first_char = trimmed_raw:sub(1, 1)
            if ro.expect_array and first_char ~= "[" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Sentry API returned non-array JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            if ro.expect_object and first_char ~= "{" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Sentry API returned non-object JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            local decoded, d_err = json.decode(trimmed_raw)
            if d_err or type(decoded) ~= "table" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Sentry API returned malformed or non-JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            return {
                success = true,
                status_code = status,
                data = decoded,
                next_cursor = M.parse_next_cursor(reply.headers),
            }, nil
        end

        local parsed: any = nil
        if raw ~= "" then
            local decoded, d_err = json.decode(raw)
            if not d_err then
                parsed = decoded
            end
        end

        local safe_raw = url_guard.redact(raw, secrets)
        local err_msg = "Sentry API error (HTTP " .. tostring(status) .. ")"
        if type(parsed) == "table" then
            local pt = parsed :: { [string]: any }
            local detail = pt.detail or pt.error or pt.message
            if type(detail) == "string" and detail ~= "" then
                err_msg = err_msg .. ": " .. url_guard.redact(detail, secrets)
            end
        elseif safe_raw ~= "" then
            err_msg = err_msg .. ": " .. safe_raw:sub(1, 200)
        end

        local out: { [string]: any } = {
            success = false,
            status_code = status,
            error = err_msg,
            details = safe_raw:sub(1, 300),
            retryable = status == 429,
        }
        if status == 429 then
            out.error_kind = "rate_limited"
            out.retry_after_ms = M.parse_retry_after_ms(reply.headers) or M.DEFAULT_RATE_LIMIT_MS
        end
        return out, nil
    end

    return M._capacity.invoke(comp_id, execute_http)
end

function M.get_organization(conn: any, org: string, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    return send_request(conn, "GET", "/api/0/organizations/" .. (o :: string) .. "/", nil, nil, deadline, { expect_object = true })
end

function M.list_projects(conn: any, org: string, cursor: string?, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local q: { { string } } = {}
    if type(cursor) == "string" and cursor ~= "" then q[#q + 1] = { "cursor", cursor } end
    return send_request(conn, "GET", "/api/0/organizations/" .. (o :: string) .. "/projects/", q, nil, deadline, { expect_array = true })
end

-- Always targets the canonical organization issues endpoint (/api/0/organizations/{org}/issues/),
-- passing optional project (slug or numeric ID) as a query parameter.
function M.list_issues(conn: any, org: string, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local o_tbl = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o_tbl.project) == "string" and o_tbl.project ~= "" then
        local proj, p_err = url_guard.validate_slug(o_tbl.project, "project")
        if not proj then return nil, p_err end
        q[#q + 1] = { "project", proj :: string }
    end
    if type(o_tbl.query) == "string" and o_tbl.query ~= "" then q[#q + 1] = { "query", o_tbl.query } end
    if type(o_tbl.stats_period) == "string" and o_tbl.stats_period ~= "" then q[#q + 1] = { "statsPeriod", o_tbl.stats_period } end
    if type(o_tbl.sort) == "string" and o_tbl.sort ~= "" then q[#q + 1] = { "sort", o_tbl.sort } end
    if type(o_tbl.environment) == "string" and o_tbl.environment ~= "" then q[#q + 1] = { "environment", o_tbl.environment } end
    if type(o_tbl.limit) == "number" and o_tbl.limit >= 1 then q[#q + 1] = { "limit", tostring(math.floor(o_tbl.limit)) } end
    if type(o_tbl.cursor) == "string" and o_tbl.cursor ~= "" then q[#q + 1] = { "cursor", o_tbl.cursor } end
    return send_request(conn, "GET", "/api/0/organizations/" .. (o :: string) .. "/issues/", q, nil, deadline, { expect_array = true })
end

function M.get_issue(conn: any, org: string, issue_id: string, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local id, i_err = url_guard.validate_id(issue_id, "issue_id")
    if not id then return nil, i_err end
    return send_request(conn, "GET", "/api/0/organizations/" .. (o :: string) .. "/issues/" .. (id :: string) .. "/", nil, nil, deadline, { expect_object = true })
end

function M.get_latest_event(conn: any, org: string, issue_id: string, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local id, i_err = url_guard.validate_id(issue_id, "issue_id")
    if not id then return nil, i_err end
    return send_request(conn, "GET", "/api/0/organizations/" .. (o :: string) .. "/issues/" .. (id :: string) .. "/events/latest/", nil, nil, deadline, { expect_object = true })
end

function M.list_releases(conn: any, org: string, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local o_tbl = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o_tbl.project) == "string" and o_tbl.project ~= "" then
        local proj, p_err = url_guard.validate_slug(o_tbl.project, "project")
        if not proj then return nil, p_err end
        q[#q + 1] = { "project", proj :: string }
    end
    -- project=-1 names every accessible project; an empty status includes archived releases.
    if o_tbl.every == true then
        q[#q + 1] = { "project", "-1" }
        q[#q + 1] = { "status", "" }
    end
    if type(o_tbl.query) == "string" and o_tbl.query ~= "" then q[#q + 1] = { "query", o_tbl.query } end
    if type(o_tbl.limit) == "number" and o_tbl.limit >= 1 then q[#q + 1] = { "per_page", tostring(math.floor(o_tbl.limit)) } end
    if type(o_tbl.cursor) == "string" and o_tbl.cursor ~= "" then q[#q + 1] = { "cursor", o_tbl.cursor } end
    return send_request(conn, "GET", "/api/0/organizations/" .. (o :: string) .. "/releases/", q, nil, deadline, { expect_array = true })
end

function M.get_release_health(conn: any, org: string, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local o_tbl = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {
        { "field", "sum(session)" },
        { "field", "crash_free_rate(session)" },
        { "field", "crash_free_rate(user)" },
    }
    local stats_period = type(o_tbl.stats_period) == "string" and o_tbl.stats_period ~= "" and o_tbl.stats_period or "24h"
    local interval = type(o_tbl.interval) == "string" and o_tbl.interval ~= "" and o_tbl.interval or "1h"
    q[#q + 1] = { "statsPeriod", stats_period }
    q[#q + 1] = { "interval", interval }
    local raw_proj_id = o_tbl.project_id ~= nil and tostring(o_tbl.project_id) or (type(o_tbl.project) == "string" and o_tbl.project or "")
    if raw_proj_id ~= "" then
        if not raw_proj_id:match("^%d+$") then
            return nil, errors.new({ kind = errors.INVALID, message = "Sentry /sessions/ endpoint requires a numeric project ID" })
        end
        q[#q + 1] = { "project", raw_proj_id }
    end
    if type(o_tbl.environment) == "string" and o_tbl.environment ~= "" then
        q[#q + 1] = { "environment", o_tbl.environment }
    end
    if type(o_tbl.release) == "string" and o_tbl.release ~= "" then
        local ver, v_err = url_guard.validate_release_version(o_tbl.release)
        if not ver then return nil, v_err end
        local escaped = (ver :: string):gsub('"', '\\"')
        q[#q + 1] = { "query", 'release:"' .. escaped .. '"' }
    end
    return send_request(conn, "GET", "/api/0/organizations/" .. (o :: string) .. "/sessions/", q, nil, deadline, { expect_object = true })
end

-- Alerts are organization workflows. No project list means every accessible project.
function M.list_alert_rules(conn: any, org: string, projects: { string }?, cursor: string?, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local q: { { string } } = {}
    for _, project in ipairs(projects or { "-1" }) do
        q[#q + 1] = { "project", project }
    end
    if type(cursor) == "string" and cursor ~= "" then q[#q + 1] = { "cursor", cursor } end
    return send_request(conn, "GET", "/api/0/organizations/" .. (o :: string) .. "/workflows/", q, nil, deadline, { expect_array = true })
end

function M.update_issue(conn: any, org: string, issue_id: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local id, i_err = url_guard.validate_id(issue_id, "issue_id")
    if not id then return nil, i_err end
    return send_request(conn, "PUT", "/api/0/organizations/" .. (o :: string) .. "/issues/" .. (id :: string) .. "/", nil, payload, deadline, { expect_object = true })
end

-- Sentry clears an issue assignee with an empty actor string.
function M.unassign_issue(conn: any, org: string, issue_id: string, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local id, i_err = url_guard.validate_id(issue_id, "issue_id")
    if not id then return nil, i_err end
    return send_request(
        conn,
        "PUT",
        "/api/0/organizations/" .. (o :: string) .. "/issues/" .. (id :: string) .. "/",
        nil,
        nil,
        deadline,
        { expect_object = true, raw_json_body = '{"assignedTo":""}' }
    )
end

function M.add_issue_comment(conn: any, org: string, issue_id: string, text: string, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local id, i_err = url_guard.validate_id(issue_id, "issue_id")
    if not id then return nil, i_err end
    return send_request(conn, "POST", "/api/0/organizations/" .. (o :: string) .. "/issues/" .. (id :: string) .. "/comments/", nil, { text = text }, deadline, { expect_object = true })
end

function M.create_deploy(conn: any, org: string, version: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local o, err = url_guard.validate_slug(org, "organization_slug")
    if not o then return nil, err end
    local ver, v_err = url_guard.validate_release_version(version)
    if not ver then return nil, v_err end
    local encoded_ver = url_guard.encode_component(ver :: string)
    return send_request(
        conn,
        "POST",
        "/api/0/organizations/" .. (o :: string) .. "/releases/" .. encoded_ver .. "/deploys/",
        nil,
        payload,
        deadline,
        { expect_object = true, allow_encoded_slash = true }
    )
end

return M

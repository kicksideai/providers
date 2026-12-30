-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- PagerDuty REST API v2 HTTP transport client enforcing strict HTTPS:443 origin
-- pinning (https://api.pagerduty.com), Token auth + v2 Accept header + optional
-- From header, capacity_http integration + clamped Retry-After, redirect and
-- cross-origin refusal, fail-closed 2xx JSON validation, api.empty_array(),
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
M.ACCEPT_V2 = "application/vnd.pagerduty+json;version=2"

local EMPTY_ARRAY_SENTINEL = {}

type RequestOpts = {
    expect_object?: boolean,
    from_email?: string,
}

-- Returns an explicit empty JSON array sentinel so encode_json_body emits "[]"
-- instead of "{}" for empty array fields.
function M.empty_array(): any
    return { [EMPTY_ARRAY_SENTINEL] = true }
end

local function is_empty_array_box(v: any): boolean
    return type(v) == "table" and (v :: { [any]: any })[EMPTY_ARRAY_SENTINEL] == true
end

local function is_lua_array(t: { [any]: any }): boolean
    local n = #t
    local count = 0
    for k, _ in pairs(t) do
        count = count + 1
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
            return false
        end
    end
    return count == n
end

local function encode_value(v: any, depth: number): (string?, error?)
    if depth > 32 then
        return nil, errors.new({ kind = errors.INVALID, message = "Request JSON exceeds maximum nesting depth" })
    end
    if is_empty_array_box(v) then
        return "[]", nil
    end
    local tv = type(v)
    if tv == "nil" then
        return "null", nil
    elseif tv == "boolean" or tv == "number" or tv == "string" then
        local enc, err = json.encode(v)
        if err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode PagerDuty request JSON scalar" })
        end
        return enc :: string, nil
    elseif tv == "table" then
        local t = v :: { [any]: any }
        if next(t) == nil then
            return "{}", nil
        end
        if is_lua_array(t) then
            local parts: { string } = {}
            for i = 1, #t do
                local encoded, err = encode_value(t[i], depth + 1)
                if not encoded then return nil, err end
                parts[i] = encoded
            end
            return "[" .. table.concat(parts, ",") .. "]", nil
        end
        local keys: { string } = {}
        for k, _ in pairs(t) do
            if type(k) ~= "string" then
                return nil, errors.new({ kind = errors.INVALID, message = "PagerDuty request JSON object keys must be strings" })
            end
            keys[#keys + 1] = k
        end
        table.sort(keys)
        local parts: { string } = {}
        for _, k in ipairs(keys) do
            local val = t[k]
            if val ~= nil then
                local ek, k_err = json.encode(k)
                if k_err then
                    return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode PagerDuty request JSON key" })
                end
                local ev, v_err = encode_value(val, depth + 1)
                if not ev then return nil, v_err end
                parts[#parts + 1] = (ek :: string) .. ":" .. ev
            end
        end
        return "{" .. table.concat(parts, ",") .. "}", nil
    end
    return nil, errors.new({ kind = errors.INVALID, message = "Unsupported value type in PagerDuty request JSON" })
end

function M.encode_json_body(value: any): (string?, error?)
    return encode_value(value, 0)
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

-- Reads Retry-After, or PagerDuty's ratelimit-reset (seconds until the window resets),
-- via shared kickside.connection:capacity_http, clamped to MAX_RETRY_AFTER_MS.
function M.parse_retry_after_ms(headers: any): number?
    local ra = header_ci(headers, "retry-after") or header_ci(headers, "ratelimit-reset")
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
        if type(conn.api_token) == "string" and conn.api_token ~= "" then
            out[#out + 1] = conn.api_token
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
        if type(k) == "string" and k ~= "" and type(v) == "string" and v ~= "" then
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
    local origin, o_err = url_guard.resolve_origin(type(conn) == "table" and conn.region or nil)
    if not origin then return nil, o_err end

    local ro = req_opts or {}
    local qs = query_string(query_pairs)
    local safe_url, u_err = url_guard.build_api_url(origin :: string, path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local api_token = type(conn) == "table" and type(conn.api_token) == "string" and conn.api_token or ""
    if api_token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "PagerDuty connection is missing an api_token" })
    end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "PagerDuty request deadline elapsed", retryable = true })
    end

    local secrets = collect_secrets(conn)
    local headers: { [string]: string } = {
        ["Authorization"] = "Token token=" .. api_token,
        ["Accept"] = M.ACCEPT_V2,
        ["User-Agent"] = "kickside-pagerduty-provider",
    }
    if type(ro.from_email) == "string" and ro.from_email ~= "" then
        local clean_email, e_err = url_guard.validate_email(ro.from_email, "from_email")
        if not clean_email then return nil, e_err end
        headers["From"] = clean_email :: string
    end

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = M.encode_json_body(body)
        if not enc then return nil, enc_err end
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
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "PagerDuty request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "PagerDuty transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = idempotent,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "PagerDuty returned no response", retryable = idempotent })
        end

        -- Fail closed if response URL is missing/empty or redirected across origin/host/port.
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
                message = "PagerDuty request redirected to a different origin",
            })
        end

        local status = tonumber(reply.status_code) or 0
        if status >= 300 and status < 400 then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "PagerDuty API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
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

        if status >= 200 and status < 300 then
            local trimmed_raw = (raw:gsub("^%s+", ""):gsub("%s+$", ""))
            if trimmed_raw == "" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "PagerDuty API returned an empty response body (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            if ro.expect_object ~= false and trimmed_raw:sub(1, 1) ~= "{" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "PagerDuty API returned non-object JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            local decoded, d_err = json.decode(trimmed_raw)
            if d_err or type(decoded) ~= "table" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "PagerDuty API returned malformed or non-JSON response (HTTP " .. tostring(status) .. ")",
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
            local decoded, d_err = json.decode(raw)
            if not d_err then
                parsed = decoded
            end
        end

        local safe_raw = url_guard.redact(raw, secrets)
        local err_msg = "PagerDuty API error (HTTP " .. tostring(status) .. ")"
        if type(parsed) == "table" then
            local pt = parsed :: { [string]: any }
            local inner = type(pt.error) == "table" and (pt.error :: { [string]: any }) or nil
            local detail = inner and inner.message or (type(pt.error) == "string" and pt.error or pt.message)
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

local function append_array_param(q: { { string } }, key: string, values: any)
    if type(values) ~= "table" then return end
    for _, v in ipairs(values :: { any }) do
        if type(v) == "string" and v ~= "" then
            q[#q + 1] = { key, v }
        end
    end
end

function M.get_abilities(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/abilities", nil, nil, deadline, { expect_object = true })
end

function M.list_incidents(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = { { "time_zone", "UTC" } }
    append_array_param(q, "statuses[]", o.statuses)
    append_array_param(q, "urgencies[]", o.urgencies)
    append_array_param(q, "service_ids[]", o.service_ids)
    if o.date_range == "all" then
        q[#q + 1] = { "date_range", "all" }
    else
        if type(o.since) == "string" and o.since ~= "" then q[#q + 1] = { "since", o.since } end
        if type(o["until"]) == "string" and o["until"] ~= "" then q[#q + 1] = { "until", o["until"] } end
    end
    if type(o.sort_by) == "string" and o.sort_by ~= "" then q[#q + 1] = { "sort_by", o.sort_by } end
    if type(o.limit) == "number" and o.limit >= 1 then q[#q + 1] = { "limit", tostring(math.floor(o.limit)) } end
    if type(o.offset) == "number" and o.offset >= 0 then q[#q + 1] = { "offset", tostring(math.floor(o.offset)) } end
    return send_request(conn, "GET", "/incidents", q, nil, deadline, { expect_object = true })
end

function M.get_incident(conn: any, incident_id: string, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_id(incident_id, "incident_id")
    if not id then return nil, err end
    return send_request(conn, "GET", "/incidents/" .. (id :: string), nil, nil, deadline, { expect_object = true })
end

function M.list_incident_notes(conn: any, incident_id: string, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_id(incident_id, "incident_id")
    if not id then return nil, err end
    return send_request(conn, "GET", "/incidents/" .. (id :: string) .. "/notes", nil, nil, deadline, { expect_object = true })
end

function M.list_incident_log_entries(conn: any, incident_id: string, limit: number?, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_id(incident_id, "incident_id")
    if not id then return nil, err end
    local q: { { string } } = { { "time_zone", "UTC" } }
    if type(limit) == "number" and limit >= 1 then
        q[#q + 1] = { "limit", tostring(math.floor(limit)) }
    end
    return send_request(conn, "GET", "/incidents/" .. (id :: string) .. "/log_entries", q, nil, deadline, { expect_object = true })
end

function M.list_log_entries(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = { { "time_zone", "UTC" } }
    if type(o.since) == "string" and o.since ~= "" then q[#q + 1] = { "since", o.since } end
    if type(o["until"]) == "string" and o["until"] ~= "" then q[#q + 1] = { "until", o["until"] } end
    if o.is_overview == true then q[#q + 1] = { "is_overview", "true" } end
    append_array_param(q, "include[]", o.include)
    if type(o.limit) == "number" and o.limit >= 1 then q[#q + 1] = { "limit", tostring(math.floor(o.limit)) } end
    if type(o.offset) == "number" and o.offset >= 0 then q[#q + 1] = { "offset", tostring(math.floor(o.offset)) } end
    return send_request(conn, "GET", "/log_entries", q, nil, deadline, { expect_object = true })
end

function M.list_oncalls(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = { { "time_zone", "UTC" } }
    append_array_param(q, "schedule_ids[]", o.schedule_ids)
    append_array_param(q, "escalation_policy_ids[]", o.escalation_policy_ids)
    if type(o.since) == "string" and o.since ~= "" then q[#q + 1] = { "since", o.since } end
    if type(o["until"]) == "string" and o["until"] ~= "" then q[#q + 1] = { "until", o["until"] } end
    if o.earliest == true then q[#q + 1] = { "earliest", "true" } end
    if type(o.limit) == "number" and o.limit >= 1 then q[#q + 1] = { "limit", tostring(math.floor(o.limit)) } end
    if type(o.offset) == "number" and o.offset >= 0 then q[#q + 1] = { "offset", tostring(math.floor(o.offset)) } end
    return send_request(conn, "GET", "/oncalls", q, nil, deadline, { expect_object = true })
end

function M.list_services(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o.query) == "string" and o.query ~= "" then q[#q + 1] = { "query", o.query } end
    if type(o.limit) == "number" and o.limit >= 1 then q[#q + 1] = { "limit", tostring(math.floor(o.limit)) } end
    if type(o.offset) == "number" and o.offset >= 0 then q[#q + 1] = { "offset", tostring(math.floor(o.offset)) } end
    return send_request(conn, "GET", "/services", q, nil, deadline, { expect_object = true })
end

function M.list_escalation_policies(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o.query) == "string" and o.query ~= "" then q[#q + 1] = { "query", o.query } end
    if type(o.limit) == "number" and o.limit >= 1 then q[#q + 1] = { "limit", tostring(math.floor(o.limit)) } end
    if type(o.offset) == "number" and o.offset >= 0 then q[#q + 1] = { "offset", tostring(math.floor(o.offset)) } end
    return send_request(conn, "GET", "/escalation_policies", q, nil, deadline, { expect_object = true })
end

function M.list_schedules(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o.query) == "string" and o.query ~= "" then q[#q + 1] = { "query", o.query } end
    if type(o.limit) == "number" and o.limit >= 1 then q[#q + 1] = { "limit", tostring(math.floor(o.limit)) } end
    if type(o.offset) == "number" and o.offset >= 0 then q[#q + 1] = { "offset", tostring(math.floor(o.offset)) } end
    return send_request(conn, "GET", "/schedules", q, nil, deadline, { expect_object = true })
end

function M.list_users(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o.query) == "string" and o.query ~= "" then q[#q + 1] = { "query", o.query } end
    if type(o.limit) == "number" and o.limit >= 1 then q[#q + 1] = { "limit", tostring(math.floor(o.limit)) } end
    if type(o.offset) == "number" and o.offset >= 0 then q[#q + 1] = { "offset", tostring(math.floor(o.offset)) } end
    return send_request(conn, "GET", "/users", q, nil, deadline, { expect_object = true })
end

function M.trigger_incident(conn: any, payload: { [string]: any }, from_email: string, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/incidents", nil, payload, deadline, { expect_object = true, from_email = from_email })
end

function M.update_incident(conn: any, incident_id: string, payload: { [string]: any }, from_email: string, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_id(incident_id, "incident_id")
    if not id then return nil, err end
    return send_request(conn, "PUT", "/incidents/" .. (id :: string), nil, payload, deadline, { expect_object = true, from_email = from_email })
end

function M.add_incident_note(conn: any, incident_id: string, content: string, from_email: string, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_id(incident_id, "incident_id")
    if not id then return nil, err end
    return send_request(
        conn,
        "POST",
        "/incidents/" .. (id :: string) .. "/notes",
        nil,
        { note = { content = content } },
        deadline,
        { expect_object = true, from_email = from_email }
    )
end

function M.create_maintenance_window(conn: any, payload: { [string]: any }, from_email: string, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/maintenance_windows", nil, payload, deadline, { expect_object = true, from_email = from_email })
end

return M

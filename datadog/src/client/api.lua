-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Datadog REST API v1 and v2 HTTP transport client enforcing strict site origin
-- allowlist, capacity_http integration, clamped Retry-After + X-RateLimit-Reset
-- parsing, redirect & missing/cross-origin reply.url denial, exact 64-bit integer
-- JSON serialization (api.int64) and api.empty_array(), fail-closed 2xx JSON
-- structural validation, and DD-API-KEY / DD-APPLICATION-KEY / 5xx redaction.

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

local INT64_SENTINEL = {}
local EMPTY_ARRAY_SENTINEL = {}

type RequestOpts = {
    expect_array?: boolean,
    expect_object?: boolean,
    allow_empty_204?: boolean,
    read_only?: boolean,
}

-- Wraps a validated positive 64-bit decimal ID string so encode_json_body emits
-- an exact unquoted 64-bit JSON integer literal without float64 loss.
function M.int64(id_str: any): any
    local valid, err = url_guard.validate_int64_id(id_str, "id")
    if not valid then
        error(tostring(err))
    end
    return { [INT64_SENTINEL] = valid }
end

-- Returns an explicit empty JSON array sentinel so encode_json_body emits "[]"
-- instead of "{}" for empty array fields.
function M.empty_array(): any
    return { [EMPTY_ARRAY_SENTINEL] = true }
end

local function is_int64_box(v: any): string?
    if type(v) == "table" then
        local digits = (v :: { [any]: any })[INT64_SENTINEL]
        if type(digits) == "string" then
            return digits
        end
    end
    return nil
end

local function is_empty_array_box(v: any): boolean
    return type(v) == "table" and (v :: { [any]: any })[EMPTY_ARRAY_SENTINEL] == true
end

local function is_json_array(t: any): boolean
    if type(t) ~= "table" then return false end
    local tbl = t :: { [any]: any }
    local n = #tbl
    local count = 0
    for k, _ in pairs(tbl) do
        count = count + 1
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
            return false
        end
    end
    return count == n
end

local function is_json_object(t: any): boolean
    if type(t) ~= "table" then return false end
    local tbl = t :: { [any]: any }
    for k, _ in pairs(tbl) do
        if type(k) ~= "string" then
            return false
        end
    end
    return true
end

local function encode_value(v: any, depth: number): (string?, error?)
    if depth > 32 then
        return nil, errors.new({ kind = errors.INVALID, message = "Request JSON exceeds maximum nesting depth" })
    end
    local digits = is_int64_box(v)
    if digits then
        return digits, nil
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
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode JSON scalar" })
        end
        return enc :: string, nil
    elseif tv == "table" then
        local t = v :: { [any]: any }
        if next(t) == nil then
            return "{}", nil
        end
        if is_json_array(t) then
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
                return nil, errors.new({ kind = errors.INVALID, message = "JSON object keys must be strings" })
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
                    return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode JSON key" })
                end
                local ev, v_err = encode_value(val, depth + 1)
                if not ev then return nil, v_err end
                parts[#parts + 1] = (ek :: string) .. ":" .. ev
            end
        end
        return "{" .. table.concat(parts, ",") .. "}", nil
    end
    return nil, errors.new({ kind = errors.INVALID, message = "Unsupported value type in JSON payload: " .. tv })
end

function M.encode_json_body(body: any): (string?, error?)
    return encode_value(body, 0)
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
    local parsed, err = time.parse(time.RFC3339NANO, deadline)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, deadline)
    end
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

-- Parses Retry-After (numeric seconds or RFC 1123 HTTP-date via capacity_http)
-- AND falls back to Datadog's X-RateLimit-Reset header (seconds until reset).
-- Clamps all finite delays to [0, MAX_RETRY_AFTER_MS].
function M.parse_retry_after_ms(headers: any): number?
    local ra = header_ci(headers, "retry-after")
    if ra and ra ~= "" then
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
    local reset = header_ci(headers, "x-ratelimit-reset")
    if reset and reset ~= "" then
        local secs = tonumber(reset)
        if secs and secs == secs and secs >= 0 and secs < math.huge then
            local ms = math.ceil(secs * 1000)
            if ms > M.MAX_RETRY_AFTER_MS then
                return M.MAX_RETRY_AFTER_MS
            end
            return ms
        end
        return M.DEFAULT_RATE_LIMIT_MS
    end
    return nil
end

local function collect_secrets(conn: any): { string }
    local out: { string } = {}
    if type(conn) == "table" then
        if type(conn.api_key) == "string" and conn.api_key ~= "" then
            out[#out + 1] = conn.api_key
        end
        if type(conn.app_key) == "string" and conn.app_key ~= "" then
            out[#out + 1] = conn.app_key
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

local function extract_error_detail(parsed: any, secrets: { string }): string?
    if type(parsed) ~= "table" then return nil end
    local pt = parsed :: { [string]: any }
    if type(pt.errors) == "table" then
        local errs = pt.errors :: { any }
        local parts: { string } = {}
        for i = 1, math.min(#errs, 3) do
            local item = errs[i]
            if type(item) == "string" and item ~= "" then
                parts[#parts + 1] = url_guard.redact(item, secrets)
            elseif type(item) == "table" then
                local it = item :: { [string]: any }
                local msg = it.detail or it.title or it.message
                if type(msg) == "string" and msg ~= "" then
                    parts[#parts + 1] = url_guard.redact(msg, secrets)
                end
            end
        end
        if #parts > 0 then
            return table.concat(parts, "; ")
        end
    end
    local single = pt.error or pt.message or pt.detail
    if type(single) == "string" and single ~= "" then
        return url_guard.redact(single, secrets)
    end
    return nil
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
    local origin, o_err = url_guard.resolve_origin(type(conn) == "table" and conn.site or nil)
    if not origin then return nil, o_err end

    local ro = req_opts or {}
    local qs = query_string(query_pairs)
    local safe_url, u_err = url_guard.build_api_url(origin :: string, path, qs ~= "" and qs or nil)
    if not safe_url then return nil, u_err end

    local api_key = type(conn) == "table" and type(conn.api_key) == "string" and conn.api_key or ""
    local app_key = type(conn) == "table" and type(conn.app_key) == "string" and conn.app_key or ""
    if api_key == "" or app_key == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Datadog connection is missing api_key or app_key" })
    end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Datadog request deadline elapsed", retryable = true })
    end

    local secrets = collect_secrets(conn)
    local headers: { [string]: string } = {
        ["DD-API-KEY"] = api_key,
        ["DD-APPLICATION-KEY"] = app_key,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-datadog-provider",
    }
    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = M.encode_json_body(body)
        if not enc then
            return nil, enc_err or errors.new({ kind = errors.INVALID, message = "Failed to encode Datadog request JSON" })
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
    local idempotent = method == "GET" or ro.read_only == true

    local function execute_http(): (any?, error?)
        local reply, req_err = M._http.request(method, safe_url :: string, opts)
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Datadog request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "Datadog transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = idempotent,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Datadog returned no response", retryable = idempotent })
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
                message = "Datadog request redirected to a different origin",
            })
        end

        local status = tonumber(reply.status_code) or 0
        if status >= 300 and status < 400 then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Datadog API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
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

        if status == 204 and ro.allow_empty_204 then
            return {
                success = true,
                status_code = status,
                data = nil,
            }, nil
        end

        if status >= 200 and status < 300 then
            local trimmed_raw = (raw:gsub("^%s+", ""):gsub("%s+$", ""))
            if trimmed_raw == "" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Datadog API returned an empty response body (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            local first_char = trimmed_raw:sub(1, 1)
            if ro.expect_array and first_char ~= "[" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Datadog API returned non-array JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            if ro.expect_object and first_char ~= "{" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Datadog API returned non-object JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            local decoded, d_err = json.decode(trimmed_raw)
            if d_err or type(decoded) ~= "table" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Datadog API returned malformed or non-JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            if ro.expect_array and not is_json_array(decoded) then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Datadog API returned unexpected non-array payload (HTTP " .. tostring(status) .. ")",
                    retryable = idempotent,
                }, nil
            end
            if ro.expect_object and not is_json_object(decoded) then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Datadog API returned unexpected non-object payload (HTTP " .. tostring(status) .. ")",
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
        local detail = extract_error_detail(parsed, secrets)
        local err_msg = "Datadog API error (HTTP " .. tostring(status) .. ")"
        if detail and detail ~= "" then
            err_msg = err_msg .. ": " .. detail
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

-- ─── Datadog API v1 & v2 endpoint wrappers ─────────────────────────────

function M.validate_api_key(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/api/v1/validate", nil, nil, deadline, { expect_object = true })
end

function M.list_monitors(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o.group_states) == "string" and o.group_states ~= "" then q[#q + 1] = { "group_states", o.group_states } end
    if type(o.name) == "string" and o.name ~= "" then q[#q + 1] = { "name", o.name } end
    if type(o.tags) == "string" and o.tags ~= "" then q[#q + 1] = { "tags", o.tags } end
    if type(o.monitor_tags) == "string" and o.monitor_tags ~= "" then q[#q + 1] = { "monitor_tags", o.monitor_tags } end
    if type(o.page) == "number" and o.page >= 0 then q[#q + 1] = { "page", tostring(math.floor(o.page)) } end
    if type(o.page_size) == "number" and o.page_size >= 1 then q[#q + 1] = { "page_size", tostring(math.floor(o.page_size)) } end
    return send_request(conn, "GET", "/api/v1/monitor", q, nil, deadline, { expect_array = true })
end

function M.get_monitor(conn: any, monitor_id: any, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_int64_id(monitor_id, "monitor_id")
    if not id then return nil, err end
    return send_request(conn, "GET", "/api/v1/monitor/" .. (id :: string), nil, nil, deadline, { expect_object = true })
end

function M.query_metrics(conn: any, from_ts: number, to_ts: number, query: string, deadline: string?): (any?, error?)
    local q: { { string } } = {
        { "from", tostring(math.floor(from_ts)) },
        { "to", tostring(math.floor(to_ts)) },
        { "query", query },
    }
    return send_request(conn, "GET", "/api/v1/query", q, nil, deadline, { expect_object = true })
end

function M.search_logs(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/api/v2/logs/events/search", nil, payload, deadline, { expect_object = true, read_only = true })
end

function M.list_events(conn: any, opts: { [string]: any }, deadline: string?): (any?, error?)
    local q: { { string } } = {
        { "start", tostring(math.floor(opts.start)) },
        { "end", tostring(math.floor(opts["end"])) },
    }
    if type(opts.priority) == "string" and opts.priority ~= "" then q[#q + 1] = { "priority", opts.priority } end
    if type(opts.sources) == "string" and opts.sources ~= "" then q[#q + 1] = { "sources", opts.sources } end
    if type(opts.tags) == "string" and opts.tags ~= "" then q[#q + 1] = { "tags", opts.tags } end
    if opts.unaggregated == true then
        q[#q + 1] = { "unaggregated", "true" }
        if type(opts.page) == "number" and opts.page >= 0 then
            q[#q + 1] = { "page", tostring(math.floor(opts.page)) }
        end
    end
    return send_request(conn, "GET", "/api/v1/events", q, nil, deadline, { expect_object = true })
end

function M.list_downtimes(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if o.current_only == true then q[#q + 1] = { "current_only", "true" } end
    if type(o.page_limit) == "number" and o.page_limit >= 1 then q[#q + 1] = { "page[limit]", tostring(math.floor(o.page_limit)) } end
    if type(o.page_offset) == "number" and o.page_offset >= 0 then q[#q + 1] = { "page[offset]", tostring(math.floor(o.page_offset)) } end
    return send_request(conn, "GET", "/api/v2/downtime", q, nil, deadline, { expect_object = true })
end

function M.get_downtime(conn: any, downtime_id: any, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_resource_id(downtime_id, "downtime_id")
    if not id then return nil, err end
    return send_request(conn, "GET", "/api/v2/downtime/" .. (id :: string), nil, nil, deadline, { expect_object = true })
end

function M.list_slos(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o.ids) == "string" and o.ids ~= "" then q[#q + 1] = { "ids", o.ids } end
    if type(o.query) == "string" and o.query ~= "" then q[#q + 1] = { "query", o.query } end
    if type(o.tags_query) == "string" and o.tags_query ~= "" then q[#q + 1] = { "tags_query", o.tags_query } end
    if type(o.limit) == "number" and o.limit >= 1 then q[#q + 1] = { "limit", tostring(math.floor(o.limit)) } end
    if type(o.offset) == "number" and o.offset >= 0 then q[#q + 1] = { "offset", tostring(math.floor(o.offset)) } end
    return send_request(conn, "GET", "/api/v1/slo", q, nil, deadline, { expect_object = true })
end

function M.get_slo_history(conn: any, slo_id: any, from_ts: number, to_ts: number, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_resource_id(slo_id, "slo_id")
    if not id then return nil, err end
    local q: { { string } } = {
        { "from_ts", tostring(math.floor(from_ts)) },
        { "to_ts", tostring(math.floor(to_ts)) },
    }
    return send_request(conn, "GET", "/api/v1/slo/" .. (id :: string) .. "/history", q, nil, deadline, { expect_object = true })
end

function M.list_dashboards(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if o.filter_shared == true then q[#q + 1] = { "filter[shared]", "true" } end
    if type(o.count) == "number" and o.count >= 1 then q[#q + 1] = { "count", tostring(math.floor(o.count)) } end
    if type(o.start) == "number" and o.start >= 0 then q[#q + 1] = { "start", tostring(math.floor(o.start)) } end
    return send_request(conn, "GET", "/api/v1/dashboard", q, nil, deadline, { expect_object = true })
end

function M.list_incidents(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o.page_size) == "number" and o.page_size >= 1 then q[#q + 1] = { "page[size]", tostring(math.floor(o.page_size)) } end
    if type(o.page_offset) == "number" and o.page_offset >= 0 then q[#q + 1] = { "page[offset]", tostring(math.floor(o.page_offset)) } end
    return send_request(conn, "GET", "/api/v2/incidents", q, nil, deadline, { expect_object = true })
end

function M.mute_monitor(conn: any, monitor_id: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_int64_id(monitor_id, "monitor_id")
    if not id then return nil, err end
    return send_request(conn, "POST", "/api/v1/monitor/" .. (id :: string) .. "/mute", nil, payload, deadline, { expect_object = true })
end

function M.unmute_monitor(conn: any, monitor_id: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_int64_id(monitor_id, "monitor_id")
    if not id then return nil, err end
    return send_request(conn, "POST", "/api/v1/monitor/" .. (id :: string) .. "/unmute", nil, payload, deadline, { expect_object = true })
end

function M.create_downtime(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/api/v2/downtime", nil, payload, deadline, { expect_object = true })
end

function M.cancel_downtime(conn: any, downtime_id: any, deadline: string?): (any?, error?)
    local id, err = url_guard.validate_resource_id(downtime_id, "downtime_id")
    if not id then return nil, err end
    return send_request(conn, "DELETE", "/api/v2/downtime/" .. (id :: string), nil, nil, deadline, { allow_empty_204 = true })
end

function M.create_event(conn: any, payload: { [string]: any }, deadline: string?): (any?, error?)
    return send_request(conn, "POST", "/api/v1/events", nil, payload, deadline, { expect_object = true })
end

return M

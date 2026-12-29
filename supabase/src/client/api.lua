-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Supabase HTTP transport client (PostgREST, Storage, Auth Admin, Edge Functions)
-- enforcing strict HTTPS:443 origin & path pinning, apikey + Bearer auth,
-- Accept-Profile / Content-Profile schema headers, capacity_http integration +
-- clamped Retry-After, redirect and cross-origin refusal, fail-closed 2xx JSON
-- validation, exact 64-bit integer serialization/preservation (api.int64,
-- api.id_to_string), api.empty_array(), and secret/JWT/5xx body redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client
M._capacity = capacity_http.new()

M.MAX_RESPONSE_BYTES = 2 * 1024 * 1024
M.MAX_FUNCTION_TEXT_BYTES = 256 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 15
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M.DEFAULT_RATE_LIMIT_MS = 1000
M.MAX_RETRY_AFTER_MS = 86400000

local INT64_SENTINEL = {}
local EMPTY_ARRAY_SENTINEL = {}

type RequestOpts = {
    expect_shape?: string, -- "object" | "array" | "any_json" | "function_response"
    schema?: string,
    prefer?: string,
    extra_headers?: { [string]: string },
}

-- Wraps a validated signed 64-bit integer string so encode_json_body emits an
-- exact unquoted JSON integer literal without float64 precision loss.
function M.int64(id_str: string): any
    if type(id_str) ~= "string" or not id_str:match("^%-?[0-9]+$") or #id_str > 20 then
        error("int64 requires a valid decimal integer string")
    end
    return { [INT64_SENTINEL] = id_str }
end

-- Returns an explicit empty JSON array sentinel so encode_json_body emits "[]"
-- instead of "{}" for empty array fields.
function M.empty_array(): any
    return { [EMPTY_ARRAY_SENTINEL] = true }
end

-- Converts a row ID value to an exact string preserving 64-bit Lua integers
-- (lua.LInteger via math.tointeger) without scientific notation or float loss.
function M.id_to_string(v: any): string
    if type(v) == "string" then
        return (v:gsub("^%s+", ""):gsub("%s+$", ""))
    elseif type(v) == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "" end
        local i = math.tointeger(v)
        if i ~= nil then
            return tostring(i)
        end
        if math.floor(v) == v then
            return string.format("%.0f", v)
        end
        return tostring(v)
    end
    return ""
end

local function is_int64_box(v: any): string?
    if type(v) == "table" then
        local digits = (v :: { [any]: any })[INT64_SENTINEL]
        if type(digits) == "string" then return digits end
    end
    return nil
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
    elseif tv == "number" then
        local i = math.tointeger(v)
        if i ~= nil then
            return tostring(i), nil
        end
        local enc, err = json.encode(v)
        if err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Supabase request JSON number" })
        end
        return enc :: string, nil
    elseif tv == "boolean" or tv == "string" then
        local enc, err = json.encode(v)
        if err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Supabase request JSON scalar" })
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
                return nil, errors.new({ kind = errors.INVALID, message = "Supabase request JSON object keys must be strings" })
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
                    return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Supabase request JSON key" })
                end
                local ev, v_err = encode_value(val, depth + 1)
                if not ev then return nil, v_err end
                parts[#parts + 1] = (ek :: string) .. ":" .. ev
            end
        end
        return "{" .. table.concat(parts, ",") .. "}", nil
    end
    return nil, errors.new({ kind = errors.INVALID, message = "Unsupported value type in Supabase request JSON" })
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

function M.parse_content_range_total(headers: any): number?
    local cr = header_ci(headers, "content-range")
    if not cr or cr == "" then return nil end
    local total_str = cr:match("/(%d+)$")
    if not total_str then return nil end
    return tonumber(total_str)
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

local function collect_secrets(conn: any): { string }
    local out: { string } = {}
    if type(conn) == "table" then
        if type(conn.api_key) == "string" and conn.api_key ~= "" then
            out[#out + 1] = conn.api_key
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
    local pref = type(conn) == "table" and conn.project_ref or nil
    local origin, o_err = url_guard.resolve_origin(pref)
    if not origin then return nil, o_err end

    local ro = req_opts or {}
    local qs = query_string(query_pairs)
    local safe_url, u_err = url_guard.build_api_url(origin :: string, path, qs ~= "" and qs or nil, type(pref) == "string" and pref or nil)
    if not safe_url then return nil, u_err end

    local api_key = type(conn) == "table" and type(conn.api_key) == "string" and conn.api_key or ""
    if api_key == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Supabase connection is missing an api_key" })
    end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Supabase request deadline elapsed", retryable = true })
    end

    local secrets = collect_secrets(conn)
    local headers: { [string]: string } = {
        ["apikey"] = api_key,
        ["Authorization"] = "Bearer " .. api_key,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-supabase-provider",
    }

    if path:sub(1, 9) == "/rest/v1/" then
        local explicit_schema = (type(ro.schema) == "string" and ro.schema ~= "") and ro.schema or nil
        local conn_schema = (type(conn) == "table" and type(conn.default_schema) == "string" and conn.default_schema ~= "")
            and conn.default_schema
            or "public"
        local schema = explicit_schema or conn_schema
        if explicit_schema ~= nil or (schema ~= "" and schema ~= "public") then
            if method == "GET" or method == "HEAD" then
                headers["Accept-Profile"] = schema
            else
                headers["Content-Profile"] = schema
                headers["Accept-Profile"] = schema
            end
        end
    end

    if type(ro.prefer) == "string" and ro.prefer ~= "" then
        headers["Prefer"] = ro.prefer
    end

    if type(ro.extra_headers) == "table" then
        for k, v in pairs(ro.extra_headers :: { [string]: string }) do
            local want = string.lower(k)
            for existing_k, _ in pairs(headers) do
                if string.lower(existing_k) == want then
                    headers[existing_k] = nil
                end
            end
            headers[k] = v
        end
    end

    local opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        if type(body) == "string" and ro.expect_shape == "function_response" then
            opts.body = body :: string
            if not header_ci(headers, "content-type") then
                headers["Content-Type"] = "text/plain; charset=utf-8"
            end
        else
            local enc, enc_err = M.encode_json_body(body)
            if not enc then return nil, enc_err end
            opts.body = enc
            for existing_k, _ in pairs(headers) do
                if string.lower(existing_k) == "content-type" then
                    headers[existing_k] = nil
                end
            end
            headers["Content-Type"] = "application/json"
        end
    end

    local comp_id: string? = nil
    if type(conn) == "table" then
        local raw_cid = conn.component_id or conn.connection_id
        if type(raw_cid) == "string" and raw_cid ~= "" then
            comp_id = raw_cid
        end
    end

    local function execute_http(): (any?, error?)
        local reply, req_err = M._http.request(method, safe_url :: string, opts)
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Supabase request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "Supabase transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = true,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Supabase returned no response", retryable = true })
        end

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
                message = "Supabase request redirected to a different origin",
            })
        end

        local status = tonumber(reply.status_code) or 0
        if status >= 300 and status < 400 then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Supabase API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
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
                retryable = true,
            }, nil
        end

        if status >= 200 and status < 300 then
            local shape = ro.expect_shape or "object"
            local trimmed_raw = (raw:gsub("^%s+", ""):gsub("%s+$", ""))

            if shape == "function_response" then
                local ct = header_ci(reply.headers, "content-type") or ""
                if trimmed_raw == "" then
                    return {
                        success = true,
                        status_code = status,
                        content_type = ct,
                        data = nil,
                        body_text = "",
                        truncated = false,
                    }, nil
                end
                local first = trimmed_raw:sub(1, 1)
                if ct:lower():find("json", 1, true) or first == "{" or first == "[" then
                    local decoded, d_err = json.decode(trimmed_raw)
                    if not d_err then
                        return {
                            success = true,
                            status_code = status,
                            content_type = ct,
                            data = decoded,
                            truncated = false,
                        }, nil
                    end
                end
                local truncated = #raw > M.MAX_FUNCTION_TEXT_BYTES
                local body_text = truncated and raw:sub(1, M.MAX_FUNCTION_TEXT_BYTES) or raw
                return {
                    success = true,
                    status_code = status,
                    content_type = ct,
                    body_text = url_guard.redact(body_text, secrets),
                    truncated = truncated,
                }, nil
            end

            if trimmed_raw == "" then
                if status == 204 and shape == "any_json" then
                    return {
                        success = true,
                        status_code = status,
                        data = nil,
                    }, nil
                end
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Supabase API returned an empty response body (HTTP " .. tostring(status) .. ")",
                    retryable = true,
                }, nil
            end

            if shape == "object" and trimmed_raw:sub(1, 1) ~= "{" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Supabase API returned non-object JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = true,
                }, nil
            end
            if shape == "array" and trimmed_raw:sub(1, 1) ~= "[" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Supabase API returned non-array JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = true,
                }, nil
            end

            local decoded, d_err = json.decode(trimmed_raw)
            if d_err then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Supabase API returned malformed or non-JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = true,
                }, nil
            end
            if (shape == "object" or shape == "array") and type(decoded) ~= "table" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Supabase API returned unexpected JSON value (HTTP " .. tostring(status) .. ")",
                    retryable = true,
                }, nil
            end

            return {
                success = true,
                status_code = status,
                data = decoded,
                total_count = M.parse_content_range_total(reply.headers),
            }, nil
        end

        local parsed: any = nil
        if raw ~= "" then
            local decoded, d_err = json.decode(raw)
            if not d_err then parsed = decoded end
        end

        local safe_raw = url_guard.redact(raw, secrets)
        local err_msg = "Supabase API error (HTTP " .. tostring(status) .. ")"
        local provider_code: string? = nil
        if type(parsed) == "table" then
            local pt = parsed :: { [string]: any }
            if type(pt.code) == "string" and pt.code ~= "" then
                provider_code = pt.code
            end
            local detail = pt.message or pt.msg or pt.error_description or (type(pt.error) == "string" and pt.error or nil)
            if type(detail) == "string" and detail ~= "" then
                err_msg = err_msg .. ": " .. url_guard.redact(detail, secrets)
            end
            if type(pt.hint) == "string" and pt.hint ~= "" then
                err_msg = err_msg .. " (hint: " .. url_guard.redact(pt.hint, secrets) .. ")"
            end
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

    return M._capacity.invoke(comp_id, execute_http)
end

-- PostgREST OpenAPI root specification.
function M.get_openapi_spec(conn: any, schema: string?, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/rest/v1/", nil, nil, deadline, {
        expect_shape = "object",
        schema = schema,
    })
end

-- PostgREST SELECT rows with exact total_count via Prefer: count=exact.
function M.select_rows(conn: any, table_name: string, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local tbl, t_err = url_guard.validate_identifier(table_name, "table")
    if not tbl then return nil, t_err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o.select) == "string" and o.select ~= "" then
        q[#q + 1] = { "select", o.select }
    end
    if type(o.filters) == "table" then
        local keys: { string } = {}
        for k, _ in pairs(o.filters :: { [string]: any }) do
            keys[#keys + 1] = k
        end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local v = (o.filters :: { [string]: any })[k]
            if type(v) == "string" and v ~= "" then
                q[#q + 1] = { k, v }
            end
        end
    end
    if type(o.or_clause) == "string" and o.or_clause ~= "" then
        q[#q + 1] = { "or", o.or_clause }
    end
    if type(o.order) == "string" and o.order ~= "" then
        q[#q + 1] = { "order", o.order }
    end
    if type(o.limit) == "number" and o.limit >= 1 then
        q[#q + 1] = { "limit", tostring(math.floor(o.limit)) }
    end
    if type(o.offset) == "number" and o.offset >= 0 then
        q[#q + 1] = { "offset", tostring(math.floor(o.offset)) }
    end
    return send_request(conn, "GET", "/rest/v1/" .. (tbl :: string), q, nil, deadline, {
        expect_shape = "array",
        schema = type(o.schema) == "string" and o.schema or nil,
        prefer = o.skip_count == true and nil or "count=exact",
    })
end

-- PostgREST INSERT / UPSERT rows.
function M.insert_rows(conn: any, table_name: string, rows: { any }, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local tbl, t_err = url_guard.validate_identifier(table_name, "table")
    if not tbl then return nil, t_err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    local prefer = "return=representation"
    if o.upsert == true then
        prefer = "resolution=merge-duplicates,return=representation"
        if type(o.on_conflict) == "string" and o.on_conflict ~= "" then
            q[#q + 1] = { "on_conflict", o.on_conflict }
        end
    end
    return send_request(conn, "POST", "/rest/v1/" .. (tbl :: string), q, rows, deadline, {
        expect_shape = "array",
        schema = type(o.schema) == "string" and o.schema or nil,
        prefer = prefer,
    })
end

-- PostgREST PATCH rows (caller must supply non-empty validated filters).
function M.update_rows(
    conn: any,
    table_name: string,
    values: { [string]: any },
    filters: { [string]: string },
    opts: { [string]: any }?,
    deadline: string?
): (any?, error?)
    local tbl, t_err = url_guard.validate_identifier(table_name, "table")
    if not tbl then return nil, t_err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    local keys: { string } = {}
    for k, _ in pairs(filters) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        q[#q + 1] = { k, filters[k] }
    end
    if #q == 0 then
        return nil, errors.new({ kind = errors.INVALID, message = "update_rows requires non-empty filters" })
    end
    return send_request(conn, "PATCH", "/rest/v1/" .. (tbl :: string), q, values, deadline, {
        expect_shape = "array",
        schema = type(o.schema) == "string" and o.schema or nil,
        prefer = "return=representation",
    })
end

-- PostgREST DELETE rows (caller must supply non-empty validated filters).
function M.delete_rows(
    conn: any,
    table_name: string,
    filters: { [string]: string },
    opts: { [string]: any }?,
    deadline: string?
): (any?, error?)
    local tbl, t_err = url_guard.validate_identifier(table_name, "table")
    if not tbl then return nil, t_err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    local keys: { string } = {}
    for k, _ in pairs(filters) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        q[#q + 1] = { k, filters[k] }
    end
    if #q == 0 then
        return nil, errors.new({ kind = errors.INVALID, message = "delete_rows requires non-empty filters" })
    end
    return send_request(conn, "DELETE", "/rest/v1/" .. (tbl :: string), q, nil, deadline, {
        expect_shape = "array",
        schema = type(o.schema) == "string" and o.schema or nil,
        prefer = "return=representation",
    })
end

-- PostgREST strictly read-only GET RPC.
function M.call_rpc_readonly(
    conn: any,
    fn_name: string,
    params: { [string]: string }?,
    opts: { [string]: any }?,
    deadline: string?
): (any?, error?)
    local fn, f_err = url_guard.validate_identifier(fn_name, "function_name")
    if not fn then return nil, f_err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(params) == "table" then
        local keys: { string } = {}
        for k, _ in pairs(params :: { [string]: string }) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do
            q[#q + 1] = { k, (params :: { [string]: string })[k] }
        end
    end
    return send_request(conn, "GET", "/rest/v1/rpc/" .. (fn :: string), q, nil, deadline, {
        expect_shape = "any_json",
        schema = type(o.schema) == "string" and o.schema or nil,
    })
end

-- PostgREST mutating POST RPC.
function M.call_rpc(
    conn: any,
    fn_name: string,
    params: { [string]: any }?,
    opts: { [string]: any }?,
    deadline: string?
): (any?, error?)
    local fn, f_err = url_guard.validate_identifier(fn_name, "function_name")
    if not fn then return nil, f_err end
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    return send_request(conn, "POST", "/rest/v1/rpc/" .. (fn :: string), nil, params or {}, deadline, {
        expect_shape = "any_json",
        schema = type(o.schema) == "string" and o.schema or nil,
    })
end

-- Supabase Storage: list buckets.
function M.list_buckets(conn: any, deadline: string?): (any?, error?)
    return send_request(conn, "GET", "/storage/v1/bucket", nil, nil, deadline, {
        expect_shape = "array",
    })
end

-- Supabase Storage: list objects in bucket.
function M.list_objects(conn: any, bucket: string, payload: { [string]: any }, deadline: string?): (any?, error?)
    local b, b_err = url_guard.validate_bucket(bucket, "bucket")
    if not b then return nil, b_err end
    return send_request(conn, "POST", "/storage/v1/object/list/" .. url_guard.encode_component(b :: string), nil, payload, deadline, {
        expect_shape = "array",
    })
end

-- Supabase Storage: create signed URL for object.
function M.create_signed_url(conn: any, bucket: string, object_path: string, expires_in: number, deadline: string?): (any?, error?)
    local b, b_err = url_guard.validate_bucket(bucket, "bucket")
    if not b then return nil, b_err end
    local p, p_err = url_guard.validate_object_path(object_path, "path", false)
    if not p then return nil, p_err end
    local path = "/storage/v1/object/sign/" .. url_guard.encode_component(b :: string) .. "/" .. url_guard.encode_path_segments(p :: string)
    return send_request(conn, "POST", path, nil, { expiresIn = math.floor(expires_in) }, deadline, {
        expect_shape = "object",
    })
end

-- Supabase Storage: delete objects in bucket.
function M.delete_objects(conn: any, bucket: string, prefixes: { string }, deadline: string?): (any?, error?)
    local b, b_err = url_guard.validate_bucket(bucket, "bucket")
    if not b then return nil, b_err end
    return send_request(conn, "DELETE", "/storage/v1/object/" .. url_guard.encode_component(b :: string), nil, {
        prefixes = prefixes,
    }, deadline, {
        expect_shape = "array",
    })
end

-- Supabase Auth Admin: list users.
function M.list_auth_users(conn: any, opts: { [string]: any }?, deadline: string?): (any?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local q: { { string } } = {}
    if type(o.page) == "number" and o.page >= 1 then
        q[#q + 1] = { "page", tostring(math.floor(o.page)) }
    end
    if type(o.per_page) == "number" and o.per_page >= 1 then
        q[#q + 1] = { "per_page", tostring(math.floor(o.per_page)) }
    end
    return send_request(conn, "GET", "/auth/v1/admin/users", q, nil, deadline, {
        expect_shape = "object",
    })
end

-- Supabase Edge Functions: invoke function.
function M.invoke_edge_function(
    conn: any,
    fn_name: string,
    body: any?,
    extra_headers: { [string]: string }?,
    deadline: string?
): (any?, error?)
    local fn, f_err = url_guard.validate_function_name(fn_name, "function_name")
    if not fn then return nil, f_err end
    local payload = body
    if payload == nil then
        payload = {}
    end
    return send_request(conn, "POST", "/functions/v1/" .. (fn :: string), nil, payload, deadline, {
        expect_shape = "function_response",
        extra_headers = extra_headers,
    })
end

return M

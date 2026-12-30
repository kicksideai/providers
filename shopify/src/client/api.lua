-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shopify Admin REST API HTTP client.
-- Enforces strict HTTPS:443 *.myshopify.com/admin/api/* URL guard, redirect
-- denial, exact 64-bit integer literal JSON serialization (zero float64 ID
-- corruption), fail-closed 2xx JSON validation, Link-header cursor pagination,
-- bounded responses, shared connection capacity for 429 windows, and strict X-Shopify-Access-Token + 5xx body redaction.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local M = {}
M._http = http_client

M.MAX_RESPONSE_BYTES = 2 * 1024 * 1024
M.DEFAULT_TIMEOUT_SECONDS = 20
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120

type RequestOpts = { deadline: string?, allow_empty_2xx: boolean?, unrepeatable: boolean? }

M._capacity = capacity_http.new()

local INT64_SENTINEL = {}
local EMPTY_ARRAY_SENTINEL = {}

-- Wraps a validated positive decimal Shopify ID string so encode_json_body
-- emits an exact unquoted 64-bit JSON integer literal without float64 loss.
function M.int64(id_str: string): any
    local valid, err = url_guard.validate_numeric_id(id_str, "id")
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

local function is_json_array(t: { [any]: any }): boolean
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
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then
        return tostring(configured) .. "s"
    end
    local rem = parsed:sub(time.now()):seconds()
    if rem <= 0 then return nil end
    local bounded = math.max(1, math.min(configured, math.floor(rem)))
    return tostring(bounded) .. "s"
end

local function get_header(headers: any, name: string): string?
    if type(headers) ~= "table" then return nil end
    local target = name:lower()
    for k, v in pairs(headers :: { [string]: any }) do
        if type(k) == "string" and k:lower() == target then
            if type(v) == "string" and v ~= "" then return v end
            if type(v) == "table" and type((v :: { any })[1]) == "string" then
                return (v :: { string })[1]
            end
        end
    end
    return nil
end

local function percent_decode(raw: string): string?
    local bad = false
    local i = 1
    local len = #raw
    while i <= len do
        if raw:sub(i, i) == "%" then
            if i + 2 > len or not raw:sub(i + 1, i + 2):match("^[0-9A-Fa-f][0-9A-Fa-f]$") then
                bad = true
                break
            end
            i = i + 3
        else
            i = i + 1
        end
    end
    if bad then return nil end
    return (raw:gsub("%%([0-9A-Fa-f][0-9A-Fa-f])", function(hex: string): string
        return string.char(tonumber(hex, 16) :: number)
    end))
end

-- Parses Shopify RFC 5988 Link header:
--   <https://shop.myshopify.com/admin/api/2026-10/orders.json?limit=50&page_info=abc>; rel="next"
function M.parse_next_page_info(link_header: any): string?
    if type(link_header) ~= "string" or link_header == "" then return nil end
    for segment in link_header:gmatch("[^,]+") do
        local has_rel_next = segment:match(';%s*rel%s*=%s*"next"%s*$') ~= nil
            or segment:match(';%s*rel%s*=%s*"next"%s*;') ~= nil
            or segment:match(";%s*rel%s*=%s*next%s*$") ~= nil
            or segment:match(";%s*rel%s*=%s*next%s*;") ~= nil
        if has_rel_next then
            local href = segment:match("<([^>]+)>")
            if href then
                local page_info = href:match("[?&]page_info=([^&]+)")
                if page_info then
                    local decoded = percent_decode(page_info)
                    if decoded then
                        local valid = url_guard.validate_page_info(decoded)
                        if valid then return valid end
                    end
                end
            end
        end
    end
    return nil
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

local function format_error_detail(parsed: any, secrets: { string }): string?
    if type(parsed) ~= "table" then return nil end
    local pt = parsed :: { [string]: any }
    local err_val = pt.errors or pt.error or pt.message
    if type(err_val) == "string" and err_val ~= "" then
        return url_guard.redact(err_val, secrets)
    end
    if type(err_val) == "table" then
        local enc, enc_err = json.encode(err_val)
        if not enc_err and type(enc) == "string" then
            return url_guard.redact(enc:sub(1, 240), secrets)
        end
    end
    return nil
end

local function raw_request(
    conn: any,
    method: string,
    path: string,
    params: { [string]: string? }?,
    body: any?,
    opts: RequestOpts?
): (any?, error?)
    -- An unrepeatable write is not retryable once the request is sent: it may have been applied.
    local retry_safe = not (opts and opts.unrepeatable)
    if type(conn) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "Shopify connection configuration is invalid" })
    end
    local access_token = type(conn.access_token) == "string" and conn.access_token or ""
    if access_token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Shopify connection is missing an access_token" })
    end

    local qs = query_string(params)
    local url, u_err = url_guard.build_admin_url(
        conn.shop_domain,
        conn.api_version or url_guard.DEFAULT_API_VERSION,
        path,
        qs ~= "" and qs or nil
    )
    if not url then return nil, u_err end

    local timeout = resolve_timeout(conn, opts and opts.deadline or nil)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Shopify request deadline elapsed", retryable = true })
    end

    local secrets: { string } = { access_token }
    if type(conn.webhook_secret) == "string" and conn.webhook_secret ~= "" then
        secrets[#secrets + 1] = conn.webhook_secret
    end

    local headers: { [string]: string } = {
        ["X-Shopify-Access-Token"] = access_token,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-shopify-provider/1.0",
    }

    local req_opts: { headers: { [string]: string }, timeout: string, max_response_body: number, body?: string } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }
    if body ~= nil then
        local enc, enc_err = M.encode_json_body(body)
        if not enc then
            return nil, enc_err or errors.new({ kind = errors.INVALID, message = "Failed to encode Shopify request JSON" })
        end
        req_opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local reply, req_err = M._http.request(method, url :: string, req_opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Shopify request blocked by outbound security policy" })
        end
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = retry_safe,
            message = "Shopify transport failed: " .. url_guard.redact(tostring(req_err), secrets),
        })
    end
    if type(reply) ~= "table" then
        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = retry_safe, message = "Shopify returned no response" })
    end

    local status = math.floor(tonumber(reply.status_code) or 0)
    if status >= 300 and status < 400 then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Shopify API redirects are not permitted" })
    end
    if type(reply.url) == "string" and reply.url ~= "" then
        local expected_origin = url_guard.origin_of(url)
        local final_origin = url_guard.origin_of(reply.url)
        if not expected_origin or not final_origin or final_origin ~= expected_origin then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Shopify API redirected to a different origin" })
        end
        local _, final_err = url_guard.validate_url(reply.url)
        if final_err then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Shopify API redirected to a disallowed endpoint" })
        end
    end

    local raw = type(reply.body) == "string" and (reply.body :: string) or ""
    local request_id = get_header(reply.headers, "x-request-id")
    local retry_after_raw = get_header(reply.headers, "retry-after")
    local retry_after_ms: number? = nil
    if retry_after_raw then
        local sec = tonumber(retry_after_raw)
        if sec and sec > 0 then
            retry_after_ms = math.floor(sec * 1000)
        end
    end

    -- Strictly redact upstream 5xx response bodies to avoid leaking internal HTML/stack traces or tokens.
    if status >= 500 or status == 0 then
        return {
            success = false,
            status_code = status,
            error_code = "provider_unavailable",
            retryable = retry_safe,
            request_id = request_id,
            retry_after_ms = retry_after_ms,
            error = "Shopify API error (HTTP " .. tostring(status) .. "): upstream server error [5xx body redacted]",
            details = "[5xx body redacted]",
        }, nil
    end

    local parsed: any = nil
    local decode_failed = false
    if raw ~= "" then
        local decoded, d_err = json.decode(raw)
        if d_err then
            decode_failed = true
        else
            parsed = decoded
        end
    end

    local safe_raw = url_guard.redact(raw, secrets)
    local allow_empty = opts ~= nil and opts.allow_empty_2xx == true

    if status >= 200 and status < 300 then
        if raw == "" then
            if allow_empty then
                return {
                    success = true,
                    status_code = status,
                    data = {},
                    next_page_info = nil,
                    request_id = request_id,
                }, nil
            end
            return {
                success = false,
                status_code = status,
                error_code = "invalid_response",
                retryable = retry_safe,
                request_id = request_id,
                error = "Shopify returned an empty response body (HTTP " .. tostring(status) .. ")",
            }, nil
        end
        if decode_failed then
            return {
                success = false,
                status_code = status,
                error_code = "invalid_response",
                retryable = retry_safe,
                request_id = request_id,
                error = "Shopify returned malformed JSON response (HTTP " .. tostring(status) .. ")",
                details = safe_raw:sub(1, 400),
            }, nil
        end
        if type(parsed) ~= "table" then
            return {
                success = false,
                status_code = status,
                error_code = "invalid_response",
                retryable = retry_safe,
                request_id = request_id,
                error = "Shopify returned a non-object JSON response (HTTP " .. tostring(status) .. ")",
                details = safe_raw:sub(1, 400),
            }, nil
        end
        local next_page = M.parse_next_page_info(get_header(reply.headers, "link"))
        return {
            success = true,
            status_code = status,
            data = parsed,
            next_page_info = next_page,
            request_id = request_id,
        }, nil
    end

    local detail = format_error_detail(parsed, secrets)
    local err_msg = "Shopify API error (HTTP " .. tostring(status) .. ")"
    if detail then
        err_msg = err_msg .. ": " .. detail
    elseif safe_raw ~= "" then
        err_msg = err_msg .. ": " .. safe_raw:sub(1, 240)
    end

    return {
        success = false,
        status_code = status,
        retryable = status == 429,
        request_id = request_id,
        retry_after_ms = retry_after_ms,
        error = err_msg,
        details = safe_raw:sub(1, 400),
    }, nil
end

-- A 429 opens a window in the connection's shared capacity; calls inside it fail
-- with a capacity-scoped RATE_LIMITED error.
function M.request(
    conn: any,
    method: string,
    path: string,
    params: { [string]: string? }?,
    body: any?,
    opts: RequestOpts?
): (any?, error?)
    local connection_id: string? = type(conn) == "table" and conn.connection_id or nil
    return M._capacity.invoke(connection_id, function(): (any?, error?)
        return raw_request(conn, method, path, params, body, opts)
    end)
end

function M.get(conn: any, path: string, params: { [string]: string? }?, deadline: string?): (any?, error?)
    return M.request(conn, "GET", path, params, nil, { deadline = deadline })
end

function M.post(conn: any, path: string, body: any?, opts: RequestOpts?): (any?, error?)
    return M.request(conn, "POST", path, nil, body, opts)
end

function M.put(conn: any, path: string, body: any?, opts: RequestOpts?): (any?, error?)
    return M.request(conn, "PUT", path, nil, body, opts)
end

return M

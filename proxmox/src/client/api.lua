-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Proxmox VE API v2 HTTP transport client.
-- Enforces strict HTTPS base URL validation, PVEAPIToken header serialization,
-- custom private CA / optional homelab insecure_skip_verify TLS config,
-- kickside.connection:capacity_http integration, 3xx and missing/cross-origin
-- redirect denial, bounded responses, fail-closed Proxmox `{ "data": ... }`
-- envelope verification, clamped Retry-After parsing, and secret + 5xx redaction.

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
    expect_data_array?: boolean,
    expect_data_object?: boolean,
    expect_data_string?: boolean,
    allow_null_data?: boolean,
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

local function query_string(params: { [string]: any }?): string
    if type(params) ~= "table" then return "" end
    local keys: { string } = {}
    for k, v in pairs(params :: { [string]: any }) do
        if type(k) == "string" and k ~= "" and v ~= nil then
            local sv = tostring(v)
            if sv ~= "" then
                keys[#keys + 1] = k
            end
        end
    end
    if #keys == 0 then return "" end
    table.sort(keys)
    local parts: { string } = {}
    for _, k in ipairs(keys) do
        local v = (params :: { [string]: any })[k]
        local sv = type(v) == "boolean" and (v and "1" or "0") or tostring(v)
        parts[#parts + 1] = url_guard.encode_component(k) .. "=" .. url_guard.encode_component(sv)
    end
    return table.concat(parts, "&")
end

local function collect_secrets(conn: any): { string }
    local out: { string } = {}
    if type(conn) == "table" then
        local tid = type(conn.token_id) == "string" and conn.token_id or ""
        local tsec = type(conn.token_secret) == "string" and conn.token_secret or ""
        if tsec ~= "" then
            out[#out + 1] = tsec
            if tid ~= "" then
                out[#out + 1] = tid .. "=" .. tsec
                out[#out + 1] = "PVEAPIToken=" .. tid .. "=" .. tsec
            end
        end
    end
    return out
end

-- Scans a raw JSON object string strictly at top-level depth 1 for the "data"
-- property and returns the first non-whitespace byte of its value ('[', '{',
-- '"', 'n', etc.), or nil if no top-level "data" key exists.
-- Distinguishes empty JSON [] vs {} (both decode to {} in Lua) and prevents
-- nested {"meta":{"data":...}} keys from passing as a top-level envelope.
local function find_top_level_data_byte(raw: string): string?
    local len = #raw
    local i = 1
    local function skip_ws()
        while i <= len do
            local b = raw:byte(i)
            if b == 32 or b == 9 or b == 10 or b == 13 then
                i = i + 1
            else
                break
            end
        end
    end
    local function read_json_string(): string?
        if raw:byte(i) ~= 34 then return nil end
        local start_idx = i + 1
        i = i + 1
        local has_escape = false
        while i <= len do
            local b = raw:byte(i)
            if b == 92 then -- backslash
                has_escape = true
                i = i + 2
            elseif b == 34 then -- closing quote
                local content = raw:sub(start_idx, i - 1)
                i = i + 1
                if has_escape then
                    -- Unescape simple escapes only for key matching
                    local dec, dec_err = json.decode('"' .. content .. '"')
                    if not dec_err and type(dec) == "string" then return dec end
                end
                return content
            else
                i = i + 1
            end
        end
        return nil
    end

    skip_ws()
    if i > len or raw:byte(i) ~= 123 then return nil end -- must start with '{'
    i = i + 1
    local depth = 1

    while i <= len and depth >= 1 do
        skip_ws()
        if i > len then return nil end
        local b = raw:byte(i)
        if depth == 1 then
            if b == 125 then -- '}'
                return nil
            elseif b == 44 then -- ','
                i = i + 1
            elseif b == 34 then -- '"' top-level key
                local key = read_json_string()
                if key == nil then return nil end
                skip_ws()
                if i > len or raw:byte(i) ~= 58 then return nil end -- ':'
                i = i + 1
                skip_ws()
                if i > len then return nil end
                if key == "data" then
                    return raw:sub(i, i)
                end
                -- Advance over this non-"data" value
                local vb = raw:byte(i)
                if vb == 34 then
                    if read_json_string() == nil then return nil end
                elseif vb == 123 or vb == 91 then
                    depth = depth + 1
                    i = i + 1
                else
                    while i <= len do
                        local cb = raw:byte(i)
                        if cb == 44 or cb == 125 then break end
                        i = i + 1
                    end
                end
            else
                return nil
            end
        else
            if b == 34 then
                if read_json_string() == nil then return nil end
            elseif b == 123 or b == 91 then
                depth = depth + 1
                i = i + 1
            elseif b == 125 or b == 93 then
                depth = depth - 1
                i = i + 1
            else
                i = i + 1
            end
        end
    end
    return nil
end

local function is_json_array(v: any): boolean
    if type(v) ~= "table" then return false end
    local count = 0
    for k, _ in pairs(v :: { [any]: any }) do
        if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    return count == #(v :: { any })
end

local function is_json_object(v: any): boolean
    if type(v) ~= "table" then return false end
    for k, _ in pairs(v :: { [any]: any }) do
        if type(k) ~= "string" then return false end
    end
    return true
end

function M.request(
    conn: any,
    method: string,
    api_path: string,
    query: { [string]: any }?,
    body: any?,
    deadline: string?,
    req_opts: RequestOpts?
): (any?, error?)
    if type(conn) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "Proxmox connection configuration is required" })
    end
    local base_url, b_err = url_guard.validate_base_url(conn.base_url)
    if not base_url then return nil, b_err end

    local token_id, tid_err = url_guard.validate_token_id(conn.token_id)
    if not token_id then return nil, tid_err end

    local token_secret = type(conn.token_secret) == "string" and conn.token_secret or ""
    if token_secret == "" or token_secret:find("[%c]") then
        return nil, errors.new({ kind = errors.INVALID, message = "Proxmox token_secret is required and must not contain control characters" })
    end

    if type(api_path) ~= "string" or api_path == "" or api_path:sub(1, 1) ~= "/" then
        return nil, errors.new({ kind = errors.INVALID, message = "Proxmox API path must start with '/'" })
    end

    local timeout = resolve_timeout(conn, deadline)
    if not timeout then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Proxmox request deadline elapsed", retryable = true })
    end

    local qs = query_string(query)
    local full_url = (base_url :: string) .. "/api2/json" .. api_path .. (qs ~= "" and ("?" .. qs) or "")

    local secrets = collect_secrets(conn)
    local headers: { [string]: string } = {
        ["Authorization"] = "PVEAPIToken=" .. (token_id :: string) .. "=" .. token_secret,
        ["Accept"] = "application/json",
        ["User-Agent"] = "kickside-proxmox-provider",
    }

    local opts: {
        headers: { [string]: string },
        timeout: string,
        max_response_body: number,
        body?: string,
        tls?: { ca?: string, insecure_skip_verify?: boolean },
    } = {
        headers = headers,
        timeout = timeout,
        max_response_body = M.MAX_RESPONSE_BYTES,
    }

    local tls_cfg: { ca?: string, insecure_skip_verify?: boolean } = {}
    local has_tls = false
    if type(conn.ca_cert_pem) == "string" and conn.ca_cert_pem ~= "" then
        tls_cfg.ca = conn.ca_cert_pem
        has_tls = true
    end
    if conn.insecure_skip_verify == true then
        tls_cfg.insecure_skip_verify = true
        has_tls = true
    end
    if has_tls then
        opts.tls = tls_cfg
    end

    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then
            return nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Proxmox request JSON" })
        end
        opts.body = enc
        headers["Content-Type"] = "application/json"
    end

    local comp_id: string? = nil
    local raw_cid = conn.component_id or conn.connection_id
    if type(raw_cid) == "string" and raw_cid ~= "" then
        comp_id = raw_cid
    end

    local ro = req_opts or {}

    local function execute_http(): (any?, error?)
        local reply, req_err = M._http.request(method, full_url, opts)
        if req_err then
            if errors.is(req_err, errors.PERMISSION_DENIED) then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Proxmox request blocked by outbound security policy" })
            end
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = "Proxmox transport failed: " .. url_guard.redact(tostring(req_err), secrets),
                retryable = true,
            })
        end
        if not reply then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Proxmox returned no response", retryable = true })
        end

        -- Fail closed on missing/empty reply.url or any cross-origin redirect.
        local final_url = type(reply.url) == "string" and (reply.url:gsub("^%s+", ""):gsub("%s+$", "")) or ""
        if final_url == "" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Response URL missing; refusing unverified redirect target",
            })
        end
        local expected_origin = url_guard.origin_of(full_url)
        local final_origin = url_guard.origin_of(final_url)
        if not expected_origin or not final_origin or final_origin ~= expected_origin then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Proxmox API redirected to a different origin",
            })
        end

        local status = math.floor(tonumber(reply.status_code) or 0)
        if status >= 300 and status < 400 then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Proxmox API redirect responses (HTTP " .. tostring(status) .. ") are not followed",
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
            local trimmed = (raw:gsub("^%s+", ""):gsub("%s+$", ""))
            if trimmed == "" or trimmed:sub(1, 1) ~= "{" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Proxmox VE API returned empty or non-object JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = true,
                }, nil
            end
            local decoded, dec_err = json.decode(trimmed)
            if dec_err or type(decoded) ~= "table" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Proxmox VE API returned malformed JSON response (HTTP " .. tostring(status) .. ")",
                    retryable = true,
                }, nil
            end
            local dt = decoded :: { [string]: any }
            -- Proxmox VE API v2 always wraps payloads in a top-level { "data": ... }.
            -- Strictly verify depth-1 "data" presence and raw first byte so nested
            -- {"meta":{"data":...}} is rejected and empty [] vs {} are distinguished.
            local data_first_byte = find_top_level_data_byte(trimmed)
            if not data_first_byte then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Proxmox VE API response is missing the required top-level 'data' envelope",
                    retryable = true,
                }, nil
            end
            if dt.data == nil and not ro.allow_null_data then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Proxmox VE API returned null 'data' where a value was expected",
                    retryable = true,
                }, nil
            end
            if ro.expect_data_array and (data_first_byte ~= "[" or not is_json_array(dt.data)) then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Proxmox VE API returned unexpected 'data' shape (expected JSON array)",
                    retryable = true,
                }, nil
            end
            if ro.expect_data_object and (data_first_byte ~= "{" or not is_json_object(dt.data)) then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Proxmox VE API returned unexpected 'data' shape (expected JSON object)",
                    retryable = true,
                }, nil
            end
            if ro.expect_data_string and type(dt.data) ~= "string" then
                return {
                    success = false,
                    status_code = status,
                    error_kind = "invalid_response",
                    error = "Proxmox VE API returned unexpected 'data' shape (expected string)",
                    retryable = true,
                }, nil
            end
            return {
                success = true,
                status_code = status,
                data = dt.data,
                total = tonumber(dt.total),
            }, nil
        end

        -- 4xx client/auth/rate-limit errors
        local safe_raw = url_guard.redact(raw, secrets)
        local err_msg = "Proxmox VE API error (HTTP " .. tostring(status) .. ")"
        local decoded, d_err = json.decode(raw)
        if not d_err and type(decoded) == "table" then
            local dt = decoded :: { [string]: any }
            if type(dt.message) == "string" and dt.message ~= "" then
                err_msg = err_msg .. ": " .. url_guard.redact(dt.message, secrets)
            elseif type(dt.errors) == "table" then
                local parts: { string } = {}
                for k, v in pairs(dt.errors :: { [string]: any }) do
                    parts[#parts + 1] = tostring(k) .. ": " .. url_guard.redact(tostring(v), secrets)
                end
                table.sort(parts)
                if #parts > 0 then
                    err_msg = err_msg .. ": " .. table.concat(parts, "; ")
                end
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

return M

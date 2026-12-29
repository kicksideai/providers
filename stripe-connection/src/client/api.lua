-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Stripe REST client for kickside/stripe-connection.
-- Encodes bracketed form/query parameters, preserves exact minor-unit amounts,
-- validates https://api.stripe.com before every call, honors caller deadlines,
-- bounds response size, blocks off-origin redirects, and never leaks secrets
-- or raw 5xx/non-JSON upstream bodies.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local config = require("config")
local output = require("output")
local types = require("types")

local M = {}

M.MAX_RESPONSE_BODY = 10 * 1024 * 1024
M.DEFAULT_TIMEOUT_S = 30

-- Test seam so deterministic unit & harness suites never touch private IPs or the network.
M._http = http_client

function M.encode_segment(value: string): string
    return (value:gsub("[^%w%-%_%.%~]", function(char: string): string
        return string.format("%%%02X", string.byte(char))
    end))
end

function M.minor_amount(value: unknown): integer?
    if type(value) == "string" then
        value = value:match("^%s*%+?(%d+)%.?0*%s*$")
    end
    if type(value) ~= "number" and type(value) ~= "string" then return nil end
    local number = tonumber(value)
    if not number or number ~= number or number < 0 or number > 9007199254740991 or number % 1 ~= 0 then return nil end
    return math.floor(number)
end

local function flatten(target: { [string]: string }, prefix: string, value: any)
    if value == nil then return end
    if type(value) == "table" then
        if #value > 0 then
            if prefix == "expand" and #value == 1 then
                target["expand[]"] = tostring(value[1])
                return
            end
            for index, item in ipairs(value) do
                flatten(target, prefix .. "[" .. tostring(index - 1) .. "]", item)
            end
            return
        end
        local empty = true
        for key, item in pairs(value) do
            empty = false
            flatten(target, prefix .. "[" .. tostring(key) .. "]", item)
        end
        if empty then target[prefix] = "" end
        return
    end
    if type(value) == "boolean" then
        target[prefix] = value and "true" or "false"
    else
        target[prefix] = tostring(value)
    end
end

function M.flat(params: any): { [string]: string }
    local result: { [string]: string } = {}
    if type(params) ~= "table" then return result end
    for key, value in pairs(params) do
        flatten(result, tostring(key), value)
    end
    return result
end

local function classify_status(status: integer): (string, boolean)
    if status == 401 then return "UNAUTHORIZED", false end
    if status == 403 then return "FORBIDDEN", false end
    if status == 404 then return "NOT_FOUND", false end
    if status == 409 then return "CONFLICT", false end
    if status == 429 then return "RATE_LIMITED", true end
    if status >= 500 then return "STRIPE_UNAVAILABLE", true end
    return "STRIPE_INVALID_REQUEST", false
end

local function valid_path(path: string): boolean
    return type(path) == "string"
        and path:sub(1, 4) == "/v1/"
        and not path:find("[%c%s%?#]")
        and not path:find("..", 1, true)
end

local function origin_of(url: string): string?
    local scheme, authority = url:match("^([A-Za-z][A-Za-z0-9+.-]*)://([^/%?#]+)")
    if not scheme or not authority then return nil end
    local host, port = authority:match("^([^:]+):(%d+)$")
    if host then
        if scheme:lower() == "https" and port == "443" then
            authority = host
        end
    end
    return scheme:lower() .. "://" .. authority:lower()
end

local function resolve_timeout(conn: types.Conn, opts: { timeout: string? }?): (string?, error?)
    local timeout_s = M.DEFAULT_TIMEOUT_S
    if opts and type(opts.timeout) == "string" and opts.timeout ~= "" then
        local parsed_s = tonumber(opts.timeout:match("^(%d+)s$"))
        if parsed_s and parsed_s >= 1 and parsed_s < timeout_s then
            timeout_s = math.floor(parsed_s)
        elseif not conn.deadline or conn.deadline == "" then
            return opts.timeout, nil
        end
    end
    if type(conn.deadline) == "string" and conn.deadline ~= "" then
        local parsed, parse_err = time.parse(time.RFC3339, conn.deadline)
        if parse_err or not parsed then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "Invalid Stripe request deadline",
            })
        end
        local remaining_s = math.floor(parsed:sub(time.now()):seconds())
        if remaining_s < 1 then
            return nil, errors.new({
                kind = errors.TIMEOUT,
                retryable = true,
                message = "Stripe request deadline elapsed",
            })
        end
        if remaining_s < timeout_s then
            timeout_s = remaining_s
        end
    end
    return tostring(timeout_s) .. "s", nil
end

local function safe_4xx_error_data(body: any, key: string): any?
    if type(body) ~= "table" or type(body.error) ~= "table" then return nil end
    local err_obj = body.error
    local out: { [string]: any } = {}
    if type(err_obj.type) == "string" then out.type = output.scrub_text(err_obj.type, key) end
    if type(err_obj.code) == "string" then out.code = output.scrub_text(err_obj.code, key) end
    if type(err_obj.param) == "string" then out.param = output.scrub_text(err_obj.param, key) end
    if type(err_obj.decline_code) == "string" then out.decline_code = output.scrub_text(err_obj.decline_code, key) end
    if type(err_obj.message) == "string" then out.message = output.scrub_text(err_obj.message, key) end
    if next(out) == nil then return nil end
    return { error = out }
end

function M.request(
    conn: types.Conn,
    method: string,
    path: string,
    params: any?,
    opts: { idempotency_key: string?, timeout: string? }?
): (types.Result?, error?)
    local base_url, base_err = config.validate_api_base(conn.api_base)
    if not base_url then
        return nil, errors.new({ kind = errors.INVALID, message = base_err or "Invalid Stripe API base URL" })
    end
    if not valid_path(path) then
        return nil, errors.new({ kind = errors.INVALID, message = "Invalid Stripe API path" })
    end
    local key, _, key_err = config.validate_api_key(conn.api_key)
    if not key then
        return nil, errors.new({ kind = errors.INVALID, message = key_err or "Invalid Stripe API key" })
    end
    local timeout_str, timeout_err = resolve_timeout(conn, opts)
    if not timeout_str then
        return nil, timeout_err
    end

    local request_options: { [string]: any } = {
        headers = {
            ["Authorization"] = "Bearer " .. key,
            ["Accept"] = "application/json",
            ["User-Agent"] = "kickside-stripe-connection/1.0",
            ["Stripe-Version"] = config.STRIPE_VERSION,
        },
        timeout = timeout_str,
        max_response_body = M.MAX_RESPONSE_BODY,
    }
    if method == "GET" or method == "DELETE" then
        local query = M.flat(params)
        if next(query) ~= nil then request_options.query = query end
    else
        request_options.form = M.flat(params)
    end
    if method ~= "GET" and opts and type(opts.idempotency_key) == "string" and opts.idempotency_key ~= "" then
        request_options.headers["Idempotency-Key"] = opts.idempotency_key
    end

    local response, transport_err = M._http.request(method, base_url .. path, request_options)
    if transport_err then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = method == "GET",
            message = "Stripe request failed: " .. output.scrub_text(transport_err, key),
        })
    end
    if type(response) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = method == "GET",
            message = "Stripe returned no response",
        })
    end

    -- Verify the final response URL did not redirect off-origin or downgrade scheme.
    if type(response.url) == "string" and response.url ~= "" then
        local expected_origin = origin_of(base_url)
        local final_origin = origin_of(response.url)
        if not expected_origin or not final_origin or final_origin ~= expected_origin then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = false,
                message = "Stripe request was redirected to an unexpected host",
            })
        end
    end

    local status = math.floor(tonumber(response.status_code) or 0)
    local body: any = nil
    local body_is_json = false
    if type(response.body) == "string" and response.body ~= "" then
        local decoded, decode_err = json.decode(response.body)
        if not decode_err and type(decoded) == "table" then
            body = decoded
            body_is_json = true
        end
    end

    local request_id: string? = nil
    if type(body) == "table" and type(body.request_id) == "string" then
        request_id = body.request_id
    end
    if not request_id and type(response.headers) == "table" then
        local hdr = response.headers["request-id"] or response.headers["Request-Id"]
        if type(hdr) == "string" and hdr ~= "" then request_id = hdr end
    end

    if status >= 200 and status < 300 then
        if type(response.body) == "string" and response.body ~= "" and not body_is_json then
            return nil, errors.new({
                kind = errors.INTERNAL,
                message = "Stripe returned an invalid JSON response",
            })
        end
        return {
            success = true,
            status_code = status,
            data = output.sanitize(body or {}, key),
            request_id = request_id,
        }, nil
    end

    local code, retryable = classify_status(status)
    if status >= 500 or status == 0 then
        return {
            success = false,
            status_code = status,
            error = "Stripe service unavailable (HTTP " .. tostring(status) .. ")",
            error_code = code,
            retryable = retryable,
            data = nil,
            request_id = request_id,
        }, nil
    end

    local message = "Stripe request failed (HTTP " .. tostring(status) .. ")"
    if type(body) == "table" and type(body.error) == "table" and type(body.error.message) == "string" then
        message = output.scrub_text(body.error.message, key)
    end
    return {
        success = false,
        status_code = status,
        error = message,
        error_code = code,
        retryable = retryable,
        data = safe_4xx_error_data(body, key),
        request_id = request_id,
    }, nil
end

function M.get(conn: types.Conn, path: string, params: any?, opts: any?): (types.Result?, error?)
    return M.request(conn, "GET", path, params, opts)
end

function M.post(conn: types.Conn, path: string, params: any?, opts: any?): (types.Result?, error?)
    return M.request(conn, "POST", path, params, opts)
end

function M.delete(conn: types.Conn, path: string, params: any?, opts: any?): (types.Result?, error?)
    return M.request(conn, "DELETE", path, params, opts)
end

return M

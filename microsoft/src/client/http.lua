-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS Microsoft Graph HTTP transport with host pinning, bounded reads,
-- deadline propagation, and bearer-token redaction on every error path.
local http_client = require("http_client")
local json = require("json")
local registry = require("registry")
local time = require("time")

local DEFAULT_BASE_URL = "https://graph.microsoft.com/v1.0"
local ENDPOINTS_ENTRY = "kickside.microsoft:endpoints"
local MAX_RESPONSE_BODY = 10485760
local DEFAULT_TIMEOUT_SEC = 30

local M = {}

-- Optional test seam for unit tests without registry mutation.
M._endpoint_api_override = nil :: string?

local function trim(v: unknown): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function strip_trailing_slash(url: string): string
    return (url:gsub("/+$", ""))
end

function M.origin_of(url: string): (string?, string?)
    if type(url) ~= "string" or url == "" then return nil, "URL is required" end
    if url:find("[%c%s]") then return nil, "URL contains control or whitespace characters" end
    local scheme, rest = url:match("^(https?)://([^/?#\\]+)")
    if not scheme or not rest then return nil, "URL must be a valid HTTP(S) origin" end
    local after_scheme = url:sub(#scheme + 4)
    local raw_auth = after_scheme:match("^([^/?#]*)") or ""
    if raw_auth:find("\\", 1, true) then return nil, "URL authority must not contain backslashes" end
    if rest:find("@", 1, true) then return nil, "URL userinfo is not allowed" end
    return scheme:lower() .. "://" .. rest:lower(), nil
end

function M.validate_tenant(tenant: unknown): (string?, error?)
    local t = trim(tenant)
    if t == "" then return "common", nil end
    if t == "common" or t == "organizations" or t == "consumers" then
        return t, nil
    end
    -- GUID or verified domain name (no slashes, whitespace, query, or fragment).
    if t:match("^[0-9a-fA-F%-]+$") and #t == 36 then
        return t:lower(), nil
    end
    if t:match("^[A-Za-z0-9][A-Za-z0-9%-%.]*%.[A-Za-z][A-Za-z]+$") and not t:find("..", 1, true) then
        return t:lower(), nil
    end
    return nil, errors.new({ kind = errors.INVALID, message = "invalid Microsoft Entra tenant identifier" })
end

function M.configured_api_base(): string?
    if type(M._endpoint_api_override) == "string" then
        local api = trim(M._endpoint_api_override)
        if api ~= "" then
            local normalized = strip_trailing_slash(api)
            if normalized ~= DEFAULT_BASE_URL then
                return normalized
            end
        end
    end
    local ok, entry = pcall(registry.get, ENDPOINTS_ENTRY)
    if ok and type(entry) == "table" then
        local raw = entry :: { data: { endpoints: { api: string? }? }?, endpoints: { api: string? }? }
        local endpoints = (type(raw.data) == "table" and raw.data.endpoints) or raw.endpoints
        if type(endpoints) == "table" then
            local api = trim(endpoints.api)
            if api ~= "" then
                local normalized = strip_trailing_slash(api)
                if normalized ~= DEFAULT_BASE_URL then
                    return normalized
                end
            end
        end
    end
    return nil
end

function M.base_url(): string
    return M.configured_api_base() or DEFAULT_BASE_URL
end

local function is_numeric_ip_label(label: string): boolean
    if label == "" then return false end
    if label:match("^%d+$") then return true end
    if label:match("^0[xX][0-9a-fA-F]+$") then return true end
    return false
end

local function is_raw_ip_hostname(host: string): boolean
    if host == "" then return true end
    if host:find(":", 1, true) then return true end
    local all_numeric = true
    local label_count = 0
    for label in host:gmatch("[^%.]+") do
        label_count = label_count + 1
        if not is_numeric_ip_label(label) then
            all_numeric = false
            break
        end
    end
    return label_count > 0 and all_numeric
end

function M.is_private_or_loopback_host(host: string): boolean
    local h = host:lower()
    if h == "" or h:find("\\", 1, true) then return true end
    -- Reject all bracketed IPv6 literals and raw IP literals (including non-canonical IPv4
    -- forms like 127.1, 2130706433, 0x7f000001, 0177.0.0.1, [0:0:0:0:0:0:0:1]).
    if h:sub(1, 1) == "[" then return true end
    h = h:gsub(":%d+$", "")
    h = h:gsub("%.+$", "")
    if h == "" then return true end
    if h == "localhost" or h:match("%.localhost$") or h:match("%.local$") or h:match("%.internal$") then
        return true
    end
    if is_raw_ip_hostname(h) then return true end
    return false
end

-- Check whether a URL is permitted under the configured Graph base URL.
-- By default requires HTTPS and rejects private, loopback, and link-local hosts.
-- When the host explicitly overrides kickside.microsoft:endpoint_api at install/boot
-- time, permits requests strictly pinned to that configured origin while still
-- refusing cross-origin requests, userinfo, control characters, and path traversal.
function M.validate_url(url: string, base_url: string?): (string?, error?)
    local configured = M.configured_api_base()
    local base = strip_trailing_slash(base_url or configured or DEFAULT_BASE_URL)
    local host_overridden = configured ~= nil and base == configured
    local base_origin, base_err = M.origin_of(base)
    if not base_origin then
        return nil, errors.new({ kind = errors.INVALID, message = tostring(base_err) })
    end
    local target_origin, target_err = M.origin_of(url)
    if not target_origin then
        return nil, errors.new({ kind = errors.INVALID, message = tostring(target_err) })
    end
    if not host_overridden then
        if not base_origin:match("^https://") or not target_origin:match("^https://") then
            return nil, errors.new({ kind = errors.INVALID, message = "Microsoft Graph requests require HTTPS" })
        end
        local base_host = base_origin:sub(#"https://" + 1)
        local target_host = target_origin:sub(#"https://" + 1)
        if M.is_private_or_loopback_host(base_host) or M.is_private_or_loopback_host(target_host) then
            return nil, errors.new({ kind = errors.INVALID, message = "Microsoft Graph refuses private or loopback hosts" })
        end
    end
    if target_origin ~= base_origin then
        return nil, errors.new({ kind = errors.INVALID, message = "refusing request outside configured Microsoft Graph origin" })
    end
    if url:find("%.%.%/", 1, false) then
        return nil, errors.new({ kind = errors.INVALID, message = "path traversal is not allowed" })
    end
    return url, nil
end

function M.redact(text: unknown, secret: string?): string
    local out = tostring(text or "")
    if type(secret) == "string" and secret ~= "" then
        out = out:gsub(secret:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"), "[REDACTED]")
    end
    out = out:gsub("Bearer%s+[A-Za-z0-9%._~%+/=-]+", "Bearer [REDACTED]")
    return out
end

function M.url_encode(value: unknown): string
    local s = tostring(value or "")
    return (s:gsub("([^A-Za-z0-9%-%_%.%~])", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

function M.encode_query(params: { [string]: unknown }?): string
    if type(params) ~= "table" then return "" end
    local parts: { string } = {}
    local keys: { string } = {}
    for k, v in pairs(params) do
        if v ~= nil and tostring(v) ~= "" then keys[#keys + 1] = tostring(k) end
    end
    table.sort(keys)
    for _, k in ipairs(keys) do
        parts[#parts + 1] = M.url_encode(k) .. "=" .. M.url_encode(params[k])
    end
    if #parts == 0 then return "" end
    return "?" .. table.concat(parts, "&")
end

local function timeout_for_deadline(deadline: string?): string
    if type(deadline) == "string" and deadline ~= "" then
        local target, err = time.parse(time.RFC3339, deadline)
        if not err and target then
            local now = time.now()
            local remaining = math.floor(target:unix() - now:unix())
            if remaining <= 0 then return "1s" end
            if remaining < DEFAULT_TIMEOUT_SEC then return tostring(remaining) .. "s" end
        end
    end
    return tostring(DEFAULT_TIMEOUT_SEC) .. "s"
end

local function parse_retry_after(headers: { [string]: unknown }?): integer?
    if type(headers) ~= "table" then return nil end
    for k, v in pairs(headers) do
        if tostring(k):lower() == "retry-after" then
            local n = tonumber(v)
            if n and n >= 0 then return math.floor(n * 1000) end
        end
    end
    return nil
end

function M.build_url(path_or_url: string, query: { [string]: unknown }?, base_url: string?): (string?, error?)
    local base = strip_trailing_slash(base_url or M.base_url())
    local full: string
    if path_or_url:match("^https?://") then
        full = path_or_url
    else
        local path = path_or_url
        if path:sub(1, 1) ~= "/" then path = "/" .. path end
        full = base .. path .. M.encode_query(query)
    end
    return M.validate_url(full, base)
end

function M.error_from_response(status: integer, body: string, token: string?, headers: { [string]: unknown }?): error
    local code = "unavailable"
    local kind = errors.INTERNAL
    local retryable = false
    local message = "Microsoft Graph request failed (HTTP " .. tostring(status) .. ")"
    local decoded, dec_err = json.decode(body)
    if not dec_err and type(decoded) == "table" then
        local err_obj = (decoded :: { error: { code: string?, message: string? }? }).error
        if type(err_obj) == "table" then
            if type(err_obj.message) == "string" and err_obj.message ~= "" then
                message = M.redact(err_obj.message, token)
            end
            if type(err_obj.code) == "string" and err_obj.code ~= "" then
                local gcode = err_obj.code
                if gcode == "ErrorItemNotFound" or gcode == "ItemNotFound" then
                    code = "not_found"
                    kind = errors.NOT_FOUND
                elseif gcode == "SyncStateNotFound" or gcode == "SyncStateInvalid" or gcode == "ResyncRequired" then
                    code = "cursor_expired"
                    kind = errors.INVALID
                elseif gcode == "ErrorMessageSizeExceeded" or gcode == "ErrorAttachmentSizeLimitExceeded" then
                    code = "message_too_large"
                    kind = errors.INVALID
                end
            end
        end
    end
    if status == 401 then
        code, kind, retryable = "needs_reauth", errors.PERMISSION_DENIED, false
    elseif status == 403 then
        code, kind, retryable = "denied_by_provider", errors.PERMISSION_DENIED, false
    elseif status == 404 then
        code, kind, retryable = "not_found", errors.NOT_FOUND, false
    elseif status == 410 then
        code, kind, retryable = "cursor_expired", errors.INVALID, false
    elseif status == 413 then
        code, kind, retryable = "message_too_large", errors.INVALID, false
    elseif status == 429 then
        code, kind, retryable = "rate_limited", errors.RESOURCE_EXHAUSTED, true
    elseif status == 400 then
        if code == "unavailable" then code = "unsupported_query" end
        kind, retryable = errors.INVALID, false
    elseif status >= 500 then
        code, kind, retryable = "unavailable", errors.UNAVAILABLE, true
    end
    local details: { [string]: unknown } = { code = code, status_code = status }
    local retry_ms = parse_retry_after(headers)
    if retry_ms then details.retry_after_ms = retry_ms end
    return errors.new({ kind = kind, message = message, retryable = retryable, details = details })
end

type RequestOpts = {
    query: { [string]: unknown }?,
    body: unknown?,
    headers: { [string]: string }?,
    deadline: string?,
    base_url: string?,
    http: { request: (string, string, { [string]: unknown }) -> (any, any?) }?,
}

function M.request(method: string, path_or_url: string, token: string, opts: RequestOpts?): (unknown, { [string]: unknown }?, error?)
    local options = opts or {}
    local full_url, url_err = M.build_url(path_or_url, options.query, options.base_url)
    if not full_url then return nil, nil, url_err end
    local headers: { [string]: string } = {
        Authorization = "Bearer " .. token,
        Accept = "application/json",
    }
    if type(options.headers) == "table" then
        for k, v in pairs(options.headers) do headers[k] = v end
    end
    local req_opts: { [string]: unknown } = {
        headers = headers,
        timeout = timeout_for_deadline(options.deadline),
        max_response_body = MAX_RESPONSE_BODY,
    }
    if options.body ~= nil then
        local encoded, enc_err = json.encode(options.body)
        if enc_err then
            return nil, nil, errors.new({ kind = errors.INVALID, message = "failed to encode request body" })
        end
        headers["Content-Type"] = "application/json"
        req_opts.body = encoded
    end
    local caller = options.http or http_client
    local resp, req_err = caller.request(method, full_url, req_opts)
    if req_err or not resp then
        return nil, nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "Microsoft Graph transport failed: " .. M.redact(req_err or "empty response", token),
            retryable = true,
            details = { code = "unavailable" },
        })
    end
    local status = math.floor(tonumber(resp.status_code) or 0)
    local body = type(resp.body) == "string" and resp.body or ""
    local resp_headers = type(resp.headers) == "table" and resp.headers or {}
    if status < 200 or status >= 300 then
        return nil, resp_headers, M.error_from_response(status, body, token, resp_headers)
    end
    if status == 204 or body == "" then
        return {}, resp_headers, nil
    end
    local decoded, dec_err = json.decode(body)
    if dec_err then
        return nil, resp_headers, errors.new({
            kind = errors.INTERNAL,
            message = "Microsoft Graph returned invalid JSON",
            details = { code = "unavailable" },
        })
    end
    return decoded, resp_headers, nil
end

return M

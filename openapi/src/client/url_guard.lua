-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Address rules, origin pinning, and path-traversal protection for OpenAPI base
-- URLs, spec URLs, operation paths, and redirects. Public services use HTTPS on
-- port 443. With `internal` set, http, other ports, and internal hosts are valid
-- too, and the policies of the calling function decide which addresses it reaches.

local registry = require("registry")

local ENDPOINTS_ENTRY = "kickside.openapi:endpoints"

local M = {}

M.INTERNAL_HINT = ". An administrator can allow internal services in Settings."

-- Optional test seam for unit tests without registry mutation.
M._endpoint_api_override = nil :: string?

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function strip_trailing_slash(url: string): string
    return (url:gsub("/+$", ""))
end

function M.configured_endpoint_api(): string?
    if type(M._endpoint_api_override) == "string" and trim(M._endpoint_api_override) ~= "" then
        return strip_trailing_slash(trim(M._endpoint_api_override))
    end
    local ok, entry = pcall(registry.get, ENDPOINTS_ENTRY)
    if ok and type(entry) == "table" then
        local raw = entry :: { data: { endpoints: { api: string? }? }?, endpoints: { api: string? }? }
        local endpoints = (type(raw.data) == "table" and raw.data.endpoints) or raw.endpoints
        if type(endpoints) == "table" then
            local api = trim(endpoints.api)
            if api ~= "" then
                return strip_trailing_slash(api)
            end
        end
    end
    return nil
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

-- Returns true if host looks like a numeric/obfuscated IPv4 literal (decimal,
-- octal, hex, or shorthand dotted form), regardless of range.
local function parse_ipv4(host: string): (integer?, integer?, integer?, integer?)
    local a, b, c, d = host:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return nil, nil, nil, nil end
    local n1, n2, n3, n4 = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
    if not n1 or not n2 or not n3 or not n4 then return nil, nil, nil, nil end
    if n1 > 255 or n2 > 255 or n3 > 255 or n4 > 255 then return nil, nil, nil, nil end
    return math.floor(n1), math.floor(n2), math.floor(n3), math.floor(n4)
end

local function is_obfuscated_ip(host: string): boolean
    if host:match("^%d+$") or host:match("^0x[%da-f]+$") then return true end
    local all_num = true
    for part in host:gmatch("[^%.]+") do
        if not (part:match("^%d+$") or part:match("^0x[%da-f]+$")) then
            all_num = false
            break
        end
    end
    return all_num
end

local function is_blocked_ipv4(a: integer, b: integer): boolean
    if a == 0 then return true end                                 -- 0.0.0.0/8
    if a == 10 then return true end                                -- 10.0.0.0/8
    if a == 100 and b >= 64 and b <= 127 then return true end      -- 100.64.0.0/10 (CGNAT)
    if a == 127 then return true end                               -- 127.0.0.0/8 (loopback)
    if a == 169 and b == 254 then return true end                  -- 169.254.0.0/16 (link-local & metadata)
    if a == 172 and b >= 16 and b <= 31 then return true end       -- 172.16.0.0/12
    if a == 192 and b == 168 then return true end                  -- 192.168.0.0/16
    if a == 192 and b == 0 then return true end                    -- 192.0.0.0/24 / TEST-NET-1
    if a == 198 and (b == 18 or b == 19) then return true end      -- 198.18.0.0/15 (benchmark)
    if a >= 224 then return true end                               -- multicast & reserved
    return false
end

local function check_host(raw_host: string, internal: boolean?): (string?, error?)
    local host = raw_host:lower()
    if host == "" or #host > 253 then
        return nil, invalid("OpenAPI URL host is missing or too long")
    end
    if host:sub(1, 1) == "[" or host:find(":", 1, true) then
        if not internal then
            return nil, invalid("IPv6 literal hosts are not permitted for OpenAPI connections" .. M.INTERNAL_HINT)
        end
        if not host:match("^%[[%x:%.]+%]$") then
            return nil, invalid("Invalid OpenAPI hostname")
        end
        return host, nil
    end
    if not internal and (host == "localhost"
        or host:sub(-10) == ".localhost"
        or host:sub(-6) == ".local"
        or host:sub(-9) == ".internal"
        or host:sub(-5) == ".arpa"
        or host == "metadata.google.internal") then
        return nil, invalid("Private or local OpenAPI host is not permitted: " .. host .. M.INTERNAL_HINT)
    end
    if not internal and not host:find(".", 1, true) then
        return nil, invalid("Single-label hostnames are not permitted for OpenAPI connections" .. M.INTERNAL_HINT)
    end
    if not host:match("^[a-z0-9][a-z0-9%.%-]*$")
        or host:find("..", 1, true)
        or host:match("[%.%-]$")
        or host:find(".-", 1, true)
        or host:find("-.", 1, true) then
        return nil, invalid("Invalid OpenAPI hostname")
    end
    local a, b, c, d = parse_ipv4(host)
    if a and b and c and d then
        if not internal and is_blocked_ipv4(a, b) then
            return nil, invalid("Private, loopback, or link-local IP addresses are not permitted"
                .. (a == 169 and "" or M.INTERNAL_HINT))
        end
        return host, nil
    end
    if is_obfuscated_ip(host) then
        return nil, invalid("Numeric or obfuscated IP host literals are not permitted")
    end
    return host, nil
end

local function has_traversal(path: string): boolean
    local lowered = path:lower()
    if lowered:find("%2e", 1, true) or lowered:find("%2f", 1, true) or lowered:find("%5c", 1, true) then
        return true
    end
    if path:find("\\", 1, true) then return true end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then return true end
    end
    return false
end

-- Validates a public HTTPS URL (port omitted or 443), an http or https URL of any
-- host and port when `internal` is set, or a URL strictly matching the
-- host-configured kickside.openapi:endpoint_api prefix when one is set.
-- Returns canonical origin, path ("" or "/..."), and optional raw query string.
function M.parse_url(raw: any, allow_query: boolean?, internal: boolean?): ({ origin: string, host: string, path: string, query: string?, full: string }?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("OpenAPI URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("OpenAPI URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("OpenAPI URL contains disallowed characters or fragment")
    end

    local configured = M.configured_endpoint_api()
    if configured ~= nil then
        local normalized_value = allow_query and value or strip_trailing_slash(value)
        local matches_prefix = normalized_value == configured
            or normalized_value:sub(1, #configured + 1) == configured .. "/"
            or (allow_query and normalized_value:sub(1, #configured + 1) == configured .. "?")
        if matches_prefix then
            local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
            if not scheme or (scheme:lower() ~= "http" and scheme:lower() ~= "https") or not rest then
                return nil, invalid("OpenAPI URL must use http:// or https://")
            end
            local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
            if not authority or not tail then
                return nil, invalid("OpenAPI URL is missing authority")
            end
            if authority:find("@", 1, true) then
                return nil, invalid("OpenAPI URL must not embed credentials")
            end
            local path: string = tail :: string
            local query: string? = nil
            local qpos = path:find("?", 1, true)
            if qpos then
                if not allow_query then
                    return nil, invalid("OpenAPI base_url must not include a query string")
                end
                local qstr = path:sub(qpos + 1)
                path = path:sub(1, qpos - 1)
                if qstr:find("[#%c%s]") then
                    return nil, invalid("OpenAPI URL query contains disallowed characters")
                end
                query = qstr
            end
            if path ~= "" and path:sub(1, 1) ~= "/" then
                return nil, invalid("OpenAPI URL path must start with /")
            end
            if has_traversal(path) then
                return nil, invalid("OpenAPI URL path traversal is not permitted")
            end
            if not allow_query then
                path = path:gsub("/+$", "")
            end
            local origin = scheme:lower() .. "://" .. authority:lower()
            local full = origin .. path .. (query and ("?" .. query) or "")
            return { origin = origin, host = authority:lower(), path = path, query = query, full = full }, nil
        end
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    local plain = scheme ~= nil and scheme:lower() == "http"
    if not scheme or not rest or (scheme:lower() ~= "https" and not plain) then
        return nil, invalid(internal and "OpenAPI URL must use https:// or http://" or "OpenAPI URL must use https://")
    end
    if plain and not internal then
        return nil, invalid("OpenAPI URL must use https://" .. M.INTERNAL_HINT)
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("OpenAPI URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("OpenAPI URL must not embed credentials")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if internal and authority:sub(1, 1) == "[" then
        raw_host, port = authority:match("^(%[[^%]]*%]):(%d+)$")
        raw_host = raw_host or authority:match("^%[[^%]]*%]$")
    end
    if authority:find(":", 1, true) and not port and not (internal and raw_host) then
        return nil, invalid("OpenAPI URL has an invalid host or port"
            .. (not internal and authority:sub(1, 1) == "[" and M.INTERNAL_HINT or ""))
    end
    local default_port = plain and 80 or 443
    local port_number = port and tonumber(port) or default_port
    if not internal and port_number ~= 443 then
        return nil, invalid("OpenAPI URL must use HTTPS port 443" .. M.INTERNAL_HINT)
    end
    if port_number < 1 or port_number > 65535 then
        return nil, invalid("OpenAPI URL has an invalid host or port")
    end
    local host, host_err = check_host(raw_host or authority, internal)
    if not host then return nil, host_err end

    local path: string = tail :: string
    local query: string? = nil
    local qpos = path:find("?", 1, true)
    if qpos then
        if not allow_query then
            return nil, invalid("OpenAPI base_url must not include a query string")
        end
        local qstr = path:sub(qpos + 1)
        path = path:sub(1, qpos - 1)
        if qstr:find("[#%c%s]") then
            return nil, invalid("OpenAPI URL query contains disallowed characters")
        end
        query = qstr
    end
    if path == "" then path = "" end
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("OpenAPI URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("OpenAPI URL path traversal is not permitted")
    end
    if not allow_query then
        path = path:gsub("/+$", "")
    end
    local origin = (plain and "http://" or "https://") .. host
    if port_number ~= default_port then
        origin = origin .. ":" .. tostring(math.floor(port_number))
    end
    local full = origin .. path .. (query and ("?" .. query) or "")
    return { origin = origin, host = host, path = path, query = query, full = full }, nil
end

function M.normalize_base_url(raw: any, internal: boolean?): ({ origin: string, host: string, path: string, full: string }?, error?)
    local parsed, err = M.parse_url(raw, false, internal)
    if not parsed then return nil, err end
    return { origin = parsed.origin, host = parsed.host, path = parsed.path, full = parsed.full }, nil
end

function M.validate_spec_url(raw: any, internal: boolean?): (string?, error?)
    local parsed, err = M.parse_url(raw, true, internal)
    if not parsed then return nil, err end
    return parsed.full, nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Validates a relative API path against the pinned base URL and appends an
-- optional encoded query string. Guarantees the final URL stays on base.origin.
function M.build_request_url(base: { origin: string, host: string, path: string, full: string }, rel_path: string, query_params: { [string]: any }?): (string?, error?)
    if type(rel_path) ~= "string" or rel_path == "" then
        return nil, invalid("Operation path is required")
    end
    if rel_path:sub(1, 1) ~= "/" or rel_path:sub(1, 2) == "//" then
        return nil, invalid("Operation path must be a single-origin relative path starting with /")
    end
    if rel_path:find("^[A-Za-z]+://") or rel_path:find("[%c%s@#\\]") or rel_path:find("?", 1, true) then
        return nil, invalid("Operation path contains disallowed characters")
    end
    if has_traversal(rel_path) then
        return nil, invalid("Operation path traversal is not permitted")
    end
    local combined = base.path .. rel_path
    if has_traversal(combined) then
        return nil, invalid("Resolved request path traversal is not permitted")
    end
    local url = base.origin .. combined
    if query_params and next(query_params) ~= nil then
        local keys: { string } = {}
        for k in pairs(query_params) do
            if type(k) == "string" and k ~= "" then
                keys[#keys + 1] = k
            end
        end
        table.sort(keys)
        local parts: { string } = {}
        for _, k in ipairs(keys) do
            local v = query_params[k]
            if type(v) == "table" then
                for _, item in ipairs(v :: { any }) do
                    if item ~= nil then
                        parts[#parts + 1] = M.encode_component(k) .. "=" .. M.encode_component(tostring(item))
                    end
                end
            elseif v ~= nil then
                parts[#parts + 1] = M.encode_component(k) .. "=" .. M.encode_component(tostring(v))
            end
        end
        if #parts > 0 then
            url = url .. "?" .. table.concat(parts, "&")
        end
    end
    -- Final origin-pin check.
    local prefix = base.origin .. "/"
    if url ~= base.origin and url:sub(1, #prefix) ~= prefix then
        return nil, invalid("Resolved URL escaped configured base_url origin")
    end
    return url, nil
end

-- Validates a redirect Location against the pinned origin. Returns canonical
-- target URL or nil + error if cross-origin, outside the address rules, or traversal.
function M.validate_redirect(pinned_origin: string, current_url: string, location: string, internal: boolean?): (string?, error?)
    if type(location) ~= "string" or trim(location) == "" then
        return nil, invalid("Redirect Location is empty")
    end
    local loc = trim(location)
    if loc:find("[%c%s#\\]") then
        return nil, invalid("Redirect Location contains disallowed characters")
    end
    local target = loc
    local origin_scheme = pinned_origin:match("^(https?):") or "https"
    if loc:sub(1, 1) == "/" and loc:sub(1, 2) ~= "//" then
        target = pinned_origin .. loc
    elseif loc:sub(1, 2) == "//" then
        target = origin_scheme .. ":" .. loc
    elseif not loc:find("://", 1, true) then
        local base_dir = current_url:match("^(https?://[^?#]*/)") or (pinned_origin .. "/")
        target = base_dir .. loc
    end
    local parsed, err = M.parse_url(target, true, internal)
    if not parsed then return nil, err end
    if parsed.origin ~= pinned_origin then
        return nil, invalid("Cross-origin redirect blocked for security: " .. parsed.origin)
    end
    return parsed.full, nil
end

return M

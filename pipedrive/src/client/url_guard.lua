-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 Pipedrive origin/subdomain/path allowlist, RFC 3986 authority
-- parsing, non-canonical IPv4 and RFC 4291 / 6to4 / Teredo / SIIT / NAT64 IPv6
-- blocking, metadata host blocking, and strict CRM input validators.

local endpoints = require("endpoints")

local M = {}

M.API_ORIGIN = "https://api.pipedrive.com"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.pipedrive:endpoints"
local MAX_SAFE_INT = 9007199254740991
local MAX_DEAL_VALUE_LIMIT = 1000000000
local MAX_PIPELINE_LIST_ITEMS = 100

local BLOCKED_EXACT_HOSTS: { [string]: boolean } = {
    ["localhost"] = true,
    ["localhost.localdomain"] = true,
    ["ip6-localhost"] = true,
    ["ip6-loopback"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.goog"] = true,
    ["metadata.azure.internal"] = true,
    ["metadata.azure.com"] = true,
    ["instance-data"] = true,
    ["instance-data.ec2.internal"] = true,
    ["oauth.pipedrive.com"] = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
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

local function parse_ipv4_part(part: string): number?
    if part == "" then return nil end
    if part:match("^0[xX][0-9a-fA-F]+$") then
        return tonumber(part:sub(3), 16)
    end
    if #part > 1 and part:sub(1, 1) == "0" then
        if part:match("^0[0-7]+$") then
            return tonumber(part, 8)
        end
        return nil
    end
    if part:match("^%d+$") then
        return tonumber(part, 10)
    end
    return nil
end

function M.parse_ipv4_u32(host: string): number?
    if type(host) ~= "string" or host == "" then return nil end
    if host:find("[^0-9a-fA-FxX%.]") then return nil end
    local parts: { string } = {}
    for seg in (host .. "."):gmatch("([^%.]*)%.") do
        parts[#parts + 1] = seg
    end
    local count = #parts
    if count < 1 or count > 4 then return nil end
    local vals: { number } = {}
    for i = 1, count do
        local v = parse_ipv4_part(parts[i])
        if not v or v < 0 then return nil end
        vals[i] = v
    end
    if count == 1 then
        if vals[1] > 0xFFFFFFFF then return nil end
        return vals[1]
    elseif count == 2 then
        if vals[1] > 0xFF or vals[2] > 0xFFFFFF then return nil end
        return vals[1] * 0x1000000 + vals[2]
    elseif count == 3 then
        if vals[1] > 0xFF or vals[2] > 0xFF or vals[3] > 0xFFFF then return nil end
        return vals[1] * 0x1000000 + vals[2] * 0x10000 + vals[3]
    else
        if vals[1] > 0xFF or vals[2] > 0xFF or vals[3] > 0xFF or vals[4] > 0xFF then return nil end
        return vals[1] * 0x1000000 + vals[2] * 0x10000 + vals[3] * 0x100 + vals[4]
    end
end

function M.is_blocked_ipv4_u32(ip: number): boolean
    local a = math.floor(ip / 0x1000000) % 256
    local b = math.floor(ip / 0x10000) % 256
    local c = math.floor(ip / 0x100) % 256
    local d = ip % 256
    if a == 0 then return true end
    if a == 10 then return true end
    if a == 100 and b >= 64 and b <= 127 then return true end
    if a == 127 then return true end
    if a == 169 and b == 254 then return true end
    if a == 172 and b >= 16 and b <= 31 then return true end
    if a == 192 and b == 0 and (c == 0 or c == 2) then return true end
    if a == 192 and b == 168 then return true end
    if a == 198 and (b == 18 or b == 19 or (b == 51 and c == 100)) then return true end
    if a == 203 and b == 0 and c == 113 then return true end
    if a >= 224 then return true end
    if a == 100 and b == 100 and c == 100 and d == 200 then return true end
    return false
end

local function parse_ipv6_groups(raw_host: string): ({ number }?, boolean)
    local h = raw_host
    if h:sub(1, 1) == "[" and h:sub(-1) == "]" then
        h = h:sub(2, -2)
    end
    if not h:find(":", 1, true) then
        return nil, false
    end
    if h:find("%", 1, true) then
        return nil, true
    end
    local last_colon = h:find(":[^:]*$")
    if last_colon then
        local tail = h:sub(last_colon + 1)
        if tail:find(".", 1, true) then
            local ip4 = M.parse_ipv4_u32(tail)
            if not ip4 then return nil, true end
            local hi = math.floor(ip4 / 65536) % 65536
            local lo = ip4 % 65536
            h = h:sub(1, last_colon) .. string.format("%x:%x", hi, lo)
        end
    end

    local double_pos = h:find("::", 1, true)
    local left_parts: { string } = {}
    local right_parts: { string } = {}
    if double_pos then
        if h:find("::", double_pos + 2, true) then return nil, true end
        local left = h:sub(1, double_pos - 1)
        local right = h:sub(double_pos + 2)
        if left ~= "" then
            for seg in (left .. ":"):gmatch("([^:]*):") do
                left_parts[#left_parts + 1] = seg
            end
        end
        if right ~= "" then
            for seg in (right .. ":"):gmatch("([^:]*):") do
                right_parts[#right_parts + 1] = seg
            end
        end
        if #left_parts + #right_parts >= 8 then return nil, true end
    else
        for seg in (h .. ":"):gmatch("([^:]*):") do
            left_parts[#left_parts + 1] = seg
        end
        if #left_parts ~= 8 then return nil, true end
    end

    local groups: { number } = {}
    local function push_hex(seg: string): boolean
        if seg == "" or #seg > 4 or not seg:match("^[0-9a-fA-F]+$") then return false end
        local n = tonumber(seg, 16)
        if not n then return false end
        groups[#groups + 1] = n
        return true
    end

    for _, seg in ipairs(left_parts) do
        if not push_hex(seg) then return nil, true end
    end
    if double_pos then
        local zeros = 8 - (#left_parts + #right_parts)
        for _ = 1, zeros do
            groups[#groups + 1] = 0
        end
        for _, seg in ipairs(right_parts) do
            if not push_hex(seg) then return nil, true end
        end
    end
    if #groups ~= 8 then return nil, true end
    return groups, false
end

function M.is_blocked_ipv6(raw_host: string): boolean
    local g, malformed_v6 = parse_ipv6_groups(raw_host)
    if malformed_v6 then return true end
    if not g then return false end

    local g1, g2, g3, g4, g5, g6, g7, g8 = g[1], g[2], g[3], g[4], g[5], g[6], g[7], g[8]
    if g1 == 0 and g2 == 0 and g3 == 0 and g4 == 0 and g5 == 0 and g6 == 0 and g7 == 0 and g8 == 0 then
        return true
    end
    if g1 == 0 and g2 == 0 and g3 == 0 and g4 == 0 and g5 == 0 and g6 == 0 and g7 == 0 and g8 == 1 then
        return true
    end
    if g1 >= 0xfe80 and g1 <= 0xfebf then return true end
    if g1 >= 0xfec0 and g1 <= 0xfeff then return true end
    if g1 >= 0xfc00 and g1 <= 0xfdff then return true end
    if g1 >= 0xff00 then return true end
    if g1 == 0 and g2 == 0 and g3 == 0 and g4 == 0 and g5 == 0 and g6 == 0xffff then
        return true
    end
    if g1 == 0 and g2 == 0 and g3 == 0 and g4 == 0 and g5 == 0 and g6 == 0 then
        return true
    end
    if g1 == 0 and g2 == 0 and g3 == 0 and g4 == 0 and g5 == 0xffff and g6 == 0 then
        return true
    end
    if g1 == 0x0064 and g2 == 0xff9b then
        if g3 == 0x0001 then return true end
        if g3 == 0 and g4 == 0 and g5 == 0 and g6 == 0 then return true end
    end
    if g1 == 0x2002 then return true end
    if g1 == 0x2001 and g2 == 0x0000 then return true end
    if g1 == 0x2001 and g2 == 0x0db8 then return true end
    if g1 == 0x0100 and g2 == 0 and g3 == 0 and g4 == 0 then return true end
    return false
end

function M.is_blocked_host(raw_host: any): boolean
    if type(raw_host) ~= "string" then return true end
    local host = trim(raw_host):lower():gsub("%.$", "")
    if host == "" then return true end
    if BLOCKED_EXACT_HOSTS[host] then return true end
    if host:sub(-10) == ".localhost" or host:sub(-6) == ".local" or host:sub(-9) == ".internal" then
        return true
    end
    if host:sub(1, 1) == "[" or host:find(":", 1, true) then
        return M.is_blocked_ipv6(host)
    end
    local ip4 = M.parse_ipv4_u32(host)
    if ip4 ~= nil then
        return M.is_blocked_ipv4_u32(ip4)
    end
    return false
end

-- Strict single-label Pipedrive company subdomain validation:
-- ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ (rejects oauth, leading/trailing hyphens, dots, etc.).
function M.is_valid_subdomain_label(label: any): boolean
    if type(label) ~= "string" then return false end
    if #label < 1 or #label > 63 then return false end
    if label == "oauth" then return false end
    if #label == 1 then
        return label:match("^[a-z0-9]$") ~= nil
    end
    return label:match("^[a-z0-9][a-z0-9%-]*[a-z0-9]$") ~= nil
end

function M.is_allowed_pipedrive_host(host: any): boolean
    if type(host) ~= "string" then return false end
    local h = host:lower()
    if M.is_blocked_host(h) then return false end
    if h == "pipedrive.com" or h == "api.pipedrive.com" then
        return true
    end
    local sub = h:match("^([^%.]+)%.pipedrive%.com$")
    if not sub then return false end
    return M.is_valid_subdomain_label(sub)
end

function M.api_origin(): string
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw = pcall(ep.get, ENDPOINTS_ENTRY, "api")
        if ok and type(raw) == "string" then
            local cleaned = trim(raw):gsub("/+$", "")
            if cleaned ~= "" then return cleaned end
        end
    end
    return M.API_ORIGIN
end

-- RFC 3986 authority extraction: ^([^/%?#]+)(.*)$
local function split_url(raw: any): (string?, string?, string?, string?)
    if type(raw) ~= "string" then return nil, nil, nil, nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil, nil, nil, nil end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or authority == "" or tail == nil then return nil, nil, nil, nil end
    if (tail :: string):find("#", 1, true) then return nil, nil, nil, nil end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    return scheme:lower(), authority, path_part or "", query_part or ""
end

local function extract_host_and_port(authority: string): (string?, number?, error?)
    if authority:find("@", 1, true) then
        return nil, nil, invalid("Pipedrive URL must not embed credentials")
    end
    if authority:sub(1, 1) == "[" then
        local v6_host, rest = authority:match("^(%[[^%]]+%])(.*)$")
        if not v6_host then
            return nil, nil, invalid("Pipedrive URL has a malformed IPv6 authority")
        end
        if rest == "" then
            return v6_host:lower(), nil, nil
        end
        local port_str = (rest :: string):match("^:(%d+)$")
        if not port_str then
            return nil, nil, invalid("Pipedrive URL has an invalid IPv6 port")
        end
        return v6_host:lower(), tonumber(port_str), nil
    end
    local raw_host, port_str = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port_str then
        return nil, nil, invalid("Pipedrive URL has an invalid host or port")
    end
    local host = (raw_host or authority):lower()
    local port = port_str and tonumber(port_str) or nil
    return host, port, nil
end

function M.origin_of(raw: any): string?
    local scheme, authority = split_url(raw)
    if not scheme or not authority then return nil end
    local host, port, err = extract_host_and_port(authority)
    if err or not host then return nil end
    if scheme == "https" and (port == nil or port == 443) then
        return "https://" .. host
    end
    if scheme == "http" and (port == nil or port == 80) then
        return "http://" .. host
    end
    if port ~= nil then
        return scheme .. "://" .. host .. ":" .. tostring(port)
    end
    return scheme .. "://" .. host
end

function M.path_of(raw: any): string?
    local scheme, authority, path = split_url(raw)
    if not scheme or not authority then return nil end
    local _, _, err = extract_host_and_port(authority)
    if err then return nil end
    if path == nil or path == "" then return "/" end
    return path
end

function M.same_origin_and_path(expected_url: any, actual_url: any): boolean
    local eo = M.origin_of(expected_url)
    local ao = M.origin_of(actual_url)
    if not eo or not ao or eo ~= ao then return false end
    local ep = M.path_of(expected_url)
    local ap = M.path_of(actual_url)
    if not ep or not ap then return false end
    return ep == ap
end

-- Normalizes a Pipedrive company_domain or api_domain into a strict
-- https://<subdomain>.pipedrive.com origin and domain key.
-- Accepts:
--   "mycompany" -> ("https://mycompany.pipedrive.com", "mycompany.pipedrive.com")
--   "mycompany.pipedrive.com" -> ("https://mycompany.pipedrive.com", "mycompany.pipedrive.com")
--   "https://mycompany.pipedrive.com" (with optional :443 or trailing /)
function M.validate_company_domain(raw: any, label: string?): (string?, string?, error?)
    local field = label or "company_domain"
    if type(raw) ~= "string" then
        return nil, nil, invalid(field .. " must be a string")
    end
    local cleaned = trim(raw)
    if cleaned == "" or #cleaned > 256 then
        return nil, nil, invalid(field .. " must not be empty or exceed 256 characters")
    end
    if cleaned:find("[%c%s#\\@]") then
        return nil, nil, invalid(field .. " contains disallowed characters")
    end

    local lowered = cleaned:lower()
    -- Case 1: bare single-label company subdomain (e.g. "acme-sales")
    if not lowered:find("://", 1, true) and not lowered:find("/", 1, true) and not lowered:find(":", 1, true) then
        if not lowered:find(".", 1, true) then
            if not M.is_valid_subdomain_label(lowered) then
                return nil, nil, invalid(field .. " must be a valid Pipedrive company subdomain label")
            end
            local host = lowered .. ".pipedrive.com"
            return "https://" .. host, host, nil
        end
        -- Bare host like "acme.pipedrive.com"
        if not M.is_allowed_pipedrive_host(lowered) then
            return nil, nil, invalid(field .. " must be a valid *.pipedrive.com host")
        end
        return "https://" .. lowered, lowered, nil
    end

    -- Case 2: full URL (e.g. OAuth token api_domain "https://acme.pipedrive.com")
    local scheme, authority, path_part, query_part = split_url(cleaned)
    if not scheme or not authority then
        return nil, nil, invalid(field .. " is malformed")
    end
    if scheme ~= "https" then
        return nil, nil, invalid(field .. " must use https://")
    end
    if query_part ~= "" or (path_part ~= "" and path_part ~= "/") then
        return nil, nil, invalid(field .. " must not include a path or query string")
    end
    local host, port, auth_err = extract_host_and_port(authority)
    if auth_err or not host then
        return nil, nil, auth_err or invalid(field .. " has invalid authority")
    end
    if port ~= nil and port ~= 443 then
        return nil, nil, invalid(field .. " must use HTTPS port 443")
    end
    if not M.is_allowed_pipedrive_host(host) then
        return nil, nil, invalid(field .. " host is not an allowed Pipedrive domain: " .. host)
    end
    return "https://" .. host, host, nil
end

local function is_allowed_pipedrive_path(path: string): boolean
    if path:sub(1, 8) == "/api/v2/" and #path > 8 then return true end
    if path:sub(1, 8) == "/api/v1/" and #path > 8 then return true end
    return false
end

function M.validate_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Pipedrive URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("Pipedrive URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Pipedrive URL contains disallowed characters")
    end

    local scheme, authority, path_part, query_part = split_url(value)
    if not scheme or not authority then
        return nil, invalid("Pipedrive URL is malformed")
    end
    local host, port, auth_err = extract_host_and_port(authority)
    if auth_err or not host then
        return nil, auth_err or invalid("Pipedrive URL has invalid authority")
    end
    local path = path_part or ""
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("Pipedrive URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("Pipedrive URL path traversal is not permitted")
    end

    if scheme ~= "https" then
        return nil, invalid("Pipedrive URL must use https://")
    end
    if port ~= nil and port ~= 443 then
        return nil, invalid("Pipedrive URL must use HTTPS port 443")
    end
    if M.is_blocked_host(host) then
        return nil, invalid("Pipedrive URL host is blocked by SSRF guard: " .. host)
    end
    if not is_allowed_pipedrive_path(path) then
        return nil, invalid("Pipedrive URL path must target /api/v1/ or /api/v2/")
    end

    local configured = M.api_origin()
    if configured ~= M.API_ORIGIN then
        local cfg_origin = M.origin_of(configured)
        local val_origin = M.origin_of(value)
        if cfg_origin and val_origin and val_origin == cfg_origin then
            return "https://" .. host .. path .. (query_part or ""), nil
        end
    end

    if not M.is_allowed_pipedrive_host(host) then
        return nil, invalid("Pipedrive URL host is not an allowed Pipedrive origin: " .. host)
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_url(origin: string?, path: string, query: string?): (string?, error?)
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("Pipedrive API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Pipedrive API path contains disallowed characters or traversal")
    end
    local base = (type(origin) == "string" and trim(origin) ~= "") and trim(origin):gsub("/+$", "") or M.api_origin()
    local full = base .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full)
end

-- Strict optional string validator: returns (nil, nil) ONLY when raw == nil.
function M.opt_string(raw: any, label: string, max_len: number?): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local cleaned = trim(raw)
    if cleaned == "" then
        return nil, invalid(label .. " must not be empty or whitespace-only")
    end
    local cap = max_len or 512
    if #cleaned > cap then
        return nil, invalid(label .. " exceeds maximum length of " .. tostring(cap) .. " characters")
    end
    if cleaned:find("[%c]") then
        return nil, invalid(label .. " must not contain control characters")
    end
    return cleaned, nil
end

-- Allows newlines/tabs for multi-line note/activity descriptions, rejecting NUL and other control chars.
function M.opt_multiline_string(raw: any, label: string, max_len: number?): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local cleaned = trim(raw)
    if cleaned == "" then
        return nil, invalid(label .. " must not be empty or whitespace-only")
    end
    local cap = max_len or 65536
    if #cleaned > cap then
        return nil, invalid(label .. " exceeds maximum length of " .. tostring(cap) .. " characters")
    end
    if cleaned:find("[%z\1-\8\11\12\14-\31\127]") then
        return nil, invalid(label .. " must not contain control characters")
    end
    return cleaned, nil
end

function M.req_string(raw: any, label: string, max_len: number?): (string?, error?)
    local cleaned, err = M.opt_string(raw, label, max_len)
    if err then return nil, err end
    if not cleaned then
        return nil, invalid(label .. " is required")
    end
    return cleaned, nil
end

function M.req_multiline_string(raw: any, label: string, max_len: number?): (string?, error?)
    local cleaned, err = M.opt_multiline_string(raw, label, max_len)
    if err then return nil, err end
    if not cleaned then
        return nil, invalid(label .. " is required")
    end
    return cleaned, nil
end

function M.validate_positive_int(raw: any, label: string, max_val: number?): (integer?, error?)
    local cap = max_val or MAX_SAFE_INT
    local n: number? = nil
    if type(raw) == "number" then
        if raw ~= raw or raw == math.huge or raw == -math.huge or raw ~= math.floor(raw) then
            return nil, invalid(label .. " must be a positive integer")
        end
        n = raw
    elseif type(raw) == "string" then
        local cleaned = trim(raw)
        if not cleaned:match("^[1-9]%d*$") then
            return nil, invalid(label .. " must be a positive integer")
        end
        n = tonumber(cleaned)
    else
        return nil, invalid(label .. " must be a positive integer")
    end
    if not n or n ~= math.floor(n) or n < 1 or n > cap then
        return nil, invalid(label .. " must be an integer between 1 and " .. tostring(cap))
    end
    return math.floor(n) :: integer, nil
end

function M.opt_positive_int(raw: any, label: string, max_val: number?): (integer?, error?)
    if raw == nil then return nil, nil end
    return M.validate_positive_int(raw, label, max_val)
end

-- Strict timeout_seconds validation: integer in [5, 120], NO silent clamping.
function M.validate_timeout_seconds(raw: any, default_val: number?): (number?, error?)
    if raw == nil or raw == "" then
        return default_val or 30, nil
    end
    local n: number? = nil
    if type(raw) == "number" then
        if raw ~= raw or raw == math.huge or raw == -math.huge or raw ~= math.floor(raw) then
            return nil, invalid("timeout_seconds must be an integer between 5 and 120")
        end
        n = raw
    elseif type(raw) == "string" then
        local cleaned = trim(raw)
        if not cleaned:match("^%d+$") then
            return nil, invalid("timeout_seconds must be an integer between 5 and 120")
        end
        n = tonumber(cleaned)
    else
        return nil, invalid("timeout_seconds must be an integer between 5 and 120")
    end
    if not n or n < 5 or n > 120 then
        return nil, invalid("timeout_seconds must be an integer between 5 and 120")
    end
    return n, nil
end

function M.validate_positive_amount(raw: any, label: string): (number?, error?)
    local n: number? = nil
    if type(raw) == "number" then
        n = raw
    elseif type(raw) == "string" then
        local cleaned = trim(raw)
        if cleaned == "" or (not cleaned:match("^%d+%.?%d*$") and not cleaned:match("^%.%d+$")) then
            return nil, invalid(label .. " must be a positive number")
        end
        n = tonumber(cleaned)
    else
        return nil, invalid(label .. " must be a positive number")
    end
    if not n or n ~= n or n <= 0 or n == math.huge or n > MAX_DEAL_VALUE_LIMIT then
        return nil, invalid(label .. " must be greater than 0 and at most " .. tostring(MAX_DEAL_VALUE_LIMIT))
    end
    return n, nil
end

function M.validate_nonneg_amount(raw: any, label: string): (number?, error?)
    local n: number? = nil
    if type(raw) == "number" then
        n = raw
    elseif type(raw) == "string" then
        local cleaned = trim(raw)
        if cleaned == "" or (not cleaned:match("^%d+%.?%d*$") and not cleaned:match("^%.%d+$")) then
            return nil, invalid(label .. " must be a non-negative number")
        end
        n = tonumber(cleaned)
    else
        return nil, invalid(label .. " must be a non-negative number")
    end
    if not n or n ~= n or n < 0 or n == math.huge or n > MAX_DEAL_VALUE_LIMIT then
        return nil, invalid(label .. " must be between 0 and " .. tostring(MAX_DEAL_VALUE_LIMIT))
    end
    return n, nil
end

-- Parses comma-separated positive integer pipeline IDs into a deduplicated set + sorted list.
-- Returns (nil, nil) when raw is nil or empty/whitespace-only.
function M.parse_pipeline_id_list(raw: any, label: string): ({ [integer]: boolean }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) == "string" then
        local cleaned = trim(raw)
        if cleaned == "" then return nil, nil end
        if cleaned:find("[%c]") then
            return nil, invalid(label .. " must not contain control characters")
        end
        local out: { [integer]: boolean } = {}
        local count = 0
        for seg in (cleaned .. ","):gmatch("([^,]*),") do
            local item = trim(seg)
            if item == "" then
                return nil, invalid(label .. " must not contain empty entries")
            end
            local pid, pid_err = M.validate_positive_int(item, label)
            if pid_err or not pid then return nil, pid_err end
            if not out[pid] then
                count = count + 1
                if count > MAX_PIPELINE_LIST_ITEMS then
                    return nil, invalid(label .. " exceeds maximum of " .. tostring(MAX_PIPELINE_LIST_ITEMS) .. " entries")
                end
                out[pid] = true
            end
        end
        return out, nil
    end
    return nil, invalid(label .. " must be a comma-separated string of positive integers")
end

function M.validate_iso_date(raw: any, label: string): (string?, error?)
    local cleaned, err = M.req_string(raw, label, 16)
    if err then return nil, err end
    local y_s, m_s, d_s = (cleaned :: string):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y_s then
        return nil, invalid(label .. " must be formatted as YYYY-MM-DD")
    end
    local y = tonumber(y_s) :: number
    local m = tonumber(m_s) :: number
    local d = tonumber(d_s) :: number
    if m < 1 or m > 12 or d < 1 then
        return nil, invalid(label .. " is not a valid calendar date")
    end
    local days_in_month = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    local leap = (y % 4 == 0 and y % 100 ~= 0) or (y % 400 == 0)
    local max_d = (m == 2 and leap) and 29 or days_in_month[m]
    if d > max_d then
        return nil, invalid(label .. " is not a valid calendar date")
    end
    return cleaned, nil
end

function M.validate_hhmm(raw: any, label: string): (string?, error?)
    local cleaned, err = M.req_string(raw, label, 8)
    if err then return nil, err end
    local hh_s, mm_s = (cleaned :: string):match("^(%d%d):(%d%d)$")
    if not hh_s then
        return nil, invalid(label .. " must be formatted as HH:MM")
    end
    local hh = tonumber(hh_s) :: number
    local mm = tonumber(mm_s) :: number
    if hh < 0 or hh > 23 or mm < 0 or mm > 59 then
        return nil, invalid(label .. " must be a valid 24-hour time (00:00-23:59)")
    end
    return cleaned, nil
end

function M.validate_currency_code(raw: any, label: string): (string?, error?)
    local cleaned, err = M.req_string(raw, label, 8)
    if err then return nil, err end
    local upper = (cleaned :: string):upper()
    if not upper:match("^[A-Z][A-Z][A-Z]$") then
        return nil, invalid(label .. " must be a 3-letter ISO currency code (e.g. USD)")
    end
    return upper, nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

return M

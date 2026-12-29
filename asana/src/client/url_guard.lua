-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin/path allowlist, RFC 3986 authority parsing,
-- non-canonical IPv4 and RFC 4291 / 6to4 / Teredo / SIIT / NAT64 IPv6 blocking,
-- CGNAT & IMDS metadata host blocking, strict Asana numeric GID & allowlist
-- validators, and secret/Bearer/JWT redaction for Asana REST API v1.0
-- (https://app.asana.com/api/1.0/).

local endpoints = require("endpoints")

local M = {}

M.API_ORIGIN = "https://app.asana.com"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.asana:endpoints"
local MAX_GID_LEN = 64
local MAX_ALLOWLIST_ENTRIES = 200

local ALLOWED_HOSTS: { [string]: boolean } = {
    ["app.asana.com"] = true,
}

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
        if tail:find("%.", 1, true) then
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
        return nil, nil, invalid("Asana URL must not embed credentials")
    end
    if authority:sub(1, 1) == "[" then
        local v6_host, rest = authority:match("^(%[[^%]]+%])(.*)$")
        if not v6_host then
            return nil, nil, invalid("Asana URL has a malformed IPv6 authority")
        end
        if rest == "" then
            return v6_host:lower(), nil, nil
        end
        local port_str = (rest :: string):match("^:(%d+)$")
        if not port_str then
            return nil, nil, invalid("Asana URL has an invalid IPv6 port")
        end
        return v6_host:lower(), tonumber(port_str), nil
    end
    local raw_host, port_str = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port_str then
        return nil, nil, invalid("Asana URL has an invalid host or port")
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

local function is_allowed_asana_path(path: string): boolean
    return path:sub(1, 9) == "/api/1.0/" and #path > 9
end

function M.validate_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Asana URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid("Asana URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Asana URL contains disallowed characters")
    end

    local scheme, authority, path_part, query_part = split_url(value)
    if not scheme or not authority then
        return nil, invalid("Asana URL is malformed")
    end
    local host, port, auth_err = extract_host_and_port(authority)
    if auth_err or not host then
        return nil, auth_err or invalid("Asana URL has invalid authority")
    end
    local path = path_part or ""
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("Asana URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("Asana URL path traversal is not permitted")
    end

    if scheme ~= "https" then
        return nil, invalid("Asana URL must use https://")
    end
    if port ~= nil and port ~= 443 then
        return nil, invalid("Asana URL must use HTTPS port 443")
    end
    if M.is_blocked_host(host) then
        return nil, invalid("Asana URL host is blocked by SSRF guard: " .. host)
    end
    if not is_allowed_asana_path(path) then
        return nil, invalid("Asana URL path must target /api/1.0/")
    end

    local configured = M.api_origin()
    if configured ~= M.API_ORIGIN then
        local cfg_origin = M.origin_of(configured)
        local val_origin = M.origin_of(value)
        if cfg_origin and val_origin and val_origin == cfg_origin then
            return "https://" .. host .. path .. (query_part or ""), nil
        end
    end

    if not ALLOWED_HOSTS[host] then
        return nil, invalid("Asana URL host is not an allowed Asana origin: " .. host)
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_url(path: string, query: string?): (string?, error?)
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("Asana API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Asana API path contains disallowed characters or traversal")
    end
    local full = M.api_origin() .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full)
end

-- Strict optional string validator: returns (nil, nil) ONLY when raw == nil.
-- Non-string values or empty/whitespace-only strings fail closed with INVALID.
function M.opt_string(raw: any, label: string, max_len: number?, allow_newlines: boolean?): (string?, error?)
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
    if allow_newlines then
        -- Permit \n, \r, \t in notes/comments, reject NUL and other control chars.
        if cleaned:find("[%z\1-\8\11\12\14-\31\127]") then
            return nil, invalid(label .. " must not contain disallowed control characters")
        end
    else
        if cleaned:find("[%c]") then
            return nil, invalid(label .. " must not contain control characters")
        end
    end
    return cleaned, nil
end

function M.req_string(raw: any, label: string, max_len: number?, allow_newlines: boolean?): (string?, error?)
    local cleaned, err = M.opt_string(raw, label, max_len, allow_newlines)
    if err then return nil, err end
    if not cleaned then
        return nil, invalid(label .. " is required")
    end
    return cleaned, nil
end

-- Strict Asana numeric GID validation (^[0-9]+$, 1..64 digits).
function M.validate_gid(raw: any, label: string): (string?, error?)
    local cleaned, err = M.req_string(raw, label, MAX_GID_LEN)
    if err then return nil, err end
    if not (cleaned :: string):match("^[0-9]+$") then
        return nil, invalid(label .. " must be a numeric Asana GID")
    end
    return cleaned, nil
end

function M.opt_gid(raw: any, label: string): (string?, error?)
    if raw == nil then return nil, nil end
    return M.validate_gid(raw, label)
end

-- Parses an optional comma-separated string or array of numeric Asana GIDs
-- into a set { [gid] = true }, or nil when empty. Fails closed on any malformed entry.
function M.parse_gid_allowlist(raw: any, label: string): ({ [string]: boolean }?, error?)
    if raw == nil then return nil, nil end
    local set: { [string]: boolean } = {}
    local count = 0
    if type(raw) == "string" then
        local cleaned = trim(raw)
        if cleaned == "" then return nil, nil end
        if #cleaned > 4096 then
            return nil, invalid(label .. " exceeds maximum length of 4096 characters")
        end
        for part in (cleaned .. ","):gmatch("([^,]*),") do
            local gid, g_err = M.validate_gid(part, label .. " entry")
            if g_err or not gid then return nil, g_err end
            if not set[gid] then
                count = count + 1
                if count > MAX_ALLOWLIST_ENTRIES then
                    return nil, invalid(label .. " exceeds maximum of " .. tostring(MAX_ALLOWLIST_ENTRIES) .. " entries")
                end
                set[gid] = true
            end
        end
        return set, nil
    elseif type(raw) == "table" then
        local t = raw :: { any }
        if #t == 0 then return nil, nil end
        for i, item in ipairs(t) do
            local gid, g_err = M.validate_gid(item, label .. "[" .. tostring(i) .. "]")
            if g_err or not gid then return nil, g_err end
            if not set[gid] then
                count = count + 1
                if count > MAX_ALLOWLIST_ENTRIES then
                    return nil, invalid(label .. " exceeds maximum of " .. tostring(MAX_ALLOWLIST_ENTRIES) .. " entries")
                end
                set[gid] = true
            end
        end
        return set, nil
    end
    return nil, invalid(label .. " must be a comma-separated string or array of numeric Asana GIDs")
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

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts explicit secrets (length >= 8 to avoid corrupting plain English words),
-- Bearer/Basic authorization headers, and 3-part JWTs.
function M.redact(text: any, secrets: { string }?): string
    local out = tostring(text or "")
    if type(secrets) == "table" then
        for _, s in ipairs(secrets) do
            if type(s) == "string" and #s >= 8 then
                local esc = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
                out = out:gsub(esc, "[REDACTED]")
            end
        end
    end
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("[Bb][Aa][Ss][Ii][Cc]%s+[^%s\"';,%)%]}]+", "Basic [REDACTED]")
    out = out:gsub("eyJ[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+", "[REDACTED_JWT]")
    return out
end

return M

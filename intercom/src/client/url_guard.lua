-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 regional origin allowlist (US/EU/AU), RFC 3986 authority
-- parsing, non-canonical IPv4 / RFC 4291 / 6to4 / Teredo / SIIT / NAT64 IPv6 /
-- metadata blocking, strict option validators, and secret/Bearer/JWT redaction
-- for Intercom REST API v2.11.

local endpoints = require("endpoints")

local M = {}

M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.intercom:endpoints"

M.REGIONAL_ORIGINS = {
    us = "https://api.intercom.io",
    eu = "https://api.eu.intercom.io",
    au = "https://api.au.intercom.io",
}

local ENDPOINT_KEYS: { [string]: string } = {
    us = "api_us",
    eu = "api_eu",
    au = "api_au",
}

local ALLOWED_HOSTS: { [string]: string } = {
    ["api.intercom.io"] = "us",
    ["api.eu.intercom.io"] = "eu",
    ["api.au.intercom.io"] = "au",
}

local BLOCKED_HOSTNAMES: { [string]: boolean } = {
    ["localhost"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.goog"] = true,
    ["metadata.azure.internal"] = true,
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

local function is_numeric_ipv4_part(part: string): boolean
    if part == "" then return false end
    if part:match("^0[xX][0-9a-fA-F]+$") then return true end
    if part:match("^%d+$") then return true end
    return false
end

-- Returns true if the host is an IP literal (standard or non-canonical IPv4
-- including decimal/hex/octal/shorthand, or any IPv6 literal including RFC 4291,
-- loopback, link-local, ULA, IPv4-mapped, IPv4-compatible, 6to4, Teredo, SIIT,
-- and NAT64) or a blocked local/cloud-metadata hostname.
function M.is_blocked_host(raw_host: any): boolean
    if type(raw_host) ~= "string" then return true end
    local host = trim(raw_host):lower()
    if host == "" then return true end
    -- Reject trailing dot FQDN obfuscation (e.g. api.intercom.io. or localhost.)
    local bare = host:gsub("%.+$", "")
    if bare == "" then return true end

    if BLOCKED_HOSTNAMES[bare] then return true end
    if bare:sub(-6) == ".local" or bare:sub(-9) == ".internal" or bare:sub(-10) == ".localhost" then
        return true
    end

    -- Any IPv6 literal (bracketed or raw colons): covers ::1, ::, fe80::/10,
    -- fc00::/7 (fd00:ec2::254), ::ffff:0:0/96, 0:0:0:0:0:ffff:..., 2002::/16 (6to4),
    -- 2001:0000::/32 (Teredo), ::ffff:0:0:0/96 (SIIT), 64:ff9b::/96 & 64:ff9b:1::/48 (NAT64).
    if bare:sub(1, 1) == "[" or bare:sub(-1) == "]" or bare:find(":", 1, true) then
        return true
    end

    -- Standard or non-canonical IPv4: decimal integer (2130706433), hex (0x7f000001),
    -- octal (0177.0.0.1), shorthand (127.1, 169.254.1), or standard dotted quad.
    local parts: { string } = {}
    for seg in (bare .. "."):gmatch("([^%.]*)%.") do
        parts[#parts + 1] = seg
    end
    if #parts >= 1 and #parts <= 4 then
        local all_numeric = true
        for _, p in ipairs(parts) do
            if not is_numeric_ipv4_part(p) then
                all_numeric = false
                break
            end
        end
        if all_numeric then
            return true
        end
    end

    return false
end

function M.validate_region(raw: any): (string?, error?)
    if raw == nil then return "us", nil end
    if type(raw) ~= "string" then
        return nil, invalid("Intercom region must be a string (us, eu, or au)")
    end
    local v = trim(raw):lower()
    if v == "" then return "us", nil end
    if M.REGIONAL_ORIGINS[v] then return v, nil end
    return nil, invalid("Intercom region must be one of: us, eu, au")
end

function M.validate_access_mode(raw: any): (string?, error?)
    if raw == nil then return "read_only", nil end
    if type(raw) ~= "string" then
        return nil, invalid("Intercom access_mode must be a string (read_only or read_write)")
    end
    local v = trim(raw):lower()
    if v == "" then return "read_only", nil end
    if v == "read_only" or v == "read_write" then return v, nil end
    return nil, invalid("Intercom access_mode must be read_only or read_write")
end

-- Strictly validates timeout_seconds ("5".."120" or integer 5..120).
-- Fails closed on invalid or out-of-range values; never clamps silently.
function M.validate_timeout_seconds(raw: any): (number?, error?)
    if raw == nil then return 15, nil end
    if type(raw) == "string" then
        local v = trim(raw)
        if v == "" then return 15, nil end
        if not v:match("^%d+$") then
            return nil, invalid("timeout_seconds must be an integer between 5 and 120")
        end
        local n = tonumber(v)
        if not n or n ~= n or n < 5 or n > 120 then
            return nil, invalid("timeout_seconds must be between 5 and 120")
        end
        return math.floor(n), nil
    end
    if type(raw) == "number" then
        if raw ~= raw or raw ~= math.floor(raw) or raw < 5 or raw > 120 then
            return nil, invalid("timeout_seconds must be an integer between 5 and 120")
        end
        return math.floor(raw), nil
    end
    return nil, invalid("timeout_seconds must be an integer string or number between 5 and 120")
end

-- Strict optional string validation: returns nil when omitted, rejects
-- non-string values and empty/whitespace-only strings instead of silently
-- dropping them.
function M.opt_string(raw: any, label: string, max_len: number?): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if v == "" then
        return nil, invalid(label .. " must not be empty or whitespace-only")
    end
    local cap = max_len or 4096
    if #v > cap then
        return nil, invalid(label .. " exceeds maximum length of " .. tostring(cap) .. " characters")
    end
    return v, nil
end

function M.req_string(raw: any, label: string, max_len: number?): (string?, error?)
    if raw == nil then
        return nil, invalid(label .. " is required")
    end
    return M.opt_string(raw, label, max_len)
end

function M.validate_id(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 128 then
        return nil, invalid(label .. " must be between 1 and 128 characters")
    end
    if not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(label .. " contains disallowed characters (allowed: A-Z, a-z, 0-9, _, -)")
    end
    return v, nil
end

function M.opt_id(raw: any, label: string): (string?, error?)
    if raw == nil then return nil, nil end
    return M.validate_id(raw, label)
end

function M.api_origin(region: string?): (string?, error?)
    local reg, r_err = M.validate_region(region)
    if not reg then return nil, r_err end
    local default_origin = M.REGIONAL_ORIGINS[reg :: string]
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw = pcall(ep.get, ENDPOINTS_ENTRY, ENDPOINT_KEYS[reg :: string])
        if ok and type(raw) == "string" then
            local cleaned = trim(raw):gsub("/+$", "")
            if cleaned ~= "" then return cleaned, nil end
        end
    end
    return default_origin, nil
end

-- RFC 3986 authority + tail extraction: scheme://authority[path][?query][#fragment].
local function split_url(raw: any): (string?, string?, string?)
    if type(raw) ~= "string" then return nil, nil, nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil, nil, nil end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or authority == "" then return nil, nil, nil end
    return scheme:lower(), authority, tail or ""
end

-- Extracts normalized scheme://host(:port) origin for response URL verification.
function M.origin_of(raw: any): string?
    local scheme, authority, _ = split_url(raw)
    if not scheme or not authority or authority:find("@", 1, true) then return nil end
    local lower_auth = authority:lower()
    if scheme == "https" then
        lower_auth = lower_auth:gsub(":443$", "")
    elseif scheme == "http" then
        lower_auth = lower_auth:gsub(":80$", "")
    end
    return scheme .. "://" .. lower_auth
end

-- Extracts the normalized URL path (excluding query/fragment) for response parity.
function M.path_of(raw: any): string?
    local _, _, tail = split_url(raw)
    if tail == nil then return nil end
    local path_part = (tail :: string):match("^([^%?#]*)") or ""
    if path_part == "" then return "/" end
    return path_part
end

function M.same_origin_and_path(expected_url: any, final_url: any): boolean
    local eo = M.origin_of(expected_url)
    local fo = M.origin_of(final_url)
    if not eo or not fo or eo ~= fo then return false end
    local ep = M.path_of(expected_url)
    local fp = M.path_of(final_url)
    if not ep or not fp then return false end
    return ep == fp
end

-- Validates an outbound Intercom URL using RFC 3986 authority parsing.
-- Enforces strictly HTTPS:443 on Intercom regional origins (api.intercom.io,
-- api.eu.intercom.io, api.au.intercom.io) with zero userinfo, fragments,
-- control chars, backslashes, IP literals, metadata hosts, or path traversal.
function M.validate_url(raw: any, expected_region: string?): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Intercom URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("Intercom URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Intercom URL contains disallowed characters")
    end

    local region: string? = nil
    if expected_region ~= nil then
        local r, r_err = M.validate_region(expected_region)
        if not r then return nil, r_err end
        region = r
    end

    local scheme, authority, tail = split_url(value)
    if not scheme or not authority or tail == nil then
        return nil, invalid("Intercom URL is malformed")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Intercom URL must not embed credentials")
    end

    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path == "" or path:sub(1, 1) ~= "/" then
        return nil, invalid("Intercom URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("Intercom URL path traversal is not permitted")
    end

    if scheme ~= "https" then
        return nil, invalid("Intercom URL must use https://")
    end

    -- Reject IPv6 brackets or malformed port specifications before host lookup.
    if authority:find("[", 1, true) or authority:find("]", 1, true) then
        return nil, invalid("Intercom URL IP literals are not permitted")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("Intercom URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Intercom URL must use HTTPS port 443")
    end

    local host = string.lower(raw_host or authority)
    if M.is_blocked_host(host) then
        return nil, invalid("Intercom URL host is blocked: " .. host)
    end

    local host_region = ALLOWED_HOSTS[host]
    if not host_region then
        return nil, invalid("Intercom URL host is not an allowed Intercom API origin: " .. host)
    end
    if region and host_region ~= region then
        return nil, invalid("Intercom URL host does not match configured region " .. region)
    end

    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_url(region: string?, path: string, query: string?): (string?, error?)
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("Intercom API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Intercom API path contains disallowed characters or traversal")
    end
    local origin, o_err = M.api_origin(region)
    if not origin then return nil, o_err end
    local full = (origin :: string) .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full, region)
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts explicit secrets (length >= 4), Bearer credentials, JWT tokens, and
-- Intercom access token patterns (dG9r:...) without corrupting plain English prose.
function M.redact(text: any, secrets: { string }?): string
    local out = tostring(text or "")
    if type(secrets) == "table" then
        for _, s in ipairs(secrets) do
            if type(s) == "string" and #s >= 4 then
                local esc = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
                out = out:gsub(esc, "[REDACTED]")
            end
        end
    end
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("eyJ[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+", "[REDACTED_JWT]")
    out = out:gsub("dG9r:[A-Za-z0-9_%+/=-]+", "[REDACTED]")
    return out
end

return M

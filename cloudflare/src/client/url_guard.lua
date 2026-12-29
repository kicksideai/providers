-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin allowlist, identifier/bucket/DNS validators,
-- allowlist parsers, path-segment encoding, and API token redaction for the
-- Cloudflare REST API v4 (https://api.cloudflare.com/client/v4).

local endpoints = require("endpoints")

local M = {}

M.API_ORIGIN = "https://api.cloudflare.com"
M.API_BASE = "https://api.cloudflare.com/client/v4"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.cloudflare:endpoints"

local ALLOWED_HOSTS: { [string]: boolean } = {
    ["api.cloudflare.com"] = true,
}

local VALID_DNS_TYPES: { [string]: boolean } = {
    A = true,
    AAAA = true,
    CAA = true,
    CERT = true,
    CNAME = true,
    DNSKEY = true,
    DS = true,
    HTTPS = true,
    LOC = true,
    MX = true,
    NAPTR = true,
    NS = true,
    PTR = true,
    SMIMEA = true,
    SPF = true,
    SRV = true,
    SSHFP = true,
    SVCB = true,
    TLSA = true,
    TXT = true,
    URI = true,
}

local VALID_R2_LOCATIONS: { [string]: boolean } = {
    wnam = true,
    enam = true,
    weur = true,
    eeur = true,
    apac = true,
    oc = true,
}

local VALID_R2_STORAGE_CLASSES: { [string]: string } = {
    standard = "Standard",
    infrequentaccess = "InfrequentAccess",
}

local VALID_R2_JURISDICTIONS: { [string]: boolean } = {
    default = true,
    eu = true,
    fedramp = true,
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

function M.api_base(): string
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw = pcall(ep.get, ENDPOINTS_ENTRY, "api")
        if ok and type(raw) == "string" then
            local cleaned = trim(raw):gsub("/+$", "")
            if cleaned ~= "" then return cleaned end
        end
    end
    return M.API_BASE
end

local function is_metadata_host(host: string): boolean
    local h = host:lower()
    if h == "metadata.google.internal" or h == "metadata.goog" or h == "metadata.azure.internal" or h == "instance-data" then
        return true
    end
    if h == "100.100.100.200" or h:sub(1, 8) == "169.254." then return true end
    if h:sub(1, 1) == "[" and h:sub(-1) == "]" then
        local inner = h:sub(2, -2)
        if inner == "fd00:ec2::254" or inner:sub(1, 5) == "fe80:" or inner:find("169.254.", 1, true)
            or inner:find("100.100.100.200", 1, true) or inner:find("6464:64c8", 1, true)
            or inner:find("a9fe:", 1, true) or inner:sub(1, 10) == "64:ff9b:1:" or inner:sub(1, 14) == "0:0:0:0:0:ffff" then
            return true
        end
    end
    return false
end

local function is_loopback_host(host: string): boolean
    local h = host:lower()
    return h == "127.0.0.1" or h == "localhost" or h == "[::1]"
end

local function parse_authority(authority: string): (string?, number?, error?)
    if authority == "" or authority:find("@", 1, true) then
        return nil, nil, invalid("Cloudflare URL must not embed credentials or have an empty host")
    end
    -- IPv6 literal [addr] or [addr]:port
    if authority:sub(1, 1) == "[" then
        local ipv6, port_str = authority:match("^(%[[^%]]+%]):(%d+)$")
        if ipv6 and port_str then
            local p = tonumber(port_str)
            if not p or p < 1 or p > 65535 then
                return nil, nil, invalid("Cloudflare URL has an invalid port")
            end
            return ipv6:lower(), p, nil
        end
        if authority:match("^%[[^%]]+%]$") then
            return authority:lower(), nil, nil
        end
        return nil, nil, invalid("Cloudflare URL has an invalid IPv6 host or port")
    end
    local raw_host, port_str = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port_str then
        return nil, nil, invalid("Cloudflare URL has an invalid host or port")
    end
    if port_str then
        local p = tonumber(port_str)
        if not p or p < 1 or p > 65535 then
            return nil, nil, invalid("Cloudflare URL has an invalid port")
        end
        return string.lower(raw_host :: string), p, nil
    end
    return string.lower(authority), nil, nil
end

function M.origin_of(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil end
    local s_low = scheme:lower()
    local authority = (rest :: string):match("^([^/%?#]+)")
    if not authority then return nil end
    local host, port = parse_authority(authority)
    if not host then return nil end
    if port then
        if (s_low == "https" and port == 443) or (s_low == "http" and port == 80) then
            return s_low .. "://" .. (host :: string)
        end
        return s_low .. "://" .. (host :: string) .. ":" .. tostring(port)
    end
    return s_low .. "://" .. (host :: string)
end

local function validate_override_base(configured: string): (boolean, error?)
    if configured == "" or #configured > 1024 then
        return false, invalid("Configured Cloudflare endpoint_api is empty or too long")
    end
    if configured:find("[%c%s#\\@]") then
        return false, invalid("Configured Cloudflare endpoint_api contains disallowed characters or credentials")
    end
    local scheme, rest = configured:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then
        return false, invalid("Configured Cloudflare endpoint_api must be a valid URL")
    end
    local s_low = scheme:lower()
    if s_low ~= "https" and s_low ~= "http" then
        return false, invalid("Configured Cloudflare endpoint_api must use https:// (or http:// for loopback test stubs)")
    end
    local authority, tail = (rest :: string):match("^([^/%?]+)(.*)$")
    if not authority or not tail then
        return false, invalid("Configured Cloudflare endpoint_api is missing authority")
    end
    local host, _, a_err = parse_authority(authority)
    if not host then return false, a_err end
    if is_metadata_host(host :: string) then
        return false, invalid("Configured Cloudflare endpoint_api must not target metadata hosts")
    end
    if s_low == "http" and not is_loopback_host(host :: string) then
        return false, invalid("Configured Cloudflare endpoint_api must use https:// for non-loopback hosts")
    end
    local path_part = (tail :: string):match("^([^%?]*)") or ""
    if has_traversal(path_part) then
        return false, invalid("Configured Cloudflare endpoint_api path traversal is not permitted")
    end
    return true, nil
end

-- Validates an outbound Cloudflare URL. By default rejects anything other than
-- HTTPS:443 on api.cloudflare.com under /client/v4 with no userinfo, fragments,
-- control chars, or traversal. When kickside.cloudflare:endpoint_api is explicitly
-- overridden by the host (for example in local/AQA stub tests), validates the
-- override base strictly (rejecting non-HTTP/HTTPS schemes, non-loopback plain
-- HTTP, metadata hosts, userinfo, fragments, and traversal) and allows URLs
-- strictly under that configured base prefix.
function M.validate_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Cloudflare URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("Cloudflare URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Cloudflare URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("Cloudflare URL must not embed credentials")
    end

    local configured = M.api_base()
    if configured ~= M.API_BASE then
        local ok_base, base_err = validate_override_base(configured)
        if not ok_base then return nil, base_err end
        local slash_prefix = configured .. "/"
        local query_prefix = configured .. "?"
        if value == configured or value:sub(1, #slash_prefix) == slash_prefix or value:sub(1, #query_prefix) == query_prefix then
            local rest = value:sub(#configured + 1)
            local path_part = rest:match("^([^%?]*)") or ""
            if has_traversal(path_part) then
                return nil, invalid("Cloudflare URL path traversal is not permitted")
            end
            return value, nil
        end
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Cloudflare URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Cloudflare URL is missing authority")
    end
    local host, port, a_err = parse_authority(authority)
    if not host then return nil, a_err end
    if port and port ~= 443 then
        return nil, invalid("Cloudflare URL must use HTTPS port 443")
    end
    if not ALLOWED_HOSTS[host :: string] then
        return nil, invalid("Cloudflare URL host is not an allowed Cloudflare origin: " .. (host :: string))
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path ~= "/client/v4" and path:sub(1, 11) ~= "/client/v4/" then
        return nil, invalid("Cloudflare URL path must target /client/v4")
    end
    if has_traversal(path) then
        return nil, invalid("Cloudflare URL path traversal is not permitted")
    end
    return "https://" .. (host :: string) .. path .. (query_part or ""), nil
end

function M.build_url(path: string, query: string?): (string?, error?)
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("Cloudflare API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Cloudflare API path contains disallowed characters or traversal")
    end
    local full = M.api_base() .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full)
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Cloudflare account IDs and zone IDs are 32-character hexadecimal identifiers.
function M.validate_hex_id(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw):lower()
    if #v ~= 32 or not v:match("^[0-9a-f]+$") then
        return nil, invalid(label .. " must be a 32-character hexadecimal Cloudflare ID")
    end
    return v, nil
end

function M.validate_account_id(raw: any, label: string?): (string?, error?)
    return M.validate_hex_id(raw, label or "account_id")
end

function M.validate_zone_id(raw: any, label: string?): (string?, error?)
    return M.validate_hex_id(raw, label or "zone_id")
end

-- DNS record IDs (typically 32-char hex; allow strict [A-Za-z0-9_-]{1,64} with no traversal).
function M.validate_record_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "record_id"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 64 then
        return nil, invalid(lbl .. " must be between 1 and 64 characters")
    end
    if not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(lbl .. " contains disallowed characters (allowed: A-Z, a-z, 0-9, _, -)")
    end
    return v, nil
end

-- Cloudflare R2 bucket names: 3..63 chars, lowercase alphanumeric and hyphens,
-- starting and ending with an alphanumeric character.
function M.validate_bucket_name(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("bucket_name must be a string")
    end
    local v = trim(raw)
    if #v < 3 or #v > 63 then
        return nil, invalid("bucket_name must be between 3 and 63 characters")
    end
    if not v:match("^[a-z0-9][a-z0-9%-]*[a-z0-9]$") then
        return nil, invalid("bucket_name must contain only lowercase letters, numbers, and hyphens, and start/end with a letter or number")
    end
    return v, nil
end

function M.validate_dns_record_type(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("DNS record type must be a string")
    end
    local t = trim(raw):upper()
    if not VALID_DNS_TYPES[t] then
        return nil, invalid("Unsupported DNS record type: " .. t)
    end
    return t, nil
end

function M.validate_dns_name(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("DNS record name must be a string")
    end
    local v = trim(raw)
    if v == "@" then
        return "@", nil
    end
    if #v < 1 or #v > 255 or v:find("[%c%s/\\@#%?]") then
        return nil, invalid("DNS record name must be '@' or 1-255 characters without whitespace or control characters")
    end
    return v, nil
end

function M.validate_r2_location_hint(raw: any): (string?, error?)
    if raw == nil or raw == "" then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("location_hint must be a string")
    end
    local v = trim(raw):lower()
    if v == "" then return nil, nil end
    if not VALID_R2_LOCATIONS[v] then
        return nil, invalid("Unsupported R2 location_hint (allowed: wnam, enam, weur, eeur, apac, oc)")
    end
    return v, nil
end

function M.validate_r2_storage_class(raw: any): (string?, error?)
    if raw == nil or raw == "" then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("storage_class must be a string")
    end
    local v = trim(raw):lower()
    if v == "" then return nil, nil end
    local canonical = VALID_R2_STORAGE_CLASSES[v]
    if not canonical then
        return nil, invalid("Unsupported R2 storage_class (allowed: Standard, InfrequentAccess)")
    end
    return canonical, nil
end

function M.validate_r2_jurisdiction(raw: any): (string?, error?)
    if raw == nil or raw == "" then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("jurisdiction must be a string")
    end
    local v = trim(raw):lower()
    if v == "" then return nil, nil end
    if not VALID_R2_JURISDICTIONS[v] then
        return nil, invalid("Unsupported R2 jurisdiction (allowed: default, eu, fedramp)")
    end
    return v, nil
end

local function split_allowlist_tokens(raw: any): ({ string }?, error?)
    if raw == nil or raw == "" then
        return {}, nil
    end
    local out: { string } = {}
    if type(raw) == "string" then
        for token in (raw :: string):gmatch("[^,;\r\n]+") do
            local cleaned = trim(token)
            if cleaned ~= "" then
                out[#out + 1] = cleaned
            end
        end
        return out, nil
    elseif type(raw) == "table" then
        for _, item in ipairs(raw :: { any }) do
            if type(item) ~= "string" then
                return nil, invalid("Allowlist entries must be strings")
            end
            local cleaned = trim(item)
            if cleaned ~= "" then
                out[#out + 1] = cleaned
            end
        end
        return out, nil
    end
    return nil, invalid("Allowlist must be a comma-separated string or array of strings")
end

function M.parse_zone_allowlist(raw: any): (any?, error?)
    local tokens, err = split_allowlist_tokens(raw)
    if not tokens then return nil, err end
    local ids: { [string]: boolean } = {}
    local names: { [string]: boolean } = {}
    local count = 0
    local has_names = false
    for _, tok in ipairs(tokens :: { string }) do
        local lowered = tok:lower()
        if lowered:find("[%c%s/\\@#%?]") or lowered:find("..", 1, true) then
            return nil, invalid("Invalid entry in zone_allowlist: " .. tok)
        end
        if #lowered == 32 and lowered:match("^[0-9a-f]+$") then
            if not ids[lowered] then
                ids[lowered] = true
                count = count + 1
            end
        else
            if #lowered > 253 or not lowered:match("^[a-z0-9][a-z0-9%.%-]*[a-z0-9]$") or not lowered:find(".", 1, true) then
                return nil, invalid("zone_allowlist entries must be 32-hex zone IDs or valid domain names: " .. tok)
            end
            if not names[lowered] then
                names[lowered] = true
                has_names = true
                count = count + 1
            end
        end
    end
    return { ids = ids, names = names, has_names = has_names, count = count }, nil
end

function M.parse_bucket_allowlist(raw: any): (any?, error?)
    local tokens, err = split_allowlist_tokens(raw)
    if not tokens then return nil, err end
    local set: { [string]: boolean } = {}
    local count = 0
    for _, tok in ipairs(tokens :: { string }) do
        local name, b_err = M.validate_bucket_name(tok:lower())
        if not name then
            return nil, invalid("Invalid bucket in bucket_allowlist (" .. tok .. "): " .. tostring(b_err))
        end
        if not set[name :: string] then
            set[name :: string] = true
            count = count + 1
        end
    end
    return { set = set, count = count }, nil
end

-- Defensively redacts the caller's exact API token and any Bearer / Cloudflare
-- auth header credentials before returning errors or details.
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
    out = out:gsub("[Xx]%-[Aa][Uu][Tt][Hh]%-[Kk][Ee][Yy]%s*[:=]%s*[^%s\"';,%)%]}]+", "X-Auth-Key: [REDACTED]")
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*[:=]%s*[^%s\"';,%)%]}]+", "Authorization: [REDACTED]")
    return out
end

return M

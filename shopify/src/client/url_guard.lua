-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict shop_domain validation, HTTPS:443 *.myshopify.com/admin/api/* origin guard,
-- metadata/octal-IP/trailing-dot/SSRF rejection, numeric Shopify ID / idempotency_key
-- validation, and secret / X-Shopify-Access-Token redaction.

local endpoints = require("endpoints")

local M = {}

M.DEFAULT_ENDPOINT_SENTINEL = "https://myshopify.com"
M.DEFAULT_API_VERSION = "2026-10"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.shopify:endpoints"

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
    if path:find("\\", 1, true) or path:find("//", 1, true) then
        return true
    end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then return true end
    end
    return false
end

local function has_octal_ipv4(host: string): boolean
    if not host:match("^[0-9%.]+$") then return false end
    for oct in host:gmatch("[^%.]+") do
        if #oct > 1 and oct:sub(1, 1) == "0" then
            return true
        end
    end
    return false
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
        return nil, nil, invalid("Shopify URL must not embed credentials or have an empty host")
    end
    if authority:sub(1, 1) == "[" then
        local ipv6, port_str = authority:match("^(%[[^%]]+%]):(%d+)$")
        if ipv6 and port_str then
            local p = tonumber(port_str)
            if not p or p < 1 or p > 65535 then
                return nil, nil, invalid("Shopify URL has an invalid port")
            end
            return ipv6:lower(), p, nil
        end
        if authority:match("^%[[^%]]+%]$") then
            return authority:lower(), nil, nil
        end
        return nil, nil, invalid("Shopify URL has an invalid IPv6 host or port")
    end
    local raw_host, port_str = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port_str then
        return nil, nil, invalid("Shopify URL has an invalid host or port")
    end
    local host = string.lower(raw_host or authority)
    if host:sub(-1) == "." then
        return nil, nil, invalid("Shopify URL host must not have a trailing dot")
    end
    if has_octal_ipv4(host) then
        return nil, nil, invalid("Shopify URL host must not use octal IPv4 notation")
    end
    if port_str then
        local p = tonumber(port_str)
        if not p or p < 1 or p > 65535 then
            return nil, nil, invalid("Shopify URL has an invalid port")
        end
        return host, p, nil
    end
    return host, nil, nil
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

-- Returns an explicit host-configured mock endpoint override when kickside.shopify:endpoint_api
-- has been overridden away from the default sentinel https://myshopify.com.
-- Falls back to default only when the entry is absent/unreadable (NOT_FOUND / PERMISSION_DENIED);
-- propagates explicit INVALID / configuration errors so misconfigured overrides fail closed.
function M.endpoint_override(): (string?, error?)
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw, get_err = pcall(ep.get, ENDPOINTS_ENTRY, "api")
        if not ok then
            if type(raw) == "userdata" or type(raw) == "table" then
                if errors.is(raw :: any, errors.NOT_FOUND) or errors.is(raw :: any, errors.PERMISSION_DENIED) then
                    return nil, nil
                end
            end
            local msg = tostring(raw)
            local low = msg:lower()
            if low:find("not found", 1, true) or low:find("permission", 1, true) then
                return nil, nil
            end
            return nil, invalid("Invalid Shopify endpoint_api configuration: " .. msg)
        end
        if get_err ~= nil then
            if errors.is(get_err, errors.NOT_FOUND) or errors.is(get_err, errors.PERMISSION_DENIED) then
                return nil, nil
            end
            return nil, invalid("Invalid Shopify endpoint_api configuration: " .. tostring(get_err))
        end
        if raw == nil then
            return nil, nil
        end
        if type(raw) ~= "string" then
            return nil, invalid("Configured Shopify endpoint_api must be a string")
        end
        local cleaned = trim(raw):gsub("/+$", "")
        if cleaned ~= "" and cleaned:lower() ~= M.DEFAULT_ENDPOINT_SENTINEL then
            return cleaned, nil
        end
    end
    return nil, nil
end

local function validate_override_base(configured: string): (boolean, error?)
    if configured == "" or #configured > 1024 then
        return false, invalid("Configured Shopify endpoint_api is empty or too long")
    end
    if configured:find("[%c%s#\\@]") then
        return false, invalid("Configured Shopify endpoint_api contains disallowed characters or credentials")
    end
    local scheme, rest = configured:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then
        return false, invalid("Configured Shopify endpoint_api must be a valid URL")
    end
    local s_low = scheme:lower()
    if s_low ~= "https" and s_low ~= "http" then
        return false, invalid("Configured Shopify endpoint_api must use https:// (or http:// for loopback test stubs)")
    end
    local authority, tail = (rest :: string):match("^([^/%?]+)(.*)$")
    if not authority or not tail then
        return false, invalid("Configured Shopify endpoint_api is missing authority")
    end
    local host, _, a_err = parse_authority(authority)
    if not host then return false, a_err end
    if is_metadata_host(host :: string) then
        return false, invalid("Configured Shopify endpoint_api must not target metadata hosts")
    end
    if s_low == "http" and not is_loopback_host(host :: string) then
        return false, invalid("Configured Shopify endpoint_api must use https:// for non-loopback hosts")
    end
    local path_part = (tail :: string):match("^([^%?]*)") or ""
    if has_traversal(path_part) then
        return false, invalid("Configured Shopify endpoint_api path traversal is not permitted")
    end
    return true, nil
end

-- Strictly validates a carrier tracking_url: only https:// or http:// with valid host,
-- no control chars, whitespace, backslashes, userinfo, or metadata hosts.
function M.validate_tracking_url(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("tracking_url must be a string")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 1024 then
        return nil, invalid("tracking_url must be at most 1024 characters")
    end
    if v:find("[%c%s\\@]") then
        return nil, invalid("tracking_url contains disallowed whitespace, control characters, backslash, or userinfo")
    end
    local scheme, rest = v:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then
        return nil, invalid("tracking_url must use https:// or http:// with a valid host")
    end
    local s_low = scheme:lower()
    if s_low ~= "https" and s_low ~= "http" then
        return nil, invalid("tracking_url scheme must be https or http")
    end
    local authority = (rest :: string):match("^([^/%?#]+)")
    if not authority then
        return nil, invalid("tracking_url is missing host authority")
    end
    local host, _, a_err = parse_authority(authority)
    if not host then
        return nil, invalid("tracking_url host is invalid: " .. tostring(a_err))
    end
    if is_metadata_host(host :: string) then
        return nil, invalid("tracking_url must not target metadata hosts")
    end
    return v, nil
end

-- Strictly validates shop_domain against ^[a-z0-9][a-z0-9-]*\.myshopify\.com$
-- with DNS label bounds (1..63 chars, no trailing hyphen, no trailing dot).
function M.validate_shop_domain(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("shop_domain must be a string")
    end
    local v = trim(raw)
    if #v == 0 or #v > 253 then
        return nil, invalid("shop_domain is required (e.g. your-store.myshopify.com)")
    end
    if not v:match("^[a-z0-9][a-z0-9%-]*%.myshopify%.com$") then
        return nil, invalid("shop_domain must strictly match ^[a-z0-9][a-z0-9-]*\\.myshopify\\.com$")
    end
    local label = v:sub(1, #v - #".myshopify.com")
    if #label < 1 or #label > 63 or label:sub(-1) == "-" then
        return nil, invalid("shop_domain subdomain label must be 1-63 characters and must not end with a hyphen")
    end
    return v, nil
end

function M.validate_api_version(raw: any): (string?, error?)
    if raw == nil then return M.DEFAULT_API_VERSION, nil end
    if type(raw) ~= "string" then
        return nil, invalid("api_version must be a string in YYYY-MM format")
    end
    local v = trim(raw)
    if v == "" then return M.DEFAULT_API_VERSION, nil end
    local y_str, m_str = v:match("^(%d%d%d%d)%-(%d%d)$")
    if not y_str or not m_str then
        return nil, invalid("api_version must match YYYY-MM (e.g. 2026-10)")
    end
    local y = tonumber(y_str) or 0
    local m = tonumber(m_str) or 0
    if y < 2020 or y > 2099 or m < 1 or m > 12 then
        return nil, invalid("api_version is out of valid range (YYYY-MM)")
    end
    return v, nil
end

local function is_valid_admin_api_path(path: string): boolean
    local ver, rest = path:match("^/admin/api/(%d%d%d%d%-%d%d)(/.+)$")
    if not ver or not rest then return false end
    local ok_ver = M.validate_api_version(ver)
    return ok_ver ~= nil
end

-- Validates outbound Shopify Admin API URLs.
-- In production strictly pins to https://<shop>.myshopify.com/admin/api/<YYYY-MM>/...
-- on port 443 with zero userinfo, fragments, backslashes, trailing-dot hosts,
-- octal IPs, metadata hosts, control chars, or path traversal.
-- When endpoint_api is overridden for mock HTTP testing, strictly validates the
-- override base and requires URLs under <override>/admin/api/<YYYY-MM>/...
function M.validate_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Shopify URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("Shopify URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Shopify URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("Shopify URL must not embed credentials")
    end

    local override, ov_err = M.endpoint_override()
    if ov_err then return nil, ov_err end
    if override then
        local ok_base, base_err = validate_override_base(override)
        if not ok_base then return nil, base_err end
        local prefix = override .. "/"
        if value:sub(1, #prefix) == prefix then
            local rest = value:sub(#override + 1)
            local path_part = rest:match("^([^%?]*)") or ""
            if has_traversal(path_part) then
                return nil, invalid("Shopify URL path traversal is not permitted")
            end
            if not is_valid_admin_api_path(path_part) then
                return nil, invalid("Shopify URL path must target /admin/api/<YYYY-MM>/...")
            end
            return value, nil
        end
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Shopify URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Shopify URL is missing authority")
    end
    local host, port, a_err = parse_authority(authority)
    if not host then return nil, a_err end
    if is_metadata_host(host :: string) then
        return nil, invalid("Shopify URL must not target metadata hosts")
    end
    if port and port ~= 443 then
        return nil, invalid("Shopify URL must use HTTPS port 443")
    end
    local valid_host, h_err = M.validate_shop_domain(host)
    if not valid_host then
        return nil, invalid("Shopify URL host is not an allowed *.myshopify.com origin: " .. tostring(h_err or host))
    end

    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if has_traversal(path) then
        return nil, invalid("Shopify URL path traversal is not permitted")
    end
    if not is_valid_admin_api_path(path) then
        return nil, invalid("Shopify URL path must target /admin/api/<YYYY-MM>/...")
    end
    return "https://" .. (valid_host :: string) .. path .. (query_part or ""), nil
end

function M.build_admin_url(shop_domain: string, api_version: string, path: string, query: string?): (string?, error?)
    local valid_domain, d_err = M.validate_shop_domain(shop_domain)
    if not valid_domain then return nil, d_err end
    local valid_version, v_err = M.validate_api_version(api_version)
    if not valid_version then return nil, v_err end
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("Shopify API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Shopify API path contains disallowed characters or traversal")
    end
    local override, ov_err = M.endpoint_override()
    if ov_err then return nil, ov_err end
    local origin = override or ("https://" .. (valid_domain :: string))
    local full = origin .. "/admin/api/" .. (valid_version :: string) .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full)
end

-- Strict Shopify numeric resource ID validation: ^[1-9][0-9]{0,23}$
-- Preserves exact 64-bit lua.LInteger values decoded by json.decode without
-- float64 truncation while rejecting non-exact floats and scientific notation.
function M.validate_numeric_id(raw: any, label: string): (string?, error?)
    local v = ""
    if type(raw) == "number" then
        if raw ~= raw or raw == math.huge or raw == -math.huge or raw <= 0 or raw % 1 ~= 0 then
            return nil, invalid(label .. " must be a positive integer ID")
        end
        local s = tostring(raw)
        if s:match("^[1-9]%d*$") then
            v = s
        elseif raw <= 9007199254740991 then
            v = string.format("%.0f", raw)
        else
            return nil, invalid(label .. " exceeds float64 exact integer range; pass 64-bit Shopify IDs as decimal strings")
        end
    elseif type(raw) == "string" then
        v = trim(raw)
    else
        return nil, invalid(label .. " must be a positive numeric ID")
    end
    if #v < 1 or #v > 24 or not v:match("^[1-9]%d*$") then
        return nil, invalid(label .. " must be a positive numeric Shopify ID")
    end
    return v, nil
end

function M.validate_id_list(raw: any, label: string, max_items: number?): (string?, error?)
    local limit = max_items or 50
    local out: { string } = {}
    if type(raw) == "table" then
        for _, item in ipairs(raw :: { any }) do
            local id, err = M.validate_numeric_id(item, label)
            if not id then return nil, err end
            out[#out + 1] = id :: string
            if #out > limit then
                return nil, invalid(label .. " cannot exceed " .. tostring(limit) .. " items")
            end
        end
    elseif type(raw) == "string" then
        for part in raw:gmatch("[^,]+") do
            local id, err = M.validate_numeric_id(part, label)
            if not id then return nil, err end
            out[#out + 1] = id :: string
            if #out > limit then
                return nil, invalid(label .. " cannot exceed " .. tostring(limit) .. " items")
            end
        end
    elseif type(raw) == "number" then
        local id, err = M.validate_numeric_id(raw, label)
        if not id then return nil, err end
        out[1] = id :: string
    else
        return nil, invalid(label .. " must be an array or comma-separated list of numeric IDs")
    end
    if #out == 0 then
        return nil, invalid(label .. " must contain at least one numeric ID")
    end
    return table.concat(out, ","), nil
end

function M.validate_page_info(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("page_info must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 512 or not v:match("^[A-Za-z0-9_%-%+=/]+$") then
        return nil, invalid("page_info contains disallowed characters")
    end
    return v, nil
end

function M.validate_idempotency_key(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("idempotency_key is required")
    end
    local v = trim(raw)
    if #v < 8 or #v > 255 or v:find("[%c%s]") then
        return nil, invalid("idempotency_key must be 8-255 printable non-whitespace characters")
    end
    return v, nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts exact secret strings, X-Shopify-Access-Token headers, Shopify token
-- prefixes (shpat_*, shpca_*, shpss_*, shppa_*), and Bearer credentials.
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
    out = out:gsub("[Xx]%-[Ss]hopify%-[Aa]ccess%-[Tt]oken%s*[:=]%s*[^%s\"';,%)%]}]+", "X-Shopify-Access-Token: [REDACTED]")
    out = out:gsub("shp[a-z][a-z]_[A-Za-z0-9_%-]+", "[REDACTED]")
    out = out:gsub("[Bb]earer%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    return out
end

return M

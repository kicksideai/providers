-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 SSRF guard, S3 bucket/key validation, and credential
-- redaction for kickside/s3.

local registry = require("registry")

local ENDPOINTS_ENTRY = "kickside.s3:endpoints"

local M = {}

-- Optional test seam for unit tests without registry mutation.
M._endpoint_override = nil :: string?

type ParsedEndpoint = {
    scheme: string,
    host: string,
    origin: string,
    path: string,
    full: string,
    is_override: boolean,
}

type ObjectTarget = {
    url: string,
    origin: string,
    host: string,
    canonical_uri: string,
    scheme: string,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function strip_trailing_slash(url: string): string
    return (url:gsub("/+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

function M.configured_endpoint_override(): string?
    if type(M._endpoint_override) == "string" and trim(M._endpoint_override) ~= "" then
        return strip_trailing_slash(trim(M._endpoint_override))
    end
    local ok, entry = pcall(registry.get, ENDPOINTS_ENTRY)
    if ok and type(entry) == "table" then
        local raw = entry :: { data: { endpoints: { override: string? }? }?, endpoints: { override: string? }? }
        local eps = (type(raw.data) == "table" and raw.data.endpoints) or raw.endpoints
        if type(eps) == "table" then
            local ov = trim(eps.override)
            if ov ~= "" then
                return strip_trailing_slash(ov)
            end
        end
    end
    return nil
end

local function parse_ipv4(host: string): (integer?, integer?, integer?, integer?)
    local a, b, c, d = host:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return nil, nil, nil, nil end
    -- Reject leading zeros in any octet (e.g. 0177.0.0.1 octal loopback notation).
    if (#a > 1 and a:sub(1, 1) == "0")
        or (#b > 1 and b:sub(1, 1) == "0")
        or (#c > 1 and c:sub(1, 1) == "0")
        or (#d > 1 and d:sub(1, 1) == "0") then
        return nil, nil, nil, nil
    end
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
    if a == 169 and b == 254 then return true end                  -- 169.254.0.0/16 (link-local & cloud metadata)
    if a == 172 and b >= 16 and b <= 31 then return true end       -- 172.16.0.0/12
    if a == 192 and b == 168 then return true end                  -- 192.168.0.0/16
    if a == 192 and b == 0 then return true end                    -- 192.0.0.0/24
    if a == 198 and (b == 18 or b == 19) then return true end      -- 198.18.0.0/15
    if a >= 224 then return true end                               -- multicast & reserved
    return false
end

function M.check_public_host(raw_host: string): (string?, error?)
    local host = raw_host:lower()
    if host == "" or #host > 253 then
        return nil, invalid("S3 endpoint host is missing or too long")
    end
    if host:sub(1, 1) == "[" or host:find(":", 1, true) then
        return nil, invalid("IPv6 literal hosts are not permitted for S3 endpoints")
    end
    if host == "localhost"
        or host:sub(-10) == ".localhost"
        or host:sub(-6) == ".local"
        or host:sub(-9) == ".internal"
        or host:sub(-5) == ".arpa"
        or host == "metadata.google.internal" then
        return nil, invalid("Private or local S3 host is not permitted: " .. host)
    end
    if not host:find(".", 1, true) then
        return nil, invalid("Single-label hostnames are not permitted for S3 endpoints")
    end
    if not host:match("^[a-z0-9][a-z0-9%.%-]*$")
        or host:find("..", 1, true)
        or host:match("[%.%-]$")
        or host:find(".-", 1, true)
        or host:find("-.", 1, true) then
        return nil, invalid("Invalid S3 endpoint hostname")
    end
    local a, b, c, d = parse_ipv4(host)
    if a and b and c and d then
        if is_blocked_ipv4(a, b) then
            return nil, invalid("Private, loopback, or metadata IP addresses are not permitted")
        end
        return host, nil
    end
    if is_obfuscated_ip(host) then
        return nil, invalid("Numeric or obfuscated IP host literals are not permitted")
    end
    return host, nil
end

function M.has_traversal(path: string): boolean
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

local function matches_override(value: string, override: string, allow_query: boolean): boolean
    local normalized = allow_query and value or strip_trailing_slash(value)
    if normalized == override then return true end
    if normalized:sub(1, #override + 1) == override .. "/" then return true end
    if allow_query and normalized:sub(1, #override + 1) == override .. "?" then return true end
    return false
end

-- Parses and validates an S3 URL. When allow_query is false, enforces endpoint_url
-- rules (no query string, trailing slashes stripped). Enforces https:// on port 443
-- and public hosts unless the host-configured kickside.s3:endpoint_override matches.
function M.parse_url(raw: any, allow_query: boolean?): ({
    scheme: string,
    host: string,
    origin: string,
    path: string,
    query: string?,
    full: string,
    is_override: boolean,
}?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("S3 URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("S3 URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("S3 URL contains disallowed characters or fragment")
    end

    local aq = allow_query == true
    local override = M.configured_endpoint_override()
    if override ~= nil and matches_override(value, override, aq) then
        local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
        if not scheme or (scheme:lower() ~= "http" and scheme:lower() ~= "https") or not rest then
            return nil, invalid("S3 override URL must use http:// or https://")
        end
        local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
        if not authority or not tail then
            return nil, invalid("S3 URL is missing authority")
        end
        if authority:find("@", 1, true) then
            return nil, invalid("S3 URL must not embed credentials")
        end
        local path: string = tail :: string
        local query: string? = nil
        local qpos = path:find("?", 1, true)
        if qpos then
            if not aq then
                return nil, invalid("S3 endpoint_url must not include a query string")
            end
            query = path:sub(qpos + 1)
            path = path:sub(1, qpos - 1)
        end
        if path ~= "" and path:sub(1, 1) ~= "/" then
            return nil, invalid("S3 URL path must start with /")
        end
        if M.has_traversal(path) then
            return nil, invalid("S3 URL path traversal is not permitted")
        end
        if not aq then
            path = strip_trailing_slash(path)
        end
        local origin = scheme:lower() .. "://" .. authority:lower()
        local full = origin .. path .. (query and ("?" .. query) or "")
        return {
            scheme = scheme:lower(),
            host = authority:lower(),
            origin = origin,
            path = path,
            query = query,
            full = full,
            is_override = true,
        }, nil
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("S3 URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("S3 URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("S3 URL must not embed credentials")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("S3 URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("S3 URL must use HTTPS port 443")
    end
    local host, host_err = M.check_public_host(raw_host or authority)
    if not host then return nil, host_err end

    local path: string = tail :: string
    local query: string? = nil
    local qpos = path:find("?", 1, true)
    if qpos then
        if not aq then
            return nil, invalid("S3 endpoint_url must not include a query string")
        end
        query = path:sub(qpos + 1)
        path = path:sub(1, qpos - 1)
    end
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("S3 URL path must start with /")
    end
    if M.has_traversal(path) then
        return nil, invalid("S3 URL path traversal is not permitted")
    end
    if not aq then
        path = strip_trailing_slash(path)
    end
    local origin = "https://" .. (host :: string)
    local full = origin .. path .. (query and ("?" .. query) or "")
    return {
        scheme = "https",
        host = host :: string,
        origin = origin,
        path = path,
        query = query,
        full = full,
        is_override = false,
    }, nil
end

function M.parse_endpoint_url(raw: any): (ParsedEndpoint?, error?)
    local override = M.configured_endpoint_override()
    local target = raw
    if override ~= nil then
        -- When an explicit host endpoint_override is configured (CI/mock tests),
        -- allow routing requests through it if the connection specifies it or as override.
        if type(raw) == "string" and trim(raw) == "" then
            target = override
        end
    end
    local parsed, err = M.parse_url(target, false)
    if not parsed then return nil, err end
    return {
        scheme = parsed.scheme,
        host = parsed.host,
        origin = parsed.origin,
        path = parsed.path,
        full = parsed.full,
        is_override = parsed.is_override,
    }, nil
end

-- Validates an S3 bucket name (3-63 chars, lowercase DNS-safe, no IP literals).
function M.validate_bucket(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("S3 bucket name must be a string")
    end
    local b = trim(raw)
    if #b < 3 or #b > 63 then
        return nil, invalid("S3 bucket name must be between 3 and 63 characters")
    end
    if not b:match("^[a-z0-9][a-z0-9%.%-]+[a-z0-9]$") then
        return nil, invalid("S3 bucket name contains disallowed characters (use lowercase letters, digits, hyphens, or dots)")
    end
    if b:find("..", 1, true) or b:find(".-", 1, true) or b:find("-.", 1, true) then
        return nil, invalid("S3 bucket name contains invalid adjacent punctuation")
    end
    local a = parse_ipv4(b)
    if a ~= nil then
        return nil, invalid("S3 bucket name must not be formatted as an IP address")
    end
    return b, nil
end

-- Validates an S3 object key: non-empty, <= 1024 bytes, no leading slash, no
-- control chars, no fragments/backslashes, and no path traversal segments.
function M.validate_key(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("S3 object key must be a string")
    end
    if raw == "" or #raw > 1024 then
        return nil, invalid("S3 object key must be between 1 and 1024 bytes")
    end
    if raw:sub(1, 1) == "/" then
        return nil, invalid("S3 object key must not start with /")
    end
    if raw:find("[%c#\\]") then
        return nil, invalid("S3 object key contains disallowed characters")
    end
    if M.has_traversal(raw) then
        return nil, invalid("S3 object key path traversal is not permitted")
    end
    return raw, nil
end

-- Validates an optional S3 key prefix (may be empty/nil).
function M.validate_prefix(raw: any): (string?, error?)
    if raw == nil then return "", nil end
    if type(raw) ~= "string" then
        return nil, invalid("S3 prefix must be a string")
    end
    if raw == "" then return "", nil end
    if #raw > 512 then
        return nil, invalid("S3 prefix must be at most 512 bytes")
    end
    if raw:sub(1, 1) == "/" then
        return nil, invalid("S3 prefix must not start with /")
    end
    if raw:find("[%c#\\]") then
        return nil, invalid("S3 prefix contains disallowed characters")
    end
    if M.has_traversal(raw) then
        return nil, invalid("S3 prefix path traversal is not permitted")
    end
    return raw, nil
end

function M.validate_region(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("S3 region must be a string")
    end
    local r = trim(raw)
    if #r < 1 or #r > 64 or not r:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid("S3 region must contain only letters, digits, hyphens, or underscores")
    end
    return r, nil
end

function M.encode_uri_component(s: string): string
    return (s:gsub("[^A-Za-z0-9%-_.~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

function M.encode_uri_path(path: string): string
    local segments: { string } = {}
    local idx = 1
    local len = #path
    while true do
        local slash = path:find("/", idx, true)
        if not slash then
            segments[#segments + 1] = M.encode_uri_component(path:sub(idx))
            break
        end
        segments[#segments + 1] = M.encode_uri_component(path:sub(idx, slash - 1))
        idx = slash + 1
        if idx > len then
            segments[#segments + 1] = ""
            break
        end
    end
    return table.concat(segments, "/")
end

-- Builds the target URL, host, and canonical URI for bucket/object operations,
-- supporting both path-style (default, required for R2/MinIO) and virtual-hosted-style.
function M.build_target(endpoint: ParsedEndpoint, bucket: string?, key: string?, path_style: boolean): (ObjectTarget?, error?)
    if not bucket or bucket == "" then
        local canonical_uri = endpoint.path ~= "" and endpoint.path or "/"
        return {
            url = endpoint.origin .. canonical_uri,
            origin = endpoint.origin,
            host = endpoint.host,
            canonical_uri = canonical_uri,
            scheme = endpoint.scheme,
        }, nil
    end

    local safe_bucket, b_err = M.validate_bucket(bucket)
    if not safe_bucket then return nil, b_err end

    local encoded_key = ""
    if key ~= nil and key ~= "" then
        local safe_key, k_err = M.validate_key(key)
        if not safe_key then return nil, k_err end
        encoded_key = M.encode_uri_path(safe_key :: string)
    end

    if path_style or endpoint.is_override then
        local uri = endpoint.path .. "/" .. (safe_bucket :: string)
        if encoded_key ~= "" then
            uri = uri .. "/" .. encoded_key
        end
        return {
            url = endpoint.origin .. uri,
            origin = endpoint.origin,
            host = endpoint.host,
            canonical_uri = uri,
            scheme = endpoint.scheme,
        }, nil
    end

    local vhost = (safe_bucket :: string) .. "." .. endpoint.host
    local checked_host, h_err = M.check_public_host(vhost)
    if not checked_host then return nil, h_err end
    local uri = endpoint.path .. "/" .. encoded_key
    local origin = endpoint.scheme .. "://" .. (checked_host :: string)
    return {
        url = origin .. uri,
        origin = origin,
        host = checked_host :: string,
        canonical_uri = uri,
        scheme = endpoint.scheme,
    }, nil
end

-- Defensively redacts exact connection secrets, SigV4 signatures, credentials,
-- and AWS access key patterns from errors and logs.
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
    out = out:gsub("AWS4%-HMAC%-SHA256[^,\r\n]*Signature=[0-9a-fA-F]+", "AWS4-HMAC-SHA256 [REDACTED]")
    out = out:gsub("Signature=[0-9a-fA-F]+", "Signature=[REDACTED]")
    out = out:gsub("X%-Amz%-Signature=[0-9a-fA-F]+", "X-Amz-Signature=[REDACTED]")
    out = out:gsub("X%-Amz%-Security%-Token=[^&%s\"']+", "X-Amz-Security-Token=[REDACTED]")
    out = out:gsub("X%-Amz%-Credential=[^&%s\"']+", "X-Amz-Credential=[REDACTED]")
    out = out:gsub("Bearer%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("AKIA[A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9]", "[REDACTED]")
    out = out:gsub("ASIA[A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9]", "[REDACTED]")
    return out
end

return M

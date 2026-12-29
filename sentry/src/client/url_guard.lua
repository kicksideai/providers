-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin allowlist (sentry.io and *.sentry.io), cloud metadata
-- host/IP blocking (including AWS/GCP/Azure and Alibaba CGNAT 100.100.100.200,
-- mapped IPv6 hex/dotted forms, trailing-dot DNS, and non-canonical IPv4),
-- slug/ID/version validators, token redaction, and 5xx body redaction.

local endpoints = require("endpoints")

local M = {}

M.DEFAULT_ORIGIN = "https://sentry.io"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.sentry:endpoints"

local METADATA_EXACT_HOSTS: { [string]: boolean } = {
    ["169.254.169.254"] = true,
    ["100.100.100.200"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.azure.internal"] = true,
    ["metadata.goog"] = true,
    ["instance-data"] = true,
    ["fd00:ec2::254"] = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function has_traversal(path: string, allow_encoded_slash: boolean?): boolean
    local lowered = path:lower()
    if lowered:find("%2e", 1, true) or lowered:find("%5c", 1, true) or lowered:find("%00", 1, true) then
        return true
    end
    if allow_encoded_slash ~= true and lowered:find("%2f", 1, true) then
        return true
    end
    if allow_encoded_slash == true and (lowered:find("%2f%2f", 1, true) or lowered:find("/%2f", 1, true) or lowered:find("%2f/", 1, true)) then
        return true
    end
    if path:find("\\", 1, true) or path:find("//", 1, true) then return true end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then return true end
        if allow_encoded_slash == true and seg:find("..", 1, true) then return true end
    end
    return false
end

local function valid_dns_label(label: string): boolean
    if #label < 1 or #label > 63 then return false end
    if label:sub(1, 1) == "-" or label:sub(-1) == "-" then return false end
    return label:match("^[a-z0-9%-]+$") ~= nil
end

local function extract_host_from_authority(authority: string): string
    local lowered = string.lower(authority)
    if lowered:sub(1, 1) == "[" then
        local bracketed = lowered:match("^(%[[^%]]+%])")
        return bracketed or lowered
    end
    local h = lowered:match("^([^:]+)")
    return h or lowered
end

-- Rejects non-canonical numeric IPv4 encodings (integer 2130706433 / 2852039166,
-- hex 0x7f000001 / 0xa9fea9fe, shorthand 127.1, octal leading-zero octets 0177.0.0.1).
local function is_non_canonical_numeric_ipv4(bare: string): boolean
    if bare:match("^%d+$") or bare:match("^0x[0-9a-f]+$") then
        return true
    end
    if bare:find("%.") and bare:match("^[0-9a-fx%.]+$") then
        local parts: { string } = {}
        local all_numeric_tokens = true
        for seg in bare:gmatch("[^%.]+") do
            parts[#parts + 1] = seg
            if not (seg:match("^%d+$") or seg:match("^0x[0-9a-f]+$")) then
                all_numeric_tokens = false
                break
            end
        end
        if all_numeric_tokens then
            if #parts ~= 4 then return true end
            for _, seg in ipairs(parts) do
                if seg:sub(1, 2) == "0x" then return true end
                if #seg > 1 and seg:sub(1, 1) == "0" then return true end
                local n = tonumber(seg)
                if not n or n > 255 then return true end
            end
        end
    end
    return false
end

-- Parses a canonical 4-octet decimal IPv4 literal into 4 numbers (0..255), or nil.
local function parse_canonical_ipv4(s: string): (number?, number?, number?, number?)
    local a_s, b_s, c_s, d_s = s:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a_s then return nil, nil, nil, nil end
    for _, seg in ipairs({ a_s, b_s, c_s, d_s }) do
        if #seg > 1 and seg:sub(1, 1) == "0" then return nil, nil, nil, nil end
    end
    local a, b, c, d = tonumber(a_s), tonumber(b_s), tonumber(c_s), tonumber(d_s)
    if not a or not b or not c or not d then return nil, nil, nil, nil end
    if a > 255 or b > 255 or c > 255 or d > 255 then return nil, nil, nil, nil end
    return a, b, c, d
end

local function parse_ipv6_side(side: string, allow_ipv4_tail: boolean): { number }?
    if side == "" then return {} end
    if side:sub(1, 1) == ":" or side:sub(-1) == ":" or side:find("::", 1, true) then
        return nil
    end
    local tokens: { string } = {}
    for tok in side:gmatch("[^:]+") do
        tokens[#tokens + 1] = tok
    end
    local out: { number } = {}
    for i, tok in ipairs(tokens) do
        if tok:find(".", 1, true) then
            if not allow_ipv4_tail or i ~= #tokens then return nil end
            local a, b, c, d = parse_canonical_ipv4(tok)
            if not a then return nil end
            out[#out + 1] = (a :: number) * 256 + (b :: number)
            out[#out + 1] = (c :: number) * 256 + (d :: number)
        else
            if #tok < 1 or #tok > 4 or not tok:match("^[0-9a-f]+$") then return nil end
            local v = tonumber(tok, 16)
            if not v or v < 0 or v > 65535 then return nil end
            out[#out + 1] = v
        end
    end
    return out
end

-- Canonical RFC 4291 IPv6 parser: expands "::" and optional dotted-quad IPv4 tail
-- into 8 x 16-bit hextets (0..65535), returning nil for any malformed syntax.
local function parse_ipv6_hextets(bare: string): { number }?
    if not bare:find(":", 1, true) then return nil end
    if not bare:match("^[0-9a-f:%.]+$") then return nil end
    local dc_pos = bare:find("::", 1, true)
    if dc_pos then
        -- Only a single "::" compression is valid in RFC 4291
        if bare:find("::", dc_pos + 1, true) then return nil end
        local left_str = bare:sub(1, dc_pos - 1)
        local right_str = bare:sub(dc_pos + 2)
        local left = parse_ipv6_side(left_str, false)
        local right = parse_ipv6_side(right_str, true)
        if not left or not right then return nil end
        local zeros = 8 - #left - #right
        if zeros < 1 then return nil end
        local out: { number } = {}
        for _, v in ipairs(left) do out[#out + 1] = v end
        for _ = 1, zeros do out[#out + 1] = 0 end
        for _, v in ipairs(right) do out[#out + 1] = v end
        return out
    end
    local all = parse_ipv6_side(bare, true)
    if not all or #all ~= 8 then return nil end
    return all
end

-- Extracts an embedded IPv4 address from IPv4-compatible (::/96), IPv4-mapped
-- (::ffff:0:0/96), or NAT64 (64:ff9b::/96 and 64:ff9b:1::/48) 8-hextet IPv6 addresses.
local function ipv4_from_hextets(h: { number }): string?
    local is_v4_compat = h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0
    local is_v4_mapped = h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0xffff
    local is_nat64_wk = h[1] == 0x0064 and h[2] == 0xff9b and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0
    local is_nat64_local = h[1] == 0x0064 and h[2] == 0xff9b and h[3] == 0x0001
    if is_v4_compat or is_v4_mapped or is_nat64_wk or is_nat64_local then
        -- Distinguish :: (all zero) and ::1 (loopback) from embedded IPv4 in ::/96
        if is_v4_compat and h[7] == 0 and (h[8] == 0 or h[8] == 1) then
            return nil
        end
        return string.format(
            "%d.%d.%d.%d",
            math.floor(h[7] / 256),
            h[7] % 256,
            math.floor(h[8] / 256),
            h[8] % 256
        )
    end
    return nil
end

function M.is_metadata_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" then return false end
    local bare = h:gsub("^%[", ""):gsub("%]$", ""):gsub("%.+$", "")
    if bare == "" then return false end
    if METADATA_EXACT_HOSTS[bare] then return true end
    if is_non_canonical_numeric_ipv4(bare) then return true end
    if bare:find(":", 1, true) then
        local hextets = parse_ipv6_hextets(bare)
        if not hextets then return true end
        local embedded = ipv4_from_hextets(hextets)
        if embedded and M.is_metadata_host(embedded) then return true end
        -- Link-local fe80::/10 (0xfe80..0xfebf)
        if hextets[1] >= 0xfe80 and hextets[1] <= 0xfebf then return true end
        -- AWS EC2 IMDSv2 IPv6 (fd00:ec2::/32)
        if hextets[1] == 0xfd00 and hextets[2] == 0x0ec2 then return true end
        return false
    end
    if bare:sub(1, 8) == "169.254." then return true end
    if bare == "100.100.100.200" then return true end
    return false
end

function M.is_allowed_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" or #h > 253 then return false end
    if M.is_metadata_host(h) then return false end
    if h == "sentry.io" then return true end
    if h:sub(-10) ~= ".sentry.io" then return false end
    local prefix = h:sub(1, -11)
    if prefix == "" or prefix:sub(1, 1) == "." or prefix:sub(-1) == "." then
        return false
    end
    if prefix:find("..", 1, true) then return false end
    for label in prefix:gmatch("[^%.]+") do
        if not valid_dns_label(label) then return false end
    end
    return true
end

function M.configured_override_origin(): string?
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw = pcall(ep.get, ENDPOINTS_ENTRY, "api")
        if ok and type(raw) == "string" then
            local cleaned = trim(raw):gsub("/+$", "")
            if cleaned ~= "" and cleaned ~= M.DEFAULT_ORIGIN then
                return cleaned
            end
        end
    end
    return nil
end

-- Validates a connection's region_url strictly as https://sentry.io or
-- https://<subdomain>.sentry.io on port 443 with no path, query, userinfo, or fragment.
function M.validate_region_url(raw: any): (string?, error?)
    local value = trim(raw)
    if value == "" then
        return M.DEFAULT_ORIGIN, nil
    end
    value = value:gsub("/+$", "")
    if value:find("[%c%s@#\\?]") then
        return nil, invalid("Sentry region_url must be a clean https:// origin with no path, query, fragment, or userinfo")
    end
    local scheme, authority = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://([^/]+)$")
    if not scheme or scheme:lower() ~= "https" or not authority then
        return nil, invalid("Sentry region_url must use https:// with no path")
    end
    local raw_host, port = (authority :: string):match("^([^:]+):(%d+)$")
    if (authority :: string):find(":", 1, true) and not port then
        return nil, invalid("Sentry region_url has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Sentry region_url must use HTTPS port 443")
    end
    local host = string.lower(raw_host or (authority :: string))
    if not M.is_allowed_host(host) then
        return nil, invalid("Sentry region_url host must be sentry.io or *.sentry.io: " .. host)
    end
    return "https://" .. host, nil
end

-- Resolves the effective API origin. If host/test overrides kickside.sentry:endpoint_api,
-- that override wins (still blocking userinfo, fragments, control chars, and metadata hosts);
-- otherwise uses validated region_url.
function M.resolve_origin(region_url: any): (string?, error?)
    local override = M.configured_override_origin()
    if override then
        if override:find("[%c%s@#\\?]") then
            return nil, invalid("Sentry endpoint_api override contains disallowed characters")
        end
        local auth = override:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/]+)")
        if not auth or M.is_metadata_host(extract_host_from_authority(auth)) then
            return nil, invalid("Sentry endpoint_api override targets a disallowed or metadata host")
        end
        return override, nil
    end
    return M.validate_region_url(region_url)
end

-- Validates an outbound Sentry URL. Enforces HTTPS:443 on sentry.io or *.sentry.io
-- with no userinfo, fragments, backslashes, control chars, metadata IPs, or path traversal.
-- opts.allow_encoded_slash permits %2F inside a single pre-validated segment (such as
-- an encoded Sentry release version like "org/service@1.2.3") while still blocking
-- raw/encoded dot traversal, backslashes, double slashes, and null bytes.
function M.validate_url(raw: any, opts: { allow_encoded_slash?: boolean }?): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Sentry URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("Sentry URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Sentry URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("Sentry URL must not embed credentials")
    end

    local allow_enc_slash = type(opts) == "table" and (opts :: { allow_encoded_slash?: boolean }).allow_encoded_slash == true

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/]+)")
    if auth_any and M.is_metadata_host(extract_host_from_authority(auth_any)) then
        return nil, invalid("Sentry URL targets a blocked cloud metadata host")
    end

    local override = M.configured_override_origin()
    if override then
        local prefix = override .. "/"
        if value == override or value:sub(1, #prefix) == prefix then
            local rest = value:sub(#override + 1)
            local path_part = rest:match("^([^%?]*)") or ""
            if has_traversal(path_part, allow_enc_slash) then
                return nil, invalid("Sentry URL path traversal is not permitted")
            end
            return value, nil
        end
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Sentry URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Sentry URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Sentry URL must not embed credentials")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("Sentry URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Sentry URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or authority)
    if not M.is_allowed_host(host) then
        return nil, invalid("Sentry URL host is not an allowed Sentry origin: " .. host)
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("Sentry URL path must start with /")
    end
    if has_traversal(path, allow_enc_slash) then
        return nil, invalid("Sentry URL path traversal is not permitted")
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_api_url(origin: string, path: string, query: string?, opts: { allow_encoded_slash?: boolean }?): (string?, error?)
    if type(origin) ~= "string" or origin == "" then
        return nil, invalid("Sentry API origin is required")
    end
    if type(path) ~= "string" or path:sub(1, 7) ~= "/api/0/" or path:sub(1, 2) == "//" then
        return nil, invalid("Sentry API path must start with /api/0/")
    end
    local allow_enc_slash = type(opts) == "table" and (opts :: { allow_encoded_slash?: boolean }).allow_encoded_slash == true
    if path:find("[%c%s@#\\?]") or has_traversal(path, allow_enc_slash) then
        return nil, invalid("Sentry API path contains disallowed characters or traversal")
    end
    local full = origin:gsub("/+$", "") .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full, opts)
end

-- Strict Sentry organization/project slug validator.
function M.validate_slug(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 100 then
        return nil, invalid(label .. " must be between 1 and 100 characters")
    end
    if v:find("..", 1, true) or not v:match("^[A-Za-z0-9][A-Za-z0-9_%-%.]*$") then
        return nil, invalid(label .. " contains disallowed characters")
    end
    return v, nil
end

-- Strict Sentry resource ID validator (issue_id, rule_id, etc.).
function M.validate_id(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" and type(raw) ~= "number" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(tostring(raw))
    if #v < 1 or #v > 64 then
        return nil, invalid(label .. " must be between 1 and 64 characters")
    end
    if not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(label .. " contains disallowed characters (allowed: A-Z, a-z, 0-9, _, -)")
    end
    return v, nil
end

-- Validates a Sentry release version string safely before URL encoding.
-- Supports scoped release names containing '/' (e.g. "org/service@1.2.3") while
-- rejecting dot traversal, leading/trailing/double slashes, backslashes, and control chars.
function M.validate_release_version(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("release version must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 200 then
        return nil, invalid("release version must be between 1 and 200 characters")
    end
    if v:find("[%c%s#\\?]") or v == "." or v == ".." or v:find("..", 1, true) then
        return nil, invalid("release version contains disallowed characters")
    end
    if v:sub(1, 1) == "/" or v:sub(-1) == "/" or v:find("//", 1, true) then
        return nil, invalid("release version contains invalid slash placement")
    end
    local lowered = v:lower()
    if lowered:find("%2e", 1, true) or lowered:find("%5c", 1, true) or lowered:find("%00", 1, true) then
        return nil, invalid("release version contains disallowed encoded sequence")
    end
    return v, nil
end

local function is_private_or_loopback_host(host: string): boolean
    local bare = string.lower(trim(host)):gsub("^%[", ""):gsub("%]$", ""):gsub("%.+$", "")
    if bare == "" then return true end
    if is_non_canonical_numeric_ipv4(bare) then return true end
    if bare:find(":", 1, true) then
        local h = parse_ipv6_hextets(bare)
        if not h then return true end
        -- :: (unspecified) and ::1 (loopback)
        if h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0 and h[7] == 0 and (h[8] == 0 or h[8] == 1) then
            return true
        end
        -- Embedded IPv4 in ::/96, ::ffff:0:0/96, 64:ff9b::/96, 64:ff9b:1::/48
        local embedded = ipv4_from_hextets(h)
        if embedded then
            return M.is_metadata_host(embedded) or is_private_or_loopback_host(embedded)
        end
        -- Link-local fe80::/10 (0xfe80..0xfebf)
        if h[1] >= 0xfe80 and h[1] <= 0xfebf then return true end
        -- ULA fc00::/7 (0xfc00..0xfdff)
        if h[1] >= 0xfc00 and h[1] <= 0xfdff then return true end
        -- Reject any non-global-unicast IPv6 (outside IANA 2000::/3, e.g. reserved 0000::/8 like fc::1, multicast ff00::/8)
        -- and RFC 3849 documentation prefix 2001:db8::/32
        if h[1] < 0x2000 or h[1] > 0x3fff then return true end
        if h[1] == 0x2001 and h[2] == 0x0db8 then return true end
        return false
    end
    if bare == "localhost" or bare:sub(-10) == ".localhost" or bare == "0.0.0.0" then
        return true
    end
    if bare:sub(1, 4) == "127." or bare:sub(1, 3) == "10." or bare:sub(1, 2) == "0."
        or bare:sub(1, 8) == "192.168." or bare:sub(1, 8) == "169.254." then
        return true
    end
    local b1, b2 = bare:match("^(%d+)%.(%d+)%.%d+%.%d+$")
    if b1 and b2 then
        local first = tonumber(b1)
        local second = tonumber(b2)
        if first == 172 and second and second >= 16 and second <= 31 then return true end
        if first == 100 and second and second >= 64 and second <= 127 then return true end
    end
    return false
end

-- Parses an authority (host or [ipv6] with optional :port) strictly validating port 1..65535.
local function parse_authority_host_and_port(authority: string): (string?, number?)
    if authority == "" then return nil, nil end
    if authority:sub(1, 1) == "[" then
        local bracketed, rest = authority:match("^(%[[^%]]+%])(.*)$")
        if not bracketed or not rest then return nil, nil end
        if rest == "" then
            return string.lower(bracketed :: string), nil
        end
        local port_str = (rest :: string):match("^:(%d+)$")
        if not port_str then return nil, nil end
        local port = tonumber(port_str)
        if not port or port < 1 or port > 65535 then return nil, nil end
        return string.lower(bracketed :: string), port
    end
    if authority:find("[%[%] ]") then return nil, nil end
    if authority:find(":", 1, true) then
        local h, port_str = authority:match("^([^:]+):(%d+)$")
        if not h or not port_str then return nil, nil end
        local port = tonumber(port_str)
        if not port or port < 1 or port > 65535 then return nil, nil end
        return string.lower(h), port
    end
    return string.lower(authority), nil
end

-- Validates an optional external HTTPS URL (for example deploy URL metadata).
function M.validate_external_https_url(raw: any, label: string): (string?, error?)
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 1024 or v:find("[%c%s#\\]") or v:find("@", 1, true) then
        return nil, invalid(label .. " contains disallowed characters")
    end
    local auth = v:match("^https://([^/%s%?#]+)")
    if not auth then
        return nil, invalid(label .. " must be a valid public https:// URL")
    end
    local host = parse_authority_host_and_port(auth)
    if not host then
        return nil, invalid(label .. " has an invalid host or port")
    end
    if M.is_metadata_host(host) or is_private_or_loopback_host(host) then
        return nil, invalid(label .. " must be a valid public https:// URL")
    end
    return v, nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts caller secrets, Sentry tokens (sntrys_*, sntryu_*, sntry_*), and
-- Bearer headers (case-insensitive) before returning errors or details.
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
    out = out:gsub("sntrys_[A-Za-z0-9_%-%+/=]+", "[REDACTED]")
    out = out:gsub("sntryu_[A-Za-z0-9_%-%+/=]+", "[REDACTED]")
    out = out:gsub("sntry_[A-Za-z0-9_%-%+/=]+", "[REDACTED]")
    return out
end

-- Redacts raw upstream 5xx bodies completely so internal stack traces or HTML
-- error pages are never echoed to callers or logs.
function M.redact_5xx_error(status: number): (string, string)
    return "Sentry API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M

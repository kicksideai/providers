-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin pinning for PagerDuty REST API v2 (https://api.pagerduty.com),
-- canonical RFC 4291 8-hextet IPv6 + non-canonical numeric IPv4 + trailing-dot metadata
-- checks on endpoint_api override, ID/email/RFC3339 validators, token & 5xx redaction.

local endpoints = require("endpoints")

local M = {}

M.US_ORIGIN = "https://api.pagerduty.com"
M.EU_ORIGIN = "https://api.eu.pagerduty.com"
M.DEFAULT_ORIGIN = M.US_ORIGIN
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.pagerduty:endpoints"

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

local function has_traversal(path: string): boolean
    local lowered = path:lower()
    if lowered:find("%2e", 1, true)
        or lowered:find("%2f", 1, true)
        or lowered:find("%5c", 1, true)
        or lowered:find("%00", 1, true) then
        return true
    end
    if path:find("\\", 1, true) or path:find("//", 1, true) then
        return true
    end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then
            return true
        end
    end
    return false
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

-- Production strictly pins to api.pagerduty.com or api.eu.pagerduty.com
-- (rejects trailing dots and any other host/subdomain).
function M.is_allowed_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" or #h > 253 then return false end
    if h:sub(-1) == "." then return false end
    if M.is_metadata_host(h) then return false end
    return h == "api.pagerduty.com" or h == "api.eu.pagerduty.com"
end

function M.validate_region(raw: any): (string?, string?, error?)
    if raw == nil then
        return "us", M.US_ORIGIN, nil
    end
    if type(raw) ~= "string" then
        return nil, nil, invalid("PagerDuty region must be 'us' or 'eu'")
    end
    local r = string.lower(trim(raw))
    if r == "" or r == "us" then
        return "us", M.US_ORIGIN, nil
    elseif r == "eu" then
        return "eu", M.EU_ORIGIN, nil
    end
    return nil, nil, invalid("PagerDuty region must be 'us' or 'eu', got: " .. r)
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

-- Validates the host/test endpoint_api override safely: blocks userinfo, fragments,
-- control chars, whitespace, trailing-dot hosts, non-canonical IPv4, malformed IPv6,
-- and any cloud metadata IP/host.
local function validate_override_origin(override: string): (string?, error?)
    if override:find("[%c%s@#\\?]") then
        return nil, invalid("PagerDuty endpoint_api override contains disallowed characters")
    end
    local scheme, rest = override:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or (scheme:lower() ~= "http" and scheme:lower() ~= "https") or not rest then
        return nil, invalid("PagerDuty endpoint_api override must use http:// or https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or (tail ~= nil and tail ~= "") then
        return nil, invalid("PagerDuty endpoint_api override must be a clean origin without path")
    end
    local host = extract_host_from_authority(authority :: string)
    if host == "" or host:sub(-1) == "." then
        return nil, invalid("PagerDuty endpoint_api override has an invalid or trailing-dot host")
    end
    -- Validate optional port on override
    if (authority :: string):sub(1, 1) == "[" then
        local bracketed, port_tail = (authority :: string):match("^(%[[^%]]+%])(.*)$")
        if not bracketed then
            return nil, invalid("PagerDuty endpoint_api override has malformed IPv6 bracket syntax")
        end
        if port_tail ~= "" then
            local p = tonumber(port_tail:match("^:(%d+)$"))
            if not p or p < 1 or p > 65535 then
                return nil, invalid("PagerDuty endpoint_api override has invalid port")
            end
        end
    elseif (authority :: string):find(":", 1, true) then
        local _, p_str = (authority :: string):match("^([^:]+):(%d+)$")
        local p = p_str and tonumber(p_str) or nil
        if not p or p < 1 or p > 65535 then
            return nil, invalid("PagerDuty endpoint_api override has invalid port")
        end
    end
    if M.is_metadata_host(host) then
        return nil, invalid("PagerDuty endpoint_api override targets a blocked or non-canonical host")
    end
    return override, nil
end

function M.resolve_origin(region: any?): (string?, error?)
    local override = M.configured_override_origin()
    if override then
        return validate_override_origin(override)
    end
    local _, origin, err = M.validate_region(region)
    if not origin then return nil, err end
    return origin, nil
end

-- Validates an outbound PagerDuty URL. Enforces HTTPS:443 on api.pagerduty.com
-- (or validated endpoint_api override) with no userinfo, fragments, backslashes,
-- control chars, metadata IPs, or path traversal.
function M.validate_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("PagerDuty URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("PagerDuty URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("PagerDuty URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("PagerDuty URL must not embed credentials")
    end

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/]+)")
    if auth_any and M.is_metadata_host(extract_host_from_authority(auth_any)) then
        return nil, invalid("PagerDuty URL targets a blocked cloud metadata host")
    end

    local override = M.configured_override_origin()
    if override then
        local valid_ov, ov_err = validate_override_origin(override)
        if not valid_ov then return nil, ov_err end
        local prefix = (valid_ov :: string) .. "/"
        if value == valid_ov or value:sub(1, #prefix) == prefix then
            local rest = value:sub(#(valid_ov :: string) + 1)
            local path_part = rest:match("^([^%?]*)") or ""
            if has_traversal(path_part) then
                return nil, invalid("PagerDuty URL path traversal is not permitted")
            end
            return value, nil
        end
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("PagerDuty URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("PagerDuty URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("PagerDuty URL must not embed credentials")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("PagerDuty URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("PagerDuty URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or authority)
    if not M.is_allowed_host(host) then
        return nil, invalid("PagerDuty URL host is not api.pagerduty.com or api.eu.pagerduty.com: " .. host)
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("PagerDuty URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("PagerDuty URL path traversal is not permitted")
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_api_url(origin: string, path: string, query: string?): (string?, error?)
    if type(origin) ~= "string" or origin == "" then
        return nil, invalid("PagerDuty API origin is required")
    end
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("PagerDuty API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("PagerDuty API path contains disallowed characters or traversal")
    end
    local full = origin:gsub("/+$", "") .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full)
end

-- Strict PagerDuty resource ID validator (incident, service, escalation policy, schedule, user, priority).
function M.validate_id(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 64 then
        return nil, invalid(label .. " must be between 1 and 64 characters")
    end
    if not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(label .. " contains disallowed characters (allowed: A-Z, a-z, 0-9, _, -)")
    end
    return v, nil
end

-- Strict email validator for PagerDuty REST API v2 From: header.
-- Rejects CR/LF/control chars, spaces, multiple @ signs, and malformed domains.
function M.validate_email(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if #v < 3 or #v > 254 then
        return nil, invalid(label .. " must be a valid email address")
    end
    if v:find("[%c%s<>%(%)%[%];:,\"\\]") then
        return nil, invalid(label .. " contains disallowed characters")
    end
    local local_part, domain = v:match("^([^@]+)@([^@]+)$")
    if not local_part or not domain then
        return nil, invalid(label .. " must be a valid email address")
    end
    if #local_part > 64 or local_part:sub(1, 1) == "." or local_part:sub(-1) == "." or local_part:find("..", 1, true) then
        return nil, invalid(label .. " has an invalid local part")
    end
    if not domain:find(".", 1, true) or domain:sub(1, 1) == "." or domain:sub(-1) == "." or domain:find("..", 1, true) then
        return nil, invalid(label .. " has an invalid domain")
    end
    for seg in domain:gmatch("[^%.]+") do
        if #seg < 1 or #seg > 63 or seg:sub(1, 1) == "-" or seg:sub(-1) == "-" or not seg:match("^[A-Za-z0-9%-]+$") then
            return nil, invalid(label .. " has an invalid domain label")
        end
    end
    return v, nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts caller secrets, PagerDuty Token auth headers, Bearer headers, and
-- webhook secret material before returning errors or details.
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
    out = out:gsub("[Tt][Oo][Kk][Ee][Nn]%s+[Tt][Oo][Kk][Ee][Nn]%s*=%s*[^%s\"';,%)%]}]+", "Token token=[REDACTED]")
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("u%+[A-Za-z0-9_%-%+/=]+", "[REDACTED]")
    return out
end

-- Redacts raw upstream 5xx bodies completely so internal stack traces or HTML
-- error pages are never echoed to callers or logs.
function M.redact_5xx_error(status: number): (string, string)
    return "PagerDuty API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M

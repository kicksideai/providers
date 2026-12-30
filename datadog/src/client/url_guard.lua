-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict Datadog site allowlist (US1/US3/US5/EU1/AP1/US1-FED -> https://api.<site>),
-- canonical RFC 4291 8-hextet IPv6 parser, non-canonical numeric IPv4 and
-- trailing-dot DNS rejection, cloud metadata blocking (AWS/GCP/Azure + Alibaba
-- CGNAT 100.100.100.200 + IPv6 mapped/NAT64 forms), fail-closed endpoint_api
-- lookup (PERMISSION_DENIED never falls back), exact 64-bit integer ID
-- validation, strict allowed_tags parser, and credential + 5xx redaction.

local endpoints = require("endpoints")

local M = {}

M.DEFAULT_SITE = "datadoghq.com"
M.DEFAULT_ORIGIN = "https://api.datadoghq.com"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.datadog:endpoints"
local MAX_INT64_STR = "9223372036854775807"

local ALLOWED_SITES: { [string]: string } = {
    ["datadoghq.com"] = "https://api.datadoghq.com",
    ["us3.datadoghq.com"] = "https://api.us3.datadoghq.com",
    ["us5.datadoghq.com"] = "https://api.us5.datadoghq.com",
    ["datadoghq.eu"] = "https://api.datadoghq.eu",
    ["ap1.datadoghq.com"] = "https://api.ap1.datadoghq.com",
    ["ddog-gov.com"] = "https://api.ddog-gov.com",
    ["ap2.datadoghq.com"] = "https://api.ap2.datadoghq.com",
    ["uk1.datadoghq.com"] = "https://api.uk1.datadoghq.com",
    ["us2.ddog-gov.com"] = "https://api.us2.ddog-gov.com",
}

local ALLOWED_API_HOSTS: { [string]: boolean } = {
    ["api.datadoghq.com"] = true,
    ["api.us3.datadoghq.com"] = true,
    ["api.us5.datadoghq.com"] = true,
    ["api.datadoghq.eu"] = true,
    ["api.ap1.datadoghq.com"] = true,
    ["api.ddog-gov.com"] = true,
    ["api.ap2.datadoghq.com"] = true,
    ["api.uk1.datadoghq.com"] = true,
    ["api.us2.ddog-gov.com"] = true,
}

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
        or lowered:find("%00", 1, true)
    then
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

local function extract_host_from_authority(authority: string): (string?, string?)
    local lowered = string.lower(authority)
    if lowered == "" then return nil, nil end
    if lowered:sub(1, 1) == "[" then
        local bracketed, rest = lowered:match("^(%[[^%]]+%])(.*)$")
        if not bracketed or not rest then return nil, nil end
        if rest == "" then return bracketed, nil end
        local port = (rest :: string):match("^:(%d+)$")
        if not port then return nil, nil end
        return bracketed, port
    end
    if lowered:find("[%[%] ]") then return nil, nil end
    if lowered:find(":", 1, true) then
        local h, port = lowered:match("^([^:]+):(%d+)$")
        if not h or not port then return nil, nil end
        return h, port
    end
    return lowered, nil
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
function M.parse_ipv6_hextets(bare: string): { number }?
    if type(bare) ~= "string" then return nil end
    local lowered = string.lower(bare)
    if not lowered:find(":", 1, true) then return nil end
    if not lowered:match("^[0-9a-f:%.]+$") then return nil end
    local dc_pos = lowered:find("::", 1, true)
    if dc_pos then
        if lowered:find("::", dc_pos + 1, true) then return nil end
        local left_str = lowered:sub(1, dc_pos - 1)
        local right_str = lowered:sub(dc_pos + 2)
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
    local all = parse_ipv6_side(lowered, true)
    if not all or #all ~= 8 then return nil end
    return all
end

-- Extracts embedded IPv4 from ::/96, ::ffff:0:0/96, 64:ff9b::/96, or 64:ff9b:1::/48.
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
        local hextets = M.parse_ipv6_hextets(bare)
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
    -- Reject trailing-dot DNS forms (e.g. api.datadoghq.com.)
    if h:sub(-1) == "." then return false end
    if M.is_metadata_host(h) then return false end
    return ALLOWED_API_HOSTS[h] == true
end

-- Strict error classification for endpoints.get: ONLY NOT_FOUND falls back to the
-- validated Datadog site origin. PERMISSION_DENIED and all other errors fail closed!
local function is_missing_endpoint_error(err: any): boolean
    if type(err) == "userdata" then
        local ok_k, kind = pcall(function() return (err :: any):kind() end)
        if ok_k and kind ~= nil then
            return kind == errors.NOT_FOUND
        end
        if errors.is(err, errors.NOT_FOUND) then
            return true
        end
        return false
    end
    local msg = tostring(err):lower()
    if msg:find("permission", 1, true) or msg:find("denied", 1, true) then
        return false
    end
    if msg:find("endpoint descriptor is missing", 1, true)
        or msg:find("endpoint is missing", 1, true)
        or msg:find("not found", 1, true)
    then
        return true
    end
    return false
end

local function validate_override_origin(cleaned: string): (string?, error?)
    if cleaned:find("[%c%s@#\\?]") then
        return nil, invalid("Datadog endpoint_api override contains disallowed characters")
    end
    local scheme, authority = cleaned:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://([^/]+)$")
    if not scheme or not authority then
        return nil, invalid("Datadog endpoint_api override must be a clean http(s):// origin with no path")
    end
    local s_low = string.lower(scheme :: string)
    if s_low ~= "https" and s_low ~= "http" then
        return nil, invalid("Datadog endpoint_api override must use http:// or https://")
    end
    local host, port_str = extract_host_from_authority(authority :: string)
    if not host then
        return nil, invalid("Datadog endpoint_api override has an invalid host or port")
    end
    local h = host :: string
    if h:sub(-1) == "." then
        return nil, invalid("Datadog endpoint_api override must not contain a trailing dot")
    end
    if port_str then
        local port = tonumber(port_str)
        if not port or port < 1 or port > 65535 then
            return nil, invalid("Datadog endpoint_api override has an out-of-range port")
        end
    end
    local bare = h:gsub("^%[", ""):gsub("%]$", "")
    if is_non_canonical_numeric_ipv4(bare) then
        return nil, invalid("Datadog endpoint_api override must not use non-canonical numeric IPv4")
    end
    if bare:find(":", 1, true) then
        local hextets = M.parse_ipv6_hextets(bare)
        if not hextets then
            return nil, invalid("Datadog endpoint_api override has malformed IPv6 literal")
        end
    end
    if M.is_metadata_host(h) then
        return nil, invalid("Datadog endpoint_api override targets a disallowed or metadata host")
    end
    return cleaned, nil
end

-- Reads optional kickside.datadog:endpoints override. Fails closed on any non-NOT_FOUND
-- error (including PERMISSION_DENIED) so policy blocks never silently fall back.
function M.configured_override_origin(): (string?, error?)
    local ep = M._endpoints
    if type(ep) ~= "table" or type(ep.get) ~= "function" then
        return nil, nil
    end
    local ok, raw, call_err = pcall(ep.get, ENDPOINTS_ENTRY, "api")
    if not ok then
        if is_missing_endpoint_error(raw) then
            return nil, nil
        end
        if type(raw) == "userdata" then
            return nil, raw :: error
        end
        return nil, errors.new({ kind = errors.INTERNAL, message = "Datadog endpoint override lookup failed: " .. tostring(raw) })
    end
    if call_err ~= nil then
        if is_missing_endpoint_error(call_err) then
            return nil, nil
        end
        if type(call_err) == "userdata" then
            return nil, call_err :: error
        end
        return nil, errors.new({ kind = errors.INTERNAL, message = "Datadog endpoint override lookup failed: " .. tostring(call_err) })
    end
    if raw == nil then
        return nil, nil
    end
    if type(raw) ~= "string" then
        return nil, invalid("Datadog endpoint override must be a string")
    end
    local cleaned = trim(raw):gsub("/+$", "")
    if cleaned == "" then
        return nil, invalid("Datadog endpoint override must not be empty")
    end
    if cleaned == M.DEFAULT_ORIGIN then
        return nil, nil
    end
    return validate_override_origin(cleaned)
end

-- Validates a Datadog site strictly against the 6 official Datadog SaaS sites
-- and returns (canonical_site, api_origin, nil).
function M.validate_site(raw: any): (string?, string?, error?)
    if raw == nil then
        return M.DEFAULT_SITE, M.DEFAULT_ORIGIN, nil
    end
    if type(raw) ~= "string" then
        return nil, nil, invalid("Datadog site must be a string")
    end
    local site = string.lower(trim(raw))
    if site == "" then
        return M.DEFAULT_SITE, M.DEFAULT_ORIGIN, nil
    end
    local origin = ALLOWED_SITES[site]
    if not origin then
        return nil, nil, invalid("Unsupported Datadog site '" .. site .. "'; allowed: datadoghq.com, us3.datadoghq.com, us5.datadoghq.com, datadoghq.eu, ap1.datadoghq.com, ap2.datadoghq.com, uk1.datadoghq.com, ddog-gov.com, us2.ddog-gov.com")
    end
    return site, origin, nil
end

-- Resolves the effective API origin. If kickside.datadog:endpoint_api is overridden,
-- returns the validated override (propagating any non-NOT_FOUND lookup error);
-- otherwise derives https://api.<site> from the strict site allowlist.
function M.resolve_origin(site: any): (string?, error?)
    local override, o_err = M.configured_override_origin()
    if o_err then return nil, o_err end
    if override then return override, nil end
    local _, origin, s_err = M.validate_site(site)
    if not origin then return nil, s_err end
    return origin, nil
end

function M.validate_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Datadog URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid("Datadog URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Datadog URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("Datadog URL must not embed credentials")
    end

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/]+)")
    if auth_any then
        local host_any = extract_host_from_authority(auth_any)
        if not host_any or M.is_metadata_host(host_any) then
            return nil, invalid("Datadog URL targets a blocked or invalid host")
        end
    end

    local override, o_err = M.configured_override_origin()
    if o_err then return nil, o_err end
    if override then
        local prefix = override .. "/"
        if value == override or value:sub(1, #prefix) == prefix then
            local rest = value:sub(#override + 1)
            local path_part = rest:match("^([^%?]*)") or ""
            if path_part ~= "" and path_part:sub(1, 8) ~= "/api/v1/" and path_part:sub(1, 8) ~= "/api/v2/" then
                return nil, invalid("Datadog URL path must start with /api/v1/ or /api/v2/")
            end
            if has_traversal(path_part) then
                return nil, invalid("Datadog URL path traversal is not permitted")
            end
            return value, nil
        end
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Datadog URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Datadog URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Datadog URL must not embed credentials")
    end
    local host, port_str = extract_host_from_authority(authority)
    if not host then
        return nil, invalid("Datadog URL has an invalid host or port")
    end
    if port_str and tonumber(port_str) ~= 443 then
        return nil, invalid("Datadog URL must use HTTPS port 443")
    end
    if not M.is_allowed_host(host :: string) then
        return nil, invalid("Datadog URL host is not an allowed Datadog API origin: " .. tostring(host))
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path:sub(1, 8) ~= "/api/v1/" and path:sub(1, 8) ~= "/api/v2/" then
        return nil, invalid("Datadog URL path must start with /api/v1/ or /api/v2/")
    end
    if has_traversal(path) then
        return nil, invalid("Datadog URL path traversal is not permitted")
    end
    return "https://" .. (host :: string) .. path .. (query_part or ""), nil
end

function M.build_api_url(origin: string, path: string, query: string?): (string?, error?)
    if type(origin) ~= "string" or origin == "" then
        return nil, invalid("Datadog API origin is required")
    end
    if type(path) ~= "string"
        or (path:sub(1, 8) ~= "/api/v1/" and path:sub(1, 8) ~= "/api/v2/")
        or path:sub(1, 2) == "//"
    then
        return nil, invalid("Datadog API path must start with /api/v1/ or /api/v2/")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Datadog API path contains disallowed characters or traversal")
    end
    local full = origin:gsub("/+$", "") .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full)
end

-- Exact 64-bit positive integer ID validation using math.tointeger -> tostring
-- (NEVER string.format("%.0f")) so 64-bit Datadog monitor/event IDs never suffer
-- float64 precision corruption.
function M.validate_int64_id(raw: any, label: string): (string?, error?)
    local s: string
    if type(raw) == "number" then
        if raw ~= raw or raw <= 0 or raw >= math.huge then
            return nil, invalid(label .. " must be a positive 64-bit integer ID")
        end
        local int_val = math.tointeger(raw)
        if int_val == nil or int_val <= 0 then
            return nil, invalid(label .. " must be an exact positive 64-bit integer ID")
        end
        s = tostring(int_val)
    elseif type(raw) == "string" then
        s = trim(raw)
    else
        return nil, invalid(label .. " must be a positive 64-bit integer ID")
    end
    if #s < 1 or #s > 19 or not s:match("^[1-9][0-9]*$") then
        return nil, invalid(label .. " must be a positive 64-bit integer ID")
    end
    if #s == 19 and s > MAX_INT64_STR then
        return nil, invalid(label .. " exceeds signed 64-bit integer maximum")
    end
    return s, nil
end

-- Strict alphanumeric/UUID/slug resource ID validator (SLO IDs, downtime v2 UUIDs,
-- dashboard IDs, incident IDs).
function M.validate_resource_id(raw: any, label: string): (string?, error?)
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

-- Validates a single Datadog tag (e.g. env:prod, team:payments, service:checkout-v2).
function M.validate_tag(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = string.lower(trim(raw))
    if #v < 1 or #v > 200 then
        return nil, invalid(label .. " must be between 1 and 200 characters")
    end
    if v:find("[%c%s%*%?\"'%(%)%;&|!~^=<>\\]") then
        return nil, invalid(label .. " contains disallowed tag characters")
    end
    if not v:match("^[a-z0-9][a-z0-9_%-%.:/]*$") then
        return nil, invalid(label .. " has invalid Datadog tag syntax")
    end
    return v, nil
end

-- Parses optional comma-separated allowed_tags from connection private_context.
-- FAILS CLOSED if raw is non-nil and non-string!
function M.parse_allowed_tags(raw: any): ({ set: { [string]: boolean }, list: { string }, has_allowlist: boolean }?, error?)
    if raw == nil then
        return { set = {}, list = {}, has_allowlist = false }, nil
    end
    if type(raw) ~= "string" then
        return nil, invalid("allowed_tags must be a comma-separated string")
    end
    local trimmed = trim(raw)
    if trimmed == "" then
        return { set = {}, list = {}, has_allowlist = false }, nil
    end
    local set: { [string]: boolean } = {}
    local list: { string } = {}
    for part in (trimmed .. ","):gmatch("([^,]*),") do
        local p = trim(part)
        if p ~= "" then
            local tag, err = M.validate_tag(p, "allowed_tags entry")
            if not tag then return nil, err end
            local t = tag :: string
            if not set[t] then
                set[t] = true
                list[#list + 1] = t
            end
        end
    end
    table.sort(list)
    return { set = set, list = list, has_allowlist = #list > 0 }, nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts caller secrets plus DD-API-KEY, DD-APPLICATION-KEY, api_key, app_key,
-- and application_key values (case-insensitive) before returning errors or details.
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
    out = out:gsub("([Dd][Dd]%-[Aa][Pp][Ii]%-[Kk][Ee][Yy]%s*[:=]%s*)[^%s\"';,%)%]}]+", "%1[REDACTED]")
    out = out:gsub("([Dd][Dd]%-[Aa][Pp][Pp][Ll][Ii][Cc][Aa][Tt][Ii][Oo][Nn]%-[Kk][Ee][Yy]%s*[:=]%s*)[^%s\"';,%)%]}]+", "%1[REDACTED]")
    out = out:gsub("([Aa][Pp][Ii]_[Kk][Ee][Yy]%s*[:=]%s*\"?)[^%s\"'&,;%)%]}]+", "%1[REDACTED]")
    out = out:gsub("([Aa][Pp][Pp]_[Kk][Ee][Yy]%s*[:=]%s*\"?)[^%s\"'&,;%)%]}]+", "%1[REDACTED]")
    out = out:gsub("([Aa][Pp][Pp][Ll][Ii][Cc][Aa][Tt][Ii][Oo][Nn]_[Kk][Ee][Yy]%s*[:=]%s*\"?)[^%s\"'&,;%)%]}]+", "%1[REDACTED]")
    return out
end

-- Redacts upstream 5xx response bodies completely so stack traces or internal HTML
-- error pages are never echoed to callers or logs.
function M.redact_5xx_error(status: number): (string, string)
    return "Datadog API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M

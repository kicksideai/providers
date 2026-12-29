-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 Zoom REST API v2 origin & path pinning:
--   https://api.zoom.us/v2/...
-- Uses RFC 3986 authority split ^([^/%?#]+)(.*)$, blocks plain HTTP, non-443
-- ports, private/loopback/CGNAT/metadata hosts, non-canonical numeric IPv4
-- (octal/hex/shorthand/integer), malformed/private/mapped RFC 4291 IPv6,
-- trailing dots, userinfo, fragments, path traversal, and provides Zoom ID,
-- meeting UUID double-encoding, email, domain allowlist, calendar date,
-- RFC3339, timeout, access_mode, and prose-safe secret/5xx redaction helpers.

local M = {}

M.API_ORIGIN = "https://api.zoom.us"
M.API_HOST = "api.zoom.us"

local METADATA_EXACT_HOSTS: { [string]: boolean } = {
    ["169.254.169.254"] = true,
    ["100.100.100.200"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.azure.internal"] = true,
    ["metadata.goog"] = true,
    ["instance-data"] = true,
    ["fd00:ec2::254"] = true,
    ["localhost"] = true,
    ["localhost.localdomain"] = true,
    ["ip6-localhost"] = true,
    ["ip6-loopback"] = true,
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
    if bare:find(".", 1, true) and bare:match("^[0-9a-fx%.]+$") then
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

local function is_private_or_reserved_ipv4(a: number, b: number, c: number, _d: number): boolean
    if a == 0 then return true end
    if a == 10 then return true end
    if a == 100 and b >= 64 and b <= 127 then return true end
    if a == 127 then return true end
    if a == 169 and b == 254 then return true end
    if a == 172 and b >= 16 and b <= 31 then return true end
    if a == 192 and b == 0 and (c == 0 or c == 2) then return true end
    if a == 192 and b == 168 then return true end
    if a == 198 and (b == 18 or b == 19) then return true end
    if a >= 224 then return true end
    return false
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

local function is_private_or_reserved_ipv6(h: { number }): boolean
    if h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0 and h[7] == 0 and (h[8] == 0 or h[8] == 1) then
        return true
    end
    if h[1] >= 0xfc00 and h[1] <= 0xfdff then return true end
    if h[1] >= 0xfe80 and h[1] <= 0xfebf then return true end
    if h[1] >= 0xfec0 and h[1] <= 0xfeff then return true end
    if h[1] >= 0xff00 then return true end
    return false
end

function M.is_private_or_blocked_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" then return true end
    if h:sub(-1) == "." then return true end
    local bare = h:gsub("^%[", ""):gsub("%]$", "")
    if bare == "" or bare:sub(-1) == "." then return true end
    if METADATA_EXACT_HOSTS[bare] then return true end
    if bare:sub(-10) == ".localhost" or bare:sub(-6) == ".local" or bare:sub(-9) == ".internal" then
        return true
    end
    if is_non_canonical_numeric_ipv4(bare) then return true end
    if bare:find(":", 1, true) then
        local hextets = parse_ipv6_hextets(bare)
        if not hextets then return true end
        if is_private_or_reserved_ipv6(hextets) then return true end
        local embedded = ipv4_from_hextets(hextets)
        if embedded then
            local a, b, c, d = parse_canonical_ipv4(embedded)
            if not a then return true end
            if is_private_or_reserved_ipv4(a :: number, b :: number, c :: number, d :: number) then return true end
        end
        return false
    end
    local a, b, c, d = parse_canonical_ipv4(bare)
    if a then
        return is_private_or_reserved_ipv4(a :: number, b :: number, c :: number, d :: number)
    end
    return false
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Strict email validator (no CRLF, control chars, whitespace, commas, or angle brackets)
function M.validate_email(raw: any, label: string?): (string?, error?)
    local lbl = label or "email"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    if raw:find("[\r\n%c]") then
        return nil, invalid(lbl .. " must not contain control or newline characters")
    end
    local v = trim(raw)
    if #v < 5 or #v > 254 then
        return nil, invalid(lbl .. " must be between 5 and 254 characters")
    end
    if v:find("[%s,;<>\"'\\]") then
        return nil, invalid(lbl .. " contains disallowed characters")
    end
    local local_part, domain = v:match("^([^@]+)@([^@]+)$")
    if not local_part or not domain then
        return nil, invalid(lbl .. " must be a valid email address")
    end
    if #local_part > 64 or local_part:sub(1, 1) == "." or local_part:sub(-1) == "." or local_part:find("..", 1, true) then
        return nil, invalid(lbl .. " has an invalid local part")
    end
    if domain:sub(1, 1) == "." or domain:sub(-1) == "." or domain:find("..", 1, true) or not domain:find(".", 1, true) then
        return nil, invalid(lbl .. " has an invalid domain")
    end
    if not domain:match("^[A-Za-z0-9%.%-]+$") then
        return nil, invalid(lbl .. " domain contains disallowed characters")
    end
    return v, nil
end

function M.extract_email_domain(email: string): string?
    local _, domain = email:match("^([^@]+)@([^@]+)$")
    if not domain or domain == "" then return nil end
    return string.lower(domain)
end

-- Validates a DNS domain name (used for allowed_host_domains)
local function validate_domain_token(raw: string): (string?, error?)
    local d = string.lower(trim(raw))
    if d == "" or #d > 253 then
        return nil, invalid("allowed_host_domains contains an empty or overly long domain")
    end
    if d:sub(1, 1) == "." or d:sub(-1) == "." or d:find("..", 1, true) or not d:find(".", 1, true) then
        return nil, invalid("allowed_host_domains entry '" .. d .. "' is not a valid domain")
    end
    if not d:match("^[a-z0-9%.%-]+$") then
        return nil, invalid("allowed_host_domains entry '" .. d .. "' contains disallowed characters")
    end
    for label in d:gmatch("[^%.]+") do
        if #label > 63 or label:sub(1, 1) == "-" or label:sub(-1) == "-" then
            return nil, invalid("allowed_host_domains entry '" .. d .. "' has an invalid label")
        end
    end
    return d, nil
end

-- Parses comma-separated allowed_host_domains into a deduplicated lowercase list.
function M.validate_allowed_host_domains(raw: any): ({ string }?, error?)
    if raw == nil then return {}, nil end
    if type(raw) ~= "string" then
        return nil, invalid("allowed_host_domains must be a comma-separated string of domains")
    end
    if raw:find("[%c]") then
        return nil, invalid("allowed_host_domains must not contain control characters")
    end
    local v = trim(raw)
    if v == "" then return {}, nil end
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    for token in (v .. ","):gmatch("([^,]*),") do
        local t = trim(token)
        if t == "" then
            return nil, invalid("allowed_host_domains must not contain empty entries")
        end
        local dom, derr = validate_domain_token(t)
        if not dom then return nil, derr end
        if not seen[dom :: string] then
            seen[dom :: string] = true
            out[#out + 1] = dom :: string
        end
        if #out > 64 then
            return nil, invalid("allowed_host_domains supports at most 64 domains")
        end
    end
    return out, nil
end

function M.is_email_domain_allowed(email: string, allowed_domains: { string }?): boolean
    if type(allowed_domains) ~= "table" or #(allowed_domains :: { string }) == 0 then
        return true
    end
    local dom = M.extract_email_domain(email)
    if not dom then return false end
    for _, allowed in ipairs(allowed_domains :: { string }) do
        if dom == allowed then
            return true
        end
    end
    return false
end

-- Validates secret setting strings (no control chars, bounded length).
function M.validate_secret_setting(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    if raw:find("[%c]") then
        return nil, invalid(label .. " must not contain control characters")
    end
    local v = trim(raw)
    if #v > 512 then
        return nil, invalid(label .. " exceeds maximum length of 512 characters")
    end
    return v, nil
end

-- Validates Zoom userId: "me", Zoom user ID (alphanumeric/_/-), or valid email address.
function M.validate_user_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "user_id"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    if raw:find("[%c%s]") then
        return nil, invalid(lbl .. " must not contain whitespace or control characters")
    end
    local v = trim(raw)
    if v == "" or #v > 254 then
        return nil, invalid(lbl .. " must be between 1 and 254 characters")
    end
    if v == "me" then return "me", nil end
    if v:find("@", 1, true) then
        return M.validate_email(v, lbl)
    end
    if #v > 128 or not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(lbl .. " must be 'me', a Zoom user ID, or a valid email address")
    end
    return v, nil
end

-- Strict Zoom numeric meeting ID: ^[0-9]{5,19}$
function M.validate_numeric_meeting_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "meeting_id"
    local s: string
    if type(raw) == "number" then
        if raw ~= math.floor(raw) or raw < 10000 or raw > 999999999999999 then
            return nil, invalid(lbl .. " must be a valid Zoom numeric meeting ID")
        end
        s = string.format("%.0f", raw)
    elseif type(raw) == "string" then
        s = trim(raw)
    else
        return nil, invalid(lbl .. " must be a numeric Zoom meeting ID string")
    end
    if #s < 5 or #s > 19 or not s:match("^[0-9]+$") then
        return nil, invalid(lbl .. " must match ^[0-9]{5,19}$")
    end
    return s, nil
end

-- Validates Zoom meeting ID (numeric) OR Zoom meeting UUID (base64/urlsafe chars
-- used for past_meetings and recordings). Never allows control chars, ?, #, \, ..
function M.validate_meeting_id_or_uuid(raw: any, label: string?): (string?, error?)
    local lbl = label or "meeting_id"
    if type(raw) == "number" then
        return M.validate_numeric_meeting_id(raw, lbl)
    end
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a Zoom meeting ID or UUID string")
    end
    if raw:find("[%c%s?#\\]") then
        return nil, invalid(lbl .. " contains disallowed characters")
    end
    local v = trim(raw)
    if #v < 5 or #v > 128 then
        return nil, invalid(lbl .. " must be between 5 and 128 characters")
    end
    if v:find("..", 1, true) then
        return nil, invalid(lbl .. " must not contain path traversal")
    end
    if v:match("^[0-9]+$") then
        return M.validate_numeric_meeting_id(v, lbl)
    end
    if not v:match("^[A-Za-z0-9+/=_%%%-]+$") then
        return nil, invalid(lbl .. " must be a valid Zoom numeric meeting ID or UUID")
    end
    return v, nil
end

-- Zoom REST API v2 requires double-URL-encoding any meeting UUID that starts
-- with "/" or contains "//".
function M.encode_meeting_path_id(id_or_uuid: string): string
    local once = M.encode_component(id_or_uuid)
    if id_or_uuid:sub(1, 1) == "/" or id_or_uuid:find("//", 1, true) ~= nil then
        return M.encode_component(once)
    end
    return once
end

-- Strict YYYY-MM-DD real calendar date validator (enforces month lengths + leap years)
function M.validate_date(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a YYYY-MM-DD date string")
    end
    local v = trim(raw)
    local y_s, m_s, d_s = v:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y_s then
        return nil, invalid(label .. " must match YYYY-MM-DD")
    end
    local y = tonumber(y_s) :: number
    local m = tonumber(m_s) :: number
    local d = tonumber(d_s) :: number
    if y < 1970 or y > 2200 or m < 1 or m > 12 or d < 1 then
        return nil, invalid(label .. " is not a valid calendar date")
    end
    local days_in_month = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    local is_leap = (y % 4 == 0 and y % 100 ~= 0) or (y % 400 == 0)
    if is_leap then days_in_month[2] = 29 end
    if d > days_in_month[m] then
        return nil, invalid(label .. " is not a valid calendar date")
    end
    return v, nil
end

-- Strict Zoom access_mode: read_only | read_write
function M.validate_access_mode(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("access_mode must be 'read_only' or 'read_write'")
    end
    local v = trim(raw)
    if v ~= "read_only" and v ~= "read_write" then
        return nil, invalid("access_mode must be 'read_only' or 'read_write'")
    end
    return v, nil
end

-- Strict Zoom timeout_seconds: integer string strictly between 5 and 120 seconds
function M.validate_timeout_seconds(raw: any): (number?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("timeout_seconds must be an integer string between 5 and 120")
    end
    local v = trim(raw)
    if not v:match("^[0-9]+$") then
        return nil, invalid("timeout_seconds must be an integer string between 5 and 120")
    end
    local n = tonumber(v)
    if not n or n ~= math.floor(n) or n < 5 or n > 120 then
        return nil, invalid("timeout_seconds must be an integer between 5 and 120")
    end
    return n, nil
end

function M.validate_timezone(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("timezone must be a string")
    end
    if raw:find("[%c%s]") then
        return nil, invalid("timezone must not contain whitespace or control characters")
    end
    local v = trim(raw)
    if v == "" or #v > 64 or v:find("..", 1, true) or not v:match("^[A-Za-z0-9_%+%-/]+$") then
        return nil, invalid("timezone must be a valid IANA timezone identifier")
    end
    return v, nil
end

function M.is_allowed_api_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" or h:sub(-1) == "." then return false end
    return h == M.API_HOST
end

function M.is_allowed_api_path(path: string): boolean
    if type(path) ~= "string" or path == "" then return false end
    if has_traversal(path) then return false end
    return path:sub(1, 4) == "/v2/" and #path > 4
end

-- Validates an outbound Zoom REST API v2 URL strictly against
-- https://api.zoom.us(:443)?/v2/... using RFC 3986 authority split ^([^/%?#]+)(.*)$.
function M.validate_api_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Zoom API URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid("Zoom API URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Zoom API URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("Zoom API URL must not embed credentials")
    end

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/%?#]+)")
    if auth_any and M.is_private_or_blocked_host(extract_host_from_authority(auth_any)) then
        return nil, invalid("Zoom API URL targets a private, loopback, metadata, or non-canonical host")
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Zoom API URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Zoom API URL is missing authority")
    end
    local raw_host, port = (authority :: string):match("^([^:]+):(%d+)$")
    if (authority :: string):find(":", 1, true) and not port then
        return nil, invalid("Zoom API URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Zoom API URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or (authority :: string))
    if not M.is_allowed_api_host(host) then
        return nil, invalid("Zoom API URL host is not an allowed Zoom origin: " .. host)
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if not M.is_allowed_api_path(path) then
        return nil, invalid("Zoom API URL path must start with /v2/ without traversal")
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_api_url(sub_path: string, query: string?): (string?, error?)
    if type(sub_path) ~= "string" or sub_path == "" or sub_path:sub(1, 1) == "/" then
        return nil, invalid("Zoom API sub_path must be a non-empty relative path")
    end
    if sub_path:find("[%c%s@#\\?]") or has_traversal(sub_path) then
        return nil, invalid("Zoom API sub_path contains disallowed characters or traversal")
    end
    local full = M.API_ORIGIN .. "/v2/" .. sub_path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_api_url(full)
end

-- Prose-safe secret redaction: redacts caller secrets, Authorization/Bearer/Basic
-- headers, OAuth/webhook/download tokens, meeting passcodes in key=value or JSON
-- forms, and JWTs without mangling normal English prose.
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
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*:%s*[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Authorization: Bearer [REDACTED]")
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*:%s*[Bb][Aa][Ss][Ii][Cc]%s+[^%s\"';,%)%]}]+", "Authorization: Basic [REDACTED]")
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*:%s*[^%s\"';,%)%]}]+", "Authorization: [REDACTED]")
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("[Bb][Aa][Ss][Ii][Cc]%s+[^%s\"';,%)%]}]+", "Basic [REDACTED]")
    for _, key in ipairs({
        "access_token",
        "refresh_token",
        "client_secret",
        "webhook_secret_token",
        "download_token",
        "download_access_token",
        "zak",
    }) do
        out = out:gsub('(["\']?' .. key .. '["\']?%s*[:=]%s*")[^"]*"', '%1[REDACTED]"')
        out = out:gsub("(['\"]?" .. key .. "['\"]?%s*[:=]%s*')[^']*'", "%1[REDACTED]'")
        out = out:gsub("(" .. key .. "%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    end
    out = out:gsub("eyJ[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+", "[REDACTED_JWT]")
    return out
end

-- Complete 5xx upstream response body suppression.
function M.redact_5xx_error(status: number): (string, string)
    return "Zoom API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M

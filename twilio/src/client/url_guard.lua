-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin & path pinning for Twilio REST (/2010-04-01/) and
-- Verify v2 (/v2/), strict endpoint override & status_callback SSRF protection
-- (HTTPS-only, non-private, non-metadata, canonical RFC 4291 8-hextet IPv6,
-- no octal/shorthand/hex IPv4, no trailing dots, no userinfo/fragments/traversal),
-- E.164 phone number & recipient prefix allowlist validation, Twilio SID
-- validation, next_page_uri account/resource pinning, and secret/Basic/OTP/5xx redaction.

local endpoints = require("endpoints")

local M = {}

M.DEFAULT_API_ORIGIN = "https://api.twilio.com"
M.DEFAULT_VERIFY_ORIGIN = "https://verify.twilio.com"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.twilio:endpoints"

local METADATA_EXACT_HOSTS: { [string]: boolean } = {
    ["169.254.169.254"] = true,
    ["100.100.100.200"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.azure.internal"] = true,
    ["metadata.goog"] = true,
    ["instance-data"] = true,
    ["fd00:ec2::254"] = true,
}

local PRIVATE_EXACT_HOSTS: { [string]: boolean } = {
    ["localhost"] = true,
    ["ip6-localhost"] = true,
    ["ip6-loopback"] = true,
    ["broadcasthost"] = true,
}

local PRIVATE_HOST_SUFFIXES: { string } = {
    ".localhost",
    ".local",
    ".internal",
    ".localdomain",
    ".home.arpa",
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
    if a == 0 then return true end -- 0.0.0.0/8
    if a == 10 then return true end -- 10.0.0.0/8
    if a == 127 then return true end -- 127.0.0.0/8 loopback
    if a == 169 and b == 254 then return true end -- 169.254.0.0/16 link-local / IMDS
    if a == 172 and b >= 16 and b <= 31 then return true end -- 172.16.0.0/12
    if a == 192 and b == 168 then return true end -- 192.168.0.0/16
    if a == 100 and b >= 64 and b <= 127 then return true end -- 100.64.0.0/10 CGNAT / Alibaba IMDS
    if a == 192 and b == 0 and (c == 0 or c == 2) then return true end -- IETF / TEST-NET-1
    if a == 198 and (b == 18 or b == 19) then return true end -- benchmarking
    if a == 198 and b == 51 and c == 100 then return true end -- TEST-NET-2
    if a == 203 and b == 0 and c == 113 then return true end -- TEST-NET-3
    if a >= 224 then return true end -- multicast & reserved & broadcast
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
    local all_zero_prefix = h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0 and h[7] == 0
    if all_zero_prefix and (h[8] == 0 or h[8] == 1) then return true end -- :: and ::1
    if h[1] >= 0xfc00 and h[1] <= 0xfdff then return true end -- fc00::/7 ULA
    if h[1] >= 0xfe80 and h[1] <= 0xfebf then return true end -- fe80::/10 link-local
    if h[1] >= 0xfec0 and h[1] <= 0xfeff then return true end -- deprecated site-local
    if h[1] >= 0xff00 then return true end -- ff00::/8 multicast
    if h[1] == 0x0100 and h[2] == 0 and h[3] == 0 and h[4] == 0 then return true end -- 100::/64 discard
    if h[1] == 0x2001 and h[2] == 0x0000 then return true end -- 2001:0000::/32 Teredo (RFC 4380)
    if h[1] == 0x2001 and h[2] == 0x0db8 then return true end -- 2001:db8::/32 documentation
    if h[1] == 0x2002 then return true end -- 2002::/16 6to4 (RFC 3056)
    if h[1] == 0x0064 and h[2] == 0xff9b then return true end -- NAT64
    if h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0xffff and h[6] == 0 then
        return true -- ::ffff:0:0/96 SIIT (RFC 2765)
    end
    local embedded = ipv4_from_hextets(h)
    if embedded then
        local a, b, c, d = parse_canonical_ipv4(embedded)
        if not a then return true end
        return is_private_or_reserved_ipv4(a :: number, b :: number, c :: number, d :: number)
    end
    return false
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
        if hextets[1] >= 0xfe80 and hextets[1] <= 0xfebf then return true end
        if hextets[1] == 0xfd00 and hextets[2] == 0x0ec2 then return true end
        if hextets[1] == 0x2002 then return true end -- 6to4 (RFC 3056)
        if hextets[1] == 0x2001 and hextets[2] == 0x0000 then return true end -- Teredo (RFC 4380)
        if hextets[1] == 0 and hextets[2] == 0 and hextets[3] == 0 and hextets[4] == 0 and hextets[5] == 0xffff and hextets[6] == 0 then
            return true -- SIIT (RFC 2765)
        end
        return false
    end
    if bare:sub(1, 8) == "169.254." then return true end
    if bare == "100.100.100.200" then return true end
    return false
end

function M.is_private_or_reserved_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" then return true end
    if h:sub(-1) == "." then return true end
    local bare = h:gsub("^%[", ""):gsub("%]$", "")
    if bare == "" or bare:sub(-1) == "." then return true end
    if M.is_metadata_host(bare) then return true end
    if PRIVATE_EXACT_HOSTS[bare] then return true end
    for _, suffix in ipairs(PRIVATE_HOST_SUFFIXES) do
        if #bare > #suffix and bare:sub(-#suffix) == suffix then
            return true
        end
    end
    if is_non_canonical_numeric_ipv4(bare) then return true end
    if bare:find(":", 1, true) then
        local hextets = parse_ipv6_hextets(bare)
        if not hextets then return true end
        return is_private_or_reserved_ipv6(hextets)
    end
    local a, b, c, d = parse_canonical_ipv4(bare)
    if a then
        return is_private_or_reserved_ipv4(a :: number, b :: number, c :: number, d :: number)
    end
    if not bare:find(".", 1, true) then
        return true -- reject single-label internal hostnames (e.g. "redis", "metadata")
    end
    if not bare:match("^[a-z0-9][a-z0-9%.%-]*[a-z0-9]$") or bare:find("..", 1, true) then
        return true
    end
    return false
end

-- ─── Twilio Identifier, E.164, and Allowlist Validators ────────────────

-- Strict E.164 phone number: + followed by 7 to 15 digits starting with 1-9 (^\+[1-9]\d{6,14}$).
function M.validate_e164(raw: any, label: string?): (string?, error?)
    local lbl = label or "phone number"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be an E.164 phone number string (e.g. +14155552671)")
    end
    local v = trim(raw)
    if not v:match("^%+[1-9]%d+$") or #v < 8 or #v > 16 then
        return nil, invalid(lbl .. " must be a valid E.164 phone number matching ^\\+[1-9]\\d{6,14}$")
    end
    return v, nil
end

-- Strict E.164 prefix allowlist entry: + followed by 1 to 15 digits starting with 1-9 (e.g. +1, +1415, +4420).
function M.validate_e164_prefix(raw: any, label: string?): (string?, error?)
    local lbl = label or "allowed_recipient_prefixes entry"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if not v:match("^%+[1-9]%d*$") or #v < 2 or #v > 16 then
        return nil, invalid(lbl .. " must be a valid E.164 prefix matching ^\\+[1-9]\\d{0,14}$ (e.g. +1, +1415, +4420)")
    end
    return v, nil
end

-- Basic strict email validator for Verify v2 email channel.
function M.validate_email(raw: any, label: string?): (string?, error?)
    local lbl = label or "email"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a valid email address string")
    end
    local v = trim(raw)
    if #v < 5 or #v > 254 or v:find("[%c%s]") then
        return nil, invalid(lbl .. " must be a valid email address")
    end
    local local_part, domain = v:match("^([^@]+)@([^@]+)$")
    if not local_part or not domain or #local_part > 64 then
        return nil, invalid(lbl .. " must be a valid email address")
    end
    if not domain:match("^[A-Za-z0-9][A-Za-z0-9%.%-]*%.[A-Za-z][A-Za-z0-9%-]+$") or domain:find("..", 1, true) then
        return nil, invalid(lbl .. " has an invalid domain")
    end
    return v, nil
end

-- Strict Twilio 34-character SID validator: <2-letter prefix> + 32 hex chars.
function M.validate_sid(raw: any, prefix: string, label: string?): (string?, error?)
    local lbl = label or (prefix .. " SID")
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v ~= 34 or v:sub(1, #prefix) ~= prefix or not v:sub(#prefix + 1):match("^[0-9a-fA-F]+$") then
        return nil, invalid(lbl .. " must match ^" .. prefix .. "[0-9a-fA-F]{32}$")
    end
    return v, nil
end

function M.validate_account_sid(raw: any): (string?, error?)
    return M.validate_sid(raw, "AC", "account_sid")
end

function M.validate_api_key_sid(raw: any): (string?, error?)
    return M.validate_sid(raw, "SK", "api_key_sid")
end

function M.validate_messaging_service_sid(raw: any): (string?, error?)
    return M.validate_sid(raw, "MG", "messaging_service_sid")
end

function M.validate_verify_service_sid(raw: any): (string?, error?)
    return M.validate_sid(raw, "VA", "verify_service_sid")
end

function M.validate_call_sid(raw: any): (string?, error?)
    return M.validate_sid(raw, "CA", "call_sid")
end

function M.validate_phone_number_sid(raw: any): (string?, error?)
    return M.validate_sid(raw, "PN", "phone_number_sid")
end

-- Twilio messages can have SM (SMS) or MM (MMS) 34-char SIDs.
function M.validate_message_sid(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("message_sid must be a string")
    end
    local v = trim(raw)
    local p = v:sub(1, 2)
    if #v ~= 34 or (p ~= "SM" and p ~= "MM") or not v:sub(3):match("^[0-9a-fA-F]+$") then
        return nil, invalid("message_sid must match ^(SM|MM)[0-9a-fA-F]{32}$")
    end
    return v, nil
end

function M.validate_locale(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("locale must be a string")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v < 2 or #v > 16 or not v:match("^[A-Za-z][A-Za-z0-9_%-]+$") then
        return nil, invalid("locale contains disallowed characters")
    end
    return v, nil
end

-- Fail-closed CSV parser for allowed_recipient_prefixes.
function M.parse_recipient_allowlist(raw: any): ({ string }, error?)
    if raw == nil then return {}, nil end
    if type(raw) ~= "string" then
        return {}, invalid("allowed_recipient_prefixes must be a comma-separated string of E.164 prefixes")
    end
    local text = trim(raw)
    if text == "" then return {}, nil end
    local seen: { [string]: boolean } = {}
    local list: { string } = {}
    for part in (text .. ","):gmatch("([^,]*),") do
        local cleaned = trim(part)
        if cleaned ~= "" then
            local valid, err = M.validate_e164_prefix(cleaned, "allowed_recipient_prefixes entry")
            if not valid then return {}, err end
            local p = valid :: string
            if not seen[p] then
                seen[p] = true
                list[#list + 1] = p
            end
        end
    end
    if #list == 0 then
        return {}, invalid("allowed_recipient_prefixes contains no valid E.164 prefixes")
    end
    table.sort(list)
    return list, nil
end

function M.recipient_matches_allowlist(e164: string, prefixes: { string }): boolean
    if type(prefixes) ~= "table" or #prefixes == 0 then return true end
    for _, prefix in ipairs(prefixes) do
        if e164:sub(1, #prefix) == prefix then
            return true
        end
    end
    return false
end

-- ─── Endpoint Override & Origin Validation ─────────────────────────────

local function is_missing_endpoint_error(err: any): boolean
    if type(err) == "userdata" then
        local ok_k, kind = pcall(function() return (err :: any):kind() end)
        if ok_k and kind ~= nil then
            return kind == errors.NOT_FOUND
        end
        if errors.is(err, errors.NOT_FOUND) then
            return true
        end
    end
    local msg = tostring(err):lower()
    if msg:find("endpoint descriptor is missing", 1, true)
        or msg:find("endpoint is missing", 1, true)
        or msg:find("not found", 1, true) then
        return true
    end
    return false
end

local function configured_endpoint_raw(key: string): (string?, error?)
    local ep = M._endpoints
    if type(ep) ~= "table" or type(ep.get) ~= "function" then
        return nil, nil
    end
    local ok, raw, call_err = pcall(ep.get, ENDPOINTS_ENTRY, key)
    if not ok then
        if is_missing_endpoint_error(raw) then return nil, nil end
        if type(raw) == "userdata" then return nil, raw :: error end
        return nil, errors.new({ kind = errors.INTERNAL, message = "Twilio endpoint override lookup failed: " .. tostring(raw) })
    end
    if call_err ~= nil then
        if is_missing_endpoint_error(call_err) then return nil, nil end
        if type(call_err) == "userdata" then return nil, call_err :: error end
        return nil, errors.new({ kind = errors.INTERNAL, message = "Twilio endpoint override lookup failed: " .. tostring(call_err) })
    end
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("Twilio endpoint_" .. key .. " override must be a string")
    end
    local cleaned = trim(raw):gsub("/+$", "")
    if cleaned == "" then
        return nil, invalid("Twilio endpoint_" .. key .. " override must not be empty")
    end
    return cleaned, nil
end

local function validate_https_authority(authority: string, label: string, require_port_443: boolean): (string?, string?, error?)
    if authority == "" or authority:find("@", 1, true) or authority:find("[%c%s#\\?]") then
        return nil, nil, invalid(label .. " has an invalid authority or embedded credentials")
    end
    local host: string
    local port_str: string? = nil
    if authority:sub(1, 1) == "[" then
        local bracketed, port_tail = authority:match("^(%[[^%]]+%])(.*)$")
        if not bracketed then
            return nil, nil, invalid(label .. " has malformed IPv6 bracket syntax")
        end
        host = string.lower(bracketed)
        if type(port_tail) == "string" and port_tail ~= "" then
            local p = (port_tail :: string):match("^:(%d+)$")
            if not p then
                return nil, nil, invalid(label .. " has invalid port")
            end
            port_str = p
        end
    elseif authority:find(":", 1, true) then
        local raw_h, p = authority:match("^([^:]+):(%d+)$")
        if not raw_h or not p then
            return nil, nil, invalid(label .. " has an invalid host or port")
        end
        host = string.lower(raw_h)
        port_str = p
    else
        host = string.lower(authority)
    end

    if host == "" or host:sub(-1) == "." then
        return nil, nil, invalid(label .. " has an invalid or trailing-dot host")
    end
    if port_str ~= nil then
        local p_num = tonumber(port_str)
        if not p_num or p_num < 1 or p_num > 65535 then
            return nil, nil, invalid(label .. " has out-of-range port")
        end
        if require_port_443 and p_num ~= 443 then
            return nil, nil, invalid(label .. " must use HTTPS port 443")
        end
    end
    if M.is_private_or_reserved_host(host) then
        return nil, nil, invalid(label .. " targets a blocked private, metadata, or non-canonical host")
    end
    return host, port_str, nil
end

-- Strict public HTTPS origin validator for endpoint_api / endpoint_verify overrides.
function M.validate_override_origin(raw: any, label: string?): (string?, error?)
    local lbl = label or "Twilio endpoint override"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local override = trim(raw):gsub("/+$", "")
    if override == "" or #override > 2048 then
        return nil, invalid(lbl .. " is empty or too long")
    end
    if override:find("[%c%s@#\\?]") then
        return nil, invalid(lbl .. " contains disallowed characters")
    end
    local scheme, rest = override:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid(lbl .. " must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or (tail ~= nil and tail ~= "") then
        return nil, invalid(lbl .. " must be a clean https:// origin without path")
    end
    local host, port_str, a_err = validate_https_authority(authority :: string, lbl, false)
    if not host then return nil, a_err end
    if port_str and port_str ~= "443" then
        return "https://" .. (host :: string) .. ":" .. port_str, nil
    end
    return "https://" .. (host :: string), nil
end

-- Strict public HTTPS URL validator for optional status_callback webhooks.
function M.validate_public_https_url(raw: any, label: string?): (string?, error?)
    local lbl = label or "status_callback"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be an https:// URL string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid(lbl .. " is empty or too long")
    end
    if value:find("[%c%s@#\\]") then
        return nil, invalid(lbl .. " contains disallowed characters, userinfo, or fragment")
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid(lbl .. " must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority then
        return nil, invalid(lbl .. " is missing authority")
    end
    local host, port_str, a_err = validate_https_authority(authority :: string, lbl, false)
    if not host then return nil, a_err end
    local path_part, query_part = (tail or ""):match("^([^%?]*)(.*)$")
    local path = path_part or ""
    if path ~= "" and has_traversal(path) then
        return nil, invalid(lbl .. " must not contain path traversal segments")
    end
    local origin = "https://" .. (host :: string) .. ((port_str and port_str ~= "443") and (":" .. port_str) or "")
    return origin .. path .. (query_part or ""), nil
end

function M.configured_override_origin(key: string): (string?, error?)
    local default_origin = key == "verify" and M.DEFAULT_VERIFY_ORIGIN or M.DEFAULT_API_ORIGIN
    local raw, err = configured_endpoint_raw(key)
    if err then return nil, err end
    if not raw or string.lower(raw :: string) == default_origin then
        return nil, nil
    end
    return M.validate_override_origin(raw, "Twilio endpoint_" .. key .. " override")
end

function M.resolve_api_origin(): (string?, error?)
    local override, ov_err = M.configured_override_origin("api")
    if ov_err then return nil, ov_err end
    if override then return override, nil end
    return M.DEFAULT_API_ORIGIN, nil
end

function M.resolve_verify_origin(): (string?, error?)
    local override, ov_err = M.configured_override_origin("verify")
    if ov_err then return nil, ov_err end
    if override then return override, nil end
    return M.DEFAULT_VERIFY_ORIGIN, nil
end

local function validate_pinned_url(
    raw: any,
    endpoint_key: string,
    official_host: string,
    required_path_prefix: string,
    label: string
): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid(label .. " URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid(label .. " URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid(label .. " URL must not embed credentials")
    end

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/]+)")
    if auth_any and M.is_metadata_host(extract_host_from_authority(auth_any)) then
        return nil, invalid(label .. " URL targets a blocked cloud metadata host")
    end

    local override, ov_err = M.configured_override_origin(endpoint_key)
    if ov_err then return nil, ov_err end
    if override then
        local ov_str = override :: string
        local prefix = ov_str .. "/"
        if value:sub(1, #prefix) == prefix then
            local rest = value:sub(#ov_str + 1)
            local path_part = rest:match("^([^%?]*)") or ""
            if path_part:sub(1, #required_path_prefix) ~= required_path_prefix or has_traversal(path_part) then
                return nil, invalid(label .. " URL path must start with " .. required_path_prefix .. " without traversal")
            end
            return value, nil
        end
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid(label .. " URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid(label .. " URL is missing authority")
    end
    local host, _port, a_err = validate_https_authority(authority :: string, label .. " URL", true)
    if not host then return nil, a_err end
    if host ~= official_host then
        return nil, invalid(label .. " URL host must be " .. official_host .. ", got: " .. (host :: string))
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path = path_part or ""
    if path:sub(1, #required_path_prefix) ~= required_path_prefix or has_traversal(path) then
        return nil, invalid(label .. " URL path must start with " .. required_path_prefix .. " without traversal")
    end
    return "https://" .. official_host .. path .. (query_part or ""), nil
end

function M.validate_api_url(raw: any): (string?, error?)
    return validate_pinned_url(raw, "api", "api.twilio.com", "/2010-04-01/", "Twilio API")
end

function M.validate_verify_url(raw: any): (string?, error?)
    return validate_pinned_url(raw, "verify", "verify.twilio.com", "/v2/", "Twilio Verify")
end

function M.build_api_url(origin: string, path: string, query: string?): (string?, error?)
    if type(origin) ~= "string" or origin == "" then
        return nil, invalid("Twilio API origin is required")
    end
    if type(path) ~= "string" or path:sub(1, 12) ~= "/2010-04-01/" then
        return nil, invalid("Twilio API path must start with /2010-04-01/")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Twilio API path contains disallowed characters or traversal")
    end
    local full = origin:gsub("/+$", "") .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_api_url(full)
end

function M.build_verify_url(origin: string, path: string, query: string?): (string?, error?)
    if type(origin) ~= "string" or origin == "" then
        return nil, invalid("Twilio Verify origin is required")
    end
    if type(path) ~= "string" or path:sub(1, 4) ~= "/v2/" then
        return nil, invalid("Twilio Verify path must start with /v2/")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Twilio Verify path contains disallowed characters or traversal")
    end
    local full = origin:gsub("/+$", "") .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_verify_url(full)
end

-- Strictly pins Twilio next_page_uri relative cursor paths to
-- /2010-04-01/Accounts/<account_sid>/<resource>.json(?...)? without traversal or authority injection.
function M.validate_next_page_uri(raw: any, account_sid: string, resource_name: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("next_page_uri must be a string")
    end
    local v = trim(raw)
    if v == "" or #v > 2048 then
        return nil, invalid("next_page_uri is empty or too long")
    end
    if v:find("[%c%s@#\\]") or v:find("://", 1, true) then
        return nil, invalid("next_page_uri must be a relative Twilio API path without scheme, whitespace, or fragment")
    end
    local path_part, query_part = v:match("^([^%?]*)(.*)$")
    local expected_path = "/2010-04-01/Accounts/" .. account_sid .. "/" .. resource_name .. ".json"
    if path_part ~= expected_path or has_traversal(path_part or "") then
        return nil, invalid("next_page_uri must be strictly pinned to " .. expected_path)
    end
    return expected_path .. (query_part or ""), nil
end

-- Strictly validates Twilio Verify v2 meta.next_page_url (either absolute on the
-- pinned Verify origin or relative /v2/Services?...) and returns the normalized
-- relative /v2/Services(?...)? path.
function M.validate_verify_next_page_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("next_page_url must be a string")
    end
    local v = trim(raw)
    if v == "" or #v > 2048 then
        return nil, invalid("next_page_url is empty or too long")
    end
    if v:find("[%c%s@#\\]") then
        return nil, invalid("next_page_url contains disallowed characters")
    end
    local rel = v
    if v:find("://", 1, true) then
        local valid_full, v_err = M.validate_verify_url(v)
        if not valid_full then return nil, v_err end
        local after_auth = (valid_full :: string):match("^[A-Za-z][A-Za-z0-9%+%.%-]*://[^/]+(.*)$")
        if not after_auth then
            return nil, invalid("next_page_url is missing path")
        end
        rel = after_auth :: string
    end
    local path_part, query_part = rel:match("^([^%?]*)(.*)$")
    if path_part ~= "/v2/Services" or has_traversal(path_part or "") then
        return nil, invalid("next_page_url must be strictly pinned to /v2/Services")
    end
    return "/v2/Services" .. (query_part or ""), nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts caller secrets (Auth Token, API Key Secret, Basic base64, Verify OTP codes),
-- Authorization headers, and credential-like key=value patterns before returning errors.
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
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*:%s*[Bb][Aa][Ss][Ii][Cc]%s+[^%s\"';,%)%]}]+", "Authorization: Basic [REDACTED]")
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*:%s*[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Authorization: Bearer [REDACTED]")
    out = out:gsub("([Bb][Aa][Ss][Ii][Cc]%s+)([A-Za-z0-9%+/=]+)", function(prefix: string, tok: string): string
        if #tok >= 16 or tok:find("[0-9%+/=]") ~= nil or (#tok >= 8 and tok:find("[a-z][A-Z]") ~= nil) then
            return prefix .. "[REDACTED]"
        end
        return prefix .. tok
    end)
    out = out:gsub("([Bb][Ee][Aa][Rr][Ee][Rr]%s+)([^%s\"';,%)%]}]+)", function(prefix: string, tok: string): string
        if #tok >= 16 or tok:find("[0-9%._%-%+/=]") ~= nil or (#tok >= 8 and tok:find("[a-z][A-Z]") ~= nil) then
            return prefix .. "[REDACTED]"
        end
        return prefix .. tok
    end)
    out = out:gsub("([Aa][Uu][Tt][Hh]_?[Tt][Oo][Kk][Ee][Nn]%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    out = out:gsub("([Aa][Pp][Ii]_?[Kk][Ee][Yy]_?[Ss][Ee][Cc][Rr][Ee][Tt]%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    return out
end

-- Suppresses raw upstream 5xx bodies completely so internal stack traces or HTML
-- error pages are never echoed to callers or logs.
function M.redact_5xx_error(status: number): (string, string)
    return "Twilio API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M

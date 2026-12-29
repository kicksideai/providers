-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin & versioned path pinning for Meta WhatsApp Business Cloud API
-- (https://graph.facebook.com/v<major>.<minor>/...), canonical RFC 4291 8-hextet IPv6 +
-- non-canonical numeric IPv4 + private/metadata/trailing-dot checks on endpoint_api
-- overrides and public media links, strict E.164 & recipient prefix allowlist validation,
-- WAMID/template/language validators, and secret/5xx redaction.

local endpoints = require("endpoints")

local M = {}

M.DEFAULT_ORIGIN = "https://graph.facebook.com"
M.DEFAULT_API_VERSION = "v22.0"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.whatsapp:endpoints"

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
    if a == 100 and b >= 64 and b <= 127 then return true end -- 100.64.0.0/10 CGNAT + Alibaba IMDS
    if a == 192 and b == 0 and (c == 0 or c == 2) then return true end
    if a == 198 and (b == 18 or b == 19) then return true end
    if a >= 224 then return true end -- multicast/reserved/broadcast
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

local function fmt_ipv4_pair(hi: number, lo: number): string
    return string.format(
        "%d.%d.%d.%d",
        math.floor(hi / 256),
        hi % 256,
        math.floor(lo / 256),
        lo % 256
    )
end

-- Extracts all embedded IPv4 addresses from special-purpose IPv6 encodings:
--   * IPv4-compatible (::/96, excluding :: and ::1)
--   * IPv4-mapped (::ffff:0:0/96)
--   * RFC 2765 IPv4-translated (::ffff:0:0:0/96)
--   * NAT64 well-known (64:ff9b::/96) and local-use (64:ff9b:1::/48)
--   * 6to4 (2002::/16 — embedded IPv4 in hextets 2..3)
--   * Teredo (2001:0000::/32 — server IPv4 in hextets 3..4 and XOR-0xffff client IPv4 in hextets 7..8)
local function embedded_ipv4s_from_hextets(h: { number }): { string }
    local out: { string } = {}
    local is_v4_compat = h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0
    local is_v4_mapped = h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0xffff
    local is_v4_translated = h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0xffff and h[6] == 0
    local is_nat64_wk = h[1] == 0x0064 and h[2] == 0xff9b and h[3] == 0 and h[4] == 0 and h[5] == 0 and h[6] == 0
    local is_nat64_local = h[1] == 0x0064 and h[2] == 0xff9b and h[3] == 0x0001
    if is_v4_compat or is_v4_mapped or is_v4_translated or is_nat64_wk or is_nat64_local then
        if not (is_v4_compat and h[7] == 0 and (h[8] == 0 or h[8] == 1)) then
            out[#out + 1] = fmt_ipv4_pair(h[7], h[8])
        end
    end
    if h[1] == 0x2002 then
        out[#out + 1] = fmt_ipv4_pair(h[2], h[3])
    end
    if h[1] == 0x2001 and h[2] == 0x0000 then
        out[#out + 1] = fmt_ipv4_pair(h[3], h[4])
        out[#out + 1] = fmt_ipv4_pair(0xffff - h[7], 0xffff - h[8])
    end
    return out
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
        for _, embedded in ipairs(embedded_ipv4s_from_hextets(hextets)) do
            if M.is_metadata_host(embedded) then return true end
        end
        if hextets[1] >= 0xfe80 and hextets[1] <= 0xfebf then return true end
        if hextets[1] == 0xfd00 and hextets[2] == 0x0ec2 then return true end
        return false
    end
    if bare:sub(1, 8) == "169.254." then return true end
    if bare == "100.100.100.200" then return true end
    return false
end

function M.is_private_or_metadata_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" then return true end
    if M.is_metadata_host(h) then return true end
    local bare = h:gsub("^%[", ""):gsub("%]$", ""):gsub("%.+$", "")
    if bare == "" then return true end
    if PRIVATE_EXACT_HOSTS[bare] then return true end
    if bare:sub(-10) == ".localhost" or bare:sub(-6) == ".local"
        or bare:sub(-9) == ".internal" or bare:sub(-12) == ".localdomain" then
        return true
    end
    if is_non_canonical_numeric_ipv4(bare) then return true end
    local a, b, c, d = parse_canonical_ipv4(bare)
    if a then
        return is_private_or_reserved_ipv4(a :: number, b :: number, c :: number, d :: number)
    end
    if bare:find(":", 1, true) then
        local hextets = parse_ipv6_hextets(bare)
        if not hextets then return true end
        for _, embedded in ipairs(embedded_ipv4s_from_hextets(hextets)) do
            if M.is_private_or_metadata_host(embedded) then return true end
        end
        local all_zero = true
        for i = 1, 7 do
            if hextets[i] ~= 0 then
                all_zero = false
                break
            end
        end
        if all_zero and (hextets[8] == 0 or hextets[8] == 1) then return true end -- :: or ::1
        if hextets[1] >= 0xfe80 and hextets[1] <= 0xfebf then return true end -- link-local
        if hextets[1] >= 0xfec0 and hextets[1] <= 0xfeff then return true end -- site-local
        if hextets[1] >= 0xfc00 and hextets[1] <= 0xfdff then return true end -- ULA fc00::/7
        if hextets[1] >= 0xff00 then return true end -- multicast
        return false
    end
    -- Reject single-label hostnames without dots (e.g. internal cluster/Docker names)
    if not bare:find(".", 1, true) then
        return true
    end
    return false
end

-- Strict digits-only validator for phone_number_id, waba_id, media_id, template_id.
function M.validate_numeric_id(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string of digits")
    end
    local v = trim(raw)
    if #v < 1 or #v > 64 or not v:match("^[0-9]+$") then
        return nil, invalid(label .. " must contain digits only (1–64 digits)")
    end
    return v, nil
end

-- Strict Meta Graph API version validator: ^v%d+%.%d+$ (default "v22.0").
function M.validate_api_version(raw: any): (string?, error?)
    if raw == nil then
        return M.DEFAULT_API_VERSION, nil
    end
    if type(raw) ~= "string" then
        return nil, invalid("api_version must be a string matching ^v%d+%.%d+$")
    end
    local v = trim(raw)
    if v == "" then
        return M.DEFAULT_API_VERSION, nil
    end
    if #v > 12 or not v:match("^v%d+%.%d+$") then
        return nil, invalid("api_version must match ^v%d+%.%d+$ (e.g. v22.0)")
    end
    return v, nil
end

-- Strict ITU-T E.164 validator returning canonical digits-only string (7..15 digits,
-- no leading zero) accepted by WhatsApp Cloud API.
function M.validate_e164(raw: any, label: string?): (string?, error?)
    local lbl = label or "recipient"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be an E.164 phone number string")
    end
    local v = trim(raw)
    if v:sub(1, 1) == "+" then
        v = v:sub(2)
    end
    if #v < 7 or #v > 15 or not v:match("^[1-9][0-9]+$") then
        return nil, invalid(lbl .. " must be a valid E.164 phone number (7–15 digits, optional leading '+')")
    end
    return v, nil
end

-- Fail-closed CSV allowlist parser for allowed_recipient_prefixes.
-- Nil or empty string -> unrestricted ({}, {}, nil); non-string -> errors.INVALID.
function M.parse_recipient_prefixes(raw: any): ({ string }, error?)
    if raw == nil then return {}, nil end
    if type(raw) ~= "string" then
        return {}, invalid("allowed_recipient_prefixes must be a comma-separated string")
    end
    local text = trim(raw)
    if text == "" then return {}, nil end
    local set: { [string]: boolean } = {}
    local list: { string } = {}
    for part in (text .. ","):gmatch("([^,]*),") do
        local cleaned = trim(part)
        if cleaned ~= "" then
            if cleaned:sub(1, 1) == "+" then
                cleaned = cleaned:sub(2)
            end
            if #cleaned < 1 or #cleaned > 15 or not cleaned:match("^[1-9][0-9]*$") then
                return {}, invalid("allowed_recipient_prefixes entry '" .. part .. "' must be 1–15 digits (optional leading '+')")
            end
            if not set[cleaned] then
                set[cleaned] = true
                list[#list + 1] = cleaned
            end
        end
    end
    if #list == 0 then
        return {}, invalid("allowed_recipient_prefixes contains no valid entries")
    end
    table.sort(list)
    return list, nil
end

function M.recipient_is_allowed(e164_digits: string, prefixes: { string }?): boolean
    if type(prefixes) ~= "table" or #prefixes == 0 then
        return true
    end
    for _, prefix in ipairs(prefixes) do
        if type(prefix) == "string" and prefix ~= "" and e164_digits:sub(1, #prefix) == prefix then
            return true
        end
    end
    return false
end

-- Validates a WhatsApp message ID (e.g. wamid.HBgLM...).
function M.validate_wamid(raw: any, label: string?): (string?, error?)
    local lbl = label or "wamid"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 256 then
        return nil, invalid(lbl .. " must be between 1 and 256 characters")
    end
    if v:find("[%c%s/?#\\]") or not v:match("^[A-Za-z0-9_.=:%-%+]+$") then
        return nil, invalid(lbl .. " contains disallowed characters")
    end
    return v, nil
end

-- Validates a WhatsApp template name.
function M.validate_template_name(raw: any, label: string?): (string?, error?)
    local lbl = label or "template_name"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 512 then
        return nil, invalid(lbl .. " must be between 1 and 512 characters")
    end
    if not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(lbl .. " must match ^[A-Za-z0-9_-]+$")
    end
    return v, nil
end

-- Validates a WhatsApp language code (e.g. en_US, en, pt_BR).
function M.validate_language_code(raw: any, label: string?): (string?, error?)
    local lbl = label or "language_code"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    local ok = v:match("^[A-Za-z][A-Za-z][A-Za-z]?$") ~= nil
        or v:match("^[A-Za-z][A-Za-z][A-Za-z]?[_%-][A-Za-z0-9]+$") ~= nil
    if #v < 2 or #v > 16 or not ok then
        return nil, invalid(lbl .. " must be a valid WhatsApp language code (e.g. en_US, en, pt_BR)")
    end
    return v, nil
end

-- Validates a Graph API paging cursor token.
function M.validate_cursor(raw: any, label: string?): (string?, error?)
    local lbl = label or "after"
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 1024 or v:find("[%c%s?#\\]") then
        return nil, invalid(lbl .. " contains disallowed characters")
    end
    return v, nil
end

-- Strict err:kind() check so PERMISSION_DENIED on endpoints.get NEVER falls back
-- to the public Graph API origin.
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

local function configured_endpoint_raw(): (string?, error?)
    local ep = M._endpoints
    if type(ep) ~= "table" or type(ep.get) ~= "function" then
        return nil, nil
    end
    local ok, raw, call_err = pcall(ep.get, ENDPOINTS_ENTRY, "api")
    if not ok then
        if is_missing_endpoint_error(raw) then return nil, nil end
        if type(raw) == "userdata" then return nil, raw :: error end
        return nil, errors.new({ kind = errors.INTERNAL, message = "WhatsApp endpoint override lookup failed: " .. tostring(raw) })
    end
    if call_err ~= nil then
        if is_missing_endpoint_error(call_err) then return nil, nil end
        if type(call_err) == "userdata" then return nil, call_err :: error end
        return nil, errors.new({ kind = errors.INTERNAL, message = "WhatsApp endpoint override lookup failed: " .. tostring(call_err) })
    end
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("WhatsApp endpoint_api override must be a string")
    end
    local cleaned = trim(raw):gsub("/+$", "")
    if cleaned == "" then
        return nil, invalid("WhatsApp endpoint_api override must not be empty")
    end
    return cleaned, nil
end

-- Strict override origin validation: HTTPS only, non-private, non-metadata,
-- no leading-zero octal/shorthand/hex/integer IPv4, no trailing dots, no userinfo/fragments/traversal.
local function validate_override_origin(override: string): (string?, error?)
    if override:find("[%c%s@#\\?]") then
        return nil, invalid("WhatsApp endpoint_api override contains disallowed characters")
    end
    local scheme, rest = override:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("WhatsApp endpoint_api override must use https://")
    end
    if has_traversal(rest :: string) then
        return nil, invalid("WhatsApp endpoint_api override contains disallowed path or traversal sequences")
    end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or (tail ~= nil and tail ~= "") then
        return nil, invalid("WhatsApp endpoint_api override must be a clean origin without path")
    end
    local host = extract_host_from_authority(authority :: string)
    if host == "" or host:sub(-1) == "." then
        return nil, invalid("WhatsApp endpoint_api override has an invalid or trailing-dot host")
    end
    if (authority :: string):sub(1, 1) == "[" then
        local bracketed, port_tail = (authority :: string):match("^(%[[^%]]+%])(.*)$")
        if not bracketed then
            return nil, invalid("WhatsApp endpoint_api override has malformed IPv6 bracket syntax")
        end
        if port_tail ~= "" and port_tail ~= ":443" then
            return nil, invalid("WhatsApp endpoint_api override must use HTTPS port 443")
        end
    elseif (authority :: string):find(":", 1, true) then
        local _, p_str = (authority :: string):match("^([^:]+):(%d+)$")
        if not p_str or tonumber(p_str) ~= 443 then
            return nil, invalid("WhatsApp endpoint_api override must use HTTPS port 443")
        end
    end
    if M.is_private_or_metadata_host(host) then
        return nil, invalid("WhatsApp endpoint_api override targets a private, metadata, or non-canonical host")
    end
    -- Normalize explicit default :443 so override matches normalized reply.url without :443.
    return "https://" .. host, nil
end

function M.configured_override_origin(): (string?, error?)
    local raw, err = configured_endpoint_raw()
    if err then return nil, err end
    if not raw or raw == M.DEFAULT_ORIGIN then
        return nil, nil
    end
    return validate_override_origin(raw :: string)
end

function M.is_allowed_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" or h:sub(-1) == "." then return false end
    return h == "graph.facebook.com"
end

function M.is_allowed_path(path: string): boolean
    if type(path) ~= "string" or path == "" then return false end
    if has_traversal(path) then return false end
    return path:match("^/v%d+%.%d+/") ~= nil
end

function M.resolve_origin(): (string?, error?)
    local override, ov_err = M.configured_override_origin()
    if ov_err then return nil, ov_err end
    if override then return override, nil end
    return M.DEFAULT_ORIGIN, nil
end

-- Validates a public HTTPS media URL passed to whatsapp_send_media / send_template.
function M.validate_public_media_url(raw: any, label: string?): (string?, error?)
    local lbl = label or "link"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be an HTTPS URL string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid(lbl .. " is empty or exceeds maximum length of 2048 characters")
    end
    if value:find("[%c%s@#\\]") then
        return nil, invalid(lbl .. " contains disallowed characters, userinfo, or fragment")
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid(lbl .. " must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority then
        return nil, invalid(lbl .. " is missing authority")
    end
    local host = extract_host_from_authority(authority :: string)
    if host == "" or host:sub(-1) == "." then
        return nil, invalid(lbl .. " has an invalid or trailing-dot host")
    end
    if (authority :: string):sub(1, 1) == "[" then
        local bracketed, port_tail = (authority :: string):match("^(%[[^%]]+%])(.*)$")
        if not bracketed then
            return nil, invalid(lbl .. " has malformed IPv6 bracket syntax")
        end
        if port_tail ~= "" and port_tail ~= ":443" then
            return nil, invalid(lbl .. " must use HTTPS port 443")
        end
    elseif (authority :: string):find(":", 1, true) then
        local _, p_str = (authority :: string):match("^([^:]+):(%d+)$")
        if not p_str or tonumber(p_str) ~= 443 then
            return nil, invalid(lbl .. " must use HTTPS port 443")
        end
    end
    if M.is_private_or_metadata_host(host) then
        return nil, invalid(lbl .. " targets a private, metadata, or non-canonical host")
    end
    local path_part = (tail or ""):match("^([^%?]*)") or ""
    if path_part ~= "" and has_traversal(path_part) then
        return nil, invalid(lbl .. " contains path traversal segments")
    end
    return value, nil
end

-- Validates an outbound Meta Graph API URL against HTTPS:443 graph.facebook.com
-- (or validated HTTPS non-private endpoint_api override) and strictly requires a
-- versioned path prefix /v<major>.<minor>/ without traversal.
function M.validate_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("WhatsApp API URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid("WhatsApp API URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("WhatsApp API URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("WhatsApp API URL must not embed credentials")
    end

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/%?#]+)")
    if auth_any and M.is_private_or_metadata_host(extract_host_from_authority(auth_any)) then
        return nil, invalid("WhatsApp API URL targets a private, metadata, or non-canonical host")
    end

    local override, ov_err = M.configured_override_origin()
    if ov_err then return nil, ov_err end
    if override then
        local ov_str = override :: string
        local ov_port = ov_str .. ":443"
        local matched_rest: string? = nil
        if value:sub(1, #ov_str + 1) == (ov_str .. "/") then
            matched_rest = value:sub(#ov_str + 1)
        elseif value:sub(1, #ov_port + 1) == (ov_port .. "/") then
            matched_rest = value:sub(#ov_port + 1)
        end
        if matched_rest then
            local path_part, query_part = (matched_rest :: string):match("^([^%?]*)(.*)$")
            if not M.is_allowed_path(path_part or "") then
                return nil, invalid("WhatsApp API URL path must start with /v<major>.<minor>/ without traversal")
            end
            return ov_str .. (path_part or "") .. (query_part or ""), nil
        end
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("WhatsApp API URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("WhatsApp API URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("WhatsApp API URL must not embed credentials")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("WhatsApp API URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("WhatsApp API URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or authority)
    if not M.is_allowed_host(host) then
        return nil, invalid("WhatsApp API URL host must be graph.facebook.com: " .. host)
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if not M.is_allowed_path(path) then
        return nil, invalid("WhatsApp API URL path must start with /v<major>.<minor>/ without traversal")
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_api_url(origin: string, path: string, query: string?): (string?, error?)
    if type(origin) ~= "string" or origin == "" then
        return nil, invalid("WhatsApp API origin is required")
    end
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("WhatsApp API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or not M.is_allowed_path(path) then
        return nil, invalid("WhatsApp API path contains disallowed characters, invalid version prefix, or traversal")
    end
    local full = origin:gsub("/+$", "") .. path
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

-- Redacts caller secrets (access_token, app_secret, webhook_verify_token),
-- Authorization / Bearer headers, Meta EAA... tokens, and query tokens.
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
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*:%s*[^%c\"';,%)%]}]+", "Authorization: [REDACTED]")
    out = out:gsub('(["\']?[Aa][Cc][Cc][Ee][Ss][Ss]_[Tt][Oo][Kk][Ee][Nn]["\']?%s*[:=]%s*")[^"]*"', '%1[REDACTED]"')
    out = out:gsub("(['\"]?[Aa][Cc][Cc][Ee][Ss][Ss]_[Tt][Oo][Kk][Ee][Nn]['\"]?%s*[:=]%s*')[^']*'", "%1[REDACTED]'")
    out = out:gsub("([Aa][Cc][Cc][Ee][Ss][Ss]_[Tt][Oo][Kk][Ee][Nn]%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    out = out:gsub('(["\']?[Aa][Pp][Pp]_[Ss][Ee][Cc][Rr][Ee][Tt]["\']?%s*[:=]%s*")[^"]*"', '%1[REDACTED]"')
    out = out:gsub("([Aa][Pp][Pp]_[Ss][Ee][Cc][Rr][Ee][Tt]%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    out = out:gsub("EAA[A-Za-z0-9_%-%+/=]+", "[REDACTED]")
    return out
end

-- Redacts raw upstream 5xx bodies completely so internal stack traces or HTML
-- error pages are never echoed to callers or logs.
function M.redact_5xx_error(status: number): (string, string)
    return "WhatsApp Cloud API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M

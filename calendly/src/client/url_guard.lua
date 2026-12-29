-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 Calendly REST API v2 origin, path, and resource URI pinning:
--   origin -> https://api.calendly.com
-- Uses RFC 3986 authority parsing (^([^/%?#]+)(.*)$), blocks private/loopback/
-- CGNAT/metadata/non-canonical IPv4/RFC 4291 IPv6 hosts, validates every Calendly
-- resource URI (organization, user, event_type, scheduled_event, invitee),
-- validates RFC3339 timestamps & fixed-width UTC RFC3339NANO versions, enforces
-- allowed_invitee_domains, and provides prose-safe secret redaction.

local time = require("time")

local M = {}

M.API_ORIGIN = "https://api.calendly.com"
M.API_HOST = "api.calendly.com"
M.FIXED_RFC3339NANO_UTC = "2006-01-02T15:04:05.000000000Z"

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

local URI_PREFIX_BY_KIND: { [string]: string } = {
    organization = "/organizations/",
    user = "/users/",
    event_type = "/event_types/",
    scheduled_event = "/scheduled_events/",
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

-- Strict Calendly UUID / resource segment validator (no traversal, no slashes/spaces/control chars).
function M.validate_uuid(raw: any, label: string?): (string?, error?)
    local lbl = label or "uuid"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 128 or not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(lbl .. " must match ^[A-Za-z0-9_-]{1,128}$")
    end
    return v, nil
end

-- Strict Calendly resource URI validator pinned to https://api.calendly.com(:443)?/...
-- Supported kinds: "organization", "user", "event_type", "scheduled_event", "invitee".
-- Returns (canonical_uri, primary_uuid, err) or for invitee (canonical_uri, invitee_uuid, err, event_uuid).
function M.validate_calendly_uri(raw: any, expected_kind: string): (string?, string?, error?, string?)
    if type(raw) ~= "string" then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI must be a string"), nil
    end
    local value = trim(raw)
    if value == "" or #value > 512 then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI is empty or too long"), nil
    end
    if value:find("[%c%s#\\@%?]") then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI contains disallowed characters"), nil
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI must use https://"), nil
    end
    -- RFC 3986 strict authority split
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or not tail then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI is missing authority"), nil
    end
    if (authority :: string):find("[%%@]") then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI authority is invalid"), nil
    end
    if M.is_private_or_blocked_host(extract_host_from_authority(authority :: string)) then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI targets a blocked host"), nil
    end
    local raw_host, port = (authority :: string):match("^([^:]+):(%d+)$")
    if (authority :: string):find(":", 1, true) and not port then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI has an invalid host or port"), nil
    end
    if port and tonumber(port) ~= 443 then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI must use HTTPS port 443"), nil
    end
    local host = string.lower(raw_host or (authority :: string))
    if host ~= M.API_HOST then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI host must be api.calendly.com"), nil
    end
    local path = tail :: string
    if has_traversal(path) then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI path must not contain traversal"), nil
    end
    if expected_kind == "invitee" then
        local ev_id, inv_id = path:match("^/scheduled_events/([A-Za-z0-9_%-]+)/invitees/([A-Za-z0-9_%-]+)$")
        if not ev_id or not inv_id or #ev_id > 128 or #inv_id > 128 then
            return nil, nil, invalid("Calendly invitee URI must match https://api.calendly.com/scheduled_events/<uuid>/invitees/<uuid>"), nil
        end
        return M.API_ORIGIN .. "/scheduled_events/" .. ev_id .. "/invitees/" .. inv_id, inv_id, nil, ev_id
    end
    local prefix = URI_PREFIX_BY_KIND[expected_kind]
    if not prefix then
        return nil, nil, invalid("Unsupported Calendly resource kind: " .. tostring(expected_kind)), nil
    end
    if path:sub(1, #prefix) ~= prefix then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI must start with https://api.calendly.com" .. prefix), nil
    end
    local id_part = path:sub(#prefix + 1)
    if #id_part < 1 or #id_part > 128 or not id_part:match("^[A-Za-z0-9_%-]+$") then
        return nil, nil, invalid("Calendly " .. expected_kind .. " URI has an invalid resource identifier"), nil
    end
    return M.API_ORIGIN .. prefix .. id_part, id_part, nil, nil
end

-- Accepts either a bare Calendly UUID or a strict https://api.calendly.com/<kind>/<uuid> URI.
function M.validate_calendly_id_or_uri(raw: any, expected_kind: string, label: string?): (string?, string?, error?)
    local lbl = label or expected_kind
    if type(raw) ~= "string" then
        return nil, nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if v == "" then
        return nil, nil, invalid(lbl .. " is required")
    end
    if v:find("://", 1, true) or v:find("/", 1, true) then
        local uri, id, err = M.validate_calendly_uri(v, expected_kind)
        return uri, id, err
    end
    local prefix = URI_PREFIX_BY_KIND[expected_kind]
    if not prefix then
        return nil, nil, invalid("Unsupported Calendly resource kind: " .. tostring(expected_kind))
    end
    local id, id_err = M.validate_uuid(v, lbl)
    if not id then return nil, nil, id_err end
    return M.API_ORIGIN .. prefix .. (id :: string), id, nil
end

-- Strict Calendly access_mode: read_only | read_write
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

-- Strict Calendly timeout_seconds: integer string strictly 5..120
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

-- Validates optional comma-separated lowercase domain allowlist (e.g. "acme.com,partner.org").
function M.validate_allowed_invitee_domains(raw: any): ({ string }?, error?)
    if raw == nil then return {}, nil end
    if type(raw) ~= "string" then
        return nil, invalid("allowed_invitee_domains must be a comma-separated string of domain names")
    end
    if raw:find("[%c]") then
        return nil, invalid("allowed_invitee_domains must not contain control characters")
    end
    local s = trim(raw)
    if s == "" then return {}, nil end
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    for token in (s .. ","):gmatch("([^,]*),") do
        local dom = string.lower(trim(token))
        if dom == "" then
            return nil, invalid("allowed_invitee_domains must not contain empty entries")
        end
        if #dom < 4 or #dom > 253 or dom:find("[%s%*]") then
            return nil, invalid("allowed_invitee_domains contains invalid domain: " .. dom)
        end
        if dom:sub(1, 1) == "." or dom:sub(-1) == "." or dom:find("..", 1, true) or not dom:find(".", 1, true) then
            return nil, invalid("allowed_invitee_domains contains invalid domain: " .. dom)
        end
        if not dom:match("^[a-z0-9%.%-]+$") then
            return nil, invalid("allowed_invitee_domains contains disallowed characters: " .. dom)
        end
        for lbl in dom:gmatch("[^%.]+") do
            if #lbl > 63 or lbl:sub(1, 1) == "-" or lbl:sub(-1) == "-" then
                return nil, invalid("allowed_invitee_domains contains invalid label in domain: " .. dom)
            end
        end
        if not seen[dom] then
            seen[dom] = true
            out[#out + 1] = dom
            if #out > 50 then
                return nil, invalid("allowed_invitee_domains supports at most 50 domains")
            end
        end
    end
    return out, nil
end

function M.extract_email_domain(email: string): string?
    local _, domain = email:match("^([^@]+)@([^@]+)$")
    if type(domain) ~= "string" or domain == "" then return nil end
    return string.lower(domain)
end

function M.is_invitee_domain_allowed(email: string, allowed_domains: { string }?): boolean
    if type(allowed_domains) ~= "table" or #allowed_domains == 0 then
        return true
    end
    local dom = M.extract_email_domain(email)
    if not dom then return false end
    for _, allowed in ipairs(allowed_domains) do
        if dom == string.lower(allowed) then
            return true
        end
    end
    return false
end

-- Strict RFC3339 / RFC3339NANO parsing into fixed-width UTC RFC3339NANO.
function M.normalize_rfc3339nano_utc(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" or s:find("[%c%s]") then return nil end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed:utc():format(M.FIXED_RFC3339NANO_UTC)
    end
    return nil
end

function M.validate_rfc3339(raw: any, label: string): (string?, any?, error?)
    if type(raw) ~= "string" then
        return nil, nil, invalid(label .. " must be an RFC3339 timestamp string")
    end
    local s = trim(raw)
    if s == "" or s:find("[%c%s]") then
        return nil, nil, invalid(label .. " must be a valid RFC3339 timestamp")
    end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if err or not parsed then
        return nil, nil, invalid(label .. " must be a valid RFC3339 timestamp")
    end
    return parsed:utc():format(time.RFC3339), parsed, nil
end

function M.is_allowed_api_path(path: string): boolean
    if type(path) ~= "string" or path == "" or path:sub(1, 1) ~= "/" then
        return false
    end
    if has_traversal(path) then return false end
    if path == "/users/me" then return true end
    if path == "/event_types" or path:match("^/event_types/[A-Za-z0-9_%-]+$") then return true end
    if path == "/scheduled_events"
        or path:match("^/scheduled_events/[A-Za-z0-9_%-]+$")
        or path:match("^/scheduled_events/[A-Za-z0-9_%-]+/invitees$")
        or path:match("^/scheduled_events/[A-Za-z0-9_%-]+/cancellation$") then
        return true
    end
    if path == "/event_type_available_times" then return true end
    if path == "/organization_memberships" then return true end
    if path == "/scheduling_links" then return true end
    if path == "/invitee_no_shows" then return true end
    return false
end

-- Validates an outbound Calendly REST API v2 URL strictly against HTTPS:443
-- https://api.calendly.com/<allowed_path> using RFC 3986 authority split.
function M.validate_api_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Calendly API URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid("Calendly API URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Calendly API URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("Calendly API URL must not embed credentials")
    end

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/%?#]+)")
    if auth_any and M.is_private_or_blocked_host(extract_host_from_authority(auth_any)) then
        return nil, invalid("Calendly API URL targets a private, loopback, metadata, or non-canonical host")
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Calendly API URL must use https://")
    end
    -- Strict RFC 3986 authority split: stops at /, %, ?, or #
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Calendly API URL is missing authority")
    end
    if (authority :: string):find("[%%@]") then
        return nil, invalid("Calendly API URL authority contains disallowed characters")
    end
    local raw_host, port = (authority :: string):match("^([^:]+):(%d+)$")
    if (authority :: string):find(":", 1, true) and not port then
        return nil, invalid("Calendly API URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Calendly API URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or (authority :: string))
    if host ~= M.API_HOST then
        return nil, invalid("Calendly API URL host must be api.calendly.com: " .. host)
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if not M.is_allowed_api_path(path) then
        return nil, invalid("Calendly API URL path is not an allowed Calendly v2 endpoint: " .. path)
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_api_url(path: string, query: string?): (string?, error?)
    if type(path) ~= "string" or path == "" or path:sub(1, 1) ~= "/" then
        return nil, invalid("Calendly API path must start with '/'")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Calendly API path contains disallowed characters or traversal")
    end
    local full = M.API_ORIGIN .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_api_url(full)
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Validates a Calendly booking URL returned by POST /scheduling_links.
-- Enforces strict RFC 3986 authority parsing, HTTPS port 443 only, valid
-- hostname syntax, and pinning strictly to calendly.com or *.calendly.com.
function M.validate_booking_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("booking_url must be a string")
    end
    local v = trim(raw)
    if v == "" or #v > 2048 or v:find("[%c%s#\\@]") then
        return nil, invalid("booking_url is invalid")
    end
    local scheme, rest = v:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("booking_url must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("booking_url is missing authority")
    end
    if (authority :: string):find("[%%@]") then
        return nil, invalid("booking_url authority contains disallowed characters")
    end
    local raw_host, port = (authority :: string):match("^([^:]+):(%d+)$")
    if (authority :: string):find(":", 1, true) and not port then
        return nil, invalid("booking_url has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("booking_url must use HTTPS port 443")
    end
    local host = string.lower(raw_host or (authority :: string))
    if host == "" or #host > 253 or host:sub(1, 1) == "." or host:sub(-1) == "."
        or host:find("..", 1, true) or not host:match("^[a-z0-9%.%-]+$") then
        return nil, invalid("booking_url has an invalid hostname")
    end
    for lbl in host:gmatch("[^%.]+") do
        if #lbl > 63 or lbl:sub(1, 1) == "-" or lbl:sub(-1) == "-" then
            return nil, invalid("booking_url hostname contains an invalid label")
        end
    end
    if M.is_private_or_blocked_host(host) then
        return nil, invalid("booking_url targets a blocked host")
    end
    if host ~= "calendly.com" and host:sub(-13) ~= ".calendly.com" then
        return nil, invalid("booking_url host must be calendly.com or a *.calendly.com subdomain")
    end
    local path_part = (tail :: string):match("^([^%?]*)" ) or ""
    if path_part ~= "" and has_traversal(path_part) then
        return nil, invalid("booking_url path must not contain traversal")
    end
    return v, nil
end

-- Prose-safe secret redaction: strips caller secrets, Authorization headers,
-- Bearer tokens, base64 Basic credentials (without corrupting normal English
-- prose like "Basic plan"), OAuth/webhook key=value assignments, and JWTs.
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
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*:%s*[^\r\n\"';,%)%]}]+", "Authorization: [REDACTED]")
    out = out:gsub("([Bb][Ee][Aa][Rr][Ee][Rr]%s+)([^%s\"';,%)%]}]+)", function(prefix: string, tok: string): string
        if #tok >= 8 or tok:find("[%d%._%-=]") then
            return prefix .. "[REDACTED]"
        end
        return prefix .. tok
    end)
    out = out:gsub("([Bb][Aa][Ss][Ii][Cc]%s+)([A-Za-z0-9%+/=_%-]+)", function(prefix: string, tok: string): string
        if (#tok >= 12 and tok:find("[%d%+/=]") ~= nil) or (#tok >= 16 and tok:match("^[A-Za-z0-9%+/]+=?=?$") ~= nil) then
            return prefix .. "[REDACTED]"
        end
        return prefix .. tok
    end)
    for _, key in ipairs({
        "access_token",
        "refresh_token",
        "client_secret",
        "webhook_signing_key",
        "signing_key",
    }) do
        out = out:gsub('(["\']?' .. key .. '["\']?%s*[:=]%s*")[^"]*"', '%1[REDACTED]"')
        out = out:gsub("(['\"]?" .. key .. "['\"]?%s*[:=]%s*')[^']*'", "%1[REDACTED]'")
        out = out:gsub("(" .. key .. "%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    end
    out = out:gsub("eyJ[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+", "[REDACTED_JWT]")
    return out
end

-- Suppresses raw upstream 5xx response bodies completely.
function M.redact_5xx_error(status: number): (string, string)
    return "Calendly API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M

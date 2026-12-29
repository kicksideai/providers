-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 Figma REST API origin & path pinning:
--   https://api.figma.com/v1/... and https://api.figma.com/v2/...
-- Strictly aligned with provider_http_egress_policy. Uses RFC 3986
-- ^([^/%?#]+)(.*)$ authority splitting and defends against SSRF, plain HTTP,
-- non-443 ports, private/loopback/CGNAT/metadata hosts, non-canonical numeric
-- IPv4 (octal/hex/shorthand/integer), malformed/private/mapped RFC 4291 IPv6,
-- trailing dots, userinfo, fragments, path traversal, and secret/token/5xx leaks.

local M = {}

M.API_ORIGIN = "https://api.figma.com"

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

local ALLOWED_IMAGE_FORMATS: { [string]: boolean } = {
    png = true,
    jpg = true,
    svg = true,
    pdf = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

-- Formats string or large finite JSON integer IDs/cursors (>= 1e14) into exact
-- decimal strings without Lua scientific notation ("1.2345678901234e+14").
function M.id_to_string(raw: any): string?
    if type(raw) == "string" then
        local s = trim(raw)
        return s ~= "" and s or nil
    end
    if type(raw) == "number" then
        if raw ~= raw or raw == math.huge or raw == -math.huge or raw ~= math.floor(raw) then
            return nil
        end
        return string.format("%.0f", raw)
    end
    return nil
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

-- Rejects non-canonical numeric IPv4 encodings (integer, hex, shorthand, octal).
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

-- Strict Figma file_key: ^[A-Za-z0-9_-]{4,128}$
function M.validate_file_key(raw: any, label: string?): (string?, error?)
    local lbl = label or "file_key"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 4 or #v > 128 or not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(lbl .. " must match ^[A-Za-z0-9_-]{4,128}$")
    end
    return v, nil
end

-- Strict Figma numeric team_id: ^[0-9]{1,32}$
function M.validate_team_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "team_id"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a numeric string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 32 or not v:match("^[0-9]+$") then
        return nil, invalid(lbl .. " must match ^[0-9]{1,32}$")
    end
    return v, nil
end

-- Strict Figma numeric project_id: ^[0-9]{1,32}$
function M.validate_project_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "project_id"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a numeric string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 32 or not v:match("^[0-9]+$") then
        return nil, invalid(lbl .. " must match ^[0-9]{1,32}$")
    end
    return v, nil
end

-- Strict Figma comment_id: ^[A-Za-z0-9_-]{1,128}$
function M.validate_comment_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "comment_id"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 128 or not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid(lbl .. " must match ^[A-Za-z0-9_-]{1,128}$")
    end
    return v, nil
end

-- Strict Figma node_id: e.g. "0:1", "12:345", "I12:34;56:78", "12-34"
function M.validate_node_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "node_id"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 128 or not v:match("^[A-Za-z0-9:%-_;]+$") then
        return nil, invalid(lbl .. " must match ^[A-Za-z0-9:_;-]{1,128}$")
    end
    return v, nil
end

-- Validates an array (1..50) of Figma node IDs.
function M.validate_node_ids(raw: any, label: string?): ({ string }?, error?)
    local lbl = label or "node_ids"
    if type(raw) ~= "table" then
        return nil, invalid(lbl .. " must be a non-empty array of Figma node IDs")
    end
    local t = raw :: { [any]: any }
    local count = 0
    for k, _ in pairs(t) do
        if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
            return nil, invalid(lbl .. " must be a JSON array")
        end
        count = count + 1
    end
    if count ~= #t or #t < 1 or #t > 50 then
        return nil, invalid(lbl .. " must contain between 1 and 50 node IDs")
    end
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    for i, item in ipairs(t :: { any }) do
        local nid, err = M.validate_node_id(item, lbl .. "[" .. tostring(i) .. "]")
        if not nid then return nil, err end
        if not seen[nid :: string] then
            seen[nid :: string] = true
            out[#out + 1] = nid :: string
        end
    end
    return out, nil
end

-- Parses optional comma-separated allowed_file_keys allowlist into list + set.
function M.validate_allowed_file_keys(raw: any): ({ list: { string }, set: { [string]: boolean } }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("allowed_file_keys must be a comma-separated string of Figma file keys")
    end
    local s = trim(raw)
    if s == "" then return nil, nil end
    if s:find("[%c]") then
        return nil, invalid("allowed_file_keys must not contain control characters")
    end
    local list: { string } = {}
    local set: { [string]: boolean } = {}
    -- Split explicitly on commas so trailing/empty entries like "abc,," are rejected cleanly.
    local pos = 1
    while true do
        local comma = s:find(",", pos, true)
        local part = comma and s:sub(pos, comma - 1) or s:sub(pos)
        local fk, err = M.validate_file_key(part, "allowed_file_keys entry")
        if not fk then return nil, err end
        if #list >= 200 then
            return nil, invalid("allowed_file_keys may contain at most 200 file keys")
        end
        if not set[fk :: string] then
            set[fk :: string] = true
            list[#list + 1] = fk :: string
        end
        if not comma then break end
        pos = comma + 1
    end
    return { list = list, set = set }, nil
end

-- Strict access_mode: read_only | read_write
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

-- Strict timeout_seconds: integer string between 5 and 120 seconds (fail closed)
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

-- Optional Figma Webhooks v2 passcode: 1..100 printable chars, no control characters.
function M.validate_webhook_passcode(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("webhook_passcode must be a string")
    end
    if raw:find("[%c]") then
        return nil, invalid("webhook_passcode must not contain control characters")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 100 then
        return nil, invalid("webhook_passcode must be at most 100 characters (Figma Webhooks v2 limit)")
    end
    return v, nil
end

-- Strict bounded file tree depth (default 2, range 1..6) so huge files do not exceed 10 MiB.
function M.validate_depth(raw: any, default_val: number?): (number?, error?)
    if raw == nil then return default_val or 2, nil end
    if type(raw) ~= "number" or raw ~= raw or raw ~= math.floor(raw) or raw < 1 or raw > 6 then
        return nil, invalid("depth must be an integer between 1 and 6")
    end
    return raw, nil
end

function M.validate_image_format(raw: any): (string?, error?)
    if raw == nil then return "png", nil end
    if type(raw) ~= "string" then
        return nil, invalid("format must be one of: png, jpg, svg, pdf")
    end
    local v = string.lower(trim(raw))
    if v == "" then return "png", nil end
    if not ALLOWED_IMAGE_FORMATS[v] then
        return nil, invalid("format must be one of: png, jpg, svg, pdf")
    end
    return v, nil
end

function M.validate_image_scale(raw: any): (number?, error?)
    if raw == nil then return 1, nil end
    if type(raw) ~= "number" or raw ~= raw or raw == math.huge or raw == -math.huge or raw < 0.01 or raw > 4 then
        return nil, invalid("scale must be a finite number between 0.01 and 4")
    end
    return raw, nil
end

function M.validate_emoji(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("emoji must be a non-empty string")
    end
    if raw:find("[%c%s]") then
        return nil, invalid("emoji must not contain whitespace or control characters")
    end
    if #raw < 1 or #raw > 64 then
        return nil, invalid("emoji must be between 1 and 64 bytes")
    end
    return raw, nil
end

function M.is_allowed_api_host(host: string): boolean
    local h = string.lower(trim(host))
    if h == "" or h:sub(-1) == "." then return false end
    return h == "api.figma.com"
end

function M.is_allowed_api_path(path: string): boolean
    if type(path) ~= "string" or path == "" then return false end
    if has_traversal(path) then return false end
    return path:match("^/v[12]/.+") ~= nil
end

-- Validates an outbound Figma REST API URL strictly against
-- HTTPS:443 api.figma.com/v(1|2)/... matching provider_http_egress_policy.
-- Uses RFC 3986 authority splitting ^([^/%?#]+)(.*)$ so query/fragment tricks
-- without a slash are caught deterministically.
function M.validate_api_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Figma API URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid("Figma API URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Figma API URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("Figma API URL must not embed credentials")
    end

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/%?#]+)")
    if auth_any and M.is_private_or_blocked_host(extract_host_from_authority(auth_any)) then
        return nil, invalid("Figma API URL targets a private, loopback, metadata, or non-canonical host")
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Figma API URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Figma API URL is missing authority")
    end
    local raw_host, port = (authority :: string):match("^([^:]+):(%d+)$")
    if (authority :: string):find(":", 1, true) and not port then
        return nil, invalid("Figma API URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Figma API URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or (authority :: string))
    if not M.is_allowed_api_host(host) then
        return nil, invalid("Figma API URL host is not an allowed Figma origin: " .. host)
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if not M.is_allowed_api_path(path) then
        return nil, invalid("Figma API URL path must start with /v1/ or /v2/ without traversal")
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_api_url(sub_path: string, query: string?): (string?, error?)
    if type(sub_path) ~= "string" or sub_path == "" or sub_path:sub(1, 1) ~= "/" then
        return nil, invalid("Figma API path must start with /v1/ or /v2/")
    end
    if sub_path:find("[%c%s@#\\?]") or has_traversal(sub_path) then
        return nil, invalid("Figma API path contains disallowed characters or traversal")
    end
    local full = M.API_ORIGIN .. sub_path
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

-- Prose-safe secret redaction: redacts explicit caller secrets, Authorization /
-- X-Figma-Token headers, Bearer/Basic tokens, figd_/figu_/figr_ Figma tokens,
-- key[:=]value secret fields (access_token, refresh_token, client_secret, passcode),
-- and JWTs without mangling normal English prose.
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
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*:%s*[^\r\n\"';,%)%]}]+", "Authorization: [REDACTED]")
    out = out:gsub("[Xx]%-[Ff][Ii][Gg][Mm][Aa]%-[Tt][Oo][Kk][Ee][Nn]%s*:%s*[^\r\n\"';,%)%]}]+", "X-Figma-Token: [REDACTED]")
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("[Bb][Aa][Ss][Ii][Cc]%s+[^%s\"';,%)%]}]+", "Basic [REDACTED]")
    out = out:gsub("fig[dur]_[A-Za-z0-9_%-]+", "[REDACTED_FIGMA_TOKEN]")
    for _, key in ipairs({ "access_token", "refresh_token", "client_secret", "passcode", "webhook_passcode" }) do
        out = out:gsub('(["\']?' .. key .. '["\']?%s*[:=]%s*")[^"]*"', '%1[REDACTED]"')
        out = out:gsub("(['\"]?" .. key .. "['\"]?%s*[:=]%s*')[^']*'", "%1[REDACTED]'")
        out = out:gsub("(" .. key .. "%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    end
    out = out:gsub("eyJ[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+", "[REDACTED_JWT]")
    return out
end

-- Suppresses raw upstream 5xx response bodies completely so internal stack traces
-- or upstream HTML error pages are never echoed to callers or logs.
function M.redact_5xx_error(status: number): (string, string)
    return "Figma API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Generic OIDC enable validation and issuer URL validator.
-- The shared gate blocks enabling until client credentials and issuer are configured;
-- validate_issuer enforces HTTPS and blocks private/loopback/metadata/non-standard
-- IP targets, userinfo, query strings, fragments, and control characters.
local gate = require("sso_provider_gate")

local function is_private_ipv4_octets(a: number, b: number, c: number, d: number): boolean
    if a < 0 or a > 255 or b < 0 or b > 255 or c < 0 or c > 255 or d < 0 or d > 255 then return true end
    if a == 0 or a == 10 or a == 127 then return true end
    if a == 100 and b >= 64 and b <= 127 then return true end
    if a == 168 and b == 63 and c == 129 and d == 16 then return true end
    if a == 169 and b == 254 then return true end
    if a == 172 and b >= 16 and b <= 31 then return true end
    if a == 192 and b == 0 and c == 0 then return true end
    if a == 192 and b == 168 then return true end
    if a == 198 and (b == 18 or b == 19) then return true end
    if a >= 224 then return true end
    return false
end

local function parse_ipv6_hextets(raw: string): { number }?
    local s = raw:lower():gsub("%%.*$", "")
    if s == "" then return nil end
    local double_pos = s:find("::", 1, true)
    if double_pos and s:find("::", double_pos + 2, true) then return nil end

    local function parse_side(part: string): ({ number }?, boolean)
        if part == "" then return {}, false end
        local nums: { number } = {}
        local segments: { string } = {}
        for seg in (part .. ":"):gmatch("([^:]*):") do
            segments[#segments + 1] = seg
        end
        for idx, seg in ipairs(segments) do
            if seg == "" then return nil, false end
            if idx == #segments and seg:find(".", 1, true) then
                local f1, f2, f3, f4 = seg:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
                if not f1 then return nil, false end
                local a, b, c, d = tonumber(f1), tonumber(f2), tonumber(f3), tonumber(f4)
                if not a or not b or not c or not d or a > 255 or b > 255 or c > 255 or d > 255 then return nil, false end
                nums[#nums + 1] = a * 256 + b
                nums[#nums + 1] = c * 256 + d
            else
                if #seg > 4 or not seg:match("^%x+$") then return nil, false end
                local v = tonumber(seg, 16)
                if not v then return nil, false end
                nums[#nums + 1] = v
            end
        end
        return nums, true
    end

    if double_pos then
        local left, lok = parse_side(s:sub(1, double_pos - 1))
        local right, rok = parse_side(s:sub(double_pos + 2))
        if not left or not right or (not lok and s:sub(1, double_pos - 1) ~= "") or (not rok and s:sub(double_pos + 2) ~= "") then
            return nil
        end
        local missing = 8 - #left - #right
        if missing < 1 then return nil end
        local out: { number } = {}
        for _, v in ipairs(left) do out[#out + 1] = v end
        for _ = 1, missing do out[#out + 1] = 0 end
        for _, v in ipairs(right) do out[#out + 1] = v end
        return out
    end
    local all = parse_side(s)
    if not all or #all ~= 8 then return nil end
    return all
end

local function is_private_ipv6(host: string): boolean
    local h = parse_ipv6_hextets(host)
    if not h then return true end
    local all_zero = true
    for i = 1, 7 do
        if h[i] ~= 0 then all_zero = false break end
    end
    if all_zero and (h[8] == 0 or h[8] == 1) then return true end
    local first = h[1]
    if first >= 0xfc00 and first <= 0xfdff then return true end
    if first >= 0xfe80 and first <= 0xfebf then return true end
    if first >= 0xff00 then return true end
    -- NAT64 (64:ff9b::/96, 64:ff9b:1::/48) and 6to4 (2002::/16) can embed private IPv4
    if (first == 0x0064 and h[2] == 0xff9b) or first == 0x2002 then return true end
    if h[1] == 0 and h[2] == 0 and h[3] == 0 and h[4] == 0 and h[5] == 0 and (h[6] == 0xffff or h[6] == 0) then
        local a = math.floor(h[7] / 256)
        local b = h[7] % 256
        local c = math.floor(h[8] / 256)
        local d = h[8] % 256
        return is_private_ipv4_octets(a, b, c, d)
    end
    return false
end

local function is_valid_public_host(raw_host: string): boolean
    local host = raw_host:lower():gsub("%.+$", "")
    if host == "" or #host > 253 then return false end
    if host:sub(1, 1) == "[" and host:sub(-1) == "]" then
        local inner = host:sub(2, -2)
        if not inner:find(":", 1, true) then return false end
        return not is_private_ipv6(inner)
    end
    if host:find(":", 1, true) then return false end
    if host == "localhost" or host:sub(-10) == ".localhost" or host:sub(-6) == ".local" or host:sub(-9) == ".internal" then
        return false
    end
    if host:sub(1, 1) == "." or host:find("..", 1, true) then return false end

    local segments: { string } = {}
    local all_numeric = true
    for seg in host:gmatch("[^%.]+") do
        segments[#segments + 1] = seg
        if not (seg:match("^%d+$") or seg:match("^0[xX]%x+$")) then
            all_numeric = false
        end
    end
    if all_numeric then
        if #segments ~= 4 then return false end
        local octets: { number } = {}
        for _, seg in ipairs(segments) do
            if seg:match("^0[xX]") or (#seg > 1 and seg:sub(1, 1) == "0") then return false end
            local n = tonumber(seg)
            if not n then return false end
            octets[#octets + 1] = n
        end
        return not is_private_ipv4_octets(octets[1], octets[2], octets[3], octets[4])
    end

    if #segments < 2 then return false end
    for _, label in ipairs(segments) do
        if #label < 1 or #label > 63 then return false end
        if not label:match("^[a-z0-9]$") and not label:match("^[a-z0-9][a-z0-9%-]*[a-z0-9]$") then
            return false
        end
    end
    local tld = segments[#segments]
    if not tld:match("^[a-z][a-z]+$") and not tld:match("^xn%-%-[a-z0-9%-]+$") then
        return false
    end
    return true
end

local function validate_issuer_value(value: unknown): (boolean, string?)
    if type(value) ~= "string" then
        return false, "issuer must be a string"
    end
    local issuer = value :: string
    -- Empty string is allowed to clear the setting while disabled; the enabled
    -- gate still blocks enabling without a configured issuer.
    if issuer == "" then return true, nil end
    if #issuer > 2048 then
        return false, "issuer URL is too long"
    end
    if issuer:find("[%c%s]") then
        return false, "issuer URL must not contain whitespace or control characters"
    end
    if not issuer:match("^https://") then
        return false, "issuer URL must use https://"
    end
    if issuer:find("[?#\\]") then
        return false, "issuer URL must not contain query, fragment, or backslash characters"
    end
    local authority, path = issuer:match("^https://([^/]+)(.*)$")
    if not authority or authority == "" then
        return false, "issuer URL must include a host"
    end
    if authority:find("@", 1, true) or authority:find("%", 1, true) then
        return false, "issuer URL must not contain userinfo or percent-encoding in host"
    end
    local host: string?, port: string?
    if authority:sub(1, 1) == "[" then
        host, port = authority:match("^(%[[^%]]+%]):?(%d*)$")
    else
        host, port = authority:match("^([^:]+):?(%d*)$")
    end
    if not host or host == "" then
        return false, "issuer URL has an invalid host"
    end
    if port ~= "" then
        local pnum = tonumber(port)
        if not pnum or pnum < 1 or pnum > 65535 then
            return false, "issuer URL has an invalid port"
        end
    end
    if not is_valid_public_host(host :: string) then
        return false, "issuer URL host must be a public domain or public IP address"
    end
    if type(path) == "string" then
        local lp = (path :: string):lower()
        if lp:find("/../", 1, true) or lp:match("/%.%.$")
            or lp:find("%2e%2e", 1, true) or lp:find("/.%2e", 1, true) or lp:find("/%2e.", 1, true)
            or lp:find("%5c", 1, true) then
            return false, "issuer URL must not contain path traversal segments"
        end
    end
    return true, nil
end

local function validate(args: any): any
    return gate.check("oidc", args)
end

local function validate_issuer(args: any): { valid: boolean, error: string? }
    local ok, err = validate_issuer_value(type(args) == "table" and (args :: any).value or nil)
    if not ok then
        return { valid = false, error = err }
    end
    return { valid = true }
end

return {
    validate = validate,
    validate_issuer = validate_issuer,
}

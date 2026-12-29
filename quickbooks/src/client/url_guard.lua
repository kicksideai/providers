-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 Intuit origin & path pinning for QuickBooks Online
-- Accounting API v3:
--   production -> https://quickbooks.api.intuit.com/v3/company/<realm_id>/...
--   sandbox    -> https://sandbox-quickbooks.api.intuit.com/v3/company/<realm_id>/...
-- Strictly aligned with provider_http_egress_policy (zero contradictory
-- non-Intuit endpoint override requirements). Defends against SSRF, plain HTTP,
-- non-443 ports, private/loopback/CGNAT/metadata hosts, non-canonical numeric
-- IPv4 (octal/hex/shorthand/integer), malformed/private/mapped RFC 4291 IPv6,
-- trailing dots, userinfo, fragments, path traversal, and secret/token/5xx leaks.

local M = {}

M.PROD_ORIGIN = "https://quickbooks.api.intuit.com"
M.SANDBOX_ORIGIN = "https://sandbox-quickbooks.api.intuit.com"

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

local ALLOWED_REPORTS: { [string]: boolean } = {
    ProfitAndLoss = true,
    BalanceSheet = true,
    CashFlow = true,
    AgedReceivables = true,
    AgedPayables = true,
}

local ALLOWED_ACCOUNTING_METHODS: { [string]: boolean } = {
    Accrual = true,
    Cash = true,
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
    if a == 0 then return true end -- 0.0.0.0/8
    if a == 10 then return true end -- 10.0.0.0/8
    if a == 100 and b >= 64 and b <= 127 then return true end -- 100.64.0.0/10 (CGNAT + Alibaba 100.100.100.200)
    if a == 127 then return true end -- 127.0.0.0/8 loopback
    if a == 169 and b == 254 then return true end -- 169.254.0.0/16 link-local / IMDS
    if a == 172 and b >= 16 and b <= 31 then return true end -- 172.16.0.0/12
    if a == 192 and b == 0 and (c == 0 or c == 2) then return true end -- IETF / TEST-NET-1
    if a == 192 and b == 168 then return true end -- 192.168.0.0/16
    if a == 198 and (b == 18 or b == 19) then return true end -- benchmark
    if a >= 224 then return true end -- multicast & reserved / broadcast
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

-- Strict QuickBooks Online realm_id (Company ID): ^[0-9]{4,32}$
function M.validate_realm_id(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("QuickBooks realm_id must be a string")
    end
    local v = trim(raw)
    if #v < 4 or #v > 32 or not v:match("^[0-9]+$") then
        return nil, invalid("QuickBooks realm_id must match ^[0-9]{4,32}$")
    end
    return v, nil
end

-- Strict QuickBooks Online environment: "production" | "sandbox" (default "production")
function M.validate_environment(raw: any): (string?, error?)
    if raw == nil then return "production", nil end
    if type(raw) ~= "string" then
        return nil, invalid("QuickBooks environment must be 'production' or 'sandbox'")
    end
    local v = string.lower(trim(raw))
    if v == "" then return "production", nil end
    if v ~= "production" and v ~= "sandbox" then
        return nil, invalid("QuickBooks environment must be 'production' or 'sandbox'")
    end
    return v, nil
end

-- Strict QuickBooks minor_version: ^[0-9]{1,4}$ (default "75")
function M.validate_minor_version(raw: any): (string?, error?)
    if raw == nil then return "75", nil end
    if type(raw) ~= "string" then
        return nil, invalid("QuickBooks minor_version must be a numeric string")
    end
    local v = trim(raw)
    if v == "" then return "75", nil end
    if #v > 4 or not v:match("^[0-9]+$") then
        return nil, invalid("QuickBooks minor_version must match ^[0-9]{1,4}$")
    end
    local n = tonumber(v)
    if not n or n < 1 then
        return nil, invalid("QuickBooks minor_version must be a positive integer string")
    end
    return tostring(math.floor(n)), nil
end

-- Optional string-typed decimal cap guardrail on write operations (max_invoice_amount).
function M.validate_max_invoice_amount(raw: any): (number?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("QuickBooks max_invoice_amount must be a decimal string")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if not v:match("^[0-9]+$") and not v:match("^[0-9]+%.[0-9][0-9]?$") then
        return nil, invalid("QuickBooks max_invoice_amount must be a positive decimal string with up to 2 decimal places")
    end
    local n = tonumber(v)
    if not n or n ~= n or n <= 0 or n > 1e12 then
        return nil, invalid("QuickBooks max_invoice_amount must be greater than 0 and at most 1000000000000")
    end
    return n, nil
end

-- Strict QuickBooks numeric entity Id: ^[0-9]{1,32}$
function M.validate_qbo_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "id"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a numeric string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 32 or not v:match("^[0-9]+$") then
        return nil, invalid(lbl .. " must match ^[0-9]{1,32}$")
    end
    return v, nil
end

-- Strict QuickBooks optimistic concurrency SyncToken: ^[0-9]{1,16}$
function M.validate_sync_token(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("sync_token must be a numeric string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 16 or not v:match("^[0-9]+$") then
        return nil, invalid("sync_token must match ^[0-9]{1,16}$")
    end
    return v, nil
end

-- Strict QuickBooks financial report allowlist
function M.validate_report_name(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("report_name must be a string")
    end
    local v = trim(raw)
    if not ALLOWED_REPORTS[v] then
        return nil, invalid("report_name must be one of: ProfitAndLoss, BalanceSheet, CashFlow, AgedReceivables, AgedPayables")
    end
    return v, nil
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
    if y < 1900 or y > 2200 or m < 1 or m > 12 or d < 1 then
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

-- Strict QuickBooks accounting_method: Accrual | Cash
function M.validate_accounting_method(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("accounting_method must be 'Accrual' or 'Cash'")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if not ALLOWED_ACCOUNTING_METHODS[v] then
        return nil, invalid("accounting_method must be 'Accrual' or 'Cash'")
    end
    return v, nil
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

-- Strict positive finite monetary amount validator
function M.validate_positive_amount(raw: any, label: string): (number?, error?)
    if type(raw) ~= "number" then
        return nil, invalid(label .. " must be a positive finite number")
    end
    if raw ~= raw or raw == math.huge or raw == -math.huge or raw <= 0 or raw > 1e12 then
        return nil, invalid(label .. " must be a positive finite number up to 1000000000000")
    end
    return raw, nil
end

-- Strict QuickBooks access_mode: read_only | read_write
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

-- Strict QuickBooks timeout_seconds: integer string between 5 and 120 seconds (fail closed)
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

function M.resolve_api_origin(environment: any): (string?, error?)
    local env, e_err = M.validate_environment(environment)
    if not env then return nil, e_err end
    return env == "sandbox" and M.SANDBOX_ORIGIN or M.PROD_ORIGIN, nil
end

function M.is_allowed_api_host(host: string, environment: string?): boolean
    local h = string.lower(trim(host))
    if h == "" or h:sub(-1) == "." then return false end
    if environment == "sandbox" then
        return h == "sandbox-quickbooks.api.intuit.com"
    elseif environment == "production" then
        return h == "quickbooks.api.intuit.com"
    end
    return h == "quickbooks.api.intuit.com" or h == "sandbox-quickbooks.api.intuit.com"
end

function M.is_allowed_api_path(path: string, realm_id: string?): boolean
    if type(path) ~= "string" or path == "" then return false end
    if has_traversal(path) then return false end
    if type(realm_id) == "string" and realm_id ~= "" then
        local prefix = "/v3/company/" .. realm_id .. "/"
        return path:sub(1, #prefix) == prefix and #path > #prefix
    end
    return path:match("^/v3/company/[0-9]+/.+") ~= nil
end

-- Validates an outbound QuickBooks Accounting API v3 URL strictly against
-- HTTPS:443 (sandbox-)?quickbooks.api.intuit.com/v3/company/<realm_id>/...
-- matching provider_http_egress_policy with zero override contradiction.
function M.validate_api_url(raw: any, environment: string?, realm_id: string?): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("QuickBooks API URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid("QuickBooks API URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("QuickBooks API URL contains disallowed characters")
    end
    if value:find("@", 1, true) then
        return nil, invalid("QuickBooks API URL must not embed credentials")
    end

    local auth_any = value:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://([^/]+)")
    if auth_any and M.is_private_or_blocked_host(extract_host_from_authority(auth_any)) then
        return nil, invalid("QuickBooks API URL targets a private, loopback, metadata, or non-canonical host")
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("QuickBooks API URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("QuickBooks API URL is missing authority")
    end
    local raw_host, port = (authority :: string):match("^([^:]+):(%d+)$")
    if (authority :: string):find(":", 1, true) and not port then
        return nil, invalid("QuickBooks API URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("QuickBooks API URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or (authority :: string))
    if not M.is_allowed_api_host(host, environment) then
        return nil, invalid("QuickBooks API URL host is not an allowed Intuit origin: " .. host)
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if not M.is_allowed_api_path(path, realm_id) then
        return nil, invalid("QuickBooks API URL path must start with /v3/company/<realm_id>/ without traversal")
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_api_url(origin: string, realm_id: string, sub_path: string, query: string?, environment: string?): (string?, error?)
    local rid, r_err = M.validate_realm_id(realm_id)
    if not rid then return nil, r_err end
    if type(origin) ~= "string" or origin == "" then
        return nil, invalid("QuickBooks API origin is required")
    end
    if type(sub_path) ~= "string" or sub_path == "" or sub_path:sub(1, 1) == "/" then
        return nil, invalid("QuickBooks API sub_path must be a non-empty relative path")
    end
    if sub_path:find("[%c%s@#\\?]") or has_traversal(sub_path) then
        return nil, invalid("QuickBooks API sub_path contains disallowed characters or traversal")
    end
    local path = "/v3/company/" .. (rid :: string) .. "/" .. sub_path
    local full = origin:gsub("/+$", "") .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_api_url(full, environment, rid)
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts caller secrets, Bearer/Basic/Authorization headers, OAuth params, and JWT tokens.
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
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("[Bb][Aa][Ss][Ii][Cc]%s+[^%s\"';,%)%]}]+", "Basic [REDACTED]")
    out = out:gsub('(["\']?access_token["\']?%s*[:=]%s*")[^"]*"', '%1[REDACTED]"')
    out = out:gsub("(['\"]?access_token['\"]?%s*[:=]%s*')[^']*'", "%1[REDACTED]'")
    out = out:gsub("(access_token%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    out = out:gsub('(["\']?refresh_token["\']?%s*[:=]%s*")[^"]*"', '%1[REDACTED]"')
    out = out:gsub("(['\"]?refresh_token['\"]?%s*[:=]%s*')[^']*'", "%1[REDACTED]'")
    out = out:gsub("(refresh_token%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    out = out:gsub('(["\']?client_secret["\']?%s*[:=]%s*")[^"]*"', '%1[REDACTED]"')
    out = out:gsub("(['\"]?client_secret['\"]?%s*[:=]%s*')[^']*'", "%1[REDACTED]'")
    out = out:gsub("(client_secret%s*[:=]%s*)[^%s\"';,&%)%]}]+", "%1[REDACTED]")
    out = out:gsub("eyJ[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+", "[REDACTED_JWT]")
    return out
end

-- Suppresses raw upstream 5xx response bodies completely so internal stack traces
-- or upstream HTML error pages are never echoed to callers or logs.
function M.redact_5xx_error(status: number): (string, string)
    return "QuickBooks API error (HTTP " .. tostring(status) .. "): upstream server error", "[REDACTED 5xx response body]"
end

return M

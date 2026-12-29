-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin allowlist, RFC 3986 authority parsing, non-canonical
-- IPv4 and RFC 4291/6to4/Teredo/SIIT/NAT64 IPv6 & metadata blocking, DocuSign
-- regional base_uri validation, strict string/email/timeout/domain validation,
-- and secret/Bearer/JWT redaction for kickside/docusign.

local endpoints = require("endpoints")

local M = {}

M.PROD_USERINFO_URL = "https://account.docusign.com/oauth/userinfo"
M.DEMO_USERINFO_URL = "https://account-d.docusign.com/oauth/userinfo"
M.DEFAULT_TIMEOUT_SECONDS = 15
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.docusign:endpoints"

local METADATA_HOSTS: { [string]: boolean } = {
    ["metadata.google.internal"] = true,
    ["metadata.azure.internal"] = true,
    ["metadata.goog"] = true,
    ["instance-data"] = true,
    ["instance-data.ec2.internal"] = true,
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
    if lowered:find("%2e", 1, true) or lowered:find("%2f", 1, true) or lowered:find("%5c", 1, true) then
        return true
    end
    if path:find("\\", 1, true) then return true end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then return true end
    end
    return false
end

-- Detects decimal, octal, hex, or shorthand IPv4 literals (e.g. 127.0.0.1,
-- 2130706433, 0177.0.0.1, 0x7f000001, 127.1, 169.254.169.254).
local function is_ip_or_noncanonical_ipv4(host: string): boolean
    local h = host:lower()
    if h == "" then return true end
    if h:sub(1, 1) == "[" or h:find(":", 1, true) then
        return true
    end
    -- Pure integer (decimal), hex (0x...), or octal single-component IPv4
    if h:match("^%d+$") or h:match("^0[xX][0-9a-f]+$") then
        return true
    end
    -- Multi-part numeric/hex/octal IPv4 (2, 3, or 4 dotted components where every part is numeric/hex)
    local all_numeric = true
    local parts = 0
    for seg in h:gmatch("[^.]+") do
        parts = parts + 1
        if not (seg:match("^%d+$") or seg:match("^0[xX][0-9a-f]+$")) then
            all_numeric = false
            break
        end
    end
    if parts >= 2 and all_numeric then
        return true
    end
    return false
end

-- Explicit check for blocked IPv6 representations (RFC 4291 loopback/unspecified/
-- link-local/ULA/IPv4-mapped/IPv4-compatible, 6to4 2002::, Teredo 2001:0::,
-- SIIT ::ffff:0:, NAT64 64:ff9b:: & 64:ff9b:1::, AWS IMDS fd00:ec2::254).
function M.is_blocked_host(raw_host: any): boolean
    if type(raw_host) ~= "string" then return true end
    local h = trim(raw_host):lower()
    if h == "" then return true end
    -- Strip trailing FQDN dot before checks
    local no_dot = h:gsub("%.+$", "")
    if METADATA_HOSTS[no_dot] then return true end
    if no_dot:sub(-10) == ".localhost" or no_dot:sub(-6) == ".local" or no_dot:sub(-9) == ".internal" then
        return true
    end
    if is_ip_or_noncanonical_ipv4(no_dot) then
        return true
    end
    return false
end

-- Splits a URL using strict RFC 3986 authority boundary ^([^/%?#]+)(.*)$
function M.parse_url(raw: any): ({ scheme: string, authority: string, host: string, port: number?, path: string, query: string }?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("DocuSign URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("DocuSign URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("DocuSign URL contains disallowed characters")
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then
        return nil, invalid("DocuSign URL must include a valid scheme and authority")
    end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or authority == "" then
        return nil, invalid("DocuSign URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("DocuSign URL must not embed credentials")
    end
    if authority:sub(1, 1) == "[" then
        return nil, invalid("DocuSign URL must not use IPv6 literals")
    end
    local raw_host, port_str = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port_str then
        return nil, invalid("DocuSign URL has an invalid host or port")
    end
    local host = string.lower(raw_host or authority)
    local port: number? = port_str and tonumber(port_str) or nil
    local path_part, query_part = (tail or ""):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("DocuSign URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("DocuSign URL path traversal is not permitted")
    end
    return {
        scheme = scheme:lower(),
        authority = authority:lower(),
        host = host,
        port = port,
        path = path,
        query = query_part or "",
    }, nil
end

local function is_docusign_regional_host(host: string): boolean
    if M.is_blocked_host(host) then return false end
    local sub = host:match("^([a-z0-9%-]+)%.docusign%.net$")
    if not sub then return false end
    if sub == "demo" then return true end
    if #sub < 1 or #sub > 63 then return false end
    if sub:sub(1, 1) == "-" or sub:sub(-1, -1) == "-" then return false end
    return true
end

local function is_docusign_account_host(host: string): boolean
    return host == "account.docusign.com" or host == "account-d.docusign.com"
end

function M.userinfo_url(environment: string?): string
    local env_name = environment == "demo" and "demo" or "production"
    local key = env_name == "demo" and "demo_userinfo" or "userinfo"
    local fallback = env_name == "demo" and M.DEMO_USERINFO_URL or M.PROD_USERINFO_URL
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw = pcall(ep.get, ENDPOINTS_ENTRY, key)
        if ok and type(raw) == "string" then
            local cleaned = trim(raw):gsub("/+$", "")
            if cleaned ~= "" then return cleaned end
        end
    end
    return fallback
end

-- Validates a DocuSign regional base_uri against ^https://(demo|[a-z0-9-]+)\.docusign\.net(:443)?$
function M.validate_base_uri(raw: any): (string?, error?)
    local parsed, err = M.parse_url(raw)
    if not parsed then return nil, err end
    if parsed.scheme ~= "https" then
        return nil, invalid("DocuSign base_uri must use https://")
    end
    if parsed.port ~= nil and parsed.port ~= 443 then
        return nil, invalid("DocuSign base_uri must use HTTPS port 443")
    end
    if parsed.path ~= "" or parsed.query ~= "" then
        return nil, invalid("DocuSign base_uri must be a bare origin without path or query")
    end
    if not is_docusign_regional_host(parsed.host) then
        return nil, invalid("DocuSign base_uri host must match https://(demo|[a-z0-9-]+).docusign.net")
    end
    return "https://" .. parsed.host, nil
end

-- Validates a DocuSign OAuth userinfo URL (production or demo).
function M.validate_userinfo_url(raw: any): (string?, error?)
    local parsed, err = M.parse_url(raw)
    if not parsed then return nil, err end
    if parsed.scheme ~= "https" then
        return nil, invalid("DocuSign userinfo URL must use https://")
    end
    if parsed.port ~= nil and parsed.port ~= 443 then
        return nil, invalid("DocuSign userinfo URL must use HTTPS port 443")
    end
    if not is_docusign_account_host(parsed.host) then
        return nil, invalid("DocuSign userinfo host must be account.docusign.com or account-d.docusign.com")
    end
    if parsed.path ~= "/oauth/userinfo" or parsed.query ~= "" then
        return nil, invalid("DocuSign userinfo URL path must be /oauth/userinfo")
    end
    return "https://" .. parsed.host .. "/oauth/userinfo", nil
end

-- Validates any outbound DocuSign URL (either /oauth/userinfo or regional
-- /restapi/v2.1/accounts/...).
function M.validate_url(raw: any): (string?, error?)
    local parsed, err = M.parse_url(raw)
    if not parsed then return nil, err end
    if parsed.scheme ~= "https" then
        return nil, invalid("DocuSign URL must use https://")
    end
    if parsed.port ~= nil and parsed.port ~= 443 then
        return nil, invalid("DocuSign URL must use HTTPS port 443")
    end
    if is_docusign_account_host(parsed.host) then
        if parsed.path ~= "/oauth/userinfo" or parsed.query ~= "" then
            return nil, invalid("DocuSign account host is restricted to /oauth/userinfo")
        end
        return "https://" .. parsed.host .. "/oauth/userinfo", nil
    end
    if is_docusign_regional_host(parsed.host) then
        if parsed.path:sub(1, 22) ~= "/restapi/v2.1/accounts" then
            return nil, invalid("DocuSign API path must start with /restapi/v2.1/accounts/")
        end
        if parsed.path:sub(23, 23) ~= "/" or #parsed.path <= 23 then
            return nil, invalid("DocuSign API path must target a specific account under /restapi/v2.1/accounts/")
        end
        return "https://" .. parsed.host .. parsed.path .. parsed.query, nil
    end
    return nil, invalid("DocuSign URL host is not an allowed DocuSign origin: " .. parsed.host)
end

-- Builds and validates a regional DocuSign eSignature REST API v2.1 URL.
function M.build_account_url(base_uri: string, account_id: string, sub_path: string, query: string?): (string?, error?)
    local clean_base, base_err = M.validate_base_uri(base_uri)
    if not clean_base then return nil, base_err end
    local aid, aid_err = M.validate_id(account_id, "account_id")
    if not aid then return nil, aid_err end
    local sp = sub_path or ""
    if type(sp) ~= "string" then
        return nil, invalid("DocuSign API sub_path must be a string")
    end
    if sp ~= "" and (sp:sub(1, 1) ~= "/" or sp:sub(1, 2) == "//") then
        return nil, invalid("DocuSign API sub_path must start with /")
    end
    if sp:find("[%c%s@#\\?]") or has_traversal(sp) then
        return nil, invalid("DocuSign API sub_path contains disallowed characters or traversal")
    end
    local full = (clean_base :: string) .. "/restapi/v2.1/accounts/" .. M.encode_component(aid :: string) .. sp
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full)
end

-- Verifies both same-origin AND exact path parity between expected URL and
-- response.url returned by http_client (prevents silent cross-host or path-rewrite
-- redirects). Fails closed when response_url is missing, empty, or whitespace-only.
function M.response_url_matches(expected_url: string, response_url: any): boolean
    if type(response_url) ~= "string" or trim(response_url) == "" then
        return false
    end
    local exp, e_err = M.parse_url(expected_url)
    local got, g_err = M.parse_url(response_url)
    if e_err or g_err or not exp or not got then
        return false
    end
    if exp.scheme ~= got.scheme then return false end
    if exp.host ~= got.host then return false end
    local exp_port = exp.port or (exp.scheme == "https" and 443 or 80)
    local got_port = got.port or (got.scheme == "https" and 443 or 80)
    if exp_port ~= got_port then return false end
    return exp.path == got.path
end

-- Strict optional string: nil -> (nil, nil); non-string or empty/whitespace-only -> (nil, INVALID).
function M.opt_string(v: any, label: string, max_len: number?): (string?, error?)
    if v == nil then return nil, nil end
    if type(v) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local cleaned = trim(v)
    if cleaned == "" then
        return nil, invalid(label .. " must not be empty or whitespace")
    end
    local limit = max_len or 1024
    if #cleaned > limit then
        return nil, invalid(label .. " exceeds maximum length of " .. tostring(limit))
    end
    if cleaned:find("[%c]") then
        return nil, invalid(label .. " must not contain control characters")
    end
    return cleaned, nil
end

-- Strict required string.
function M.req_string(v: any, label: string, max_len: number?): (string?, error?)
    if v == nil then
        return nil, invalid(label .. " is required")
    end
    return M.opt_string(v, label, max_len)
end

-- Strict identifier validation for account_id, template_id, envelope_id, etc.
function M.validate_id(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 128 then
        return nil, invalid(label .. " must be between 1 and 128 characters")
    end
    if v == "." or v == ".." or v:find("..", 1, true) then
        return nil, invalid(label .. " must not contain path traversal segments")
    end
    if not v:match("^[A-Za-z0-9][A-Za-z0-9_%-]*$") then
        return nil, invalid(label .. " contains disallowed characters")
    end
    return v, nil
end

-- Strict timeout_seconds validation: nil or "" -> default 15; otherwise MUST be
-- an integer in [5, 120] (fail closed, no silent clamping).
function M.validate_timeout_seconds(raw: any): (number?, error?)
    if raw == nil then return M.DEFAULT_TIMEOUT_SECONDS, nil end
    if type(raw) == "string" then
        local cleaned = trim(raw)
        if cleaned == "" then return M.DEFAULT_TIMEOUT_SECONDS, nil end
        if not cleaned:match("^%d+$") then
            return nil, invalid("timeout_seconds must be an integer between 5 and 120")
        end
        local n = tonumber(cleaned)
        if not n or n < M.MIN_TIMEOUT_SECONDS or n > M.MAX_TIMEOUT_SECONDS then
            return nil, invalid("timeout_seconds must be an integer between 5 and 120")
        end
        return math.floor(n), nil
    elseif type(raw) == "number" then
        if raw ~= raw or raw ~= math.floor(raw) or raw < M.MIN_TIMEOUT_SECONDS or raw > M.MAX_TIMEOUT_SECONDS then
            return nil, invalid("timeout_seconds must be an integer between 5 and 120")
        end
        return math.floor(raw), nil
    end
    return nil, invalid("timeout_seconds must be an integer between 5 and 120")
end

local function is_valid_domain_label(domain: string): boolean
    if #domain < 3 or #domain > 253 then return false end
    if domain:find("[%c%s@/\\:?#%*]") then return false end
    if domain:sub(1, 1) == "." or domain:sub(-1, -1) == "." or domain:find("..", 1, true) then
        return false
    end
    local count = 0
    for label in domain:gmatch("[^.]+") do
        count = count + 1
        if #label < 1 or #label > 63 then return false end
        if not label:match("^[a-z0-9][a-z0-9%-]*[a-z0-9]$") and not label:match("^[a-z0-9]$") then
            return false
        end
    end
    return count >= 2
end

-- Strict email validation: rejects CR/LF, comma, semicolon, whitespace, angle
-- brackets, control characters, and malformed local/domain parts.
-- Returns (trimmed_email, lowercase_domain, err).
function M.validate_email(raw: any, label: string?): (string?, string?, error?)
    local field = label or "email"
    if type(raw) ~= "string" then
        return nil, nil, invalid(field .. " must be a string")
    end
    if raw:find("[\r\n,;<>%c]") then
        return nil, nil, invalid(field .. " contains disallowed characters")
    end
    local cleaned = trim(raw)
    if cleaned == "" or #cleaned > 254 or cleaned:find("%s") then
        return nil, nil, invalid(field .. " must be a valid email address")
    end
    local at_pos = cleaned:find("@", 1, true)
    if not at_pos or cleaned:find("@", at_pos + 1, true) then
        return nil, nil, invalid(field .. " must contain a single '@' separator")
    end
    local local_part = cleaned:sub(1, at_pos - 1)
    local domain = cleaned:sub(at_pos + 1):lower()
    if #local_part < 1 or #local_part > 64 then
        return nil, nil, invalid(field .. " local part is invalid")
    end
    if local_part:sub(1, 1) == "." or local_part:sub(-1, -1) == "." or local_part:find("..", 1, true) then
        return nil, nil, invalid(field .. " local part is invalid")
    end
    if not local_part:match("^[A-Za-z0-9%.!#%$%%&'%*%+/=%?%^_`{|}~%-]+$") then
        return nil, nil, invalid(field .. " local part contains disallowed characters")
    end
    if not is_valid_domain_label(domain) then
        return nil, nil, invalid(field .. " domain is invalid")
    end
    return local_part .. "@" .. domain, domain, nil
end

-- Parses comma-separated allowed_recipient_domains into a lowercase lookup set.
-- Fails closed on malformed or empty segments; returns (nil, nil) when unset.
function M.parse_allowed_recipient_domains(csv: any): ({ [string]: boolean }?, error?)
    if csv == nil then return nil, nil end
    if type(csv) ~= "string" then
        return nil, invalid("allowed_recipient_domains must be a string")
    end
    local cleaned = trim(csv)
    if cleaned == "" then return nil, nil end
    if #cleaned > 2048 or cleaned:find("[%c]") then
        return nil, invalid("allowed_recipient_domains is too long or contains control characters")
    end
    local out: { [string]: boolean } = {}
    for part in (cleaned .. ","):gmatch("([^,]*),") do
        local item = trim(part):lower()
        if item == "" or not is_valid_domain_label(item) then
            return nil, invalid("allowed_recipient_domains contains invalid domain: " .. tostring(item))
        end
        out[item] = true
    end
    return out, nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts explicit secrets (len >= 4), Bearer credentials, JWT tokens, and
-- DocuSign Connect signature values without corrupting plain English prose.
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
    out = out:gsub("eyJ[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+%.[A-Za-z0-9_%-]+", "[REDACTED_JWT]")
    out = out:gsub("([Xx]%-[Dd]ocu[Ss]ign%-[Ss]ignature%-%d+%s*:%s*)[^%s\"';,%)%]}]+", "%1[REDACTED]")
    return out
end

return M

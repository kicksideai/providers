-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict RFC 3986 HTTPS:443 URL guard, origin pinning, non-canonical
-- IPv4/IPv6/loopback/private/CGNAT/IMDS/local blocking, Grafana UID/ID/option
-- validators, and glsa_/glc_/Bearer/JWT/secret redaction.

local M = {}

M.DEFAULT_TIMEOUT_SECONDS = 15
M.MIN_TIMEOUT_SECONDS = 5
M.MAX_TIMEOUT_SECONDS = 120

M.DEFAULT_MAX_QUERY_RANGE_SECONDS = 86400
M.MIN_QUERY_RANGE_SECONDS = 60
M.MAX_QUERY_RANGE_SECONDS_CAP = 2592000

M.DEFAULT_MAX_SILENCE_DURATION_SECONDS = 86400
M.MIN_SILENCE_DURATION_SECONDS = 60
M.MAX_SILENCE_DURATION_SECONDS_CAP = 604800

local BLOCKED_HOSTNAMES: { [string]: boolean } = {
    ["localhost"] = true,
    ["localhost.localdomain"] = true,
    ["ip6-localhost"] = true,
    ["ip6-loopback"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.goog"] = true,
    ["metadata.azure.internal"] = true,
    ["instance-data"] = true,
    ["instance-data.ec2.internal"] = true,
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

local function is_numeric_ipv4_part(part: string): boolean
    if part == "" then return false end
    if part:match("^0[xX][0-9a-fA-F]+$") then return true end
    if part:match("^%d+$") then return true end
    return false
end

local function is_valid_dns_hostname(host: string): boolean
    if #host < 3 or #host > 253 then return false end
    if not host:find(".", 1, true) then return false end
    if host:sub(1, 1) == "." or host:sub(-1) == "." then return false end
    if host:find("..", 1, true) then return false end
    for label in host:gmatch("[^%.]+") do
        if #label < 1 or #label > 63 then return false end
        if not label:match("^[a-z0-9][a-z0-9%-]*[a-z0-9]$") and not label:match("^[a-z0-9]$") then
            return false
        end
    end
    return true
end

-- Returns true if the host is any IP literal (standard or non-canonical IPv4
-- including decimal/hex/octal/shorthand/loopback/RFC1918/CGNAT/link-local, or
-- any IPv6 literal including RFC 4291, ::1, fe80::/10, fc00::/7, ::ffff:...,
-- 6to4, Teredo, SIIT, NAT64) or a blocked local/internal/cloud-metadata host.
function M.is_blocked_host(raw_host: any): boolean
    if type(raw_host) ~= "string" then return true end
    local host = trim(raw_host):lower()
    if host == "" then return true end
    -- Reject trailing-dot FQDN obfuscation
    local bare = host:gsub("%.+$", "")
    if bare == "" then return true end

    if BLOCKED_HOSTNAMES[bare] then return true end
    if bare:sub(-6) == ".local"
        or bare:sub(-9) == ".internal"
        or bare:sub(-10) == ".localhost"
        or bare:sub(-12) == ".localdomain"
        or bare:sub(-5) == ".home"
        or bare:sub(-5) == ".arpa"
    then
        return true
    end

    -- Reject any IPv6 literal (bracketed or raw colons)
    if bare:sub(1, 1) == "[" or bare:sub(-1) == "]" or bare:find(":", 1, true) then
        return true
    end

    -- Reject all standard & non-canonical IPv4 literals (dotted quad, shorthand,
    -- decimal integer, hex, octal)
    local parts: { string } = {}
    for seg in (bare .. "."):gmatch("([^%.]*)%.") do
        parts[#parts + 1] = seg
    end
    if #parts >= 1 and #parts <= 4 then
        local all_numeric = true
        for _, p in ipairs(parts) do
            if not is_numeric_ipv4_part(p) then
                all_numeric = false
                break
            end
        end
        if all_numeric then
            return true
        end
    end

    if not is_valid_dns_hostname(bare) then
        return true
    end

    return false
end

-- RFC 3986 authority + tail extraction: scheme://authority[path][?query][#fragment].
local function split_url(raw: any): (string?, string?, string?)
    if type(raw) ~= "string" then return nil, nil, nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil, nil, nil end
    local authority, tail = (rest :: string):match("^([^/%?#]+)(.*)$")
    if not authority or authority == "" then return nil, nil, nil end
    return scheme:lower(), authority, tail or ""
end

-- Extracts normalized scheme://host(:port) origin for response URL parity.
-- Rejects leading-zero port representations (e.g. :0443) so origin_of agrees
-- strictly with validate_base_url and validate_url.
function M.origin_of(raw: any): string?
    local scheme, authority, _ = split_url(raw)
    if not scheme or not authority or authority:find("@", 1, true) then return nil end
    local lower_auth = authority:lower()
    if lower_auth:find(":", 1, true) and not lower_auth:find("[", 1, true) then
        local h, p = lower_auth:match("^([^:]+):(%d+)$")
        if not h or not p or p:sub(1, 1) == "0" then
            return nil
        end
        if (scheme == "https" and p == "443") or (scheme == "http" and p == "80") then
            lower_auth = h
        end
    end
    return scheme .. "://" .. lower_auth
end

-- Extracts normalized URL path (excluding query/fragment) for response parity.
function M.path_of(raw: any): string?
    local _, _, tail = split_url(raw)
    if tail == nil then return nil end
    local path_part = (tail :: string):match("^([^%?#]*)") or ""
    if path_part == "" then return "/" end
    return path_part
end

function M.same_origin_and_path(expected_url: any, final_url: any): boolean
    local eo = M.origin_of(expected_url)
    local fo = M.origin_of(final_url)
    if not eo or not fo or eo ~= fo then return false end
    local ep = M.path_of(expected_url)
    local fp = M.path_of(final_url)
    if not ep or not fp then return false end
    return ep == fp
end

-- Validates and normalizes a Grafana connection base_url.
-- Enforces strictly HTTPS:443 on a public DNS hostname with zero userinfo,
-- query, fragment, control chars, backslashes, IP literals, private/local/IMDS
-- hostnames, or path traversal. Optional clean subpath (e.g. /grafana) is
-- normalized without trailing slash.
function M.validate_base_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Grafana base_url must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 512 then
        return nil, invalid("Grafana base_url is required and must be at most 512 characters")
    end
    if value:find("[%c%s#%?\\]") then
        return nil, invalid("Grafana base_url must not contain whitespace, query strings, fragments, or backslashes")
    end

    local scheme, authority, tail = split_url(value)
    if not scheme or not authority or tail == nil then
        return nil, invalid("Grafana base_url must be a valid https:// URL")
    end
    if scheme ~= "https" then
        return nil, invalid("Grafana base_url must use https://")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Grafana base_url must not embed credentials")
    end
    if authority:find("[", 1, true) or authority:find("]", 1, true) then
        return nil, invalid("Grafana base_url IP literals are not permitted")
    end

    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("Grafana base_url has an invalid host or port")
    end
    if port and port ~= "443" then
        return nil, invalid("Grafana base_url must use HTTPS port 443")
    end

    local host = string.lower(raw_host or authority)
    if host:sub(-1) == "." then
        return nil, invalid("Grafana base_url host must not end with a trailing dot")
    end
    if M.is_blocked_host(host) then
        return nil, invalid("Grafana base_url host is blocked: " .. host)
    end

    local base_path = trim(tail)
    if base_path ~= "" then
        if base_path:sub(1, 1) ~= "/" or base_path:sub(1, 2) == "//" or base_path:find("//", 1, true) then
            return nil, invalid("Grafana base_url path is malformed")
        end
        if has_traversal(base_path) then
            return nil, invalid("Grafana base_url path traversal is not permitted")
        end
        base_path = base_path:gsub("/+$", "")
    end

    return "https://" .. host .. base_path, nil
end

-- Validates an outbound Grafana URL pinned strictly to the configured base_url origin.
function M.validate_url(raw: any, base_url: string): (string?, error?)
    local norm_base, b_err = M.validate_base_url(base_url)
    if not norm_base then return nil, b_err end
    if type(raw) ~= "string" then
        return nil, invalid("Grafana URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 4096 then
        return nil, invalid("Grafana URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Grafana URL contains disallowed characters")
    end

    local scheme, authority, tail = split_url(value)
    if not scheme or not authority or tail == nil then
        return nil, invalid("Grafana URL is malformed")
    end
    if scheme ~= "https" then
        return nil, invalid("Grafana URL must use https://")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Grafana URL must not embed credentials")
    end
    if authority:find("[", 1, true) or authority:find("]", 1, true) then
        return nil, invalid("Grafana URL IP literals are not permitted")
    end

    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("Grafana URL has an invalid host or port")
    end
    if port and port ~= "443" then
        return nil, invalid("Grafana URL must use HTTPS port 443")
    end

    local host = string.lower(raw_host or authority)
    if M.is_blocked_host(host) then
        return nil, invalid("Grafana URL host is blocked: " .. host)
    end

    local expected_origin = M.origin_of(norm_base)
    local actual_origin = "https://" .. host
    if not expected_origin or actual_origin ~= expected_origin then
        return nil, invalid("Grafana URL origin does not match configured base_url")
    end

    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path == "" or path:sub(1, 1) ~= "/" then
        return nil, invalid("Grafana URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("Grafana URL path traversal is not permitted")
    end

    local base_path = M.path_of(norm_base) or ""
    if base_path == "/" then base_path = "" end
    local expected_prefix = base_path .. "/api/"
    if path:sub(1, #expected_prefix) ~= expected_prefix then
        return nil, invalid("Grafana URL path must stay under configured /api/ prefix")
    end

    return actual_origin .. path .. (query_part or ""), nil
end

function M.build_url(base_url: string, path: string, query: string?): (string?, error?)
    local norm_base, b_err = M.validate_base_url(base_url)
    if not norm_base then return nil, b_err end
    if type(path) ~= "string" or path:sub(1, 5) ~= "/api/" or path:sub(1, 2) == "//" then
        return nil, invalid("Grafana API path must start with /api/")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Grafana API path contains disallowed characters or traversal")
    end
    local full = (norm_base :: string) .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full, norm_base :: string)
end

function M.validate_access_mode(raw: any, default_val: string?): (string?, error?)
    if raw == nil then return default_val or "read_only", nil end
    if type(raw) ~= "string" then
        return nil, invalid("Grafana access_mode must be 'read_only' or 'read_write'")
    end
    local v = trim(raw):lower()
    if v == "" then return default_val or "read_only", nil end
    if v == "read_only" or v == "read_write" then return v, nil end
    return nil, invalid("Grafana access_mode must be 'read_only' or 'read_write'")
end

function M.validate_int_setting(
    raw: any,
    label: string,
    min_val: number,
    max_val: number,
    default_val: number?
): (number?, error?)
    if raw == nil then
        return default_val, nil
    end
    if type(raw) == "string" then
        local v = trim(raw)
        if v == "" then return default_val, nil end
        if not v:match("^%d+$") then
            return nil, invalid(label .. " must be an integer between " .. tostring(min_val) .. " and " .. tostring(max_val))
        end
        local n = tonumber(v)
        if not n or n ~= n or n < min_val or n > max_val then
            return nil, invalid(label .. " must be between " .. tostring(min_val) .. " and " .. tostring(max_val))
        end
        return math.floor(n), nil
    end
    if type(raw) == "number" then
        if raw ~= raw or raw ~= math.floor(raw) or raw < min_val or raw > max_val then
            return nil, invalid(label .. " must be an integer between " .. tostring(min_val) .. " and " .. tostring(max_val))
        end
        return math.floor(raw), nil
    end
    return nil, invalid(label .. " must be an integer string or number between " .. tostring(min_val) .. " and " .. tostring(max_val))
end

function M.validate_timeout_seconds(raw: any, default_val: number?): (number?, error?)
    return M.validate_int_setting(
        raw,
        "timeout_seconds",
        M.MIN_TIMEOUT_SECONDS,
        M.MAX_TIMEOUT_SECONDS,
        default_val ~= nil and default_val or M.DEFAULT_TIMEOUT_SECONDS
    )
end

function M.validate_max_query_range_seconds(raw: any, default_val: number?): (number?, error?)
    return M.validate_int_setting(
        raw,
        "max_query_range_seconds",
        M.MIN_QUERY_RANGE_SECONDS,
        M.MAX_QUERY_RANGE_SECONDS_CAP,
        default_val
    )
end

function M.validate_max_silence_duration_seconds(raw: any, default_val: number?): (number?, error?)
    return M.validate_int_setting(
        raw,
        "max_silence_duration_seconds",
        M.MIN_SILENCE_DURATION_SECONDS,
        M.MAX_SILENCE_DURATION_SECONDS_CAP,
        default_val
    )
end

function M.validate_org_id(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    local n, err = M.validate_int_setting(raw, "org_id", 1, 2147483647, nil)
    if err then return nil, err end
    if n == nil then return nil, nil end
    return tostring(n), nil
end

function M.validate_uid(raw: any, label: string): (string?, error?)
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

function M.opt_uid(raw: any, label: string): (string?, error?)
    if raw == nil then return nil, nil end
    return M.validate_uid(raw, label)
end

function M.validate_id(raw: any, label: string): (string?, error?)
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

function M.parse_uid_list(raw: any, label: string): ({ string }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) == "string" then
        local cleaned = trim(raw)
        if cleaned == "" then return nil, nil end
        if #cleaned > 2048 then
            return nil, invalid(label .. " exceeds maximum length of 2048 characters")
        end
        local seen: { [string]: boolean } = {}
        local out: { string } = {}
        for part in (cleaned .. ","):gmatch("([^,]*),") do
            local uid, err = M.validate_uid(part, label .. " entry")
            if not uid then return nil, err end
            if not seen[uid :: string] then
                seen[uid :: string] = true
                out[#out + 1] = uid :: string
                if #out > 100 then
                    return nil, invalid(label .. " may contain at most 100 UIDs")
                end
            end
        end
        table.sort(out)
        return out, nil
    end
    if type(raw) == "table" then
        local seen: { [string]: boolean } = {}
        local out: { string } = {}
        for _, item in ipairs(raw :: { any }) do
            local uid, err = M.validate_uid(item, label .. " entry")
            if not uid then return nil, err end
            if not seen[uid :: string] then
                seen[uid :: string] = true
                out[#out + 1] = uid :: string
                if #out > 100 then
                    return nil, invalid(label .. " may contain at most 100 UIDs")
                end
            end
        end
        if #out == 0 then return nil, nil end
        table.sort(out)
        return out, nil
    end
    return nil, invalid(label .. " must be a comma-separated string or array of UIDs")
end

function M.opt_string(raw: any, label: string, max_len: number?): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if v == "" then
        return nil, invalid(label .. " must not be empty or whitespace-only")
    end
    local cap = max_len or 4096
    if #v > cap then
        return nil, invalid(label .. " exceeds maximum length of " .. tostring(cap) .. " characters")
    end
    return v, nil
end

function M.req_string(raw: any, label: string, max_len: number?): (string?, error?)
    if raw == nil then
        return nil, invalid(label .. " is required")
    end
    return M.opt_string(raw, label, max_len)
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Redacts explicit secrets (length >= 4), Bearer credentials, JWT tokens, and
-- Grafana Service Account / Cloud token prefixes (glsa_..., glc_...).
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
    out = out:gsub("glsa_[A-Za-z0-9_%-]+", "[REDACTED]")
    out = out:gsub("glc_[A-Za-z0-9_%+/=-]+", "[REDACTED]")
    return out
end

return M

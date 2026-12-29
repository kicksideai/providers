-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 *.zendesk.com/api/v2/... origin allowlist, subdomain &
-- numeric ID validation, metadata/octal-IPv4 SSRF guards, allowed_group_ids
-- parsing, and Basic Auth / token redaction for the Zendesk REST API v2.

local endpoints = require("endpoints")

local M = {}

M.DEFAULT_API_TEMPLATE = "https://{subdomain}.zendesk.com"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.zendesk:endpoints"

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
    if path:find("\\", 1, true) or path:find("//", 1, true) then
        return true
    end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then return true end
    end
    return false
end

local function is_octal_ipv4(host: string): boolean
    local a, b, c, d = host:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return false end
    for _, part in ipairs({ a, b, c, d }) do
        if #part > 1 and part:sub(1, 1) == "0" then
            return true
        end
    end
    return false
end

local function is_metadata_host(host: string): boolean
    local h = host:lower()
    if h == "100.100.100.200" or h == "[::ffff:100.100.100.200]" or h == "[::ffff:6464:64c8]" then
        return true
    end
    if h:match("^169%.254%.") or h:match("^%[fd00:ec2::254%]") or h:match("^%[fe80:") then
        return true
    end
    if h:find("169.254.", 1, true) or h:find("a9fe:", 1, true) or h:find("6464:64c8", 1, true) then
        return true
    end
    if h == "metadata.google.internal" or h == "metadata.azure.internal" or h == "metadata.goog" or h == "instance-data" then
        return true
    end
    return false
end

local function extract_authority_host(authority: string): (string?, string?)
    if authority:sub(1, 1) == "[" then
        local bracketed, rest = authority:match("^(%[[^%]]+%])(.*)$")
        if not bracketed or not rest then return nil, nil end
        local b_str = bracketed :: string
        local r_str = rest :: string
        if r_str == "" then return b_str:lower(), nil end
        local port = r_str:match("^:(%d+)$")
        if not port then return nil, nil end
        return b_str:lower(), port
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, nil
    end
    return string.lower(raw_host or authority), port
end

-- Strictly validates a Zendesk subdomain against ^[a-z0-9][a-z0-9-]*$ (1..63 chars).
function M.validate_subdomain(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Zendesk subdomain must be a string")
    end
    local value = trim(raw)
    if #value < 1 or #value > 63 then
        return nil, invalid("Zendesk subdomain must be between 1 and 63 characters")
    end
    if not value:match("^[a-z0-9][a-z0-9%-]*$") then
        return nil, invalid("Zendesk subdomain must match ^[a-z0-9][a-z0-9-]*$ (lowercase letters, digits, hyphens)")
    end
    return value, nil
end

function M.validate_email(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Zendesk agent email must be a string")
    end
    local value = trim(raw)
    if #value < 3 or #value > 254 or value:find("[%c%s:]") then
        return nil, invalid("Zendesk agent email is invalid")
    end
    if not value:match("^[^@:%s%c]+@[^@:%s%c]+%.[^@:%s%c]+$") then
        return nil, invalid("Zendesk agent email must be a valid email address")
    end
    return value, nil
end

-- Strictly validates a positive numeric Zendesk resource ID (ticket, group, user, article).
function M.validate_numeric_id(raw: any, label: string): (string?, error?)
    local s: string
    if type(raw) == "number" then
        if raw ~= raw or raw <= 0 or raw >= math.huge or raw ~= math.floor(raw) then
            return nil, invalid(label .. " must be a positive numeric ID")
        end
        local i = math.tointeger(raw)
        s = i ~= nil and tostring(i) or string.format("%.0f", raw)
    elseif type(raw) == "string" then
        s = trim(raw)
    else
        return nil, invalid(label .. " must be a positive numeric ID")
    end
    if #s < 1 or #s > 20 or not s:match("^[1-9][0-9]*$") then
        return nil, invalid(label .. " must be a positive numeric ID")
    end
    return s, nil
end

function M.validate_locale(raw: any): (string?, error?)
    if raw == nil or raw == "" then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("Help Center locale must be a string")
    end
    local value = trim(raw):lower()
    if value == "" then return nil, nil end
    if #value > 16 or (not value:match("^[a-z][a-z][a-z]?(%-[a-z0-9][a-z0-9%-]*)$") and not value:match("^[a-z][a-z][a-z]?$")) then
        return nil, invalid("Help Center locale has an invalid format (example: en-us)")
    end
    return value, nil
end

-- Parses optional comma-separated numeric group IDs into { set = { [id]=true }, list = { id... } }.
-- Returns (nil, nil) when unrestricted (nil or blank).
function M.parse_allowed_group_ids(raw: any): ({ set: { [string]: boolean }, list: { string } }?, error?)
    if raw == nil then return nil, nil end
    local tokens: { any } = {}
    if type(raw) == "string" then
        local trimmed = trim(raw)
        if trimmed == "" then return nil, nil end
        for part in (trimmed .. ","):gmatch("([^,]*),") do
            local p = trim(part)
            if p ~= "" then
                tokens[#tokens + 1] = p
            end
        end
    elseif type(raw) == "table" then
        for _, item in ipairs(raw :: { any }) do
            tokens[#tokens + 1] = item
        end
    else
        return nil, invalid("allowed_group_ids must be a comma-separated list of numeric group IDs")
    end
    if #tokens == 0 then return nil, nil end

    local set: { [string]: boolean } = {}
    local list: { string } = {}
    for _, tok in ipairs(tokens) do
        local id, err = M.validate_numeric_id(tok, "allowed_group_ids entry")
        if not id then return nil, err end
        local id_str = id :: string
        if not set[id_str] then
            set[id_str] = true
            list[#list + 1] = id_str
        end
    end
    table.sort(list)
    return { set = set, list = list }, nil
end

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
        or msg:find("not found", 1, true)
    then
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
        if is_missing_endpoint_error(raw) then
            return nil, nil
        end
        if type(raw) == "userdata" then
            return nil, raw :: error
        end
        return nil, errors.new({ kind = errors.INTERNAL, message = "Zendesk endpoint override lookup failed: " .. tostring(raw) })
    end
    if call_err ~= nil then
        if is_missing_endpoint_error(call_err) then
            return nil, nil
        end
        if type(call_err) == "userdata" then
            return nil, call_err :: error
        end
        return nil, errors.new({ kind = errors.INTERNAL, message = "Zendesk endpoint override lookup failed: " .. tostring(call_err) })
    end
    if raw == nil then
        return nil, nil
    end
    if type(raw) ~= "string" then
        return nil, invalid("Zendesk endpoint override must be a string")
    end
    local cleaned = trim(raw):gsub("/+$", "")
    if cleaned == "" then
        return nil, invalid("Zendesk endpoint override must not be empty")
    end
    return cleaned, nil
end

local function resolve_configured_origin(subdomain: string?): (string?, error?)
    local raw, err = configured_endpoint_raw()
    if err then return nil, err end
    if not raw or raw == M.DEFAULT_API_TEMPLATE then
        return nil, nil
    end
    if raw:find("{subdomain}", 1, true) then
        if type(subdomain) ~= "string" or subdomain == "" then
            return nil, invalid("Zendesk endpoint override template requires a subdomain")
        end
        return (raw:gsub("{subdomain}", subdomain)), nil
    end
    return raw, nil
end

function M.api_origin(subdomain: any): (string?, error?)
    local sub, err = M.validate_subdomain(subdomain)
    if not sub then return nil, err end
    local sub_str = sub :: string
    local override, ov_err = resolve_configured_origin(sub_str)
    if ov_err then return nil, ov_err end
    if override then
        return override, nil
    end
    return "https://" .. sub_str .. ".zendesk.com", nil
end

-- Validates an outbound Zendesk URL. By default enforces strictly HTTPS:443 on
-- https://<subdomain>.zendesk.com/api/v2/... with no userinfo, fragments,
-- backslashes, trailing-dot hosts, octal IPv4, metadata hosts, or traversal.
-- When kickside.zendesk:endpoint_api is explicitly overridden by the host
-- (for mock HTTP testing), allows URLs strictly under <override>/api/v2/...
-- while still enforcing metadata, octal-IPv4, trailing-dot, userinfo, and
-- traversal rejections.
function M.validate_url(raw: any, expected_subdomain: string?): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Zendesk URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("Zendesk URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Zendesk URL contains disallowed characters")
    end

    local expected_sub: string? = nil
    if expected_subdomain ~= nil and expected_subdomain ~= "" then
        local valid_sub, sub_err = M.validate_subdomain(expected_subdomain)
        if not valid_sub then return nil, sub_err end
        expected_sub = valid_sub
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then
        return nil, invalid("Zendesk URL must include a valid scheme and authority")
    end
    local authority, tail = (rest :: string):match("^([^/%?]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Zendesk URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Zendesk URL must not embed credentials")
    end
    local host, port = extract_authority_host(authority)
    if not host then
        return nil, invalid("Zendesk URL has an invalid host or port")
    end
    local host_str = host :: string
    if host_str:sub(-1) == "." then
        return nil, invalid("Zendesk URL host must not have a trailing dot")
    end
    if is_octal_ipv4(host_str) then
        return nil, invalid("Zendesk URL must not use octal IPv4 notation")
    end
    if is_metadata_host(host_str) then
        return nil, invalid("Zendesk URL must not target cloud metadata endpoints")
    end

    local override, ov_err = resolve_configured_origin(expected_sub)
    if ov_err then return nil, ov_err end
    if override then
        local prefix = override .. "/"
        if value:sub(1, #prefix) == prefix then
            local before_query = value:match("^([^%?]*)") or ""
            if before_query:find("@", 1, true) then
                return nil, invalid("Zendesk URL must not embed credentials")
            end
            local rel = value:sub(#override + 1)
            local rel_path = rel:match("^([^%?]*)") or ""
            if rel_path:sub(1, 8) ~= "/api/v2/" or #rel_path <= 8 then
                return nil, invalid("Zendesk URL path must be under /api/v2/")
            end
            if has_traversal(rel_path) then
                return nil, invalid("Zendesk URL path traversal is not permitted")
            end
            return value, nil
        end
    end

    if scheme:lower() ~= "https" then
        return nil, invalid("Zendesk URL must use https://")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Zendesk URL must use HTTPS port 443")
    end
    local label = host_str:match("^([a-z0-9][a-z0-9%-]*)%.zendesk%.com$")
    if not label or #label > 63 then
        return nil, invalid("Zendesk URL host must be a valid *.zendesk.com subdomain: " .. host_str)
    end
    if expected_sub and label ~= expected_sub then
        return nil, invalid("Zendesk URL host does not match connection subdomain")
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path:sub(1, 8) ~= "/api/v2/" or #path <= 8 then
        return nil, invalid("Zendesk URL path must be under /api/v2/")
    end
    if has_traversal(path) then
        return nil, invalid("Zendesk URL path traversal is not permitted")
    end
    return "https://" .. host_str .. path .. (query_part or ""), nil
end

function M.origin_key(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil end
    local authority = (rest :: string):match("^([^/%?]+)")
    if not authority or authority:find("@", 1, true) then return nil end
    local host, port = extract_authority_host(authority)
    if not host then return nil end
    local sl = scheme:lower()
    local eff_port = port or (sl == "https" and "443" or (sl == "http" and "80" or nil))
    if not eff_port then return nil end
    return sl .. "://" .. (host :: string) .. ":" .. eff_port
end

-- Validates an external display/article URL (e.g. Help Center html_url).
-- Strictly requires https:// with no whitespace, control chars, backslashes,
-- userinfo, trailing dot, octal IPv4, or metadata hosts; returns nil if invalid.
function M.sanitize_https_url(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local value = trim(raw)
    if value == "" or #value > 2048 then return nil end
    if value:find("[%c%s\\]") then return nil end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then return nil end
    local authority = (rest :: string):match("^([^/%?#]+)")
    if not authority or authority:find("@", 1, true) then return nil end
    local host = extract_authority_host(authority)
    if not host then return nil end
    local h = host :: string
    if h:sub(-1) == "." or is_octal_ipv4(h) or is_metadata_host(h) then return nil end
    return value
end

function M.build_api_url(subdomain: any, path: string, query: string?): (string?, error?)
    local sub, sub_err = M.validate_subdomain(subdomain)
    if not sub then return nil, sub_err end
    local sub_str = sub :: string
    if type(path) ~= "string" or path:sub(1, 8) ~= "/api/v2/" or #path <= 8 then
        return nil, invalid("Zendesk API path must start with /api/v2/")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Zendesk API path contains disallowed characters or traversal")
    end
    local origin, o_err = M.api_origin(sub_str)
    if not origin then return nil, o_err end
    local full = (origin :: string) .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full, sub_str)
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Defensively redacts explicit secrets (raw api_token, email/token:api_token,
-- base64-encoded Basic credentials) as well as any Basic or Bearer auth headers.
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
    out = out:gsub("[Bb][Aa][Ss][Ii][Cc]%s+[A-Za-z0-9%+/=_%-]+", "Basic [REDACTED]")
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    return out
end

return M

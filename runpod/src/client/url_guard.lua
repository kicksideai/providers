-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin allowlist, resource ID validation, and secret redaction
-- for the RunPod REST API v2 (https://api.runpod.io/v2) and GraphQL endpoint
-- (https://api.runpod.io/graphql).

local endpoints = require("endpoints")

local M = {}

M.API_ORIGIN = "https://api.runpod.io"
M.REST_BASE = "https://api.runpod.io/v2"
M.GRAPHQL_URL = "https://api.runpod.io/graphql"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.runpod:endpoints"

local ALLOWED_HOSTS: { [string]: boolean } = {
    ["api.runpod.io"] = true,
}

local LOOPBACK_HOSTS: { [string]: boolean } = {
    ["127.0.0.1"] = true,
    ["localhost"] = true,
}

local BLOCKED_METADATA_HOSTS: { [string]: boolean } = {
    ["169.254.169.254"] = true,
    ["169.254.170.2"] = true,
    ["169.254.169.253"] = true,
    ["100.100.100.200"] = true,
    ["0.0.0.0"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.azure.internal"] = true,
    ["metadata.goog"] = true,
    ["instance-data"] = true,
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

function M.api_origin(): string
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw = pcall(ep.get, ENDPOINTS_ENTRY, "api")
        if ok and type(raw) == "string" then
            local cleaned = trim(raw):gsub("/+$", "")
            if cleaned ~= "" then return cleaned end
        end
    end
    return M.API_ORIGIN
end

function M.rest_base(): string
    return M.api_origin() .. "/v2"
end

function M.graphql_url(): string
    return M.api_origin() .. "/graphql"
end

local function is_metadata_or_bad_host(host: string): boolean
    local h = host:lower()
    if BLOCKED_METADATA_HOSTS[h] then return true end
    if h:match("^169%.254%.") or h:match("^0%.") then return true end
    if h:sub(1, 1) == "[" then
        local inner = h:match("^%[(.*)%]$") or ""
        if inner == "" or inner == "::" or inner:match("^fe[89ab]") or inner:match("^fd00:0?ec2:")
            or inner:find("169.254.", 1, true) or inner:find("a9fe:", 1, true)
            or inner:find("100.100.100.200", 1, true) then
            return true
        end
    end
    return false
end

local function split_ipv6_authority(authority: string): (string?, string?)
    local v6, p = authority:match("^%[([%da-fA-F:%.]+)%]:(%d+)$")
    if v6 then return v6, p end
    local v6_only = authority:match("^%[([%da-fA-F:%.]+)%]$")
    if v6_only then return v6_only, nil end
    return nil, nil
end

local function parse_authority(authority: string): (string?, integer?, error?)
    if authority == "" or authority:find("@", 1, true) then
        return nil, nil, invalid("RunPod URL must not embed credentials")
    end
    local host: string
    local port_str: string? = nil
    if authority:sub(1, 1) == "[" then
        local v6, p = split_ipv6_authority(authority)
        if not v6 then
            return nil, nil, invalid("RunPod URL has an invalid IPv6 host or port")
        end
        host = "[" .. string.lower(v6) .. "]"
        port_str = p
    else
        local raw_host, p = authority:match("^([^:]+):(%d+)$")
        if authority:find(":", 1, true) and not p then
            return nil, nil, invalid("RunPod URL has an invalid host or port")
        end
        host = string.lower(raw_host or authority)
        port_str = p
        if not host:match("^[a-z0-9][a-z0-9%.%-]*$") or host:find("..", 1, true) or host:match("[%.%-]$") then
            return nil, nil, invalid("RunPod URL has an invalid hostname")
        end
    end
    local port: integer? = nil
    if port_str then
        local pnum = tonumber(port_str)
        if not pnum or pnum ~= math.floor(pnum) or pnum < 1 or pnum > 65535 then
            return nil, nil, invalid("RunPod URL has an invalid port")
        end
        port = math.floor(pnum)
    end
    return host, port, nil
end

-- Returns canonical "scheme://host[:port]" (with default ports omitted) for
-- strict same-origin validation on HTTP responses.
function M.origin_of(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil end
    local lscheme = scheme:lower()
    if lscheme ~= "https" and lscheme ~= "http" then return nil end
    local authority = (rest :: string):match("^([^/%?#]+)")
    if not authority then return nil end
    local host, port, err = parse_authority(authority)
    if err or not host then return nil end
    if port then
        if (lscheme == "https" and port == 443) or (lscheme == "http" and port == 80) then
            return lscheme .. "://" .. host
        end
        return lscheme .. "://" .. host .. ":" .. tostring(port)
    end
    return lscheme .. "://" .. host
end

-- Validates an outbound RunPod URL. By default rejects anything other than
-- HTTPS:443 on api.runpod.io with no userinfo, fragments, control chars, or
-- traversal. When kickside.runpod:endpoint_api is explicitly overridden by the
-- host (for example in local/CI stub previews), enforces HTTPS (or loopback
-- HTTP strictly on 127.0.0.1/localhost), valid port, non-metadata host, no
-- userinfo/fragments/traversal, and strict configured origin prefix matching.
function M.validate_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("RunPod URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 1024 then
        return nil, invalid("RunPod URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("RunPod URL contains disallowed characters")
    end

    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then
        return nil, invalid("RunPod URL must use https://")
    end
    local lscheme = scheme:lower()
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("RunPod URL is missing authority")
    end
    local host, port, auth_err = parse_authority(authority)
    if auth_err or not host then
        return nil, auth_err
    end
    if is_metadata_or_bad_host(host) then
        return nil, invalid("RunPod URL host is blocked")
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("RunPod URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("RunPod URL path traversal is not permitted")
    end

    local configured = M.api_origin()
    if configured ~= M.API_ORIGIN then
        if lscheme == "http" then
            if not LOOPBACK_HOSTS[host] then
                return nil, invalid("RunPod URL must use https:// for non-loopback overrides")
            end
        elseif lscheme ~= "https" then
            return nil, invalid("RunPod URL must use https://")
        end
        local prefix = configured .. "/"
        if value ~= configured and value:sub(1, #prefix) ~= prefix then
            return nil, invalid("RunPod URL must stay under the configured endpoint_api origin")
        end
        if value:find("@", 1, true) then
            return nil, invalid("RunPod URL must not embed credentials")
        end
        return value, nil
    end

    if lscheme ~= "https" then
        return nil, invalid("RunPod URL must use https://")
    end
    if port and port ~= 443 then
        return nil, invalid("RunPod URL must use HTTPS port 443")
    end
    if not ALLOWED_HOSTS[host] then
        return nil, invalid("RunPod URL host is not an allowed RunPod origin: " .. host)
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_rest_url(path: string, query: string?): (string?, error?)
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("RunPod API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("RunPod API path contains disallowed characters or traversal")
    end
    local full = M.rest_base() .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full)
end

-- Strict resource ID validation: ^[A-Za-z0-9_-]{1,64}$
function M.validate_id(raw: any, label: string): (string?, error?)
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

function M.validate_datacenter_id(raw: any): (string?, error?)
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 32 or not v:match("^[A-Za-z0-9_%-]+$") then
        return nil, invalid("Invalid RunPod datacenter ID")
    end
    return v, nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Defensively redacts the caller's exact API key, any rpa_* token, and any
-- Bearer credential header value before returning errors or details.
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
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr][ \t]+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("([Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn][ \t]*:[ \t]*)([^%s\"';,%)%]}]+[ \t]+[^%s\"';,%)%]}]+)", "%1[REDACTED]")
    out = out:gsub("([Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn][ \t]*:[ \t]*)([^%s\"';,%)%]}]+)", "%1[REDACTED]")
    out = out:gsub("rpa_[A-Za-z0-9_%-]+", "[REDACTED]")
    return out
end

return M

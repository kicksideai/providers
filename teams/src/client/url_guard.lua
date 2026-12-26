-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin allowlist for Microsoft Teams Bot Framework & Entra ID.
-- Rejects plain HTTP, non-443 ports, IP literals, private/local/internal hosts,
-- arbitrary non-Microsoft domains, userinfo, fragments, and path traversal.

local endpoints = require("endpoints")

local M = {}
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.teams:endpoints"
local DEFAULT_SERVICE_URL = "https://smba.trafficmanager.net/amer"
local DEFAULT_TOKEN_ORIGIN = "https://login.microsoftonline.com"
local DEFAULT_JWKS_URL = "https://login.botframework.com/v1/.well-known/keys"

local SERVICE_SUFFIXES: { string } = {
    ".botframework.com",
}

local EXACT_SERVICE_HOSTS: { [string]: boolean } = {
    ["api.botframework.com"] = true,
    ["smba.trafficmanager.net"] = true,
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

local function is_allowed_service_host(host: string): boolean
    if EXACT_SERVICE_HOSTS[host] then return true end
    if host:find(":", 1, true) or host:sub(1, 1) == "[" then return false end
    if host:match("^%d+%.%d+%.%d+%.%d+$") then return false end
    if not host:match("^[a-z0-9][a-z0-9%.%-]*$") or host:find("..", 1, true)
        or host:match("[%.%-]$") or host:find(".-", 1, true) or host:find("-.", 1, true) then
        return false
    end
    for _, suffix in ipairs(SERVICE_SUFFIXES) do
        if #host > #suffix and host:sub(-#suffix) == suffix then
            local prefix = host:sub(1, #host - #suffix)
            if prefix ~= "" and prefix:sub(-1) ~= "." and prefix:sub(1, 1) ~= "-" then
                return true
            end
        end
    end
    return false
end

function M.default_service_url(): string
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw = pcall(ep.get, ENDPOINTS_ENTRY, "api")
        if ok and type(raw) == "string" then
            local cleaned = trim(raw):gsub("/+$", "")
            if cleaned ~= "" then return cleaned end
        end
    end
    return DEFAULT_SERVICE_URL
end

function M.token_origin(): string
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw = pcall(ep.get, ENDPOINTS_ENTRY, "token")
        if ok and type(raw) == "string" then
            local cleaned = trim(raw):gsub("/+$", "")
            if cleaned ~= "" then return cleaned end
        end
    end
    return DEFAULT_TOKEN_ORIGIN
end

function M.jwks_url(): string
    local ep = M._endpoints
    if type(ep) == "table" and type(ep.get) == "function" then
        local ok, raw = pcall(ep.get, ENDPOINTS_ENTRY, "jwks")
        if ok and type(raw) == "string" then
            local cleaned = trim(raw):gsub("/+$", "")
            if cleaned ~= "" then return cleaned end
        end
    end
    return DEFAULT_JWKS_URL
end

-- Returns canonical "scheme://host[:port]" (lowercased, default :443/:80 omitted)
-- for strict same-origin checks on caller overrides and redirect responses.
function M.origin_of(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil end
    local lscheme = scheme:lower()
    local authority = (rest :: string):match("^([^/%?#]+)")
    if not authority or authority == "" or authority:find("@", 1, true) then return nil end
    local host, port = authority:match("^([^:]+):(%d+)$")
    local lhost = string.lower(host or authority)
    if port then
        local pnum = tonumber(port)
        if not pnum then return nil end
        if (lscheme == "https" and pnum == 443) or (lscheme == "http" and pnum == 80) then
            return lscheme .. "://" .. lhost
        end
        return lscheme .. "://" .. lhost .. ":" .. tostring(pnum)
    end
    return lscheme .. "://" .. lhost
end

function M.same_origin(a: any, b: any): boolean
    local oa = M.origin_of(a)
    local ob = M.origin_of(b)
    return oa ~= nil and ob ~= nil and oa == ob
end

-- Validates a Bot Framework serviceUrl and returns normalized base URL with no
-- trailing slash (e.g. "https://smba.trafficmanager.net/amer"). When
-- kickside.teams:endpoint_api is explicitly overridden by the host, allows that
-- configured origin prefix while still rejecting userinfo, fragments, and traversal.
function M.validate_service_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Teams service_url must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 512 then
        return nil, invalid("Teams service_url is empty or too long")
    end
    if value:find("[%c%s?#\\]") then
        return nil, invalid("Teams service_url contains disallowed characters")
    end
    local configured = M.default_service_url()
    if configured ~= DEFAULT_SERVICE_URL then
        local normalized = value:gsub("/+$", "")
        local prefix = configured .. "/"
        if normalized == configured or normalized:sub(1, #prefix) == prefix then
            if normalized:find("@", 1, true) then
                return nil, invalid("Teams service_url must not embed credentials")
            end
            local rest = normalized:sub(#configured + 1)
            if has_traversal(rest) then
                return nil, invalid("Teams service_url path traversal is not permitted")
            end
            return normalized, nil
        end
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Teams service_url must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Teams service_url is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Teams service_url must not embed credentials")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("Teams service_url has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Teams service_url must use HTTPS port 443")
    end
    local host = string.lower(raw_host or authority)
    if not is_allowed_service_host(host) then
        return nil, invalid("Teams service_url host is not an allowed Bot Framework origin: " .. host)
    end
    local path: string = (tail :: string):gsub("/+$", "")
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("Teams service_url path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("Teams service_url path traversal is not permitted")
    end
    return "https://" .. host .. path, nil
end

-- Validates an Entra ID tenant identifier (UUID, domain, or "botframework.com" /
-- "common" / "organizations") and returns the exact HTTPS token endpoint URL.
function M.token_url(tenant_id: any): (string?, error?)
    local t = trim(tenant_id):lower()
    if t == "" then
        t = "botframework.com"
    end
    if not t:match("^[a-z0-9][a-z0-9%.%-]*$") or #t > 128 or t:find("..", 1, true)
        or t:find("/", 1, true) or t:find("\\", 1, true) then
        return nil, invalid("Invalid Entra tenant_id for Teams OAuth")
    end
    return M.token_origin() .. "/" .. t .. "/oauth2/v2.0/token", nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Validates a conversation or activity ID used in Bot Framework REST paths.
function M.validate_path_id(raw: any, label: string): (string?, error?)
    local v = trim(raw)
    if v == "" or #v > 512 then
        return nil, invalid(label .. " is required")
    end
    if v == "." or v == ".." or v:find("[/\\#%?%c%s]") then
        return nil, invalid(label .. " contains disallowed characters")
    end
    local lowered = v:lower()
    if lowered:find("%2e", 1, true) or lowered:find("%2f", 1, true) or lowered:find("%5c", 1, true) then
        return nil, invalid(label .. " contains disallowed encoded traversal")
    end
    return v, nil
end

function M.validate_graph_url(path: string): (string?, error?)
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("Graph path must start with /")
    end
    if path:find("[%c%s@#\\]") or has_traversal(path) then
        return nil, invalid("Graph path contains disallowed characters or traversal")
    end
    return "https://graph.microsoft.com/v1.0" .. path, nil
end

return M

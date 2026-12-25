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

-- Validates an outbound RunPod URL. By default rejects anything other than
-- HTTPS:443 on api.runpod.io with no userinfo, fragments, control chars, or
-- traversal. When kickside.runpod:endpoint_api is explicitly overridden by the
-- host (for example in local/CI stub previews), allows URLs strictly under that
-- configured origin prefix while still rejecting userinfo, fragments, and traversal.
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
    local configured = M.api_origin()
    if configured ~= M.API_ORIGIN then
        local prefix = configured .. "/"
        if value == configured or value:sub(1, #prefix) == prefix then
            local rest = value:sub(#configured + 1)
            local path_part = rest:match("^([^%?]*)") or ""
            if value:find("@", 1, true) then
                return nil, invalid("RunPod URL must not embed credentials")
            end
            if has_traversal(path_part) then
                return nil, invalid("RunPod URL path traversal is not permitted")
            end
            return value, nil
        end
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("RunPod URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("RunPod URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("RunPod URL must not embed credentials")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("RunPod URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("RunPod URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or authority)
    if not ALLOWED_HOSTS[host] then
        return nil, invalid("RunPod URL host is not an allowed RunPod origin: " .. host)
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("RunPod URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("RunPod URL path traversal is not permitted")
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
    out = out:gsub("Bearer%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("bearer%s+[^%s\"';,%)%]}]+", "bearer [REDACTED]")
    out = out:gsub("rpa_[A-Za-z0-9_%-]+", "[REDACTED]")
    return out
end

return M

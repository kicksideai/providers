-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS:443 origin allowlist, resource identifier validation, project
-- allowlist parsing, and Bearer/token/secret redaction for Vercel REST API
-- (https://api.vercel.com).

local endpoints = require("endpoints")

local M = {}

M.API_ORIGIN = "https://api.vercel.com"
M._endpoints = endpoints

local ENDPOINTS_ENTRY = "kickside.vercel:endpoints"

local ALLOWED_HOSTS: { [string]: boolean } = {
    ["api.vercel.com"] = true,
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

-- Extracts normalized scheme://host(:port) origin for redirect validation.
function M.origin_of(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil end
    local authority = (rest :: string):match("^([^/%?#]+)")
    if not authority or authority == "" or authority:find("@", 1, true) then return nil end
    local lower_scheme = scheme:lower()
    local lower_auth = authority:lower()
    if lower_scheme == "https" then
        lower_auth = lower_auth:gsub(":443$", "")
    elseif lower_scheme == "http" then
        lower_auth = lower_auth:gsub(":80$", "")
    end
    return lower_scheme .. "://" .. lower_auth
end

-- Validates an outbound Vercel URL. By default enforces strictly HTTPS:443 on
-- api.vercel.com with no userinfo, fragments, control chars, backslashes, or
-- path traversal. When kickside.vercel:endpoint_api is explicitly overridden
-- by the host (for example in local/CI mock HTTP tests), allows URLs strictly
-- under that configured origin prefix while preserving userinfo, fragment,
-- control-char, and path-traversal rejection.
function M.validate_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Vercel URL must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 2048 then
        return nil, invalid("Vercel URL is empty or too long")
    end
    if value:find("[%c%s#\\]") then
        return nil, invalid("Vercel URL contains disallowed characters")
    end
    local configured = M.api_origin()
    if configured ~= M.API_ORIGIN then
        local prefix = configured .. "/"
        if value == configured or value:sub(1, #prefix) == prefix then
            local cfg_rest = configured:match("^[A-Za-z][A-Za-z0-9%+%.%-]*://(.+)$") or ""
            local cfg_authority = cfg_rest:match("^([^/%?#]+)") or ""
            if cfg_authority:find("@", 1, true) then
                return nil, invalid("Vercel URL must not embed credentials")
            end
            local rest = value:sub(#configured + 1)
            local path_part = rest:match("^([^%?]*)") or ""
            if has_traversal(path_part) then
                return nil, invalid("Vercel URL path traversal is not permitted")
            end
            return value, nil
        end
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Vercel URL must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Vercel URL is missing authority")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Vercel URL must not embed credentials")
    end
    local raw_host, port = authority:match("^([^:]+):(%d+)$")
    if authority:find(":", 1, true) and not port then
        return nil, invalid("Vercel URL has an invalid host or port")
    end
    if port and tonumber(port) ~= 443 then
        return nil, invalid("Vercel URL must use HTTPS port 443")
    end
    local host = string.lower(raw_host or authority)
    if not ALLOWED_HOSTS[host] then
        return nil, invalid("Vercel URL host is not an allowed Vercel origin: " .. host)
    end
    local path_part, query_part = (tail :: string):match("^([^%?]*)(.*)$")
    local path: string = path_part or ""
    if path ~= "" and path:sub(1, 1) ~= "/" then
        return nil, invalid("Vercel URL path must start with /")
    end
    if has_traversal(path) then
        return nil, invalid("Vercel URL path traversal is not permitted")
    end
    return "https://" .. host .. path .. (query_part or ""), nil
end

function M.build_url(path: string, query: string?): (string?, error?)
    if type(path) ~= "string" or path:sub(1, 1) ~= "/" or path:sub(1, 2) == "//" then
        return nil, invalid("Vercel API path must start with /")
    end
    if path:find("[%c%s@#\\?]") or has_traversal(path) then
        return nil, invalid("Vercel API path contains disallowed characters or traversal")
    end
    local full = M.api_origin() .. path
    if type(query) == "string" and query ~= "" then
        full = full .. "?" .. query
    end
    return M.validate_url(full)
end

-- Strict identifier validation for team IDs, deployment IDs, etc.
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

-- Validates a Vercel project ID (prj_...) or project name (alphanumeric, -, _, .).
function M.validate_project_ref(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 100 then
        return nil, invalid(label .. " must be between 1 and 100 characters")
    end
    if v == "." or v == ".." or v:find("..", 1, true) then
        return nil, invalid(label .. " must not contain path traversal segments")
    end
    if not v:match("^[A-Za-z0-9][A-Za-z0-9._%-]*$") then
        return nil, invalid(label .. " contains disallowed characters")
    end
    return v, nil
end

-- Validates a Vercel deployment ID (dpl_...) or deployment hostname.
function M.validate_deployment_ref(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 253 then
        return nil, invalid(label .. " must be between 1 and 253 characters")
    end
    if v == "." or v == ".." or v:find("..", 1, true) then
        return nil, invalid(label .. " must not contain path traversal segments")
    end
    if not v:match("^[A-Za-z0-9][A-Za-z0-9._%-]*$") then
        return nil, invalid(label .. " contains disallowed characters")
    end
    return v, nil
end

-- Validates an environment variable key name.
function M.validate_env_key(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Environment variable key must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 256 then
        return nil, invalid("Environment variable key must be between 1 and 256 characters")
    end
    if not v:match("^[A-Za-z_][A-Za-z0-9_]*$") then
        return nil, invalid("Environment variable key must match ^[A-Za-z_][A-Za-z0-9_]*$")
    end
    return v, nil
end

-- Parses comma-separated allowed_project_ids into a lowercase lookup set.
-- Returns nil when empty/unset (unrestricted).
function M.parse_allowed_projects(csv: any): { [string]: boolean }?
    local cleaned = trim(csv)
    if cleaned == "" then return nil end
    local out: { [string]: boolean } = {}
    local count = 0
    for part in cleaned:gmatch("[^,]+") do
        local item = trim(part)
        if item ~= "" then
            out[item:lower()] = true
            count = count + 1
        end
    end
    if count == 0 then return nil end
    return out
end

function M.has_non_id_entries(allowed: { [string]: boolean }?): boolean
    if not allowed then return false end
    for entry, _ in pairs(allowed) do
        if entry:sub(1, 4) ~= "prj_" then
            return true
        end
    end
    return false
end

function M.project_allowed(project_id: any, project_name: any, allowed: { [string]: boolean }?): boolean
    if not allowed then return true end
    local id = trim(project_id)
    if id ~= "" and allowed[id:lower()] then return true end
    local name = trim(project_name)
    if name ~= "" and allowed[name:lower()] then return true end
    return false
end

-- Authoritative deployment-level allowlist check: when project_id is present,
-- only matches project_id directly (never trusts mutable deployment.name unless
-- no project_id is present). Callers with name-based allowlists should resolve
-- the authoritative project record via get_project(project_id) first.
function M.deployment_project_id_allowed(project_id: any, allowed: { [string]: boolean }?): boolean
    if not allowed then return true end
    local id = trim(project_id)
    if id == "" then return false end
    return allowed[id:lower()] == true
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

-- Defensively redacts explicit secrets (length >= 4 chars to avoid corrupting
-- unrelated short tokens in error text), Vercel token patterns, and Bearer
-- credential values before returning error details.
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
    out = out:gsub("vc[a-z]?_[A-Za-z0-9_%-]+", "[REDACTED]")
    return out
end

return M

local endpoints = require("endpoints")
-- Atlassian site and declared gateway resolution build the REST base.
-- Cloud uses Jira REST v3 and
-- Confluence v2; Server/Data Center uses Jira REST v2 and Confluence v1. OAuth
-- targets the declared gateway keyed by cloudId.

local site = {}

local function trim(value: any): string
    if type(value) ~= "string" then return "" end
    return ((value :: string):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function parse_ipv4(host: string): (integer?, integer?, integer?, integer?)
    local a, b, c, d = host:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return nil, nil, nil, nil end
    if (#a > 1 and a:sub(1, 1) == "0")
        or (#b > 1 and b:sub(1, 1) == "0")
        or (#c > 1 and c:sub(1, 1) == "0")
        or (#d > 1 and d:sub(1, 1) == "0") then
        return nil, nil, nil, nil
    end
    local n1, n2, n3, n4 = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
    if not n1 or not n2 or not n3 or not n4 then return nil, nil, nil, nil end
    if n1 > 255 or n2 > 255 or n3 > 255 or n4 > 255 then return nil, nil, nil, nil end
    return math.floor(n1), math.floor(n2), math.floor(n3), math.floor(n4)
end

local function is_obfuscated_ip(host: string): boolean
    if host:match("^%d+$") or host:match("^0x[%da-f]+$") then return true end
    local all_num = true
    local last_part = ""
    for part in host:gmatch("[^%.]+") do
        last_part = part
        if not (part:match("^%d+$") or part:match("^0x[%da-f]+$")) then
            all_num = false
        end
    end
    if all_num then return true end
    if last_part:match("^%d+$") or last_part:match("^0x[%da-f]+$") then return true end
    return false
end

local function is_blocked_ipv4(a: integer, b: integer): boolean
    if a == 0 then return true end
    if a == 10 then return true end
    if a == 100 and b >= 64 and b <= 127 then return true end
    if a == 127 then return true end
    if a == 169 and b == 254 then return true end
    if a == 172 and b >= 16 and b <= 31 then return true end
    if a == 192 and b == 168 then return true end
    if a == 192 and b == 0 then return true end
    if a == 198 and (b == 18 or b == 19) then return true end
    if a >= 224 then return true end
    return false
end

local function is_private_or_local_host(host: string): boolean
    if host:sub(-1) == "." then return true end
    if host == "localhost"
        or host:sub(-10) == ".localhost"
        or host:sub(-6) == ".local"
        or host:sub(-9) == ".internal"
        or host:sub(-5) == ".arpa"
        or host == "metadata.google.internal"
        or host == "metadata.azure.internal"
        or host == "metadata.goog"
        or host == "instance-data" then
        return true
    end
    if not host:find(".", 1, true) then return true end
    local a, b, c, d = parse_ipv4(host)
    if a and b and c and d then
        return is_blocked_ipv4(a, b)
    end
    if is_obfuscated_ip(host) then return true end
    return false
end

local function has_traversal(path: string): boolean
    local lowered = path:lower()
    if lowered:find("%2e", 1, true) or lowered:find("%2f", 1, true) or lowered:find("%5c", 1, true) then
        return true
    end
    if path:find("//", 1, true) or path:find("\\", 1, true) then return true end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then return true end
    end
    return false
end

local function parse_site(url: string?): (string?, string?, error?)
    local raw = trim(url)
    if raw == "" then return "", "", nil end
    if #raw > 2048 then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Atlassian site_url is too long" })
    end
    if raw:find("[%c%s%?#@\\]") then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Atlassian site_url must not contain credentials, query, fragment, backslash, or whitespace" })
    end
    local scheme, rest = raw:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if scheme then
        if scheme:lower() ~= "https" then
            return nil, nil, errors.new({ kind = errors.INVALID, message = "Atlassian site_url must use https, got " .. scheme:lower() })
        end
    else
        if raw:find("://", 1, true) then
            return nil, nil, errors.new({ kind = errors.INVALID, message = "Atlassian site_url has an invalid scheme" })
        end
        rest = raw
    end
    local authority, path = (rest :: string):match("^([^/]*)(.*)$")
    if not authority or authority == "" or (authority :: string):find("[", 1, true) or (authority :: string):find("]", 1, true) then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Atlassian site_url has an invalid host" })
    end
    local host, port = (authority :: string):match("^([%w%.%-]+)(:?%d*)$")
    if not host or host:find("^[%.%-]") or host:find("[%.%-]$") or host:find("%.%.") or host:find(".-", 1, true) or host:find("-.", 1, true) then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Atlassian site_url has an invalid host" })
    end
    if port ~= "" then
        local number = tonumber((port :: string):sub(2))
        if not number or number < 1 or number > 65535 then
            return nil, nil, errors.new({ kind = errors.INVALID, message = "Atlassian site_url has an invalid port" })
        end
    end
    local lower_host = (host :: string):lower()
    if is_private_or_local_host(lower_host) then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Atlassian site_url cannot target private, loopback, or metadata hosts" })
    end
    local clean_path = ((path or ""):gsub("/+$", ""))
    if has_traversal(clean_path) then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Atlassian site_url path traversal is not permitted" })
    end
    return "https://" .. lower_host .. (port :: string) .. clean_path, lower_host, nil
end

-- Strict cloud_id validation: prevents path traversal or query/fragment
-- injection when interpolating into gateway /ex/jira/<cloud_id>/... URLs.
local function validate_cloud_id(cloud_id: any): (string?, error?)
    if type(cloud_id) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "Atlassian cloud_id must be a string" })
    end
    local clean = trim(cloud_id)
    if clean == "" or #clean > 128 or not clean:match("^[A-Za-z0-9][A-Za-z0-9%-_]*$") then
        return nil, errors.new({ kind = errors.INVALID, message = "Atlassian cloud_id is invalid" })
    end
    return clean, nil
end
site.validate_cloud_id = validate_cloud_id

-- Cloud sites have a canonical parsed hostname strictly matching *.atlassian.net;
-- everything else is Server/Data Center.
local function is_cloud(site_url: string?): boolean
    if not site_url or site_url == "" then return false end
    local normalized, host, err = parse_site(site_url)
    if err or not normalized or normalized == "" or not host then return false end
    local h = host :: string
    return #h > 14 and h:sub(-14) == ".atlassian.net"
end
site.is_cloud = is_cloud

-- Strip trailing slashes, default bare hosts to https, and validate against
-- cleartext HTTP, credentials, query/fragment, traversal, and SSRF targets.
local function normalize_url(url: string?): (string, error?)
    local normalized, _, err = parse_site(url)
    if err or not normalized then return "", err end
    return normalized, nil
end
site.normalize_url = normalize_url

-- "cloud" when the canonical hostname is *.atlassian.net, else "server".
local function detect_deployment(site_url: string?): string
    return is_cloud(site_url) and "cloud" or "server"
end
site.detect_deployment = detect_deployment

-- Jira REST base, version included. Services append /issue/... etc.
local function jira_base(deployment: string, site_url: string?, cloud_id: string?): string
    if cloud_id and cloud_id ~= "" then
        local valid_id, id_err = validate_cloud_id(cloud_id)
        if id_err or not valid_id then error(id_err or errors.new({ kind = errors.INVALID, message = "invalid Atlassian cloud_id" })) end
        return endpoints.get("kickside.atlassian:endpoints", "gateway") .. "/ex/jira/" .. (valid_id :: string) .. "/rest/api/3"
    end
    local base, url_err = normalize_url(site_url)
    if url_err then error(url_err) end
    if base == "" then error(errors.new({ kind = errors.INVALID, message = "Atlassian site_url is required" })) end
    if deployment == "server" then
        return base .. "/rest/api/2"
    end
    return base .. "/rest/api/3"
end
site.jira_base = jira_base

-- Confluence REST base. Uses the v1 REST API, which exists uniformly on Cloud
-- (under /wiki) and Server/Data Center, so the client appends the same paths
-- regardless of deployment.
local function confluence_base(deployment: string, site_url: string?, cloud_id: string?): string
    if cloud_id and cloud_id ~= "" then
        local valid_id, id_err = validate_cloud_id(cloud_id)
        if id_err or not valid_id then error(id_err or errors.new({ kind = errors.INVALID, message = "invalid Atlassian cloud_id" })) end
        return endpoints.get("kickside.atlassian:endpoints", "gateway") .. "/ex/confluence/" .. (valid_id :: string) .. "/wiki/rest/api"
    end
    local base, url_err = normalize_url(site_url)
    if url_err then error(url_err) end
    if base == "" then error(errors.new({ kind = errors.INVALID, message = "Atlassian site_url is required" })) end
    if deployment == "server" then
        return base .. "/rest/api"
    end
    return base .. "/wiki/rest/api"
end
site.confluence_base = confluence_base

return site

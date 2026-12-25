-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict input, HTTPS URL, RFC-1123 name, resource-kind allowlist, Secret hard-deny,
-- namespace allowlist, and credential redaction helpers for kickside/kubernetes.

local M = {}

local ALLOWED_KINDS: { [string]: { plural: string, api_prefix: string, namespaced: boolean } } = {
    pod = { plural = "pods", api_prefix = "/api/v1", namespaced = true },
    service = { plural = "services", api_prefix = "/api/v1", namespaced = true },
    configmap = { plural = "configmaps", api_prefix = "/api/v1", namespaced = true },
    node = { plural = "nodes", api_prefix = "/api/v1", namespaced = false },
    deployment = { plural = "deployments", api_prefix = "/apis/apps/v1", namespaced = true },
    statefulset = { plural = "statefulsets", api_prefix = "/apis/apps/v1", namespaced = true },
    daemonset = { plural = "daemonsets", api_prefix = "/apis/apps/v1", namespaced = true },
    job = { plural = "jobs", api_prefix = "/apis/batch/v1", namespaced = true },
    cronjob = { plural = "cronjobs", api_prefix = "/apis/batch/v1", namespaced = true },
    ingress = { plural = "ingresses", api_prefix = "/apis/networking.k8s.io/v1", namespaced = true },
}

local KIND_ALIASES: { [string]: string } = {
    po = "pod", pods = "pod",
    svc = "service", services = "service",
    cm = "configmap", configmaps = "configmap",
    no = "node", nodes = "node",
    deploy = "deployment", deployments = "deployment",
    sts = "statefulset", statefulsets = "statefulset",
    ds = "daemonset", daemonsets = "daemonset",
    jobs = "job",
    cj = "cronjob", cronjobs = "cronjob",
    ing = "ingress", ingresses = "ingress",
}

local BLOCKED_METADATA_HOSTS: { [string]: boolean } = {
    ["169.254.169.254"] = true,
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

-- Validates a Kubernetes API server base URL.
-- Requires https://, rejects userinfo/query/fragment/traversal, and blocks cloud
-- metadata endpoints while permitting private cluster IPs (e.g. 10.x:6443).
function M.api_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Kubernetes api_url must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 1024 then
        return nil, invalid("Kubernetes api_url is required")
    end
    if value:find("[%c%s?#\\%%]") then
        return nil, invalid("Kubernetes api_url contains disallowed characters")
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Kubernetes api_url must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Kubernetes api_url is missing host")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Kubernetes api_url must not embed credentials")
    end
    local host = authority
    local port_str: string? = nil
    if authority:sub(1, 1) == "[" then
        local v6, p = authority:match("^%[([%da-fA-F:]+)%]:?(%d*)$")
        if not v6 then return nil, invalid("Invalid IPv6 host in api_url") end
        local lv6 = string.lower(v6)
        if lv6:sub(1, 4) == "fe80" then
            return nil, invalid("Link-local IPv6 metadata addresses are not permitted")
        end
        host = "[" .. lv6 .. "]"
        port_str = p ~= "" and p or nil
    else
        local h, p = authority:match("^([^:]+):(%d+)$")
        if authority:find(":", 1, true) and not p then
            return nil, invalid("Invalid host or port in api_url")
        end
        host = string.lower(h or authority)
        port_str = p
        if not host:match("^[a-z0-9][a-z0-9%.%-]*$") or host:find("..", 1, true) or host:match("[%.%-]$") then
            return nil, invalid("Invalid hostname in api_url")
        end
    end
    if port_str then
        local pnum = tonumber(port_str)
        if not pnum or pnum < 1 or pnum > 65535 then
            return nil, invalid("Invalid port in api_url")
        end
    end
    if BLOCKED_METADATA_HOSTS[host] or host:match("^169%.254%.") then
        return nil, invalid("Cloud metadata endpoints are blocked for Kubernetes connections")
    end
    local path: string = (tail :: string):gsub("/+$", "")
    if path ~= "" then
        if path:sub(1, 1) ~= "/" then return nil, invalid("Invalid api_url path") end
        for seg in path:gmatch("[^/]+") do
            if seg == "." or seg == ".." then
                return nil, invalid("Path traversal in api_url is not permitted")
            end
        end
    end
    return "https://" .. host .. (port_str and (":" .. port_str) or "") .. path, nil
end

-- RFC-1123 DNS label (namespaces, containers, short names).
function M.dns_label(raw: any, field_name: string): (string?, error?)
    local v = trim(raw)
    if v == "" then
        return nil, invalid(field_name .. " is required")
    end
    if #v > 63 or not v:match("^[a-z0-9]$") and not v:match("^[a-z0-9][a-z0-9%-]*[a-z0-9]$") then
        return nil, invalid(field_name .. " must be a valid RFC-1123 DNS label (lowercase alphanumeric and '-')")
    end
    return v, nil
end

-- RFC-1123 DNS subdomain (pods, deployments, nodes, jobs, etc.).
function M.resource_name(raw: any, field_name: string): (string?, error?)
    local v = trim(raw)
    if v == "" then
        return nil, invalid(field_name .. " is required")
    end
    if #v > 253 or v:find("..", 1, true) then
        return nil, invalid(field_name .. " must be a valid RFC-1123 resource name")
    end
    for seg in v:gmatch("[^%.]+") do
        if #seg > 63 or (not seg:match("^[a-z0-9]$") and not seg:match("^[a-z0-9][a-z0-9%-]*[a-z0-9]$")) then
            return nil, invalid(field_name .. " must be a valid RFC-1123 resource name")
        end
    end
    if v:sub(1, 1) == "." or v:sub(-1) == "." then
        return nil, invalid(field_name .. " must be a valid RFC-1123 resource name")
    end
    return v, nil
end

-- Validates a Kubernetes resource kind and HARD-DENIES Secret resources.
function M.resolve_kind(raw: any): ({ kind: string, plural: string, api_prefix: string, namespaced: boolean }?, error?)
    local k = trim(raw):lower()
    if k == "" then
        return nil, invalid("resource kind is required")
    end
    if k == "secret" or k == "secrets" or k:find("secret", 1, true) then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Access to Kubernetes Secret resources is permanently denied" })
    end
    local canonical = KIND_ALIASES[k] or k
    local spec = ALLOWED_KINDS[canonical]
    if not spec then
        return nil, invalid("Unsupported Kubernetes resource kind: " .. k)
    end
    return { kind = canonical, plural = spec.plural, api_prefix = spec.api_prefix, namespaced = spec.namespaced }, nil
end

-- Parses comma-separated allowed_namespaces into a lookup set (nil = unrestricted).
function M.parse_allowed_namespaces(raw: any): { [string]: boolean }?
    local csv = trim(raw)
    if csv == "" then return nil end
    local set: { [string]: boolean } = {}
    local count = 0
    for part in csv:gmatch("[^,]+") do
        local ns = trim(part)
        if ns ~= "" then
            set[ns] = true
            count = count + 1
        end
    end
    return count > 0 and set or nil
end

function M.check_namespace_allowed(ns: string, allowed: { [string]: boolean }?): error?
    if allowed and not allowed[ns] then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = "Namespace is outside this connection's allowed_namespaces: " .. ns })
    end
    return nil
end

function M.clamp_int(raw: any, default_val: integer, min_val: integer, max_val: integer, label: string): (integer?, error?)
    if raw == nil then return default_val, nil end
    if type(raw) ~= "number" or raw ~= math.floor(raw) then
        return nil, invalid(label .. " must be an integer")
    end
    local n = math.floor(raw)
    if n < min_val or n > max_val then
        return nil, invalid(label .. " must be between " .. tostring(min_val) .. " and " .. tostring(max_val))
    end
    return n, nil
end

function M.label_selector(raw: any): (string?, error?)
    local s = trim(raw)
    if s == "" then return nil, nil end
    if #s > 512 or s:find("[%c]") then
        return nil, invalid("label_selector is invalid")
    end
    return s, nil
end

function M.encode_query(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

function M.redact(text: string, secrets: { string }): string
    local out = text
    for _, s in ipairs(secrets) do
        if type(s) == "string" and #s >= 4 then
            local esc = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
            out = out:gsub(esc, "[REDACTED]")
        end
    end
    return out
end

return M

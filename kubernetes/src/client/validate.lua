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
    ["169.254.170.2"] = true,
    ["169.254.169.253"] = true,
    ["100.100.100.200"] = true,
    ["0.0.0.0"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.azure.internal"] = true,
    ["metadata.goog"] = true,
    ["metadata.tencentyun.com"] = true,
    ["metadata.packet.net"] = true,
    ["metadata.platformequinix.com"] = true,
    ["instance-data"] = true,
}

local ALLOWED_PRIVATE_CONTEXT_FIELDS: { [string]: boolean } = {
    api_url = true,
    token = true,
    namespace = true,
    ca = true,
    allowed_namespaces = true,
    insecure_skip_verify = true,
    timeout_seconds = true,
    default_tail_lines = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

-- Parses an IPv4 dotted-quad strictly (4 decimal octets 0..255, no leading zeros).
local function parse_canonical_ipv4(s: string): (integer?, integer?, integer?, integer?)
    local a, b, c, d = s:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a or not b or not c or not d then return nil, nil, nil, nil end
    for _, part in ipairs({ a, b, c, d }) do
        if #part > 1 and part:sub(1, 1) == "0" then return nil, nil, nil, nil end
    end
    local o1, o2, o3, o4 = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
    if not o1 or not o2 or not o3 or not o4 then return nil, nil, nil, nil end
    if o1 > 255 or o2 > 255 or o3 > 255 or o4 > 255 then return nil, nil, nil, nil end
    return math.floor(o1), math.floor(o2), math.floor(o3), math.floor(o4)
end

-- Detects alternate IPv4 encodings (single decimal integer like 2852039166,
-- hex 0xa9fea9fe, octal 0251.0376.0251.0376, or short dotted numeric forms
-- like 169.254.43518) that OS resolvers normalize to IPv4 literals.
local function is_noncanonical_ipv4(host: string): boolean
    if host:match("^%d+$") or host:match("^0x[%da-f]+$") then
        return true
    end
    local all_numeric = true
    local count = 0
    for seg in host:gmatch("[^%.]+") do
        count = count + 1
        if not seg:match("^%d+$") and not seg:match("^0x[%da-f]+$") then
            all_numeric = false
            break
        end
    end
    if all_numeric and count >= 1 then
        local o1 = parse_canonical_ipv4(host)
        return o1 == nil
    end
    return false
end

-- Expands an IPv6 literal (supporting :: compression and trailing IPv4 dotted
-- quad like ::ffff:169.254.169.254) into 8 unsigned 16-bit integer groups.
local function parse_ipv6_groups(raw: string): { integer }?
    local s = string.lower(raw)
    if s == "" or s:find(":::", 1, true) then return nil end

    -- Replace trailing IPv4 dotted-quad with two 16-bit hex groups.
    local prefix, v4 = s:match("^(.*:)([^:]+%.[^:]+)$")
    if v4 then
        local o1, o2, o3, o4 = parse_canonical_ipv4(v4)
        if not o1 or not o2 or not o3 or not o4 then return nil end
        s = (prefix :: string) .. string.format("%x:%x", o1 * 256 + o2, o3 * 256 + o4)
    elseif s:find(".", 1, true) then
        return nil
    end

    local double_pos = s:find("::", 1, true)
    local left_parts: { integer } = {}
    local right_parts: { integer } = {}

    local function parse_side(part: string, out: { integer }): boolean
        if part == "" then return true end
        if part:sub(1, 1) == ":" or part:sub(-1) == ":" then return false end
        for seg in (part .. ":"):gmatch("([^:]*):") do
            if seg == "" or #seg > 4 or not seg:match("^[%da-f]+$") then return false end
            local val = tonumber(seg, 16)
            if not val then return false end
            out[#out + 1] = math.floor(val)
        end
        return true
    end

    if double_pos then
        if s:find("::", double_pos + 2, true) then return nil end
        local left = s:sub(1, double_pos - 1)
        local right = s:sub(double_pos + 2)
        if not parse_side(left, left_parts) or not parse_side(right, right_parts) then return nil end
        local missing = 8 - (#left_parts + #right_parts)
        if missing < 1 then return nil end
        local groups: { integer } = {}
        for _, v in ipairs(left_parts) do groups[#groups + 1] = v end
        for _ = 1, missing do groups[#groups + 1] = 0 end
        for _, v in ipairs(right_parts) do groups[#groups + 1] = v end
        return groups
    end

    if not parse_side(s, left_parts) or #left_parts ~= 8 then return nil end
    return left_parts
end

local function is_blocked_ipv6(groups: { integer }): boolean
    local g1, g2, g3, g4, g5, g6, g7, g8 =
        groups[1], groups[2], groups[3], groups[4],
        groups[5], groups[6], groups[7], groups[8]
    -- Unspecified address ::
    if g1 == 0 and g2 == 0 and g3 == 0 and g4 == 0 and g5 == 0 and g6 == 0 and g7 == 0 and g8 == 0 then
        return true
    end
    -- Link-local fe80::/10 (0xfe80..0xfebf)
    if g1 >= 0xfe80 and g1 <= 0xfebf then return true end
    -- AWS EC2 IPv6 IMDS fd00:ec2::254
    if g1 == 0xfd00 and g2 == 0x0ec2 and g3 == 0 and g4 == 0 and g5 == 0 and g6 == 0 and g7 == 0 and g8 == 0x0254 then
        return true
    end
    -- RFC 8215 local-use NAT64 prefix 64:ff9b:1::/48
    if g1 == 0x0064 and g2 == 0xff9b and g3 == 0x0001 then
        return true
    end
    -- Embedded IPv4 in IPv4-mapped (::ffff:0:0/96), IPv4-compatible (::/96),
    -- or well-known NAT64 (64:ff9b::/96) pointing at metadata/unspecified ranges
    local embedded_v4 =
        (g1 == 0 and g2 == 0 and g3 == 0 and g4 == 0 and g5 == 0 and (g6 == 0xffff or g6 == 0))
        or (g1 == 0x0064 and g2 == 0xff9b and g3 == 0 and g4 == 0 and g5 == 0 and g6 == 0)
    if embedded_v4 then
        local o1 = math.floor(g7 / 256)
        local o2 = g7 % 256
        local o3 = math.floor(g8 / 256)
        local o4 = g8 % 256
        -- 169.254.0.0/16 link-local/IMDS, 0.0.0.0/8 unspecified, 100.100.100.200 Alibaba IMDS
        if (o1 == 169 and o2 == 254) or o1 == 0 or (o1 == 100 and o2 == 100 and o3 == 100 and o4 == 200) then
            return true
        end
    end
    return false
end

local function canonical_ipv6(groups: { integer }): string
    return string.format(
        "%x:%x:%x:%x:%x:%x:%x:%x",
        groups[1], groups[2], groups[3], groups[4],
        groups[5], groups[6], groups[7], groups[8]
    )
end

local function split_ipv6_authority(authority: string): (string?, string?)
    local v6, p = authority:match("^%[([%da-fA-F:%.]+)%]:(%d+)$")
    if v6 then return v6, p end
    local v6_only = authority:match("^%[([%da-fA-F:%.]+)%]$")
    if v6_only then return v6_only, nil end
    return nil, nil
end

-- Returns canonical "scheme://host[:port]" (with :443 omitted for https) for
-- strict same-origin validation on HTTP responses.
function M.origin_of(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil end
    local lscheme = scheme:lower()
    local authority = (rest :: string):match("^([^/%?#]+)")
    if not authority or authority == "" or authority:find("@", 1, true) then return nil end
    local host, port_str
    if authority:sub(1, 1) == "[" then
        local v6, p = split_ipv6_authority(authority)
        if not v6 then return nil end
        local groups = parse_ipv6_groups(v6)
        if not groups then return nil end
        host = "[" .. canonical_ipv6(groups) .. "]"
        port_str = p
    else
        local h, p = authority:match("^([^:]+):(%d+)$")
        host = string.lower(h or authority)
        port_str = p
    end
    if port_str then
        local pnum = tonumber(port_str)
        if not pnum then return nil end
        if (lscheme == "https" and pnum == 443) or (lscheme == "http" and pnum == 80) then
            return lscheme .. "://" .. host
        end
        return lscheme .. "://" .. host .. ":" .. tostring(pnum)
    end
    return lscheme .. "://" .. host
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
        local v6, p = split_ipv6_authority(authority)
        if not v6 then return nil, invalid("Invalid IPv6 host in api_url") end
        local groups = parse_ipv6_groups(v6)
        if not groups then return nil, invalid("Invalid IPv6 host in api_url") end
        if is_blocked_ipv6(groups) then
            return nil, invalid("Cloud metadata and link-local IPv6 addresses are not permitted")
        end
        host = "[" .. string.lower(v6) .. "]"
        port_str = p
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
        if is_noncanonical_ipv4(host) then
            return nil, invalid("Non-canonical IPv4 host encoding is not permitted in api_url")
        end
    end
    if port_str then
        local pnum = tonumber(port_str)
        if not pnum or pnum < 1 or pnum > 65535 then
            return nil, invalid("Invalid port in api_url")
        end
    end
    if BLOCKED_METADATA_HOSTS[host] or host:match("^169%.254%.") or host:match("^0%.") or host == "0.0.0.0" then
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
-- Fails closed on comma/whitespace-only input (e.g. " , ") or invalid RFC-1123 names.
function M.parse_allowed_namespaces(raw: any): ({ [string]: boolean }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("allowed_namespaces must be a string")
    end
    local csv = trim(raw)
    if csv == "" then return nil, nil end
    local set: { [string]: boolean } = {}
    local count = 0
    for part in csv:gmatch("[^,]+") do
        local ns = trim(part)
        if ns ~= "" then
            local valid_ns, ns_err = M.dns_label(ns, "allowed_namespaces entry")
            if not valid_ns then return nil, ns_err end
            set[valid_ns] = true
            count = count + 1
        end
    end
    if count == 0 then
        return nil, invalid("allowed_namespaces must contain at least one valid namespace name")
    end
    return set, nil
end

function M.check_namespace_allowed(ns: string, allowed: { [string]: boolean }?): error?
    if allowed and not allowed[ns] then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = "Namespace is outside this connection's allowed_namespaces: " .. ns })
    end
    return nil
end

-- Validates and canonicalizes a Kubernetes private_context payload strictly
-- against the declared credential_schema allowlist before probing or saving.
function M.sanitize_private_context(raw: any): ({ [string]: any }?, error?)
    if type(raw) ~= "table" then
        return nil, invalid("private_context must be a table")
    end
    local src = raw :: { [any]: any }
    for key, _ in pairs(src) do
        if type(key) ~= "string" or not ALLOWED_PRIVATE_CONTEXT_FIELDS[key] then
            return nil, invalid("private_context contains undeclared field: " .. tostring(key))
        end
    end

    local api_url, u_err = M.api_url(src.api_url)
    if not api_url then return nil, u_err end

    if type(src.token) ~= "string" then
        return nil, invalid("token must be a string")
    end
    local token = trim(src.token)
    if token == "" or token:find("%c") then
        return nil, invalid("Kubernetes bearer token is required")
    end

    local out: { [string]: any } = {
        api_url = api_url,
        token = token,
    }

    if src.namespace ~= nil then
        if type(src.namespace) ~= "string" then
            return nil, invalid("namespace must be a string")
        end
        local ns_trimmed = trim(src.namespace)
        if ns_trimmed ~= "" then
            local valid_ns, ns_err = M.dns_label(ns_trimmed, "namespace")
            if not valid_ns then return nil, ns_err end
            out.namespace = valid_ns
        else
            out.namespace = "default"
        end
    else
        out.namespace = "default"
    end

    if src.ca ~= nil then
        if type(src.ca) ~= "string" then
            return nil, invalid("ca must be a string")
        end
        local ca_trimmed = trim(src.ca)
        if ca_trimmed ~= "" then
            if #ca_trimmed > 65536 or ca_trimmed:find("%z") then
                return nil, invalid("ca certificate bundle is invalid")
            end
            out.ca = ca_trimmed
        end
    end

    if src.allowed_namespaces ~= nil then
        if type(src.allowed_namespaces) ~= "string" then
            return nil, invalid("allowed_namespaces must be a string")
        end
        local allowed_set, a_err = M.parse_allowed_namespaces(src.allowed_namespaces)
        if a_err then return nil, a_err end
        if allowed_set then
            local names: { string } = {}
            for ns_name in pairs(allowed_set) do
                names[#names + 1] = ns_name
            end
            table.sort(names)
            out.allowed_namespaces = table.concat(names, ", ")
        end
    end

    if src.insecure_skip_verify ~= nil then
        if type(src.insecure_skip_verify) ~= "boolean" then
            return nil, invalid("insecure_skip_verify must be a boolean")
        end
        out.insecure_skip_verify = src.insecure_skip_verify
    else
        out.insecure_skip_verify = false
    end

    if src.timeout_seconds ~= nil then
        if type(src.timeout_seconds) ~= "string" then
            return nil, invalid("timeout_seconds must be a string")
        end
        local ts_str = trim(src.timeout_seconds)
        if ts_str ~= "" then
            local ts_num = tonumber(ts_str)
            if ts_num == nil then
                return nil, invalid("timeout_seconds must be an integer between 5 and 120")
            end
            local ts_val, ts_err = M.clamp_int(ts_num, 30, 5, 120, "timeout_seconds")
            if ts_err or not ts_val then return nil, ts_err end
            out.timeout_seconds = tostring(ts_val)
        end
    end

    if src.default_tail_lines ~= nil then
        if type(src.default_tail_lines) ~= "string" then
            return nil, invalid("default_tail_lines must be a string")
        end
        local tl_str = trim(src.default_tail_lines)
        if tl_str ~= "" then
            local tl_num = tonumber(tl_str)
            if tl_num == nil then
                return nil, invalid("default_tail_lines must be an integer between 1 and 2000")
            end
            local tl_val, tl_err = M.clamp_int(tl_num, 200, 1, 2000, "default_tail_lines")
            if tl_err or not tl_val then return nil, tl_err end
            out.default_tail_lines = tostring(tl_val)
        end
    end

    return out, nil
end

function M.clamp_int(raw: any, default_val: integer, min_val: integer, max_val: integer, label: string): (integer?, error?)
    if raw == nil then return default_val, nil end
    if type(raw) ~= "number" or raw ~= raw or raw == math.huge or raw == -math.huge or raw ~= math.floor(raw) then
        return nil, invalid(label .. " must be an integer")
    end
    local n = math.floor(raw)
    if not (n >= min_val and n <= max_val) then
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
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr][ \t]+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("([Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn][ \t]*:[ \t]*)([^%s\"';,%)%]}]+[ \t]+[^%s\"';,%)%]}]+)", "%1[REDACTED]")
    out = out:gsub("([Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn][ \t]*:[ \t]*)([^%s\"';,%)%]}]+)", "%1[REDACTED]")
    out = out:gsub("%-%-%-%-%-BEGIN [A-Z0-9 ]*PRIVATE KEY%-%-%-%-%-[%s%S]-%-%-%-%-%-END [A-Z0-9 ]*PRIVATE KEY%-%-%-%-%-", "[REDACTED PRIVATE KEY]")
    return out
end

function M.redact_value(val: any, secrets: { string }): any
    local t = type(val)
    if t == "string" then
        return M.redact(val :: string, secrets)
    elseif t == "table" then
        local out: { [any]: any } = {}
        for k, v in pairs(val :: { [any]: any }) do
            local rk = type(k) == "string" and M.redact(k :: string, secrets) or k
            out[rk] = M.redact_value(v, secrets)
        end
        return out
    end
    return val
end

return M

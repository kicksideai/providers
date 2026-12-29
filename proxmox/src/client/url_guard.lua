-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Strict HTTPS URL validation, cloud-metadata SSRF blocking (IPv4 + canonical
-- RFC 4291 8-hextet IPv6 + non-canonical numeric IPv4 + trailing-dot stripping),
-- Proxmox VE identifier/token/UPID/path validators, node/VMID allowlist parsers,
-- dynamic API v2 default-deny allowlist enforcement, and credential/secret redaction.

local M = {}

local BLOCKED_METADATA_HOSTS: { [string]: boolean } = {
    ["169.254.169.254"] = true,
    ["100.100.100.200"] = true,
    ["0.0.0.0"] = true,
    ["metadata.google.internal"] = true,
    ["metadata.azure.internal"] = true,
    ["metadata.goog"] = true,
    ["instance-data"] = true,
}

local SENSITIVE_KEYS: { [string]: boolean } = {
    password = true,
    passwd = true,
    cipassword = true,
    secret = true,
    secret_key = true,
    token = true,
    token_secret = true,
    api_key = true,
    apikey = true,
    authkey = true,
    ticket = true,
    csrfpreventiontoken = true,
    private_key = true,
    privkey = true,
    ["encryption-key"] = true,
    encryption_key = true,
    bind_dn_pw = true,
    tfa = true,
    totp = true,
    yubico = true,
    sshkeys = true,
    ssh_public_keys = true,
    ["ssh-public-keys"] = true,
    http_proxy = true,
    authorization = true,
    cookie = true,
    ["pve-key"] = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function denied(msg: string): error
    return errors.new({ kind = errors.PERMISSION_DENIED, message = msg })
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

-- Detects alternate numeric IPv4 encodings (decimal integer like 2852039166,
-- hex 0xa9fea9fe, octal 0251.0376.0251.0376, or short dotted forms like
-- 169.254.43518) that OS resolvers normalize to IPv4 addresses.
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

-- Canonical RFC 4291 8-hextet IPv6 parser supporting :: compression and trailing
-- IPv4 dotted-quads (e.g. ::ffff:169.254.169.254, 64:ff9b::100.100.100.200).
local function parse_ipv6_groups(raw: string): { integer }?
    local s = string.lower(raw)
    if s == "" or s:find(":::", 1, true) then return nil end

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

local function is_blocked_ipv4_octets(o1: integer, o2: integer, o3: integer, o4: integer): boolean
    -- Unspecified 0.0.0.0/8
    if o1 == 0 then return true end
    -- Link-local / AWS+GCP+Azure IMDS 169.254.0.0/16
    if o1 == 169 and o2 == 254 then return true end
    -- Alibaba Cloud metadata 100.100.100.200
    if o1 == 100 and o2 == 100 and o3 == 100 and o4 == 200 then return true end
    return false
end

local function is_blocked_ipv6(groups: { integer }): boolean
    local g1, g2, g3, g4, g5, g6, g7, g8 =
        groups[1], groups[2], groups[3], groups[4],
        groups[5], groups[6], groups[7], groups[8]
    -- Unspecified ::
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
    -- IPv4-translated (::ffff:0:0:0/96), or well-known NAT64 (64:ff9b::/96).
    local has_embedded_v4 =
        (g1 == 0 and g2 == 0 and g3 == 0 and g4 == 0 and g5 == 0 and (g6 == 0xffff or g6 == 0))
        or (g1 == 0 and g2 == 0 and g3 == 0 and g4 == 0 and g5 == 0xffff and g6 == 0)
        or (g1 == 0x0064 and g2 == 0xff9b and g3 == 0 and g4 == 0 and g5 == 0 and g6 == 0)
    if has_embedded_v4 then
        local o1 = math.floor(g7 / 256)
        local o2 = g7 % 256
        local o3 = math.floor(g8 / 256)
        local o4 = g8 % 256
        if is_blocked_ipv4_octets(o1, o2, o3, o4) then
            return true
        end
    end
    return false
end

local function format_canonical_ipv6(groups: { integer }): string
    return string.format(
        "%04x:%04x:%04x:%04x:%04x:%04x:%04x:%04x",
        groups[1], groups[2], groups[3], groups[4],
        groups[5], groups[6], groups[7], groups[8]
    )
end

-- Returns canonical "scheme://host:effective_port" for strict same-origin
-- comparison on HTTP responses (expands IPv6 literals canonically and strips
-- trailing DNS dots so alternate encodings cannot mismatch or bypass checks).
function M.origin_of(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local value = trim(raw)
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or not rest then return nil end
    local lscheme = scheme:lower()
    local authority = (rest :: string):match("^([^/%?#]+)")
    if not authority or authority == "" or authority:find("@", 1, true) then return nil end

    local host: string
    local port_str: string? = nil
    if authority:sub(1, 1) == "[" then
        local v6, p = authority:match("^%[([%da-fA-F:%.]+)%]:(%d+)$")
        if not v6 then
            v6 = authority:match("^%[([%da-fA-F:%.]+)%]$")
            p = nil
        end
        if not v6 then return nil end
        local groups = parse_ipv6_groups(v6)
        if not groups then return nil end
        host = "[" .. format_canonical_ipv6(groups) .. "]"
        port_str = p
    else
        local h, p = authority:match("^([^:]+):(%d+)$")
        if authority:find(":", 1, true) and not p then return nil end
        host = string.lower(h or authority):gsub("%.+$", "")
        port_str = p
    end

    local pnum: number? = nil
    if port_str then
        pnum = tonumber(port_str)
        if not pnum or pnum < 1 or pnum > 65535 then return nil end
        pnum = math.floor(pnum)
    else
        if lscheme == "https" then
            pnum = 443
        elseif lscheme == "http" then
            pnum = 80
        end
    end
    if not pnum then return nil end
    return lscheme .. "://" .. host .. ":" .. tostring(pnum)
end

-- Validates a Proxmox VE base URL (e.g. https://pve.lan:8006).
-- Strictly requires https://, rejects userinfo/path/query/fragment/traversal,
-- blocks cloud metadata & link-local addresses in IPv4, IPv6, NAT64, non-canonical
-- numeric IPv4, and trailing-dot forms, while permitting private LAN cluster hosts.
function M.validate_base_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Proxmox base_url must be a string")
    end
    local value = trim(raw)
    if value == "" or #value > 1024 then
        return nil, invalid("Proxmox base_url is required")
    end
    if value:find("[%c%s?#\\%%]") then
        return nil, invalid("Proxmox base_url contains disallowed characters (no query, fragment, whitespace, or percent-encoding)")
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9%+%.%-]*)://(.+)$")
    if not scheme or scheme:lower() ~= "https" or not rest then
        return nil, invalid("Proxmox base_url must use https://")
    end
    local authority, tail = (rest :: string):match("^([^/]+)(.*)$")
    if not authority or not tail then
        return nil, invalid("Proxmox base_url is missing host")
    end
    if authority:find("@", 1, true) then
        return nil, invalid("Proxmox base_url must not embed credentials")
    end
    -- Reject any path segments (only optional trailing '/' is allowed).
    local cleaned_tail = (tail :: string):gsub("/+$", "")
    if cleaned_tail ~= "" then
        return nil, invalid("Proxmox base_url must be an origin only (https://host[:port]) with no path")
    end

    local host: string
    local port_str: string? = nil
    if authority:sub(1, 1) == "[" then
        local v6, p = authority:match("^%[([%da-fA-F:%.]+)%]:(%d+)$")
        if not v6 then
            v6 = authority:match("^%[([%da-fA-F:%.]+)%]$")
            p = nil
        end
        if not v6 then return nil, invalid("Invalid IPv6 host in Proxmox base_url") end
        local groups = parse_ipv6_groups(v6)
        if not groups then return nil, invalid("Invalid IPv6 host in Proxmox base_url") end
        if is_blocked_ipv6(groups) then
            return nil, invalid("Cloud metadata, link-local, and unspecified IPv6 addresses are blocked")
        end
        host = "[" .. string.lower(v6) .. "]"
        port_str = p
    else
        local h, p = authority:match("^([^:]+):(%d+)$")
        if authority:find(":", 1, true) and not p then
            return nil, invalid("Invalid host or port in Proxmox base_url")
        end
        local raw_host = string.lower(h or authority)
        -- Strip trailing dots before checking metadata hosts so FQDN trailing dots
        -- like "metadata.google.internal." cannot bypass metadata host checks.
        local stripped = raw_host:gsub("%.+$", "")
        if stripped == "" then
            return nil, invalid("Invalid hostname in Proxmox base_url")
        end
        if BLOCKED_METADATA_HOSTS[stripped] or stripped:match("^169%.254%.") then
            return nil, invalid("Cloud metadata endpoints are blocked for Proxmox connections")
        end
        if raw_host ~= stripped then
            return nil, invalid("Trailing dots in Proxmox base_url hostname are not permitted")
        end
        if not stripped:match("^[a-z0-9][a-z0-9%.%-]*$") or stripped:find("..", 1, true) or stripped:match("[%.%-]$") then
            return nil, invalid("Invalid hostname in Proxmox base_url")
        end
        if is_noncanonical_ipv4(stripped) then
            return nil, invalid("Non-canonical IPv4 host encoding is not permitted in Proxmox base_url")
        end
        local o1, o2, o3, o4 = parse_canonical_ipv4(stripped)
        if o1 and o2 and o3 and o4 and is_blocked_ipv4_octets(o1, o2, o3, o4) then
            return nil, invalid("Cloud metadata and unspecified IPv4 addresses are blocked")
        end
        host = stripped
        port_str = p
    end

    if port_str then
        local pnum = tonumber(port_str)
        if not pnum or pnum < 1 or pnum > 65535 then
            return nil, invalid("Invalid port in Proxmox base_url (must be 1..65535)")
        end
        port_str = tostring(math.floor(pnum))
    end

    return "https://" .. host .. (port_str and (":" .. port_str) or ""), nil
end

-- Validates a Proxmox VE API Token ID in strict `user@realm!tokenname` format.
function M.validate_token_id(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Proxmox token_id must be a string")
    end
    local v = trim(raw)
    if #v < 5 or #v > 256 or v:find("[%c%s=:/\\?#]") then
        return nil, invalid("Proxmox token_id must match user@realm!tokenname format")
    end
    local user, realm, token_name = v:match("^([A-Za-z0-9%.%_%-]+)@([A-Za-z0-9%.%_%-]+)!([A-Za-z0-9%.%_%-]+)$")
    if not user or not realm or not token_name then
        return nil, invalid("Proxmox token_id must match user@realm!tokenname format (e.g. kickside@pve!automation)")
    end
    return v, nil
end

function M.validate_ca_cert_pem(raw: any): (string?, error?)
    if raw == nil or raw == "" then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("ca_cert_pem must be a string")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 128 * 1024 then
        return nil, invalid("ca_cert_pem exceeds maximum size (128 KiB)")
    end
    if v:upper():find("PRIVATE KEY", 1, true) then
        return nil, invalid("ca_cert_pem must contain only CA certificates, never a private key")
    end
    if not v:find("-----BEGIN CERTIFICATE-----", 1, true) or not v:find("-----END CERTIFICATE-----", 1, true) then
        return nil, invalid("ca_cert_pem must be a valid PEM-encoded X.509 certificate bundle")
    end
    return v, nil
end

-- Proxmox VE node names are RFC 1123 host labels (1..63 alphanumeric and '-').
function M.validate_node_name(raw: any, label: string?): (string?, error?)
    local lbl = label or "node"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 63 then
        return nil, invalid(lbl .. " must be a valid Proxmox node name (1-63 characters)")
    end
    if not v:match("^[A-Za-z0-9]$") and not v:match("^[A-Za-z0-9][A-Za-z0-9%-]*[A-Za-z0-9]$") then
        return nil, invalid(lbl .. " must be a valid Proxmox node name (letters, digits, and hyphens)")
    end
    return v, nil
end

function M.validate_guest_type(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("guest_type must be 'qemu' or 'lxc'")
    end
    local v = trim(raw):lower()
    if v ~= "qemu" and v ~= "lxc" then
        return nil, invalid("guest_type must be 'qemu' or 'lxc'")
    end
    return v, nil
end

-- Proxmox VE VMIDs are integers in 100..999999999.
function M.validate_vmid(raw: any, label: string?): (integer?, error?)
    local lbl = label or "vmid"
    local n: number? = nil
    if type(raw) == "number" then
        if raw ~= math.floor(raw) or raw ~= raw then
            return nil, invalid(lbl .. " must be an integer between 100 and 999999999")
        end
        n = raw
    elseif type(raw) == "string" then
        local s = trim(raw)
        if not s:match("^[1-9]%d*$") then
            return nil, invalid(lbl .. " must be an integer between 100 and 999999999")
        end
        n = tonumber(s)
    else
        return nil, invalid(lbl .. " must be an integer between 100 and 999999999")
    end
    if not n or n < 100 or n > 999999999 then
        return nil, invalid(lbl .. " must be an integer between 100 and 999999999")
    end
    return math.floor(n), nil
end

function M.validate_storage_id(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("storage must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 64 or v:find("..", 1, true) then
        return nil, invalid("storage must be a valid Proxmox storage ID")
    end
    if not v:match("^[A-Za-z][A-Za-z0-9%.%_%-]*$") then
        return nil, invalid("storage must start with a letter and contain only letters, digits, '.', '_', or '-'")
    end
    return v, nil
end

function M.validate_snapshot_name(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("snapname must be a string")
    end
    local v = trim(raw)
    if #v < 1 or #v > 40 then
        return nil, invalid("snapname must be 1-40 characters")
    end
    if v:lower() == "current" then
        return nil, invalid("snapname cannot be 'current'")
    end
    if not v:match("^[A-Za-z][A-Za-z0-9%_%-]*$") then
        return nil, invalid("snapname must start with a letter and contain only letters, digits, '_', or '-'")
    end
    return v, nil
end

-- Validates a Proxmox task UPID and extracts its embedded node name and task ID.
-- Canonical format: UPID:<node>:<pid>:<pstart>:<starttime>:<type>:<id>:<user>:<comment>
function M.validate_upid(raw: any): (string?, string?, string?, error?)
    if type(raw) ~= "string" then
        return nil, nil, nil, invalid("upid must be a string")
    end
    local v = trim(raw)
    if #v < 16 or #v > 256 or v:find("[%c%s/\\?#%%]") then
        return nil, nil, nil, invalid("upid contains disallowed characters or invalid length")
    end
    local parts: { string } = {}
    for seg in (v .. ":"):gmatch("([^:]*):") do
        parts[#parts + 1] = seg
    end
    if #parts ~= 9 or parts[1] ~= "UPID" then
        return nil, nil, nil, invalid("upid must be a valid Proxmox task UPID")
    end
    local node, n_err = M.validate_node_name(parts[2], "upid node")
    if not node then return nil, nil, nil, n_err end
    if not parts[3]:match("^[0-9A-Fa-f]+$") or not parts[4]:match("^[0-9A-Fa-f]+$") or not parts[5]:match("^[0-9A-Fa-f]+$") then
        return nil, nil, nil, invalid("upid has invalid hex process/timestamp fields")
    end
    if parts[6] == "" or parts[8] == "" then
        return nil, nil, nil, invalid("upid is missing task type or user")
    end
    return v, node, parts[7], nil
end

function M.parse_allowed_nodes(raw: any): ({ set: { [string]: boolean }, list: { string }, count: integer }?, error?)
    local text = trim(raw)
    if text == "" then
        return { set = {}, list = {}, count = 0 }, nil
    end
    local set: { [string]: boolean } = {}
    local list: { string } = {}
    for part in text:gmatch("[^,;\r\n]+") do
        local cleaned = trim(part)
        if cleaned ~= "" then
            local node, err = M.validate_node_name(cleaned, "allowed_nodes entry")
            if not node then return nil, err end
            local key = string.lower(node :: string)
            if not set[key] then
                set[key] = true
                list[#list + 1] = node :: string
            end
        end
    end
    return { set = set, list = list, count = #list }, nil
end

-- Parses comma-separated VMIDs and inclusive ranges (e.g. "100,101,200-250").
function M.parse_allowed_vmids(raw: any): (any?, error?)
    local text = trim(raw)
    local exact: { [integer]: boolean } = {}
    local ranges: { { min: integer, max: integer } } = {}
    local count = 0
    if text ~= "" then
        for part in text:gmatch("[^,;\r\n]+") do
            local cleaned = trim(part)
            if cleaned ~= "" then
                local lo_str, hi_str = cleaned:match("^(%d+)%s*%-%s*(%d+)$")
                if lo_str and hi_str then
                    local lo, lo_err = M.validate_vmid(lo_str, "allowed_vmids range start")
                    if not lo then return nil, lo_err end
                    local hi, hi_err = M.validate_vmid(hi_str, "allowed_vmids range end")
                    if not hi then return nil, hi_err end
                    if (lo :: integer) > (hi :: integer) then
                        return nil, invalid("allowed_vmids range start must be <= range end: " .. cleaned)
                    end
                    ranges[#ranges + 1] = { min = lo :: integer, max = hi :: integer }
                    count = count + 1
                else
                    local id, id_err = M.validate_vmid(cleaned, "allowed_vmids entry")
                    if not id then return nil, id_err end
                    if not exact[id :: integer] then
                        exact[id :: integer] = true
                        count = count + 1
                    end
                end
            end
        end
    end
    local matcher = {
        exact = exact,
        ranges = ranges,
        count = count,
    }
    function matcher.allows(vmid: any): boolean
        if matcher.count == 0 then return true end
        local n = tonumber(vmid)
        if not n or n ~= math.floor(n) then return false end
        local iv = math.floor(n)
        if matcher.exact[iv] then return true end
        for _, r in ipairs(matcher.ranges) do
            if iv >= r.min and iv <= r.max then return true end
        end
        return false
    end
    return matcher, nil
end

local function has_path_traversal(path: string): boolean
    local lowered = path:lower()
    if lowered:find("%2e", 1, true) or lowered:find("%2f", 1, true) or lowered:find("%5c", 1, true) then
        return true
    end
    if path:find("\\", 1, true) or path:find("//", 1, true) then return true end
    for seg in path:gmatch("[^/]+") do
        if seg == "." or seg == ".." then return true end
    end
    return false
end

local function split_segments(path: string): { string }
    local segs: { string } = {}
    for seg in path:gmatch("[^/]+") do
        segs[#segs + 1] = seg
    end
    return segs
end

local READ_CLUSTER_SCALAR: { [string]: boolean } = {
    status = true,
    resources = true,
    tasks = true,
    options = true,
    nextid = true,
    backup = true,
    replication = true,
}

local READ_NODE_SCALAR: { [string]: boolean } = {
    status = true,
    version = true,
    time = true,
    netstat = true,
    rrddata = true,
    network = true,
    tasks = true,
    storage = true,
    replication = true,
    qemu = true,
    lxc = true,
}

local READ_NODE_DISKS: { [string]: boolean } = {
    list = true,
    smart = true,
    zfs = true,
    lvm = true,
    lvmthin = true,
    directory = true,
}

local READ_STORAGE_SUBRESOURCES: { [string]: boolean } = {
    status = true,
    rrddata = true,
    content = true,
    prunebackups = true,
}

local READ_GUEST_SUBRESOURCES: { [string]: boolean } = {
    config = true,
    pending = true,
    rrddata = true,
    feature = true,
    snapshot = true,
    interfaces = true,
}

local WRITE_GUEST_POWER_ACTIONS: { [string]: boolean } = {
    start = true,
    stop = true,
    shutdown = true,
    reboot = true,
    suspend = true,
    resume = true,
    reset = true,
}

local WRITE_GUEST_POST_OPS: { [string]: boolean } = {
    clone = true,
    migrate = true,
    move_disk = true,
    move_volume = true,
    template = true,
}

-- Extracts ALL Proxmox VMIDs embedded in a volume ID, disk spec, or backup
-- archive path (e.g. "local-lvm:vm-100-disk-0", "local-lvm:base-999-disk-0",
-- "local-zfs:basevol-999-disk-0", "local:backup/vzdump-qemu-999.vma.zst",
-- "pbs:backup/vm/999/2025-01-01T00:00:00Z", "local:images/999/custom.qcow2",
-- "local-lvm:0,import-from=local-lvm:vm-999-disk-0").
function M.extract_volume_vmids(volid: any): { integer }
    local out: { integer } = {}
    if type(volid) ~= "string" or volid == "" then return out end
    local seen: { [integer]: boolean } = {}
    local hay = ":" .. string.lower(volid) .. "-"
    local patterns = {
        "vm%-(%d+)[%.%-]",
        "subvol%-(%d+)[%.%-]",
        "base%-(%d+)[%.%-]",
        "basevol%-(%d+)[%.%-]",
        "vzdump%-qemu%-(%d+)[%.%-%_]",
        "vzdump%-lxc%-(%d+)[%.%-%_]",
        ":(%d+)/",
        "[:/=,%s]images/(%d+)/",
        "[:/=,%s]backup/vm/(%d+)/",
        "[:/=,%s]backup/ct/(%d+)/",
    }
    for _, pat in ipairs(patterns) do
        for m in hay:gmatch(pat) do
            local n = tonumber(m)
            if n and n >= 100 then
                local iv = math.floor(n)
                if not seen[iv] then
                    seen[iv] = true
                    out[#out + 1] = iv
                end
            end
        end
    end
    return out
end

function M.extract_volume_vmid(volid: any): integer?
    local list = M.extract_volume_vmids(volid)
    return list[1]
end

local function method_allowed(write_method: string?, allowed_set: { [string]: boolean }): boolean
    if write_method == nil or write_method == "" then return true end
    return allowed_set[string.upper(write_method)] == true
end

-- Validates a governed dynamic Proxmox VE API v2 path using an explicit
-- default-deny allowlist for both reads (`is_write == false`) and mutations
-- (`is_write == true`, optionally checking exact HTTP method POST/PUT/DELETE).
-- Any route not explicitly listed is rejected with PERMISSION_DENIED.
function M.validate_api_path(raw_path: any, is_write: boolean, write_method: string?): ({ path: string, node: string?, guest_type: string?, vmid: integer?, subresource: string?, is_guest_create: boolean?, upid: string?, upid_id: string?, storage_volume: string?, volume_vmids: { integer }? }?, error?)
    if type(raw_path) ~= "string" then
        return nil, invalid("Proxmox API path must be a string")
    end
    local p = trim(raw_path)
    if p == "" or #p > 512 then
        return nil, invalid("Proxmox API path is required (max 512 chars)")
    end
    if p:find("[%c%s#\\?%%]") then
        return nil, invalid("Proxmox API path contains disallowed characters (pass query params via the query object)")
    end
    if p:sub(1, 1) ~= "/" then
        p = "/" .. p
    end
    if has_path_traversal(p) then
        return nil, invalid("Proxmox API path traversal is not permitted")
    end
    -- Strip optional leading /api2/json prefix so callers can pass either
    -- "/nodes/pve1/status" or "/api2/json/nodes/pve1/status".
    local lower_p = p:lower()
    if lower_p == "/api2/json" or lower_p == "/api2/json/" then
        return nil, invalid("Proxmox API path must name a concrete resource under /api2/json")
    elseif lower_p:sub(1, 11) == "/api2/json/" then
        p = p:sub(11)
    elseif lower_p == "/api2" or lower_p:sub(1, 6) == "/api2/" then
        return nil, invalid("Only /api2/json Proxmox VE API paths are supported")
    end
    p = p:gsub("/+$", "")
    if p == "" or p == "/" then
        return nil, invalid("Proxmox API path must name a concrete resource")
    end
    if has_path_traversal(p) then
        return nil, invalid("Proxmox API path traversal is not permitted")
    end

    local segs = split_segments(p)
    local n = #segs
    if n == 0 then
        return nil, invalid("Proxmox API path must name a concrete resource")
    end
    local s1 = segs[1]:lower()
    local s2 = segs[2] and segs[2]:lower() or ""
    local s3 = segs[3] and segs[3]:lower() or ""
    local s4 = segs[4] and segs[4]:lower() or ""
    local s5 = segs[5] and segs[5]:lower() or ""
    local s6 = segs[6] and segs[6]:lower() or ""
    local s7 = segs[7] and segs[7]:lower() or ""

    local function result(fields: { [string]: any }?): { path: string, node: string?, guest_type: string?, vmid: integer?, subresource: string?, is_guest_create: boolean?, upid: string?, upid_id: string?, storage_volume: string?, volume_vmids: { integer }? }
        local out: { [string]: any } = { path = p }
        if fields then
            for k, v in pairs(fields) do out[k] = v end
        end
        return out :: { path: string, node: string?, guest_type: string?, vmid: integer?, subresource: string?, is_guest_create: boolean?, upid: string?, upid_id: string?, storage_volume: string?, volume_vmids: { integer }? }
    end

    -- =========================================================================
    -- READ (GET) EXPLICIT ALLOWLIST
    -- =========================================================================
    if not is_write then
        if s1 == "version" and n == 1 then
            return result(), nil
        end

        if s1 == "pools" and (n == 1 or n == 2) then
            return result(), nil
        end

        if s1 == "cluster" then
            if n == 2 and READ_CLUSTER_SCALAR[s2] then
                return result(), nil
            end
            if n == 3 and (s2 == "backup" or s2 == "replication") then
                return result(), nil
            end
            if n == 3 and s2 == "ha" and s3 == "resources" then
                return result(), nil
            end
            if n == 3 and s2 == "backup-info" and s3 == "not-backed-up" then
                return result(), nil
            end
            if n == 4 and s2 == "ha" and s3 == "resources" then
                return result(), nil
            end
            if n == 4 and s2 == "ha" and s3 == "status" and s4 == "current" then
                return result(), nil
            end
            return nil, denied("Reading Proxmox API path '" .. p .. "' is not in the governed read allowlist")
        end

        if s1 == "nodes" then
            if n == 1 then
                return result(), nil
            end
            local valid_node, n_err = M.validate_node_name(segs[2], "node")
            if not valid_node then return nil, n_err end

            if n == 3 and READ_NODE_SCALAR[s3] then
                local gt: string? = (s3 == "qemu" or s3 == "lxc") and s3 or nil
                return result({ node = valid_node, guest_type = gt }), nil
            end
            if n == 4 and s3 == "network" then
                return result({ node = valid_node }), nil
            end
            if n == 4 and s3 == "disks" and READ_NODE_DISKS[s4] then
                return result({ node = valid_node }), nil
            end
            if n == 4 and s3 == "replication" then
                return result({ node = valid_node }), nil
            end
            if n == 5 and s3 == "replication" and s5 == "status" then
                return result({ node = valid_node }), nil
            end
            if n == 5 and s3 == "tasks" and (s5 == "status" or s5 == "log") then
                local valid_upid, upid_node, upid_id, u_err = M.validate_upid(segs[4])
                if not valid_upid then return nil, u_err end
                if string.lower(upid_node :: string) ~= string.lower(valid_node :: string) then
                    return nil, invalid("Path node '" .. (valid_node :: string) .. "' does not match UPID node '" .. (upid_node :: string) .. "'")
                end
                return result({ node = valid_node, upid = valid_upid, upid_id = upid_id }), nil
            end
            if s3 == "storage" and n >= 5 then
                local valid_st, st_err = M.validate_storage_id(segs[4])
                if not valid_st then return nil, st_err end
                if n == 5 and READ_STORAGE_SUBRESOURCES[s5] then
                    return result({ node = valid_node }), nil
                end
                if n >= 6 and s5 == "content" then
                    local vol_parts: { string } = {}
                    for idx = 6, n do vol_parts[#vol_parts + 1] = segs[idx] end
                    local vol = table.concat(vol_parts, "/")
                    return result({
                        node = valid_node,
                        storage_volume = vol,
                        volume_vmids = M.extract_volume_vmids(vol),
                    }), nil
                end
                return nil, denied("Reading Proxmox API path '" .. p .. "' is not in the governed read allowlist")
            end
            if (s3 == "qemu" or s3 == "lxc") and n >= 5 then
                local vmid, v_err = M.validate_vmid(segs[4], "vmid")
                if not vmid then return nil, v_err end
                if n == 5 and READ_GUEST_SUBRESOURCES[s5] then
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
                if n == 6 and s5 == "status" and s6 == "current" then
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
                if n == 6 and s5 == "firewall" and (s6 == "options" or s6 == "rules") then
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
                if n == 7 and s5 == "snapshot" and s7 == "config" then
                    local snap_ok, snap_err = M.validate_snapshot_name(segs[6])
                    if not snap_ok then return nil, snap_err end
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
                if n == 7 and s5 == "firewall" and s6 == "rules" and segs[7]:match("^%d+$") then
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
                return nil, denied("Reading Proxmox API path '" .. p .. "' is not in the governed read allowlist")
            end
        end

        return nil, denied("Reading Proxmox API path '" .. p .. "' is not in the governed read allowlist")
    end

    -- =========================================================================
    -- MUTATE (POST / PUT / DELETE) EXPLICIT ALLOWLIST
    -- =========================================================================
    if s1 ~= "nodes" or n < 3 then
        return nil, denied("Mutating Proxmox API path '" .. p .. "' is not in the governed mutation allowlist")
    end

    local valid_node, n_err = M.validate_node_name(segs[2], "node")
    if not valid_node then return nil, n_err end

    -- Task stop: DELETE /nodes/{node}/tasks/{upid}
    if s3 == "tasks" and n == 4 then
        if not method_allowed(write_method, { DELETE = true }) then
            return nil, denied("Only DELETE is permitted on /nodes/{node}/tasks/{upid}")
        end
        local valid_upid, upid_node, upid_id, u_err = M.validate_upid(segs[4])
        if not valid_upid then return nil, u_err end
        if string.lower(upid_node :: string) ~= string.lower(valid_node :: string) then
            return nil, invalid("Path node '" .. (valid_node :: string) .. "' does not match UPID node '" .. (upid_node :: string) .. "'")
        end
        return result({ node = valid_node, upid = valid_upid, upid_id = upid_id }), nil
    end

    -- Storage volume copy/delete: POST|DELETE /nodes/{node}/storage/{storage}/content/{volume}
    if s3 == "storage" and n >= 6 and s5 == "content" then
        if not method_allowed(write_method, { POST = true, DELETE = true }) then
            return nil, denied("Only POST or DELETE is permitted on /nodes/{node}/storage/{storage}/content/{volume}")
        end
        local valid_st, st_err = M.validate_storage_id(segs[4])
        if not valid_st then return nil, st_err end
        local vol_parts: { string } = {}
        for idx = 6, n do vol_parts[#vol_parts + 1] = segs[idx] end
        local vol = table.concat(vol_parts, "/")
        return result({
            node = valid_node,
            storage_volume = vol,
            volume_vmids = M.extract_volume_vmids(vol),
        }), nil
    end

    -- Guest mutations under /nodes/{node}/{qemu|lxc}...
    if s3 == "qemu" or s3 == "lxc" then
        -- Guest create: POST /nodes/{node}/{qemu|lxc}
        if n == 3 then
            if not method_allowed(write_method, { POST = true }) then
                return nil, denied("Only POST is permitted on /nodes/{node}/" .. s3)
            end
            return result({ node = valid_node, guest_type = s3, is_guest_create = true }), nil
        end

        if n >= 5 then
            local vmid, v_err = M.validate_vmid(segs[4], "vmid")
            if not vmid then return nil, v_err end

            -- Guest config: POST|PUT .../config
            if n == 5 and s5 == "config" then
                if not method_allowed(write_method, { POST = true, PUT = true }) then
                    return nil, denied("Only POST or PUT is permitted on guest /config")
                end
                return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
            end

            -- Guest resize: PUT .../resize
            if n == 5 and s5 == "resize" then
                if not method_allowed(write_method, { PUT = true }) then
                    return nil, denied("Only PUT is permitted on guest /resize")
                end
                return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
            end

            -- Guest ops: POST .../{clone|migrate|move_disk|move_volume|template}
            if n == 5 and WRITE_GUEST_POST_OPS[s5] then
                if not method_allowed(write_method, { POST = true }) then
                    return nil, denied("Only POST is permitted on guest /" .. s5)
                end
                return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
            end

            -- Guest power: POST .../status/{start|stop|shutdown|reboot|suspend|resume|reset}
            if n == 6 and s5 == "status" and WRITE_GUEST_POWER_ACTIONS[s6] then
                if not method_allowed(write_method, { POST = true }) then
                    return nil, denied("Only POST is permitted on guest /status/" .. s6)
                end
                return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
            end

            -- Guest snapshots:
            -- POST .../snapshot
            -- PUT|DELETE .../snapshot/{snapname}
            -- POST .../snapshot/{snapname}/rollback
            if s5 == "snapshot" then
                if n == 5 then
                    if not method_allowed(write_method, { POST = true }) then
                        return nil, denied("Only POST is permitted on guest /snapshot")
                    end
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
                if n == 6 then
                    if not method_allowed(write_method, { PUT = true, DELETE = true }) then
                        return nil, denied("Only PUT or DELETE is permitted on guest /snapshot/{snapname}")
                    end
                    local snap_ok, snap_err = M.validate_snapshot_name(segs[6])
                    if not snap_ok then return nil, snap_err end
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
                if n == 7 and s7 == "rollback" then
                    if not method_allowed(write_method, { POST = true }) then
                        return nil, denied("Only POST is permitted on guest /snapshot/{snapname}/rollback")
                    end
                    local snap_ok, snap_err = M.validate_snapshot_name(segs[6])
                    if not snap_ok then return nil, snap_err end
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
            end

            -- Guest firewall:
            -- POST .../firewall/rules
            -- PUT|DELETE .../firewall/rules/{pos}
            -- PUT .../firewall/options
            if s5 == "firewall" then
                if n == 6 and s6 == "rules" then
                    if not method_allowed(write_method, { POST = true }) then
                        return nil, denied("Only POST is permitted on guest /firewall/rules")
                    end
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
                if n == 6 and s6 == "options" then
                    if not method_allowed(write_method, { PUT = true }) then
                        return nil, denied("Only PUT is permitted on guest /firewall/options")
                    end
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
                if n == 7 and s6 == "rules" and segs[7]:match("^%d+$") then
                    if not method_allowed(write_method, { PUT = true, DELETE = true }) then
                        return nil, denied("Only PUT or DELETE is permitted on guest /firewall/rules/{pos}")
                    end
                    return result({ node = valid_node, guest_type = s3, vmid = vmid, subresource = s5 }), nil
                end
            end
        end
    end

    return nil, denied("Mutating Proxmox API path '" .. p .. "' is not in the governed mutation allowlist")
end

local function is_blocked_guest_config_key(raw_key: string): boolean
    local k = trim(raw_key):lower()
    if k == "" then return false end
    if k == "hookscript" or k == "args" or k == "cicustom" then return true end
    if k:sub(1, 4) == "lxc." then return true end
    if k:match("^mp%d+$") or k:match("^hostpci%d+$") or k:match("^usb%d+$")
        or k:match("^serial%d+$") or k:match("^parallel%d+$") or k:match("^dev%d+$")
        or k:match("^virtiofs%d+$") then
        return true
    end
    return false
end

local function is_guest_disk_key(raw_key: string): boolean
    local k = trim(raw_key):lower()
    if k == "rootfs" or k == "cdrom" then return true end
    if k:match("^scsi%d+$") or k:match("^virtio%d+$") or k:match("^ide%d+$")
        or k:match("^sata%d+$") or k:match("^efidisk%d+$") or k:match("^tpmstate%d+$")
        or k:match("^unused%d+$") then
        return true
    end
    return false
end

-- Inspects guest disk/volume config keys (scsiN, virtioN, ideN, sataN, efidiskN,
-- tpmstateN, unusedN, rootfs, cdrom) to block raw host device/file paths, traversal, and
-- cross-VM volume or import-from references outside allowed_vmids.
function M.validate_guest_disk_params(params: any, allow_vmid_fn: ((integer) -> boolean)?): error?
    if type(params) ~= "table" then return nil end
    for k, v in pairs(params :: { [any]: any }) do
        if type(k) == "string" and is_guest_disk_key(k) and v ~= nil then
            if type(v) ~= "string" then
                return invalid("Disk/volume parameter '" .. k .. "' must be a string")
            end
            local s = trim(v)
            local low = s:lower()
            if s:sub(1, 1) == "/" or s:find("..", 1, true) or s:find("\\", 1, true) or s:find("%", 1, true) or s:find("[%c]")
                or low:find("=%s*/") ~= nil or low:find("[,%s]+/") ~= nil then
                return denied("Raw host device/file paths, percent-encoding, or traversal in disk/volume parameter '" .. k .. "' are blocked")
            end
            if allow_vmid_fn then
                for _, vid in ipairs(M.extract_volume_vmids(s)) do
                    if not allow_vmid_fn(vid) then
                        return denied("Disk/volume parameter '" .. k .. "' references VMID " .. tostring(vid) .. " outside allowed_vmids")
                    end
                end
            end
        end
    end
    return nil
end

-- Rejects host-escape and host-passthrough configuration keys on guest config
-- mutations and guest creation (applied to both query and body maps).
function M.validate_guest_config_body(params: any): error?
    if type(params) ~= "table" then return nil end
    for k, v in pairs(params :: { [any]: any }) do
        if type(k) == "string" then
            if is_blocked_guest_config_key(k) then
                return denied("Guest config key '" .. k .. "' is blocked by safety policy (host-escape/passthrough risk)")
            end
            if k:lower() == "delete" then
                if type(v) == "string" then
                    for tok in (v :: string):gmatch("[^,%s;]+") do
                        if is_blocked_guest_config_key(tok) then
                            return denied("Deleting guest config key '" .. tok .. "' is blocked by safety policy")
                        end
                    end
                elseif type(v) ~= "nil" then
                    return denied("Guest config 'delete' parameter must be a string")
                end
            end
        end
    end
    return nil
end

function M.encode_component(s: string): string
    return (s:gsub("[^%w%-%_%.%~]", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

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
    out = out:gsub("[Pp][Vv][Ee][Aa][Pp][Ii][Tt][Oo][Kk][Ee][Nn]%s*=%s*[^%s\"';,%)%]}]+", "PVEAPIToken=[REDACTED]")
    out = out:gsub("[Pp][Vv][Ee][Aa][Uu][Tt][Hh][Cc][Oo][Oo][Kk][Ii][Ee]%s*=%s*[^%s\"';,%)%]}]+", "PVEAuthCookie=[REDACTED]")
    out = out:gsub("[Cc][Ss][Rr][Ff][Pp][Rr][Ee][Vv][Ee][Nn][Tt][Ii][Oo][Nn][Tt][Oo][Kk][Ee][Nn]%s*[:=]%s*[^%s\"';,%)%]}]+", "CSRFPreventionToken=[REDACTED]")
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*[:=]%s*[A-Za-z0-9_%-]+%s+[^%s\"';,%)%]}]+", "Authorization: [REDACTED]")
    out = out:gsub("[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*[:=]%s*[^%s\"';,%)%]}]+", "Authorization: [REDACTED]")
    out = out:gsub("[Bb][Ee][Aa][Rr][Ee][Rr]%s+[^%s\"';,%)%]}]+", "Bearer [REDACTED]")
    out = out:gsub("://[^/%s@]+:[^/%s@]+@", "://[REDACTED]@")
    out = out:gsub("%-%-%-%-%-BEGIN [A-Z0-9 ]*PRIVATE KEY%-%-%-%-%-[%s%S]-%-%-%-%-%-END [A-Z0-9 ]*PRIVATE KEY%-%-%-%-%-", "[REDACTED PRIVATE KEY]")
    return out
end

function M.redact_5xx_error(status: number): (string, string)
    local code = math.floor(tonumber(status) or 500)
    return "Proxmox VE API server error (HTTP " .. tostring(code) .. ")", "Upstream 5xx response body redacted"
end

local function is_sensitive_key(k: any): boolean
    if type(k) ~= "string" then return false end
    local low = k:lower()
    if SENSITIVE_KEYS[low] then return true end
    if low:find("password", 1, true) or low:find("passwd", 1, true)
        or low:find("secret", 1, true) or low:find("private_key", 1, true)
        or low:find("privkey", 1, true) or low:find("authkey", 1, true)
        or low:find("encryption%-key", 1) or low:find("api_token", 1, true)
        or low:find("token_secret", 1, true) then
        return true
    end
    return false
end

-- Deeply sanitizes a Proxmox config or API payload, redacting known secret keys
-- (e.g. cipassword, password, secret, token, sshkeys, encryption-key, private keys),
-- redacting `{ key, value, pending }` rows (such as `/pending` config diffs) when
-- `row.key` is sensitive, and scrubbing raw token secrets from all string values.
function M.redact_table(value: any, secrets: { string }?, depth: integer?): any
    local d = depth or 0
    if d > 16 then return "[TRUNCATED]" end
    local tv = type(value)
    if tv == "string" then
        return M.redact(value, secrets)
    end
    if tv ~= "table" then
        return value
    end
    local tbl = value :: { [any]: any }
    local is_sensitive_kv_row = type(tbl.key) == "string" and is_sensitive_key(tbl.key)
    local out: { [any]: any } = {}
    for k, v in pairs(tbl) do
        if is_sensitive_kv_row and (k == "value" or k == "pending") then
            out[k] = "[REDACTED]"
        elseif is_sensitive_key(k) then
            out[k] = "[REDACTED]"
        else
            out[k] = M.redact_table(v, secrets, d + 1)
        end
    end
    return out
end

return M

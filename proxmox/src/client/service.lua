-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Proxmox VE service enforcing caller actor, component
-- READ/WRITE ACLs, strict NOT_FOUND hiding, read_only mode refusal,
-- allowed_nodes & allowed_vmids enforcement across all reads and writes,
-- confirmation gates, governed dynamic API v2 default-deny allowlists, and secret redaction.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api

local DEFAULT_TIMEOUT_SECONDS = 15
local DEFAULT_DISCOVER_LIMIT = 50
local MAX_DISCOVER_LIMIT = 200
local DEFAULT_TASK_LOG_LIMIT = 100
local MAX_TASK_LOG_LIMIT = 500
local MAX_TASK_LOG_BYTES = 64 * 1024

local VALID_POWER_ACTIONS: { [string]: boolean } = {
    start = true,
    stop = true,
    shutdown = true,
    reboot = true,
    suspend = true,
    resume = true,
}

local DESTRUCTIVE_POWER_ACTIONS: { [string]: boolean } = {
    stop = true,
    reboot = true,
}

local VALID_SNAPSHOT_ACTIONS: { [string]: boolean } = {
    create = true,
    rollback = true,
    delete = true,
}

local VALID_BACKUP_MODES: { [string]: boolean } = {
    snapshot = true,
    suspend = true,
    stop = true,
}

local VALID_BACKUP_COMPRESS: { [string]: boolean } = {
    ["0"] = true,
    ["1"] = true,
    gzip = true,
    lzo = true,
    zstd = true,
}

local VALID_MUTATE_METHODS: { [string]: boolean } = {
    POST = true,
    PUT = true,
    DELETE = true,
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

local function clamp_int(v: any, default_val: integer, min_val: integer, max_val: integer): integer
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return math.floor(n)
end

local function conn_secrets(conn: any): { string }
    local out: { string } = {}
    if type(conn) == "table" and type(conn.token_secret) == "string" and conn.token_secret ~= "" then
        out[#out + 1] = conn.token_secret
        if type(conn.token_id) == "string" and conn.token_id ~= "" then
            out[#out + 1] = conn.token_id .. "=" .. conn.token_secret
        end
    end
    return out
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, denied("Proxmox VE requires an authenticated caller")
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("Proxmox connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err or type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Proxmox connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local base_url, url_err = url_guard.validate_base_url(cfg.base_url)
    if not base_url then return nil, url_err end

    local token_id, tid_err = url_guard.validate_token_id(cfg.token_id)
    if not token_id then return nil, tid_err end

    local token_secret = type(cfg.token_secret) == "string" and cfg.token_secret or ""
    if token_secret == "" or token_secret:find("[%c]") then
        return nil, invalid("Proxmox connection is missing a valid token_secret")
    end

    local ca_pem, ca_err = url_guard.validate_ca_cert_pem(cfg.ca_cert_pem)
    if ca_err then return nil, ca_err end

    local insecure = cfg.insecure_skip_verify == true or cfg.insecure_skip_verify == "true"
    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, denied("Connection is configured in read-only mode")
    end

    local nodes_allow, nodes_err = url_guard.parse_allowed_nodes(cfg.allowed_nodes)
    if not nodes_allow then return nil, nodes_err end

    local vmids_allow, vmids_err = url_guard.parse_allowed_vmids(cfg.allowed_vmids)
    if not vmids_allow then return nil, vmids_err end

    return {
        component_id = connection_id,
        connection_id = connection_id,
        base_url = base_url :: string,
        token_id = token_id :: string,
        token_secret = token_secret,
        ca_cert_pem = ca_pem,
        insecure_skip_verify = insecure,
        access_mode = access_mode,
        allowed_nodes = nodes_allow,
        has_node_allowlist = (nodes_allow :: any).count > 0,
        allowed_vmids = vmids_allow,
        has_vmid_allowlist = (vmids_allow :: any).count > 0,
        timeout_seconds = clamp_int(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

local function node_allowed(conn: any, node: any): boolean
    if not conn.has_node_allowlist then return true end
    if type(node) ~= "string" or node == "" then return false end
    return conn.allowed_nodes.set[string.lower(node)] == true
end

local function require_node_allowed(conn: any, node: string): error?
    if not node_allowed(conn, node) then
        return denied("Proxmox node '" .. node .. "' is outside this connection's allowed_nodes")
    end
    return nil
end

local function vmid_allowed(conn: any, vmid: any): boolean
    if not conn.has_vmid_allowlist then return true end
    return conn.allowed_vmids.allows(vmid)
end

local function require_vmid_allowed(conn: any, vmid: integer): error?
    if not vmid_allowed(conn, vmid) then
        return denied("Proxmox VMID " .. tostring(vmid) .. " is outside this connection's allowed_vmids")
    end
    return nil
end

local function normalize_node(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        node = tostring(r.node or ""),
        status = tostring(r.status or "unknown"),
        cpu = tonumber(r.cpu),
        maxcpu = tonumber(r.maxcpu),
        mem = tonumber(r.mem),
        maxmem = tonumber(r.maxmem),
        disk = tonumber(r.disk),
        maxdisk = tonumber(r.maxdisk),
        uptime = tonumber(r.uptime),
        level = type(r.level) == "string" and r.level or nil,
        ssl_fingerprint = type(r.ssl_fingerprint) == "string" and r.ssl_fingerprint or nil,
    }
end

local function normalize_guest(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(r.id or ""),
        vmid = math.floor(tonumber(r.vmid) or 0),
        guest_type = tostring(r.type or ""),
        node = tostring(r.node or ""),
        name = tostring(r.name or ("guest-" .. tostring(r.vmid or ""))),
        status = tostring(r.status or "unknown"),
        template = r.template == 1 or r.template == true,
        cpu = tonumber(r.cpu),
        maxcpu = tonumber(r.maxcpu),
        mem = tonumber(r.mem),
        maxmem = tonumber(r.maxmem),
        disk = tonumber(r.disk),
        maxdisk = tonumber(r.maxdisk),
        uptime = tonumber(r.uptime),
        pool = type(r.pool) == "string" and r.pool ~= "" and r.pool or nil,
        tags = type(r.tags) == "string" and r.tags ~= "" and r.tags or nil,
        hastate = type(r.hastate) == "string" and r.hastate ~= "" and r.hastate or nil,
    }
end

local function extract_volume_row_vmids(r: { [string]: any }): { integer }
    local out: { integer } = {}
    local seen: { [integer]: boolean } = {}
    local vid = tonumber(r.vmid)
    if vid and vid == math.floor(vid) and vid >= 100 then
        local iv = math.floor(vid)
        seen[iv] = true
        out[#out + 1] = iv
    end
    for _, ev in ipairs(url_guard.extract_volume_vmids(r.volid)) do
        if not seen[ev] then
            seen[ev] = true
            out[#out + 1] = ev
        end
    end
    return out
end

local function volume_row_allowed(conn: any, r: { [string]: any }, require_vmid: boolean): boolean
    if not conn.has_vmid_allowlist then return true end
    local vmids = extract_volume_row_vmids(r)
    if #vmids == 0 then
        return not require_vmid
    end
    for _, vid in ipairs(vmids) do
        if not vmid_allowed(conn, vid) then
            return false
        end
    end
    return true
end

local function extract_task_row_vmids(r: { [string]: any }): { integer }
    local out: { integer } = {}
    local seen: { [integer]: boolean } = {}
    local tid = tonumber(r.id)
    if tid and tid == math.floor(tid) and tid >= 100 then
        local iv = math.floor(tid)
        seen[iv] = true
        out[#out + 1] = iv
    end
    if type(r.upid) == "string" and r.upid ~= "" then
        local _, _, upid_id = url_guard.validate_upid(r.upid)
        local uid_n = tonumber(upid_id)
        if uid_n and uid_n == math.floor(uid_n) and uid_n >= 100 then
            local iv = math.floor(uid_n)
            if not seen[iv] then
                seen[iv] = true
                out[#out + 1] = iv
            end
        end
    end
    return out
end

local function task_row_vmids_allowed(conn: any, r: { [string]: any }): boolean
    if not conn.has_vmid_allowlist then return true end
    local vmids = extract_task_row_vmids(r)
    if #vmids == 0 then return false end
    for _, vid in ipairs(vmids) do
        if not vmid_allowed(conn, vid) then return false end
    end
    return true
end

local function normalize_task(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local vmids = extract_task_row_vmids(r)
    return {
        upid = tostring(r.upid or ""),
        node = tostring(r.node or ""),
        type = tostring(r.type or ""),
        id = type(r.id) == "string" and r.id or (r.id ~= nil and tostring(r.id) or nil),
        vmid = vmids[1],
        _all_vmids = vmids,
        user = tostring(r.user or ""),
        status = type(r.status) == "string" and r.status or nil,
        starttime = tonumber(r.starttime),
        endtime = tonumber(r.endtime),
        pstart = tonumber(r.pstart),
        pid = tonumber(r.pid),
    }
end

local function sanitize_query_map(raw: any): ({ [string]: any }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "table" then
        return nil, invalid("query must be an object of primitive key/value pairs")
    end
    local out: { [string]: any } = {}
    for k, v in pairs(raw :: { [any]: any }) do
        if type(k) ~= "string" or k == "" or k:find("[%c%s=&#%?]") then
            return nil, invalid("query parameter names must be non-empty safe strings")
        end
        local tv = type(v)
        if tv ~= "string" and tv ~= "number" and tv ~= "boolean" then
            return nil, invalid("query parameter '" .. k .. "' must be a string, number, or boolean")
        end
        out[k] = v
    end
    return out, nil
end

function M.get_version(connection_id: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end
    local res, err = M._api.request(conn, "GET", "/version", nil, nil, deadline, { expect_data_object = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end
    local d = res.data :: { [string]: any }
    return {
        success = true,
        version = tostring(d.version or ""),
        release = tostring(d.release or ""),
        repoid = tostring(d.repoid or ""),
    }, nil
end

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end

    local ver_res, v_err = M._api.request(conn, "GET", "/version", nil, nil, deadline, { expect_data_object = true })
    if v_err then return nil, v_err end
    if not ver_res or not ver_res.success then
        return {
            success = false,
            error = (ver_res and ver_res.error) or "Failed to query Proxmox VE /version",
        }, nil
    end
    local vd = ver_res.data :: { [string]: any }

    local warnings: { { reason: string, message: string } } = {}
    if conn.insecure_skip_verify == true then
        warnings[#warnings + 1] = {
            reason = "insecure_tls",
            message = "TLS certificate verification is disabled (insecure_skip_verify=true). Provide ca_cert_pem (/etc/pve/pve-root-ca.pem) for verified TLS.",
        }
    end

    local node_names: { string } = {}
    local nodes_res, n_err = M._api.request(conn, "GET", "/nodes", nil, nil, deadline, { expect_data_array = true })
    if n_err then return nil, n_err end
    if not nodes_res then
        return { success = false, error = "Proxmox /nodes probe returned no response" }, nil
    end
    if nodes_res.success then
        for _, row in ipairs(nodes_res.data :: { any }) do
            if type(row) == "table" then
                local n = tostring((row :: { [string]: any }).node or "")
                if n ~= "" and node_allowed(conn, n) then
                    node_names[#node_names + 1] = n
                end
            end
        end
        table.sort(node_names)
    elseif nodes_res.status_code == 403 then
        warnings[#warnings + 1] = {
            reason = "limited_permissions",
            message = "API token authenticated to /version but lacked Sys.Audit permission on /nodes.",
        }
    else
        return {
            success = false,
            error = tostring(nodes_res.error or "Failed to query Proxmox VE /nodes"),
        }, nil
    end

    local out: { [string]: any } = {
        success = true,
        details = {
            version = tostring(vd.version or ""),
            release = tostring(vd.release or ""),
            repoid = tostring(vd.repoid or ""),
            base_url = conn.base_url,
            access_mode = conn.access_mode,
            node_count = #node_names,
            nodes = node_names,
        },
    }
    if #warnings > 0 then
        out.warnings = warnings
    end
    return out, nil
end

local function normalize_discover_type(raw: any): string?
    local t = trim(raw):lower()
    if t == "" then return nil end
    if t == "node" or t == "nodes" then return "node" end
    if t == "vm" or t == "vms" or t == "qemu" then return "qemu" end
    if t == "container" or t == "containers" or t == "lxc" then return "lxc" end
    if t == "storage" then return "storage" end
    return t
end

local function parse_offset_cursor(raw: any): (integer?, error?)
    if raw == nil or raw == "" then return 0, nil end
    if type(raw) ~= "string" then return nil, invalid("cursor must be a string") end
    local n_str = trim(raw):match("^offset:(%d+)$")
    if not n_str then return nil, invalid("Invalid discovery cursor format") end
    local n = tonumber(n_str)
    if not n or n < 0 then return nil, invalid("Invalid discovery cursor offset") end
    return math.floor(n), nil
end

function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end

    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local type_filter = normalize_discover_type(a.type)
    local q_filter = trim(a.q):lower()
    local limit = clamp_int(a.limit, DEFAULT_DISCOVER_LIMIT, 1, MAX_DISCOVER_LIMIT)
    local offset, cur_err = parse_offset_cursor(a.cursor)
    if cur_err then
        return { success = false, error = tostring(cur_err) }, nil
    end

    local raw_rows: { any } = {}
    local res, req_err = M._api.request(conn, "GET", "/cluster/resources", nil, nil, deadline, { expect_data_array = true })
    if req_err then return nil, req_err end
    if not res then
        return { success = false, error = "Proxmox discovery returned no response" }, nil
    end
    if res.success then
        raw_rows = res.data :: { any }
    elseif res.status_code == 403 then
        -- Fallback to /nodes if token lacks cluster-wide /cluster/resources read.
        local nodes_res, n_err = M._api.request(conn, "GET", "/nodes", nil, nil, deadline, { expect_data_array = true })
        if n_err then return nil, n_err end
        if not nodes_res then
            return { success = false, error = "Proxmox node discovery returned no response" }, nil
        end
        if nodes_res.success then
            for _, nr in ipairs(nodes_res.data :: { any }) do
                if type(nr) == "table" then
                    local copy: { [string]: any } = {}
                    for k, v in pairs(nr :: { [string]: any }) do copy[k] = v end
                    copy.type = "node"
                    copy.id = "node/" .. tostring(copy.node or "")
                    raw_rows[#raw_rows + 1] = copy
                end
            end
        elseif nodes_res.status_code ~= 403 then
            return { success = false, error = tostring(nodes_res.error or "Failed to discover Proxmox resources") }, nil
        end
    else
        -- Fail closed on non-403 HTTP errors and malformed 2xx payloads.
        return { success = false, error = tostring(res.error or "Failed to discover Proxmox resources") }, nil
    end

    local capabilities = conn.access_mode == "read_write" and { "read", "write" } or { "read" }
    local all_items: { { [string]: any } } = {}

    for _, row in ipairs(raw_rows) do
        if type(row) == "table" then
            local r = row :: { [string]: any }
            local rtype = tostring(r.type or "")
            local node = tostring(r.node or "")
            local include = false
            local entry: { [string]: any }? = nil

            if rtype == "node" and node ~= "" and node_allowed(conn, node) then
                include = true
                entry = {
                    type = "node",
                    id = "node/" .. node,
                    key = node,
                    name = node,
                    description = "Proxmox VE node (" .. tostring(r.status or "unknown") .. ")",
                    selectable = true,
                    metadata = {
                        node = node,
                        status = tostring(r.status or "unknown"),
                        maxcpu = tonumber(r.maxcpu),
                        maxmem = tonumber(r.maxmem),
                    },
                    capabilities = capabilities,
                }
            elseif (rtype == "qemu" or rtype == "lxc") and node ~= "" and node_allowed(conn, node) then
                local vmid_n = tonumber(r.vmid)
                if vmid_n and vmid_allowed(conn, vmid_n) then
                    local vmid = math.floor(vmid_n)
                    local gname = tostring(r.name or (rtype .. "-" .. tostring(vmid)))
                    include = true
                    entry = {
                        type = rtype,
                        id = rtype .. "/" .. tostring(vmid),
                        key = tostring(vmid),
                        name = gname,
                        description = string.upper(rtype) .. " #" .. tostring(vmid) .. " on " .. node .. " (" .. tostring(r.status or "unknown") .. ")",
                        selectable = true,
                        parent_id = "node/" .. node,
                        metadata = {
                            node = node,
                            vmid = vmid,
                            guest_type = rtype,
                            status = tostring(r.status or "unknown"),
                            template = r.template == 1 or r.template == true,
                        },
                        capabilities = capabilities,
                    }
                end
            elseif rtype == "storage" and node ~= "" and node_allowed(conn, node) then
                local sid = tostring(r.storage or "")
                if sid ~= "" then
                    include = true
                    entry = {
                        type = "storage",
                        id = "storage/" .. node .. "/" .. sid,
                        key = sid,
                        name = sid .. " (" .. node .. ")",
                        description = "Storage pool on " .. node .. " (" .. tostring(r.plugintype or r.content or "storage") .. ")",
                        selectable = true,
                        parent_id = "node/" .. node,
                        metadata = {
                            node = node,
                            storage = sid,
                            plugintype = type(r.plugintype) == "string" and r.plugintype or nil,
                            content = type(r.content) == "string" and r.content or nil,
                            status = tostring(r.status or "unknown"),
                        },
                        capabilities = { "read" },
                    }
                end
            end

            if include and entry then
                local type_ok = (type_filter == nil) or (entry.type == type_filter)
                local q_ok = true
                if q_filter ~= "" then
                    local hay = string.lower(
                        tostring(entry.id) .. " " .. tostring(entry.name) .. " "
                        .. tostring(entry.key or "") .. " " .. tostring(entry.description or "")
                    )
                    q_ok = hay:find(q_filter, 1, true) ~= nil
                end
                if type_ok and q_ok then
                    all_items[#all_items + 1] = entry
                end
            end
        end
    end

    table.sort(all_items, function(x: { [string]: any }, y: { [string]: any }): boolean
        if x.type ~= y.type then return tostring(x.type) < tostring(y.type) end
        return tostring(x.id) < tostring(y.id)
    end)

    local page: { { [string]: any } } = {}
    local start_idx = (offset :: integer) + 1
    local end_idx = math.min(#all_items, (offset :: integer) + limit)
    for i = start_idx, end_idx do
        page[#page + 1] = all_items[i]
    end

    local out: { [string]: any } = {
        success = true,
        resources = page,
    }
    if end_idx < #all_items then
        out.next_cursor = "offset:" .. tostring(end_idx)
    end
    return out, nil
end

function M.get_cluster_status(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end

    local status_res, s_err = M._api.request(conn, "GET", "/cluster/status", nil, nil, deadline, { expect_data_array = true })
    if s_err then return nil, s_err end
    if not status_res or not status_res.success then return status_res, nil end

    local cluster_info: { [string]: any }? = nil
    local members: { any } = {}
    for _, row in ipairs(status_res.data :: { any }) do
        if type(row) == "table" then
            local r = row :: { [string]: any }
            if r.type == "cluster" then
                cluster_info = {
                    name = tostring(r.name or ""),
                    quorate = r.quorate == 1 or r.quorate == true,
                    nodes = tonumber(r.nodes),
                    version = tonumber(r.version),
                }
            elseif r.type == "node" then
                local nname = tostring(r.name or "")
                if nname ~= "" and node_allowed(conn, nname) then
                    members[#members + 1] = {
                        name = nname,
                        id = tostring(r.id or ""),
                        nodeid = tonumber(r.nodeid),
                        online = r.online == 1 or r.online == true,
                        ["local"] = r["local"] == 1 or r["local"] == true,
                        ip = type(r.ip) == "string" and r.ip or nil,
                    }
                end
            end
        end
    end

    local summary = {
        nodes_total = 0,
        nodes_online = 0,
        qemu_total = 0,
        qemu_running = 0,
        lxc_total = 0,
        lxc_running = 0,
        storage_total = 0,
    }
    local res_res, r_err = M._api.request(conn, "GET", "/cluster/resources", nil, nil, deadline, { expect_data_array = true })
    if r_err then return nil, r_err end
    if not res_res then
        return { success = false, error = "Proxmox /cluster/resources returned no response" }, nil
    end
    if res_res.success then
        for _, row in ipairs(res_res.data :: { any }) do
            if type(row) == "table" then
                local r = row :: { [string]: any }
                local rtype = tostring(r.type or "")
                local node = tostring(r.node or "")
                if rtype == "node" and node_allowed(conn, node) then
                    summary.nodes_total = summary.nodes_total + 1
                    if r.status == "online" then summary.nodes_online = summary.nodes_online + 1 end
                elseif rtype == "qemu" and node_allowed(conn, node) and vmid_allowed(conn, r.vmid) then
                    summary.qemu_total = summary.qemu_total + 1
                    if r.status == "running" then summary.qemu_running = summary.qemu_running + 1 end
                elseif rtype == "lxc" and node_allowed(conn, node) and vmid_allowed(conn, r.vmid) then
                    summary.lxc_total = summary.lxc_total + 1
                    if r.status == "running" then summary.lxc_running = summary.lxc_running + 1 end
                elseif rtype == "storage" and node_allowed(conn, node) then
                    summary.storage_total = summary.storage_total + 1
                end
            end
        end
    elseif res_res.status_code ~= 403 then
        return res_res, nil
    end

    return {
        success = true,
        cluster = cluster_info,
        nodes = members,
        summary = summary,
    }, nil
end

function M.list_nodes(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end

    local res, err = M._api.request(conn, "GET", "/nodes", nil, nil, deadline, { expect_data_array = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    local out: { any } = {}
    for _, row in ipairs(res.data :: { any }) do
        if type(row) == "table" then
            local norm = normalize_node(row)
            if norm.node ~= "" and node_allowed(conn, norm.node) then
                out[#out + 1] = norm
            end
        end
    end
    table.sort(out, function(a: any, b: any): boolean return tostring(a.node) < tostring(b.node) end)
    return { success = true, nodes = out, count = #out }, nil
end

function M.get_node_status(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local node, n_err = url_guard.validate_node_name(a.node, "node")
    if not node then return nil, n_err end
    local allow_err = require_node_allowed(conn, node :: string)
    if allow_err then return nil, allow_err end

    local enc_node = url_guard.encode_component(node :: string)
    local st_res, s_err = M._api.request(conn, "GET", "/nodes/" .. enc_node .. "/status", nil, nil, deadline, { expect_data_object = true })
    if s_err then return nil, s_err end
    if not st_res or not st_res.success then return st_res, nil end

    local storage_out: { any } = {}
    local stor_res, stor_err = M._api.request(conn, "GET", "/nodes/" .. enc_node .. "/storage", nil, nil, deadline, { expect_data_array = true })
    if stor_err then return nil, stor_err end
    if not stor_res then
        return { success = false, error = "Proxmox node /storage returned no response" }, nil
    end
    if stor_res.success then
        for _, srow in ipairs(stor_res.data :: { any }) do
            if type(srow) == "table" then
                local st = srow :: { [string]: any }
                storage_out[#storage_out + 1] = {
                    storage = tostring(st.storage or ""),
                    type = tostring(st.type or ""),
                    content = tostring(st.content or ""),
                    active = st.active == 1 or st.active == true,
                    enabled = st.enabled == 1 or st.enabled == true,
                    used = tonumber(st.used),
                    avail = tonumber(st.avail),
                    total = tonumber(st.total),
                    shared = st.shared == 1 or st.shared == true,
                }
            end
        end
        table.sort(storage_out, function(x: any, y: any): boolean return tostring(x.storage) < tostring(y.storage) end)
    elseif stor_res.status_code ~= 403 then
        return stor_res, nil
    end

    local safe_status = url_guard.redact_table(st_res.data, conn_secrets(conn))
    return {
        success = true,
        node = node,
        status = safe_status,
        storage = storage_out,
    }, nil
end

function M.list_guests(connection_id: any, args: any?, deadline: string?, internal_opts: { no_limit?: boolean }?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local no_limit = type(internal_opts) == "table" and (internal_opts :: { no_limit?: boolean }).no_limit == true

    local filter_node: string? = nil
    if a.node ~= nil and trim(a.node) ~= "" then
        local vn, ne = url_guard.validate_node_name(a.node, "node")
        if not vn then return nil, ne end
        local ae = require_node_allowed(conn, vn :: string)
        if ae then return nil, ae end
        filter_node = vn
    end

    local filter_type: string? = nil
    if a.guest_type ~= nil and trim(a.guest_type) ~= "" then
        local gt, ge = url_guard.validate_guest_type(a.guest_type)
        if not gt then return nil, ge end
        filter_type = gt
    end

    local filter_status = trim(a.status):lower()
    if filter_status ~= "" and filter_status ~= "running" and filter_status ~= "stopped" and filter_status ~= "paused" then
        return nil, invalid("status must be 'running', 'stopped', or 'paused'")
    end

    local q = trim(a.q):lower()
    local limit = clamp_int(a.limit, 200, 1, 1000)

    local res, err = M._api.request(conn, "GET", "/cluster/resources", { type = "vm" }, nil, deadline, { expect_data_array = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    local out: { any } = {}
    for _, row in ipairs(res.data :: { any }) do
        if type(row) == "table" then
            local g = normalize_guest(row)
            local ok = (g.guest_type == "qemu" or g.guest_type == "lxc")
                and g.vmid >= 100
                and node_allowed(conn, g.node)
                and vmid_allowed(conn, g.vmid)
            if ok and filter_node and string.lower(g.node) ~= string.lower(filter_node) then ok = false end
            if ok and filter_type and g.guest_type ~= filter_type then ok = false end
            if ok and filter_status ~= "" and string.lower(g.status) ~= filter_status then ok = false end
            if ok and q ~= "" then
                local hay = string.lower(tostring(g.vmid) .. " " .. tostring(g.name) .. " " .. tostring(g.node) .. " " .. tostring(g.tags or ""))
                if not hay:find(q, 1, true) then ok = false end
            end
            if ok then
                out[#out + 1] = g
            end
        end
    end

    table.sort(out, function(x: any, y: any): boolean
        if x.node ~= y.node then return tostring(x.node) < tostring(y.node) end
        if x.guest_type ~= y.guest_type then return tostring(x.guest_type) < tostring(y.guest_type) end
        return (tonumber(x.vmid) or 0) < (tonumber(y.vmid) or 0)
    end)

    local truncated = false
    if not no_limit and #out > limit then
        local trimmed: { any } = {}
        for i = 1, limit do trimmed[i] = out[i] end
        out = trimmed
        truncated = true
    end

    return {
        success = true,
        guests = out,
        count = #out,
        truncated = truncated or nil,
    }, nil
end

function M.get_guest(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local node, n_err = url_guard.validate_node_name(a.node, "node")
    if not node then return nil, n_err end
    local na_err = require_node_allowed(conn, node :: string)
    if na_err then return nil, na_err end

    local guest_type, gt_err = url_guard.validate_guest_type(a.guest_type)
    if not guest_type then return nil, gt_err end

    local vmid, v_err = url_guard.validate_vmid(a.vmid, "vmid")
    if not vmid then return nil, v_err end
    local va_err = require_vmid_allowed(conn, vmid :: integer)
    if va_err then return nil, va_err end

    local base = "/nodes/" .. url_guard.encode_component(node :: string)
        .. "/" .. (guest_type :: string) .. "/" .. tostring(vmid)

    local st_res, st_err = M._api.request(conn, "GET", base .. "/status/current", nil, nil, deadline, { expect_data_object = true })
    if st_err then return nil, st_err end
    if not st_res or not st_res.success then return st_res, nil end

    local cfg_res, cfg_err = M._api.request(conn, "GET", base .. "/config", nil, nil, deadline, { expect_data_object = true })
    if cfg_err then return nil, cfg_err end
    if not cfg_res or not cfg_res.success then return cfg_res, nil end

    local secrets = conn_secrets(conn)
    return {
        success = true,
        node = node,
        guest_type = guest_type,
        vmid = vmid,
        status = url_guard.redact_table(st_res.data, secrets),
        config = url_guard.redact_table(cfg_res.data, secrets),
    }, nil
end

function M.list_snapshots(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local node, n_err = url_guard.validate_node_name(a.node, "node")
    if not node then return nil, n_err end
    local na_err = require_node_allowed(conn, node :: string)
    if na_err then return nil, na_err end

    local guest_type, gt_err = url_guard.validate_guest_type(a.guest_type)
    if not guest_type then return nil, gt_err end

    local vmid, v_err = url_guard.validate_vmid(a.vmid, "vmid")
    if not vmid then return nil, v_err end
    local va_err = require_vmid_allowed(conn, vmid :: integer)
    if va_err then return nil, va_err end

    local path = "/nodes/" .. url_guard.encode_component(node :: string)
        .. "/" .. (guest_type :: string) .. "/" .. tostring(vmid) .. "/snapshot"

    local res, err = M._api.request(conn, "GET", path, nil, nil, deadline, { expect_data_array = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    local out: { any } = {}
    for _, row in ipairs(res.data :: { any }) do
        if type(row) == "table" then
            local r = row :: { [string]: any }
            out[#out + 1] = {
                name = tostring(r.name or ""),
                description = type(r.description) == "string" and r.description or "",
                parent = type(r.parent) == "string" and r.parent ~= "" and r.parent or nil,
                snaptime = tonumber(r.snaptime),
                vmstate = r.vmstate == 1 or r.vmstate == true,
            }
        end
    end

    return {
        success = true,
        node = node,
        guest_type = guest_type,
        vmid = vmid,
        snapshots = out,
        count = #out,
    }, nil
end

function M.list_storage(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local node, n_err = url_guard.validate_node_name(a.node, "node")
    if not node then return nil, n_err end
    local na_err = require_node_allowed(conn, node :: string)
    if na_err then return nil, na_err end

    local enc_node = url_guard.encode_component(node :: string)
    local raw_storage = trim(a.storage)
    if raw_storage ~= "" then
        local sid, s_err = url_guard.validate_storage_id(raw_storage)
        if not sid then return nil, s_err end
        local q: { [string]: any } = {}
        local content_filter = trim(a.content)
        if content_filter ~= "" then
            if not content_filter:match("^[a-z,]+$") then
                return nil, invalid("content filter must contain only lowercase Proxmox content types (e.g. backup, iso, images)")
            end
            q.content = content_filter
        end
        if a.vmid ~= nil and tostring(a.vmid) ~= "" then
            local vmid, v_err = url_guard.validate_vmid(a.vmid, "vmid")
            if not vmid then return nil, v_err end
            local va_err = require_vmid_allowed(conn, vmid :: integer)
            if va_err then return nil, va_err end
            q.vmid = vmid
        end

        local path = "/nodes/" .. enc_node .. "/storage/" .. url_guard.encode_component(sid :: string) .. "/content"
        local res, err = M._api.request(conn, "GET", path, q, nil, deadline, { expect_data_array = true })
        if err then return nil, err end
        if not res or not res.success then return res, nil end

        local items: { any } = {}
        for _, row in ipairs(res.data :: { any }) do
            if type(row) == "table" then
                local r = row :: { [string]: any }
                if volume_row_allowed(conn, r, false) then
                    local row_vmids = extract_volume_row_vmids(r)
                    items[#items + 1] = {
                        volid = tostring(r.volid or ""),
                        content = tostring(r.content or ""),
                        format = type(r.format) == "string" and r.format or nil,
                        size = tonumber(r.size),
                        used = tonumber(r.used),
                        vmid = row_vmids[1],
                        ctime = tonumber(r.ctime),
                        notes = type(r.notes) == "string" and r.notes or nil,
                        protected = r.protected == 1 or r.protected == true,
                    }
                end
            end
        end
        return {
            success = true,
            node = node,
            storage = sid,
            content = items,
            count = #items,
        }, nil
    end

    local q: { [string]: any } = {}
    if a.enabled == true then q.enabled = 1 end
    local res, err = M._api.request(conn, "GET", "/nodes/" .. enc_node .. "/storage", q, nil, deadline, { expect_data_array = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    local pools: { any } = {}
    for _, row in ipairs(res.data :: { any }) do
        if type(row) == "table" then
            local r = row :: { [string]: any }
            pools[#pools + 1] = {
                storage = tostring(r.storage or ""),
                type = tostring(r.type or ""),
                content = tostring(r.content or ""),
                active = r.active == 1 or r.active == true,
                enabled = r.enabled == 1 or r.enabled == true,
                shared = r.shared == 1 or r.shared == true,
                used = tonumber(r.used),
                avail = tonumber(r.avail),
                total = tonumber(r.total),
                used_fraction = tonumber(r.used_fraction),
            }
        end
    end
    table.sort(pools, function(x: any, y: any): boolean return tostring(x.storage) < tostring(y.storage) end)
    return {
        success = true,
        node = node,
        storage = pools,
        count = #pools,
    }, nil
end

-- PVE::UPID::normalize_status_type; node task lists report running tasks as RUNNING.
local function task_status_type(status: string?): string
    if status == nil or status == "" or status == "RUNNING" or status == "unexpected status" then
        return "unknown"
    end
    if status == "OK" then return "ok" end
    if status:match("^WARNINGS: %d+$") then return "warning" end
    return "error"
end

local function parse_status_filter(raw: any): { [string]: boolean }?
    local wanted: { [string]: boolean } = {}
    local any_wanted = false
    for name in trim(raw):lower():gmatch("[^,;%s]+") do
        wanted[name] = true
        any_wanted = true
    end
    return any_wanted and wanted or nil
end

function M.list_tasks(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local raw_node = trim(a.node)
    local limit = clamp_int(a.limit, 50, 1, 500)
    local start_offset = clamp_int(a.start, 0, 0, 100000)

    local filter_vmid: integer? = nil
    if a.vmid ~= nil and tostring(a.vmid) ~= "" then
        local v, ve = url_guard.validate_vmid(a.vmid, "vmid")
        if not v then return nil, ve end
        local ae = require_vmid_allowed(conn, v :: integer)
        if ae then return nil, ae end
        filter_vmid = v
    end

    local res: any
    local err: error?
    local target_node: string? = nil

    if raw_node ~= "" then
        local node, n_err = url_guard.validate_node_name(raw_node, "node")
        if not node then return nil, n_err end
        local na_err = require_node_allowed(conn, node :: string)
        if na_err then return nil, na_err end
        target_node = node

        local q: { [string]: any } = {
            limit = limit,
            start = start_offset,
            source = a.errors_only == true and "archive" or "all",
        }
        if filter_vmid then q.vmid = filter_vmid end
        if type(a.typefilter) == "string" and trim(a.typefilter) ~= "" then
            q.typefilter = trim(a.typefilter)
        end
        if type(a.statusfilter) == "string" and trim(a.statusfilter) ~= "" then
            q.statusfilter = trim(a.statusfilter)
        end
        if a.errors_only == true then q.errors = 1 end
        if tonumber(a.since) then q.since = math.floor(tonumber(a.since) :: number) end
        if tonumber(a.until_time) then q["until"] = math.floor(tonumber(a.until_time) :: number) end

        res, err = M._api.request(conn, "GET", "/nodes/" .. url_guard.encode_component(node :: string) .. "/tasks", q, nil, deadline, { expect_data_array = true })
    else
        res, err = M._api.request(conn, "GET", "/cluster/tasks", nil, nil, deadline, { expect_data_array = true })
    end

    if err then return nil, err end
    if not res or not res.success then return res, nil end

    local type_f = trim(a.typefilter):lower()
    local status_f = parse_status_filter(a.statusfilter)
    local since_n = tonumber(a.since)
    local until_n = tonumber(a.until_time)

    local raw_rows = res.data :: { any }
    local raw_count = #raw_rows

    local tasks: { any } = {}
    if not target_node then
        -- Cluster /cluster/tasks returns the whole recent cluster buffer in one call;
        -- sort raw rows newest first and slice window [start, start + limit) BEFORE
        -- filtering so raw_count accurately reflects server-page exhaustion.
        local sorted_raw: { any } = {}
        for _, row in ipairs(raw_rows) do
            if type(row) == "table" then
                sorted_raw[#sorted_raw + 1] = normalize_task(row)
            end
        end
        table.sort(sorted_raw, function(x: any, y: any): boolean
            local sx = tonumber(x.starttime) or 0
            local sy = tonumber(y.starttime) or 0
            if sx ~= sy then return sx > sy end
            return tostring(x.upid) > tostring(y.upid)
        end)
        local first = start_offset + 1
        local last = math.min(#sorted_raw, start_offset + limit)
        raw_count = math.max(0, last - first + 1)
        for i = first, last do
            local t = sorted_raw[i]
            local ok = node_allowed(conn, t.node)
            if ok and conn.has_vmid_allowlist then
                local vlist = type(t._all_vmids) == "table" and (t._all_vmids :: { integer }) or {}
                ok = #vlist > 0
                for _, vid in ipairs(vlist) do
                    if not vmid_allowed(conn, vid) then ok = false break end
                end
            end
            if ok and filter_vmid ~= nil and t.vmid ~= filter_vmid then ok = false end
            if ok and type_f ~= "" and string.lower(t.type) ~= type_f then ok = false end
            if ok and status_f and not status_f[task_status_type(t.status)] then ok = false end
            if ok and a.errors_only == true and (t.status == nil or t.status == "OK") then ok = false end
            if ok and since_n and (tonumber(t.starttime) or 0) < since_n then ok = false end
            if ok and until_n and (tonumber(t.starttime) or 0) > until_n then ok = false end
            if ok then
                t._all_vmids = nil
                tasks[#tasks + 1] = t
            end
        end
    else
        for _, row in ipairs(raw_rows) do
            if type(row) == "table" then
                local t = normalize_task(row)
                local ok = node_allowed(conn, t.node)
                if ok and conn.has_vmid_allowlist then
                    local vlist = type(t._all_vmids) == "table" and (t._all_vmids :: { integer }) or {}
                    ok = #vlist > 0
                    for _, vid in ipairs(vlist) do
                        if not vmid_allowed(conn, vid) then ok = false break end
                    end
                end
                if ok and filter_vmid ~= nil and t.vmid ~= filter_vmid then ok = false end
                if ok and type_f ~= "" and string.lower(t.type) ~= type_f then ok = false end
                if ok and status_f and not status_f[task_status_type(t.status)] then ok = false end
                if ok and a.errors_only == true and (t.status == nil or t.status == "OK") then ok = false end
                if ok and since_n and (tonumber(t.starttime) or 0) < since_n then ok = false end
                if ok and until_n and (tonumber(t.starttime) or 0) > until_n then ok = false end
                if ok then
                    t._all_vmids = nil
                    tasks[#tasks + 1] = t
                end
            end
        end
    end

    return {
        success = true,
        node = target_node,
        tasks = tasks,
        count = #tasks,
        raw_count = raw_count,
    }, nil
end

function M.get_task(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local upid, upid_node, upid_id, u_err = url_guard.validate_upid(a.upid)
    if not upid then return nil, u_err end

    local node: string
    if a.node ~= nil and trim(a.node) ~= "" then
        local vn, ne = url_guard.validate_node_name(a.node, "node")
        if not vn then return nil, ne end
        if string.lower(vn :: string) ~= string.lower(upid_node :: string) then
            return nil, invalid("node '" .. (vn :: string) .. "' does not match UPID node '" .. (upid_node :: string) .. "'")
        end
        node = vn :: string
    else
        node = upid_node :: string
    end

    local na_err = require_node_allowed(conn, node)
    if na_err then return nil, na_err end

    -- Up-front UPID VMID allowlist check before contacting /status or /log.
    if conn.has_vmid_allowlist then
        local tid_str = trim(upid_id)
        if tid_str:match("^[1-9]%d*$") then
            local n = tonumber(tid_str)
            if n and n >= 100 then
                local va_err = require_vmid_allowed(conn, math.floor(n))
                if va_err then return nil, va_err end
            end
        end
    end

    local base = "/nodes/" .. url_guard.encode_component(node) .. "/tasks/" .. url_guard.encode_component(upid :: string)
    local st_res, st_err = M._api.request(conn, "GET", base .. "/status", nil, nil, deadline, { expect_data_object = true })
    if st_err then return nil, st_err end
    if not st_res or not st_res.success then return st_res, nil end

    local st_data = st_res.data :: { [string]: any }
    if conn.has_vmid_allowlist then
        local task_vmids = extract_task_row_vmids({ id = st_data.id, upid = upid })
        if #task_vmids == 0 then
            return nil, denied("Connection has allowed_vmids configured; cannot access node-wide or non-VM task")
        end
        for _, vid in ipairs(task_vmids) do
            local va_err = require_vmid_allowed(conn, vid)
            if va_err then return nil, va_err end
        end
    end

    local include_log = a.include_log ~= false
    local log_lines: { string }? = nil
    local log_truncated = false
    local log_total: number? = nil
    local log_unavailable = false
    if include_log then
        local log_limit = clamp_int(a.log_limit, DEFAULT_TASK_LOG_LIMIT, 1, MAX_TASK_LOG_LIMIT)
        local log_start = clamp_int(a.log_start, 0, 0, math.maxinteger)
        local log_res, log_err = M._api.request(conn, "GET", base .. "/log", {
            start = log_start,
            limit = log_limit,
        }, nil, deadline, { expect_data_array = true })
        if log_err then return nil, log_err end
        if not log_res then
            return { success = false, error = "Proxmox task log returned no response" }, nil
        end
        if log_res.success then
            local lines: { string } = {}
            local secrets = conn_secrets(conn)
            local total_bytes = 0
            for _, line_obj in ipairs(log_res.data :: { any }) do
                if type(line_obj) == "table" then
                    local text = url_guard.redact(tostring((line_obj :: { [string]: any }).t or ""), secrets)
                    if total_bytes + #text > MAX_TASK_LOG_BYTES then
                        log_truncated = true
                        break
                    end
                    total_bytes = total_bytes + #text + 1
                    lines[#lines + 1] = text
                end
            end
            log_lines = lines
            log_total = log_res.total
            if log_total and log_start + #lines < log_total then
                log_truncated = true
            end
        elseif log_res.status_code == 403 then
            log_unavailable = true
        else
            return log_res, nil
        end
    end

    return {
        success = true,
        node = node,
        upid = upid,
        status = url_guard.redact_table(st_data, conn_secrets(conn)),
        log = log_lines,
        log_truncated = log_truncated or nil,
        log_total = log_total,
        log_unavailable = log_unavailable or nil,
    }, nil
end

function M.guest_power(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, true)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local node, n_err = url_guard.validate_node_name(a.node, "node")
    if not node then return nil, n_err end
    local na_err = require_node_allowed(conn, node :: string)
    if na_err then return nil, na_err end

    local guest_type, gt_err = url_guard.validate_guest_type(a.guest_type)
    if not guest_type then return nil, gt_err end

    local vmid, v_err = url_guard.validate_vmid(a.vmid, "vmid")
    if not vmid then return nil, v_err end
    local va_err = require_vmid_allowed(conn, vmid :: integer)
    if va_err then return nil, va_err end

    local action = trim(a.action):lower()
    if not VALID_POWER_ACTIONS[action] then
        return nil, invalid("action must be one of: start, stop, shutdown, reboot, suspend, resume")
    end
    if guest_type == "lxc" and (action == "suspend" or action == "resume") then
        return nil, invalid("LXC containers do not support '" .. action .. "' (QEMU only)")
    end
    if (DESTRUCTIVE_POWER_ACTIONS[action] or (action == "shutdown" and a.force_stop == true)) and a.confirm ~= true then
        return nil, invalid("Power action '" .. action .. "' (or shutdown with force_stop=true) is destructive and requires confirm=true")
    end

    local body: { [string]: any }? = nil
    if action == "shutdown" or action == "reboot" then
        local payload: { [string]: any } = {}
        if a.timeout ~= nil then
            payload.timeout = clamp_int(a.timeout, 60, 1, 3600)
        end
        if a.force_stop == true and action == "shutdown" then
            payload.forceStop = 1
        end
        if next(payload) ~= nil then body = payload end
    elseif action == "suspend" and a.todisk == true then
        body = { todisk = 1 }
    end

    local path = "/nodes/" .. url_guard.encode_component(node :: string)
        .. "/" .. (guest_type :: string) .. "/" .. tostring(vmid) .. "/status/" .. action
    local res, err = M._api.request(conn, "POST", path, nil, body, deadline, { allow_null_data = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    return {
        success = true,
        node = node,
        guest_type = guest_type,
        vmid = vmid,
        action = action,
        upid = type(res.data) == "string" and res.data or nil,
    }, nil
end

function M.manage_snapshot(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, true)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local node, n_err = url_guard.validate_node_name(a.node, "node")
    if not node then return nil, n_err end
    local na_err = require_node_allowed(conn, node :: string)
    if na_err then return nil, na_err end

    local guest_type, gt_err = url_guard.validate_guest_type(a.guest_type)
    if not guest_type then return nil, gt_err end

    local vmid, v_err = url_guard.validate_vmid(a.vmid, "vmid")
    if not vmid then return nil, v_err end
    local va_err = require_vmid_allowed(conn, vmid :: integer)
    if va_err then return nil, va_err end

    local action = trim(a.action):lower()
    if not VALID_SNAPSHOT_ACTIONS[action] then
        return nil, invalid("action must be 'create', 'rollback', or 'delete'")
    end

    local snapname, sn_err = url_guard.validate_snapshot_name(a.snapname)
    if not snapname then return nil, sn_err end

    if (action == "rollback" or action == "delete") and a.confirm ~= true then
        return nil, invalid("Snapshot action '" .. action .. "' requires confirm=true")
    end

    local base = "/nodes/" .. url_guard.encode_component(node :: string)
        .. "/" .. (guest_type :: string) .. "/" .. tostring(vmid) .. "/snapshot"

    local res: any
    local err: error?
    if action == "create" then
        local payload: { [string]: any } = { snapname = snapname }
        if type(a.description) == "string" and trim(a.description) ~= "" then
            payload.description = trim(a.description):sub(1, 512)
        end
        if guest_type == "qemu" and a.vmstate == true then
            payload.vmstate = 1
        end
        res, err = M._api.request(conn, "POST", base, nil, payload, deadline, { allow_null_data = true })
    elseif action == "rollback" then
        local payload: { [string]: any }? = nil
        if a.start == true then payload = { start = 1 } end
        res, err = M._api.request(conn, "POST", base .. "/" .. url_guard.encode_component(snapname :: string) .. "/rollback", nil, payload, deadline, { allow_null_data = true })
    else
        local q: { [string]: any }? = nil
        if a.force == true then q = { force = 1 } end
        res, err = M._api.request(conn, "DELETE", base .. "/" .. url_guard.encode_component(snapname :: string), q, nil, deadline, { allow_null_data = true })
    end

    if err then return nil, err end
    if not res or not res.success then return res, nil end

    return {
        success = true,
        node = node,
        guest_type = guest_type,
        vmid = vmid,
        action = action,
        snapname = snapname,
        upid = type(res.data) == "string" and res.data or nil,
    }, nil
end

function M.clone_guest(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, true)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local node, n_err = url_guard.validate_node_name(a.node, "node")
    if not node then return nil, n_err end
    local na_err = require_node_allowed(conn, node :: string)
    if na_err then return nil, na_err end

    local guest_type, gt_err = url_guard.validate_guest_type(a.guest_type)
    if not guest_type then return nil, gt_err end

    local vmid, v_err = url_guard.validate_vmid(a.vmid, "vmid")
    if not vmid then return nil, v_err end
    local va_err = require_vmid_allowed(conn, vmid :: integer)
    if va_err then return nil, va_err end

    local newid, new_err = url_guard.validate_vmid(a.newid, "newid")
    if not newid then return nil, new_err end
    if newid == vmid then
        return nil, invalid("newid must be different from source vmid")
    end
    local nva_err = require_vmid_allowed(conn, newid :: integer)
    if nva_err then return nil, nva_err end

    local payload: { [string]: any } = { newid = newid }

    local target_node: string? = nil
    if a.target ~= nil and trim(a.target) ~= "" then
        local tn, t_err = url_guard.validate_node_name(a.target, "target")
        if not tn then return nil, t_err end
        local ta_err = require_node_allowed(conn, tn :: string)
        if ta_err then return nil, ta_err end
        target_node = tn
        payload.target = tn
    end

    if a.name ~= nil and trim(a.name) ~= "" then
        local gname = trim(a.name)
        if #gname > 63 or not gname:match("^[A-Za-z0-9][A-Za-z0-9%.%-]*$") then
            return nil, invalid("name must be a valid DNS-compatible guest name (1-63 chars)")
        end
        if guest_type == "lxc" then
            payload.hostname = gname
        else
            payload.name = gname
        end
    end

    if a.full ~= nil then
        payload.full = (a.full == true) and 1 or 0
    end
    if a.storage ~= nil and trim(a.storage) ~= "" then
        local sid, s_err = url_guard.validate_storage_id(a.storage)
        if not sid then return nil, s_err end
        payload.storage = sid
    end
    if a.snapname ~= nil and trim(a.snapname) ~= "" then
        local sn, sn_err = url_guard.validate_snapshot_name(a.snapname)
        if not sn then return nil, sn_err end
        payload.snapname = sn
    end
    if a.pool ~= nil and trim(a.pool) ~= "" then
        local pool = trim(a.pool)
        if #pool > 64 or not pool:match("^[A-Za-z0-9%_%-]+$") then
            return nil, invalid("pool must contain only letters, digits, '_', or '-'")
        end
        payload.pool = pool
    end
    if type(a.description) == "string" and trim(a.description) ~= "" then
        payload.description = trim(a.description):sub(1, 512)
    end

    local path = "/nodes/" .. url_guard.encode_component(node :: string)
        .. "/" .. (guest_type :: string) .. "/" .. tostring(vmid) .. "/clone"
    local res, err = M._api.request(conn, "POST", path, nil, payload, deadline, { allow_null_data = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    return {
        success = true,
        node = node,
        target = target_node or node,
        guest_type = guest_type,
        vmid = vmid,
        newid = newid,
        upid = type(res.data) == "string" and res.data or nil,
    }, nil
end

function M.trigger_backup(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, true)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local node, n_err = url_guard.validate_node_name(a.node, "node")
    if not node then return nil, n_err end
    local na_err = require_node_allowed(conn, node :: string)
    if na_err then return nil, na_err end

    local vmid, v_err = url_guard.validate_vmid(a.vmid, "vmid")
    if not vmid then return nil, v_err end
    local va_err = require_vmid_allowed(conn, vmid :: integer)
    if va_err then return nil, va_err end

    local storage, s_err = url_guard.validate_storage_id(a.storage)
    if not storage then return nil, s_err end

    local mode = trim(a.mode):lower()
    if mode == "" then mode = "snapshot" end
    if not VALID_BACKUP_MODES[mode] then
        return nil, invalid("mode must be 'snapshot', 'suspend', or 'stop'")
    end

    local compress = trim(a.compress):lower()
    if compress == "" then compress = "zstd" end
    if not VALID_BACKUP_COMPRESS[compress] then
        return nil, invalid("compress must be one of: 0, 1, gzip, lzo, zstd")
    end

    local payload: { [string]: any } = {
        vmid = tostring(vmid),
        storage = storage,
        mode = mode,
        compress = compress,
    }
    if type(a.notes_template) == "string" and trim(a.notes_template) ~= "" then
        payload["notes-template"] = trim(a.notes_template):sub(1, 256)
    end
    -- vzdump prunes older backups unless remove is 0.
    payload.remove = (a.remove == true) and 1 or 0

    local path = "/nodes/" .. url_guard.encode_component(node :: string) .. "/vzdump"
    local res, err = M._api.request(conn, "POST", path, nil, payload, deadline, { allow_null_data = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    return {
        success = true,
        node = node,
        vmid = vmid,
        storage = storage,
        mode = mode,
        compress = compress,
        upid = type(res.data) == "string" and res.data or nil,
    }, nil
end

function M.stop_task(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, true)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Stopping a Proxmox task requires confirm=true")
    end

    local upid, upid_node, upid_id, u_err = url_guard.validate_upid(a.upid)
    if not upid then return nil, u_err end

    local node: string
    if a.node ~= nil and trim(a.node) ~= "" then
        local vn, ne = url_guard.validate_node_name(a.node, "node")
        if not vn then return nil, ne end
        if string.lower(vn :: string) ~= string.lower(upid_node :: string) then
            return nil, invalid("node '" .. (vn :: string) .. "' does not match UPID node '" .. (upid_node :: string) .. "'")
        end
        node = vn :: string
    else
        node = upid_node :: string
    end

    local na_err = require_node_allowed(conn, node)
    if na_err then return nil, na_err end

    local base = "/nodes/" .. url_guard.encode_component(node) .. "/tasks/" .. url_guard.encode_component(upid :: string)

    -- Enforce allowed_vmids before stopping a task: inspect UPID task ID first,
    -- falling back to GET .../status when the UPID ID is empty/non-numeric, and
    -- failing closed for node-wide or unassociated tasks when allowed_vmids is set.
    if conn.has_vmid_allowlist then
        local tid_str = trim(upid_id)
        local resolved_vmid: integer? = nil
        if tid_str:match("^[1-9]%d*$") then
            local n = tonumber(tid_str)
            if n and n >= 100 then
                resolved_vmid = math.floor(n)
            end
        end
        if not resolved_vmid then
            local st_res, st_err = M._api.request(conn, "GET", base .. "/status", nil, nil, deadline, { expect_data_object = true })
            if st_err then return nil, st_err end
            if not st_res or not st_res.success then
                return nil, denied("Unable to verify task VMID against allowed_vmids before stopping task")
            end
            local sid = trim(tostring((st_res.data :: { [string]: any }).id or ""))
            if sid:match("^[1-9]%d*$") then
                local n = tonumber(sid)
                if n and n >= 100 then
                    resolved_vmid = math.floor(n)
                end
            end
        end
        if not resolved_vmid then
            return nil, denied("Connection has allowed_vmids configured; cannot stop node-wide or non-VM task")
        end
        local va_err = require_vmid_allowed(conn, resolved_vmid)
        if va_err then return nil, va_err end
    end

    local res, err = M._api.request(conn, "DELETE", base, nil, nil, deadline, { allow_null_data = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    return {
        success = true,
        node = node,
        upid = upid,
        stopped = true,
    }, nil
end

local function extract_ha_sid_vmid(sid: any): integer?
    if type(sid) ~= "string" then return nil end
    local s = trim(sid):lower()
    local m = s:match("^vm:(%d+)$") or s:match("^ct:(%d+)$")
    local n = tonumber(m)
    if n and n >= 100 then return math.floor(n) end
    return nil
end

local function extract_replication_id_vmid(rep_id: any): integer?
    if type(rep_id) ~= "string" then return nil end
    local m = trim(rep_id):match("^(%d+)%-%d+$")
    local n = tonumber(m)
    if n and n >= 100 then return math.floor(n) end
    return nil
end

local function backup_job_allowed(conn: any, r: { [string]: any }): boolean
    if conn.has_node_allowlist then
        if type(r.node) ~= "string" or r.node == "" or not node_allowed(conn, r.node) then
            return false
        end
    end
    if conn.has_vmid_allowlist then
        if r.all == 1 or r.all == true then
            return false
        end
        if r.vmid == nil or trim(tostring(r.vmid)) == "" then
            return false
        end
        local raw_list = tostring(r.vmid)
        local count = 0
        for tok in raw_list:gmatch("[^,%s]+") do
            local n = tonumber(tok)
            if not n or n ~= math.floor(n) or not vmid_allowed(conn, math.floor(n)) then
                return false
            end
            count = count + 1
        end
        if count == 0 then return false end
    end
    return true
end

local function replication_job_allowed(conn: any, r: { [string]: any }, path_node_validated: boolean): boolean
    if conn.has_node_allowlist then
        local has_any_node = false
        if r.source ~= nil then
            has_any_node = true
            if type(r.source) ~= "string" or r.source == "" or not node_allowed(conn, r.source) then
                return false
            end
        end
        if r.target ~= nil then
            has_any_node = true
            if type(r.target) ~= "string" or r.target == "" or not node_allowed(conn, r.target) then
                return false
            end
        end
        if not path_node_validated and not has_any_node then
            return false
        end
    end
    if conn.has_vmid_allowlist then
        local g_num = tonumber(r.guest)
        local g_vid: integer? = nil
        if g_num and g_num == math.floor(g_num) and g_num >= 100 then
            g_vid = math.floor(g_num)
        end
        local id_vid = extract_replication_id_vmid(r.id)
        if not g_vid and not id_vid then
            return false
        end
        if g_vid and id_vid and g_vid ~= id_vid then
            return false
        end
        if g_vid and not vmid_allowed(conn, g_vid) then
            return false
        end
        if id_vid and not vmid_allowed(conn, id_vid) then
            return false
        end
    end
    return true
end

local function filter_pool_members(conn: any, members: any): any
    if type(members) ~= "table" then return members end
    local out: { any } = {}
    for _, item in ipairs(members :: { any }) do
        if type(item) == "table" then
            local r = item :: { [string]: any }
            local ok = true
            if r.node ~= nil then
                ok = node_allowed(conn, r.node)
            elseif conn.has_node_allowlist and (r.type == "qemu" or r.type == "lxc" or r.type == "storage") then
                ok = false
            end
            if ok and conn.has_vmid_allowlist then
                local vid = tonumber(r.vmid)
                if vid ~= nil then
                    ok = vmid_allowed(conn, vid)
                elseif r.type == "qemu" or r.type == "lxc" then
                    ok = false
                end
            end
            if ok then out[#out + 1] = item end
        end
    end
    return out
end

local function filter_dynamic_list(conn: any, path: string, data: any): any
    if type(data) ~= "table" then return data end
    if not conn.has_node_allowlist and not conn.has_vmid_allowlist then return data end

    local low = path:lower()
    if low == "/nodes" then
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" and node_allowed(conn, (item :: { [string]: any }).node) then
                out[#out + 1] = item
            end
        end
        return out
    elseif low == "/cluster/resources" or low == "/cluster/status" then
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" then
                local r = item :: { [string]: any }
                local ok = true
                if r.node ~= nil then
                    ok = node_allowed(conn, r.node)
                elseif r.type == "node" then
                    ok = node_allowed(conn, r.name)
                elseif conn.has_node_allowlist and (r.type == "qemu" or r.type == "lxc" or r.type == "storage") then
                    ok = false
                end
                if ok and conn.has_vmid_allowlist then
                    if r.vmid ~= nil then
                        ok = vmid_allowed(conn, r.vmid)
                    elseif r.type == "qemu" or r.type == "lxc" then
                        ok = false
                    end
                end
                if ok then out[#out + 1] = item end
            end
        end
        return out
    elseif low == "/cluster/backup" then
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" and backup_job_allowed(conn, item :: { [string]: any }) then
                out[#out + 1] = item
            end
        end
        return out
    elseif low == "/cluster/replication" then
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" and replication_job_allowed(conn, item :: { [string]: any }, false) then
                out[#out + 1] = item
            end
        end
        return out
    elseif low:match("^/nodes/[^/]+/replication$") then
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" and replication_job_allowed(conn, item :: { [string]: any }, true) then
                out[#out + 1] = item
            end
        end
        return out
    elseif low == "/cluster/tasks" then
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" then
                local r = item :: { [string]: any }
                local ok = node_allowed(conn, r.node)
                if ok and conn.has_vmid_allowlist then
                    ok = task_row_vmids_allowed(conn, r)
                end
                if ok then out[#out + 1] = item end
            end
        end
        return out
    elseif low == "/cluster/ha/resources" or low == "/cluster/ha/status/current" then
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" then
                local r = item :: { [string]: any }
                local ok = true
                if conn.has_node_allowlist then
                    ok = (type(r.node) == "string" and r.node ~= "" and node_allowed(conn, r.node))
                end
                if ok and conn.has_vmid_allowlist then
                    local vid = extract_ha_sid_vmid(r.sid)
                    if vid ~= nil then
                        ok = vmid_allowed(conn, vid)
                    elseif r.type == "service" or r.sid ~= nil then
                        ok = false
                    end
                end
                if ok then out[#out + 1] = item end
            end
        end
        return out
    elseif low == "/cluster/backup-info/not-backed-up" then
        if not conn.has_vmid_allowlist then return data end
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" then
                local vid = tonumber((item :: { [string]: any }).vmid)
                if vid ~= nil and vmid_allowed(conn, vid) then
                    out[#out + 1] = item
                end
            end
        end
        return out
    elseif low == "/pools" then
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" then
                local copy: { [string]: any } = {}
                for k, v in pairs(item :: { [string]: any }) do copy[k] = v end
                if type(copy.members) == "table" then
                    copy.members = filter_pool_members(conn, copy.members)
                end
                out[#out + 1] = copy
            end
        end
        return out
    elseif low:match("^/pools/[^/]+$") then
        local copy: { [string]: any } = {}
        for k, v in pairs(data :: { [string]: any }) do copy[k] = v end
        if type(copy.members) == "table" then
            copy.members = filter_pool_members(conn, copy.members)
        end
        return copy
    elseif low:match("^/nodes/[^/]+/qemu$") or low:match("^/nodes/[^/]+/lxc$") then
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" and vmid_allowed(conn, (item :: { [string]: any }).vmid) then
                out[#out + 1] = item
            end
        end
        return out
    elseif low:match("^/nodes/[^/]+/tasks$") then
        if not conn.has_vmid_allowlist then return data end
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" and task_row_vmids_allowed(conn, item :: { [string]: any }) then
                out[#out + 1] = item
            end
        end
        return out
    elseif low:match("^/nodes/[^/]+/storage/[^/]+/content$") then
        if not conn.has_vmid_allowlist then return data end
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" and volume_row_allowed(conn, item :: { [string]: any }, false) then
                out[#out + 1] = item
            end
        end
        return out
    elseif low:match("^/nodes/[^/]+/storage/[^/]+/prunebackups$") then
        if not conn.has_vmid_allowlist then return data end
        local out: { any } = {}
        for _, item in ipairs(data :: { any }) do
            if type(item) == "table" and volume_row_allowed(conn, item :: { [string]: any }, true) then
                out[#out + 1] = item
            end
        end
        return out
    end
    return data
end

local function verify_upid_vmid_allowed(conn: any, node: string, upid: string, upid_id: string?, deadline: string?): error?
    if not conn.has_vmid_allowlist then return nil end
    local tid_str = trim(upid_id)
    local resolved_vmid: integer? = nil
    if tid_str:match("^[1-9]%d*$") then
        local n = tonumber(tid_str)
        if n and n >= 100 then
            resolved_vmid = math.floor(n)
        end
    end
    if not resolved_vmid then
        local base = "/nodes/" .. url_guard.encode_component(node) .. "/tasks/" .. url_guard.encode_component(upid)
        local st_res, st_err = M._api.request(conn, "GET", base .. "/status", nil, nil, deadline, { expect_data_object = true })
        if st_err then return st_err end
        if not st_res or not st_res.success then
            return denied("Unable to verify task VMID against allowed_vmids")
        end
        local sid = trim(tostring((st_res.data :: { [string]: any }).id or ""))
        if sid:match("^[1-9]%d*$") then
            local n = tonumber(sid)
            if n and n >= 100 then
                resolved_vmid = math.floor(n)
            end
        end
    end
    if not resolved_vmid then
        return denied("Connection has allowed_vmids configured; cannot access node-wide or non-VM task")
    end
    return require_vmid_allowed(conn, resolved_vmid)
end

function M.api_read(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, false)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local parsed, p_err = url_guard.validate_api_path(a.path, false)
    if not parsed then return nil, p_err end
    local target = parsed :: { path: string, node: string?, guest_type: string?, vmid: integer?, subresource: string?, is_guest_create: boolean?, upid: string?, upid_id: string?, storage_volume: string?, volume_vmids: { integer }? }

    if target.node then
        local na_err = require_node_allowed(conn, target.node)
        if na_err then return nil, na_err end
    end
    if target.vmid then
        local va_err = require_vmid_allowed(conn, target.vmid)
        if va_err then return nil, va_err end
    end
    if target.upid and target.node then
        local upid_err = verify_upid_vmid_allowed(conn, target.node, target.upid, target.upid_id, deadline)
        if upid_err then return nil, upid_err end
    end
    if target.storage_volume and conn.has_vmid_allowlist then
        local vlist = target.volume_vmids or {}
        if #vlist == 0 then
            return nil, denied("Connection has allowed_vmids configured; cannot access non-VM or unattributed storage volume directly")
        end
        for _, vid in ipairs(vlist) do
            local vva_err = require_vmid_allowed(conn, vid)
            if vva_err then return nil, vva_err end
        end
    end

    local low_path = target.path:lower()
    -- Up-front allowlist checks on single-resource HA and replication paths before issuing upstream HTTP requests.
    local ha_sid = low_path:match("^/cluster/ha/resources/([^/]+)$")
    if ha_sid and conn.has_vmid_allowlist then
        local sid_vid = extract_ha_sid_vmid(ha_sid)
        if not sid_vid then
            return nil, denied("Connection has allowed_vmids configured; HA resource SID is not an allowed VM/CT")
        end
        local ha_va = require_vmid_allowed(conn, sid_vid)
        if ha_va then return nil, ha_va end
    end
    local rep_id = low_path:match("^/cluster/replication/([^/]+)$")
        or low_path:match("^/nodes/[^/]+/replication/([^/]+)")
    if rep_id and conn.has_vmid_allowlist then
        local rep_vid = extract_replication_id_vmid(rep_id)
        if not rep_vid then
            return nil, denied("Connection has allowed_vmids configured; replication job ID must target an allowed VMID")
        end
        local rep_va = require_vmid_allowed(conn, rep_vid)
        if rep_va then return nil, rep_va end
    end
    if low_path:match("^/cluster/backup/[^/]+/.+") and (conn.has_node_allowlist or conn.has_vmid_allowlist) then
        return nil, denied("Backup job subresources cannot be queried directly when allowed_nodes or allowed_vmids is configured")
    end
    if low_path == "/cluster/ha/status/manager_status" and (conn.has_node_allowlist or conn.has_vmid_allowlist) then
        return nil, denied("Reading /cluster/ha/status/manager_status is blocked when allowed_nodes or allowed_vmids is configured")
    end
    if low_path == "/cluster/backup-info/not-backed-up" and conn.has_node_allowlist then
        return nil, denied("Reading /cluster/backup-info/not-backed-up is blocked when allowed_nodes is configured (Proxmox omits node attribution)")
    end
    if low_path:match("^/nodes/[^/]+/replication/[^/]+/.+")
        and not low_path:match("^/nodes/[^/]+/replication/[^/]+/status$")
        and conn.has_node_allowlist then
        return nil, denied("Reading replication subresources beyond /status is blocked when allowed_nodes is configured")
    end

    -- Real Proxmox GET /nodes/{node}/replication/{id} (subdir index) and .../status
    -- omit source/target (and subdir index omits guest/id); pre-flight GET /cluster/replication/{id}
    -- whenever allowed_nodes or allowed_vmids is configured.
    local node_rep_id = low_path:match("^/nodes/[^/]+/replication/([^/]+)/status$")
        or low_path:match("^/nodes/[^/]+/replication/([^/]+)$")
    if node_rep_id and (conn.has_node_allowlist or conn.has_vmid_allowlist) then
        local orig_rep_id = target.path:match("^/[^/]+/[^/]+/[^/]+/([^/]+)")
        local cj_res, cj_err = M._api.request(
            conn,
            "GET",
            "/cluster/replication/" .. url_guard.encode_component(orig_rep_id or node_rep_id),
            nil,
            nil,
            deadline,
            { expect_data_object = true }
        )
        if cj_err then return nil, cj_err end
        if not cj_res or not cj_res.success or type(cj_res.data) ~= "table"
            or not replication_job_allowed(conn, cj_res.data :: { [string]: any }, false) then
            return nil, denied("Replication job is outside configured allowed_nodes or allowed_vmids")
        end
    end

    local query, q_err = sanitize_query_map(a.query)
    if q_err then return nil, q_err end

    -- Also enforce allowed_vmids if caller supplies vmid in query parameters.
    if query and query.vmid ~= nil then
        local qv, qve = url_guard.validate_vmid(query.vmid, "query.vmid")
        if not qv then return nil, qve end
        local qva = require_vmid_allowed(conn, qv :: integer)
        if qva then return nil, qva end
    end

    local res, err = M._api.request(conn, "GET", target.path, query, nil, deadline, { allow_null_data = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    -- Post-fetch allowlist checks on single-object endpoints where scope fields live in the response body.
    if conn.has_node_allowlist or conn.has_vmid_allowlist then
        if low_path:match("^/cluster/backup/[^/]+$") then
            if type(res.data) ~= "table" or not backup_job_allowed(conn, res.data :: { [string]: any }) then
                return nil, denied("Backup job is outside configured allowed_nodes or allowed_vmids")
            end
        elseif ha_sid then
            if type(res.data) ~= "table" then
                return nil, denied("HA resource response outside allowed scope")
            end
            local hr = res.data :: { [string]: any }
            if conn.has_node_allowlist then
                if type(hr.node) ~= "string" or hr.node == "" or not node_allowed(conn, hr.node) then
                    return nil, denied("HA resource node is missing or outside allowed_nodes")
                end
            end
            if conn.has_vmid_allowlist then
                local rvid = extract_ha_sid_vmid(hr.sid)
                if not rvid or not vmid_allowed(conn, rvid) then
                    return nil, denied("HA resource SID is outside allowed_vmids")
                end
            end
        elseif low_path:match("^/cluster/replication/[^/]+$") then
            if type(res.data) ~= "table" or not replication_job_allowed(conn, res.data :: { [string]: any }, false) then
                return nil, denied("Replication job is outside configured allowed_nodes or allowed_vmids")
            end
        elseif low_path:match("^/nodes/[^/]+/replication/[^/]+/status$") then
            if type(res.data) ~= "table" or not replication_job_allowed(conn, res.data :: { [string]: any }, true) then
                return nil, denied("Replication job is outside configured allowed_nodes or allowed_vmids")
            end
        end
    end

    local filtered = filter_dynamic_list(conn, target.path, res.data)
    local redacted = url_guard.redact_table(filtered, conn_secrets(conn))
    return {
        success = true,
        method = "GET",
        path = target.path,
        data = redacted,
    }, nil
end

local function is_truthy_unprivileged(val: any): boolean
    if val == true or val == 1 then return true end
    if type(val) == "string" then
        local s = trim(val):lower()
        return s == "1" or s == "true" or s == "yes"
    end
    return false
end

function M.api_mutate(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, c_err = load_connection(connection_id, true)
    if not conn then return nil, c_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("proxmox_api_mutate requires confirm=true")
    end

    local method = trim(a.method):upper()
    if not VALID_MUTATE_METHODS[method] then
        return nil, invalid("method must be POST, PUT, or DELETE")
    end

    local parsed, p_err = url_guard.validate_api_path(a.path, true, method)
    if not parsed then return nil, p_err end
    local target = parsed :: { path: string, node: string?, guest_type: string?, vmid: integer?, subresource: string?, is_guest_create: boolean?, upid: string?, upid_id: string?, storage_volume: string?, volume_vmids: { integer }? }

    local query, q_err = sanitize_query_map(a.query)
    if q_err then return nil, q_err end

    local body: { [string]: any }? = nil
    if a.body ~= nil then
        if type(a.body) ~= "table" then
            return nil, invalid("body must be a JSON object")
        end
        body = a.body :: { [string]: any }
    end

    local is_guest_create = method == "POST" and target.is_guest_create == true
    local is_guest_config = target.guest_type ~= nil and target.subresource == "config"

    -- Strict scope enforcement: when node or VMID allowlists are configured,
    -- dynamic mutations MUST explicitly target an allowed node (and allowed VMID).
    if conn.has_node_allowlist then
        if not target.node then
            return nil, denied("Connection has allowed_nodes configured; proxmox_api_mutate must target an allowed /nodes/{node}/... path")
        end
        local na_err = require_node_allowed(conn, target.node)
        if na_err then return nil, na_err end
    end
    if conn.has_vmid_allowlist then
        if target.vmid then
            local va_err = require_vmid_allowed(conn, target.vmid)
            if va_err then return nil, va_err end
        elseif is_guest_create then
            local raw_create_vmid = (body and body.vmid ~= nil) and body.vmid or (query and query.vmid)
            if raw_create_vmid == nil then
                return nil, denied("Connection has allowed_vmids configured; guest creation must specify an allowed vmid")
            end
            local cv, cve = url_guard.validate_vmid(raw_create_vmid, "vmid")
            if not cv then return nil, cve end
            local cva = require_vmid_allowed(conn, cv :: integer)
            if cva then return nil, cva end
        elseif target.upid and target.node then
            local upid_err = verify_upid_vmid_allowed(conn, target.node, target.upid, target.upid_id, deadline)
            if upid_err then return nil, upid_err end
        elseif target.storage_volume then
            local vlist = target.volume_vmids or {}
            if #vlist == 0 then
                return nil, denied("Connection has allowed_vmids configured; cannot mutate non-VM or unattributed storage volume")
            end
            for _, vid in ipairs(vlist) do
                local vva_err = require_vmid_allowed(conn, vid)
                if vva_err then return nil, vva_err end
            end
        else
            return nil, denied("Connection has allowed_vmids configured; proxmox_api_mutate must target an allowed guest path /nodes/{node}/{qemu|lxc}/{vmid}/...")
        end
    end

    -- Proxmox merges query and body parameters on mutations; enforce host-escape
    -- guest config & disk/volume guards on BOTH query and body for /config AND guest creation.
    if is_guest_config or is_guest_create then
        local q_cfg_err = url_guard.validate_guest_config_body(query)
        if q_cfg_err then return nil, q_cfg_err end
        local b_cfg_err = url_guard.validate_guest_config_body(body)
        if b_cfg_err then return nil, b_cfg_err end

        local vmid_checker: ((integer) -> boolean)? = nil
        if conn.has_vmid_allowlist then
            vmid_checker = function(vid: integer): boolean
                return vmid_allowed(conn, vid)
            end
        end
        local q_disk_err = url_guard.validate_guest_disk_params(query, vmid_checker)
        if q_disk_err then return nil, q_disk_err end
        local b_disk_err = url_guard.validate_guest_disk_params(body, vmid_checker)
        if b_disk_err then return nil, b_disk_err end
    end

    -- Enforce traversal-proof & multi-VMID checks on backup restore archives/ostemplates
    -- during guest creation (prevents restoring a disallowed or unattributed backup into an allowed VMID).
    if is_guest_create then
        local function is_truthy_restore(val: any): boolean
            if val == nil or val == false or val == 0 then return false end
            if type(val) == "string" then
                local s = trim(val):lower()
                if s == "" or s == "0" or s == "false" or s == "no" or s == "off" then return false end
            end
            return true
        end
        local is_restore = is_truthy_restore(query and query.restore) or is_truthy_restore(body and body.restore)

        local function check_restore_refs(src_tbl: any): error?
            if type(src_tbl) ~= "table" then return nil end
            local st = src_tbl :: { [string]: any }
            for _, field_name in ipairs({ "archive", "ostemplate" }) do
                local raw_ref = st[field_name]
                if raw_ref ~= nil then
                    if type(raw_ref) ~= "string" then
                        return invalid(field_name .. " must be a string")
                    end
                    if trim(raw_ref):sub(1, 1) == "/" or raw_ref:find("..", 1, true) or raw_ref:find("\\", 1, true)
                        or raw_ref:find("%", 1, true) or raw_ref:find("[%c]") then
                        return denied(field_name .. " contains disallowed host path, path traversal, or control characters")
                    end
                    if conn.has_vmid_allowlist then
                        local embedded_vmids = url_guard.extract_volume_vmids(raw_ref)
                        if #embedded_vmids == 0 and (field_name == "archive" or (field_name == "ostemplate" and is_restore)) then
                            return denied("Connection has allowed_vmids configured; cannot restore from unattributed " .. field_name .. " without an allowed VMID")
                        end
                        for _, embedded_vmid in ipairs(embedded_vmids) do
                            local ea_err = require_vmid_allowed(conn, embedded_vmid)
                            if ea_err then return ea_err end
                        end
                    end
                end
            end
            return nil
        end
        local q_ref_err = check_restore_refs(query)
        if q_ref_err then return nil, q_ref_err end
        local b_ref_err = check_restore_refs(body)
        if b_ref_err then return nil, b_ref_err end
    end

    -- Fail-closed unprivileged check across BOTH query and body on LXC creation:
    -- every supplied unprivileged field must be truthy, and at least one must be supplied.
    if is_guest_create and target.guest_type == "lxc" then
        local has_q = query ~= nil and query.unprivileged ~= nil
        local has_b = body ~= nil and body.unprivileged ~= nil
        if (has_q and not is_truthy_unprivileged((query :: { [string]: any }).unprivileged))
            or (has_b and not is_truthy_unprivileged((body :: { [string]: any }).unprivileged))
            or (not has_q and not has_b) then
            return nil, denied("Creating privileged LXC containers is blocked by safety policy (set unprivileged=1)")
        end
    end

    -- Validate query target/vmid/newid/target-vmid/target-node/target_node parameters against allowlists.
    if query then
        if query.target ~= nil then
            if target.storage_volume then
                local qts, qtse = url_guard.validate_storage_id(query.target)
                if not qts then return nil, qtse end
            else
                local qtn, qtne = url_guard.validate_node_name(query.target, "query.target")
                if not qtn then return nil, qtne end
                local qtna = require_node_allowed(conn, qtn :: string)
                if qtna then return nil, qtna end
            end
        end
        if query.vmid ~= nil then
            local qv, qve = url_guard.validate_vmid(query.vmid, "query.vmid")
            if not qv then return nil, qve end
            local qva = require_vmid_allowed(conn, qv :: integer)
            if qva then return nil, qva end
        end
        if query.newid ~= nil then
            local qn, qne = url_guard.validate_vmid(query.newid, "query.newid")
            if not qn then return nil, qne end
            local qna = require_vmid_allowed(conn, qn :: integer)
            if qna then return nil, qna end
        end
        if query["target-vmid"] ~= nil then
            local qtv, qtve = url_guard.validate_vmid(query["target-vmid"], "query.target-vmid")
            if not qtv then return nil, qtve end
            local qtva = require_vmid_allowed(conn, qtv :: integer)
            if qtva then return nil, qtva end
        end
        for _, node_field in ipairs({ "target-node", "target_node" }) do
            if query[node_field] ~= nil then
                local qtn2, qtn2e = url_guard.validate_node_name(query[node_field], "query." .. node_field)
                if not qtn2 then return nil, qtn2e end
                local qtn2a = require_node_allowed(conn, qtn2 :: string)
                if qtn2a then return nil, qtn2a end
            end
        end
    end

    if body then
        -- Check target storage/node, vmid, newid, target-vmid, and target-node/target_node fields in body against allowlists.
        if body.target ~= nil then
            if target.storage_volume then
                local bts, btse = url_guard.validate_storage_id(body.target)
                if not bts then return nil, btse end
            else
                local tn, tne = url_guard.validate_node_name(body.target, "body.target")
                if not tn then return nil, tne end
                local tna = require_node_allowed(conn, tn :: string)
                if tna then return nil, tna end
            end
        end
        for _, node_field in ipairs({ "target-node", "target_node" }) do
            if body[node_field] ~= nil then
                local tn2, tn2e = url_guard.validate_node_name(body[node_field], "body." .. node_field)
                if not tn2 then return nil, tn2e end
                local tn2a = require_node_allowed(conn, tn2 :: string)
                if tn2a then return nil, tn2a end
            end
        end
        if body.vmid ~= nil then
            local bv, bve = url_guard.validate_vmid(body.vmid, "body.vmid")
            if not bv then return nil, bve end
            local bva = require_vmid_allowed(conn, bv :: integer)
            if bva then return nil, bva end
        end
        if body.newid ~= nil then
            local bn, bne = url_guard.validate_vmid(body.newid, "body.newid")
            if not bn then return nil, bne end
            local bna = require_vmid_allowed(conn, bn :: integer)
            if bna then return nil, bna end
        end
        if body["target-vmid"] ~= nil then
            local btv, btve = url_guard.validate_vmid(body["target-vmid"], "body.target-vmid")
            if not btv then return nil, btve end
            local btva = require_vmid_allowed(conn, btv :: integer)
            if btva then return nil, btva end
        end
    end

    local res, err = M._api.request(conn, method, target.path, query, body, deadline, { allow_null_data = true })
    if err then return nil, err end
    if not res or not res.success then return res, nil end

    return {
        success = true,
        method = method,
        path = target.path,
        data = url_guard.redact_table(res.data, conn_secrets(conn)),
    }, nil
end

return M

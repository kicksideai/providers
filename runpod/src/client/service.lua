-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped RunPod service enforcing caller actor, component READ/WRITE
-- ACLs, strict NOT_FOUND hiding, server-side read_only mode refusal, and
-- max_hourly_usd safety guardrails before pod creation.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api

local DEFAULT_CLOUD_TYPE = "SECURE"
local DEFAULT_MAX_HOURLY_USD = 0.65
local DEFAULT_TIMEOUT_SECONDS = 30

local function clamp_number(v: any, default_val: number, min_val: number, max_val: number): number
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return n
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "RunPod requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "RunPod connection_id is required" })
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err or type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "RunPod connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local api_key = type(cfg.api_key) == "string" and cfg.api_key or ""
    if api_key == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "RunPod connection is missing an API key" })
    end
    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Connection is configured in read-only mode" })
    end
    local cloud_type = cfg.default_cloud_type == "COMMUNITY" and "COMMUNITY" or DEFAULT_CLOUD_TYPE
    local dc, dc_err = url_guard.validate_datacenter_id(cfg.default_datacenter_id)
    if dc_err then return nil, dc_err end

    local max_hourly: number? = nil
    if cfg.max_hourly_usd ~= nil and cfg.max_hourly_usd ~= "" then
        local parsed = tonumber(cfg.max_hourly_usd)
        if parsed and parsed == parsed and parsed > 0 then
            max_hourly = parsed
        end
    else
        max_hourly = DEFAULT_MAX_HOURLY_USD
    end

    return {
        connection_id = connection_id,
        api_key = api_key,
        access_mode = access_mode,
        default_cloud_type = cloud_type,
        default_datacenter_id = dc,
        max_hourly_usd = max_hourly,
        timeout_seconds = clamp_number(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

local function extract_rows(data: any, key: string): { any }
    if type(data) ~= "table" then return {} end
    local dt = data :: { [string]: any }
    if type(dt[key]) == "table" then
        return dt[key] :: { any }
    end
    if type(dt.items) == "table" then
        return dt.items :: { any }
    end
    if #data > 0 then
        return data :: { any }
    end
    return {}
end

local function extract_next_cursor(data: any): string?
    if type(data) ~= "table" then return nil end
    local dt = data :: { [string]: any }
    local pag = type(dt.pagination) == "table" and (dt.pagination :: { [string]: any }) or nil
    if pag and pag.hasNextPage == true and type(pag.nextCursor) == "string" and pag.nextCursor ~= "" then
        return pag.nextCursor
    end
    if type(dt.nextCursor) == "string" and dt.nextCursor ~= "" then
        return dt.nextCursor
    end
    return nil
end

local function normalize_pod(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local gpu = type(rt.gpu) == "table" and (rt.gpu :: { [string]: any }) or nil
    local runtime = type(rt.runtime) == "table" and (rt.runtime :: { [string]: any }) or nil
    local machine = type(rt.machine) == "table" and (rt.machine :: { [string]: any }) or nil
    local status = rt.desiredStatus or rt.status
    local gpu_type = (gpu and (gpu.id or gpu.displayName)) or rt.gpuTypeId or (machine and machine.gpuDisplayName)
    local gpu_count = (gpu and gpu.count) or rt.gpuCount
    local cost_per_hr = rt.costPerHr or rt.cost_per_hr
    local uptime_seconds = (runtime and runtime.uptimeInSeconds) or rt.uptimeSeconds
    local datacenter = rt.dataCenterId or (machine and machine.dataCenterId) or rt.datacenterId
    return {
        id = tostring(rt.id or ""),
        name = tostring(rt.name or rt.id or ""),
        status = type(status) == "string" and status or nil,
        gpu_type = type(gpu_type) == "string" and gpu_type or nil,
        gpu_count = tonumber(gpu_count),
        cost_per_hr = tonumber(cost_per_hr),
        uptime_seconds = tonumber(uptime_seconds),
        datacenter = type(datacenter) == "string" and datacenter or nil,
        image = type(rt.image or rt.imageName) == "string" and (rt.image or rt.imageName) or nil,
    }
end

local function normalize_pod_detail(row: any): { [string]: any }
    local base = normalize_pod(row)
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local runtime = type(rt.runtime) == "table" and (rt.runtime :: { [string]: any }) or nil
    base.ports = rt.ports or (runtime and runtime.ports) or nil
    base.runtime = runtime
    base.volumes = rt.volumeMounts or rt.volumes or nil
    base.network_volume_id = rt.networkVolumeId or nil
    base.container_disk_gb = tonumber(rt.containerDiskInGb or rt.disk)
    base.volume_gb = tonumber(rt.volumeInGb)
    base.cloud_type = type(rt.cloudType) == "string" and rt.cloudType or nil
    return base
end

local function normalize_gpu(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local lowest = type(rt.lowestPrice) == "table" and (rt.lowestPrice :: { [string]: any }) or nil
    return {
        id = tostring(rt.id or ""),
        display_name = tostring(rt.displayName or rt.id or ""),
        memory_gb = tonumber(rt.memoryInGb or rt.memoryGb),
        secure_price = tonumber(rt.securePrice),
        community_price = tonumber(rt.communityPrice),
        lowest_uninterruptible_price = lowest and tonumber(lowest.uninterruptablePrice or lowest.uninterruptiblePrice) or nil,
        minimum_bid_price = lowest and tonumber(lowest.minimumBidPrice) or nil,
        available = rt.available,
        stock_status = type(rt.stockStatus) == "string" and rt.stockStatus or nil,
    }
end

local function normalize_endpoint(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local workers = type(rt.workers) == "table" and (rt.workers :: { [string]: any }) or nil
    return {
        id = tostring(rt.id or ""),
        name = tostring(rt.name or rt.id or ""),
        template_id = type(rt.templateId) == "string" and rt.templateId or nil,
        type = type(rt.type) == "string" and rt.type or nil,
        workers_min = tonumber((workers and workers.min) or rt.workersMin),
        workers_max = tonumber((workers and workers.max) or rt.workersMax),
        workers_active = tonumber((workers and workers.active) or rt.workersActive or rt.workersRunning),
    }
end

local function normalize_template(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(rt.id or ""),
        name = tostring(rt.name or rt.id or ""),
        image = type(rt.imageName or rt.image) == "string" and (rt.imageName or rt.image) or nil,
        container_disk_gb = tonumber(rt.containerDiskInGb or rt.disk),
        volume_gb = tonumber(rt.volumeInGb),
    }
end

local function normalize_volume(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(rt.id or ""),
        name = tostring(rt.name or rt.id or ""),
        size_gb = tonumber(rt.size or rt.sizeGb),
        datacenter_id = type(rt.dataCenterId or rt.datacenterId) == "string" and (rt.dataCenterId or rt.datacenterId) or nil,
        storage_tier = type(rt.storageTier) == "string" and rt.storageTier or nil,
    }
end

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.list_pods(conn, nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local pods = extract_rows(res.data, "pods")
    return {
        success = true,
        access_mode = conn.access_mode,
        default_cloud_type = conn.default_cloud_type,
        default_datacenter_id = conn.default_datacenter_id,
        max_hourly_usd = conn.max_hourly_usd,
        pod_count = #pods,
    }, nil
end

function M.list_pods(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local res, r_err = M._api.list_pods(conn, type(a.cursor) == "string" and a.cursor or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local out: { any } = {}
    for _, row in ipairs(extract_rows(res.data, "pods")) do
        if type(row) == "table" then out[#out + 1] = normalize_pod(row) end
    end
    return { success = true, pods = out, next_cursor = extract_next_cursor(res.data) }, nil
end

function M.get_pod(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local pod_id, id_err = url_guard.validate_id(a.pod_id, "pod_id")
    if not pod_id then return nil, id_err end
    local res, r_err = M._api.get_pod(conn, pod_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and ((res.data :: { [string]: any }).pod or res.data) or {}
    return { success = true, pod = normalize_pod_detail(raw) }, nil
end

function M.list_gpu_types(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local count = tonumber(a.count)
    local res, r_err = M._api.list_gpu_types(conn, count, a.include_availability ~= false, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local out: { any } = {}
    for _, row in ipairs(extract_rows(res.data, "gpuTypes")) do
        if type(row) == "table" then out[#out + 1] = normalize_gpu(row) end
    end
    return { success = true, gpu_types = out, source = res.source or "rest_v2" }, nil
end

function M.list_endpoints(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local res, r_err = M._api.list_endpoints(conn, type(a.cursor) == "string" and a.cursor or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local out: { any } = {}
    for _, row in ipairs(extract_rows(res.data, "endpoints")) do
        if type(row) == "table" then out[#out + 1] = normalize_endpoint(row) end
    end
    return { success = true, endpoints = out, next_cursor = extract_next_cursor(res.data) }, nil
end

function M.list_templates(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local res, r_err = M._api.list_templates(conn, type(a.cursor) == "string" and a.cursor or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local out: { any } = {}
    for _, row in ipairs(extract_rows(res.data, "templates")) do
        if type(row) == "table" then out[#out + 1] = normalize_template(row) end
    end
    return { success = true, templates = out, next_cursor = extract_next_cursor(res.data) }, nil
end

function M.list_network_volumes(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local res, r_err = M._api.list_network_volumes(conn, type(a.cursor) == "string" and a.cursor or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local out: { any } = {}
    for _, row in ipairs(extract_rows(res.data, "networkVolumes")) do
        if type(row) == "table" then out[#out + 1] = normalize_volume(row) end
    end
    return { success = true, network_volumes = out, next_cursor = extract_next_cursor(res.data) }, nil
end

function M.discover_resources(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local resources: { any } = {}

    local pods_res, p_err = M.list_pods(connection_id, {}, deadline)
    if not pods_res then return nil, p_err end
    if not pods_res.success then return pods_res, nil end
    for _, p in ipairs(pods_res.pods or {}) do
        resources[#resources + 1] = {
            type = "runpod_pod",
            id = p.id,
            name = p.name,
            selectable = true,
            status = p.status,
            gpu_type = p.gpu_type,
        }
    end

    local ep_res = M.list_endpoints(connection_id, {}, deadline)
    if ep_res and ep_res.success then
        for _, ep in ipairs(ep_res.endpoints or {}) do
            resources[#resources + 1] = {
                type = "runpod_endpoint",
                id = ep.id,
                name = ep.name,
                selectable = true,
            }
        end
    end

    local tpl_res = M.list_templates(connection_id, {}, deadline)
    if tpl_res and tpl_res.success then
        for _, tpl in ipairs(tpl_res.templates or {}) do
            resources[#resources + 1] = {
                type = "runpod_template",
                id = tpl.id,
                name = tpl.name,
                selectable = true,
            }
        end
    end

    local vol_res = M.list_network_volumes(connection_id, {}, deadline)
    if vol_res and vol_res.success then
        for _, vol in ipairs(vol_res.network_volumes or {}) do
            resources[#resources + 1] = {
                type = "runpod_network_volume",
                id = vol.id,
                name = vol.name,
                selectable = true,
                datacenter_id = vol.datacenter_id,
            }
        end
    end

    return { success = true, resources = resources }, nil
end

local function check_hourly_cap(conn: any, gpu_type_id: string, gpu_count: number, cloud_type: string, supplied_rate: any, deadline: string?): error?
    local cap = conn.max_hourly_usd
    if type(cap) ~= "number" or cap <= 0 then return nil end

    local unit_rate: number? = tonumber(supplied_rate)
    if not unit_rate or unit_rate ~= unit_rate then
        -- Best-effort catalog lookup to enforce guardrail against published hourly rate.
        local cat = M._api.list_gpu_types(conn, gpu_count, false, deadline)
        if cat and cat.success then
            for _, row in ipairs(extract_rows(cat.data, "gpuTypes")) do
                if type(row) == "table" then
                    local g = normalize_gpu(row)
                    if g.id == gpu_type_id or g.display_name == gpu_type_id then
                        if cloud_type == "COMMUNITY" then
                            unit_rate = g.community_price or g.lowest_uninterruptible_price
                        else
                            unit_rate = g.secure_price or g.lowest_uninterruptible_price
                        end
                        break
                    end
                end
            end
        end
    end

    if type(unit_rate) == "number" and unit_rate > 0 then
        local estimated = unit_rate * gpu_count
        if estimated > cap then
            return errors.new({
                kind = errors.INVALID,
                message = string.format(
                    "Estimated hourly cost ($%.2f/hr for %dx %s on %s) exceeds connection max_hourly_usd guardrail ($%.2f/hr)",
                    estimated, gpu_count, gpu_type_id, cloud_type, cap
                ),
            })
        end
    end
    return nil
end

function M.create_pod(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local name = type(a.name) == "string" and (a.name:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    if name == "" or #name > 128 then
        return nil, errors.new({ kind = errors.INVALID, message = "Pod name is required (1-128 characters)" })
    end
    local image = type(a.image) == "string" and (a.image:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    if image == "" or #image > 512 or image:find("[%c%s]") then
        return nil, errors.new({ kind = errors.INVALID, message = "Container image is required" })
    end
    local gpu_type_id = type(a.gpu_type_id) == "string" and (a.gpu_type_id:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    if gpu_type_id == "" or #gpu_type_id > 128 then
        return nil, errors.new({ kind = errors.INVALID, message = "gpu_type_id is required" })
    end

    local gpu_count = math.floor(tonumber(a.gpu_count) or 1)
    if gpu_count < 1 or gpu_count > 16 then
        return nil, errors.new({ kind = errors.INVALID, message = "gpu_count must be between 1 and 16" })
    end
    local disk_gb = math.floor(tonumber(a.container_disk_gb) or 20)
    if disk_gb < 1 or disk_gb > 10000 then
        return nil, errors.new({ kind = errors.INVALID, message = "container_disk_gb must be between 1 and 10000" })
    end

    local cloud_type = conn.default_cloud_type
    if a.cloud_type == "SECURE" or a.cloud_type == "COMMUNITY" then
        cloud_type = a.cloud_type
    end

    local dc, dc_err = url_guard.validate_datacenter_id(a.datacenter_id ~= nil and a.datacenter_id or conn.default_datacenter_id)
    if dc_err then return nil, dc_err end

    local cap_err = check_hourly_cap(conn, gpu_type_id, gpu_count, cloud_type, a.hourly_rate_usd, deadline)
    if cap_err then return nil, cap_err end

    local payload: { [string]: any } = {
        name = name,
        image = image,
        cloudType = cloud_type,
        disk = disk_gb,
        gpu = {
            id = gpu_type_id,
            count = gpu_count,
        },
    }
    if dc then payload.dataCenterId = dc end
    if a.volume_gb ~= nil then
        local vol_gb = math.floor(tonumber(a.volume_gb) or 0)
        if vol_gb < 0 or vol_gb > 50000 then
            return nil, errors.new({ kind = errors.INVALID, message = "volume_gb must be between 0 and 50000" })
        end
        payload.volumeInGb = vol_gb
    end
    if type(a.network_volume_id) == "string" and a.network_volume_id ~= "" then
        local nv_id, nv_err = url_guard.validate_id(a.network_volume_id, "network_volume_id")
        if not nv_id then return nil, nv_err end
        payload.networkVolumeId = nv_id
    end
    if type(a.ports) == "table" and #a.ports > 0 then
        local ports: { string } = {}
        for _, p in ipairs(a.ports) do
            if type(p) ~= "string" or not p:match("^%d+/[a-z]+$") then
                return nil, errors.new({ kind = errors.INVALID, message = "Each port must match <port>/<proto> (e.g. 8888/http)" })
            end
            ports[#ports + 1] = p
        end
        payload.ports = ports
    end
    if type(a.env) == "table" then
        payload.env = a.env
    end

    local res, r_err = M._api.create_pod(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and ((res.data :: { [string]: any }).pod or res.data) or {}
    return { success = true, pod = normalize_pod_detail(raw) }, nil
end

function M.start_pod(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local pod_id, id_err = url_guard.validate_id(a.pod_id, "pod_id")
    if not pod_id then return nil, id_err end
    local res, r_err = M._api.start_pod(conn, pod_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and ((res.data :: { [string]: any }).pod or res.data) or { id = pod_id }
    return { success = true, pod_id = pod_id, pod = normalize_pod_detail(raw) }, nil
end

function M.stop_pod(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local pod_id, id_err = url_guard.validate_id(a.pod_id, "pod_id")
    if not pod_id then return nil, id_err end
    local res, r_err = M._api.stop_pod(conn, pod_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and ((res.data :: { [string]: any }).pod or res.data) or { id = pod_id }
    return {
        success = true,
        pod_id = pod_id,
        pod = normalize_pod_detail(raw),
        billing_note = "GPU billing stopped; volume disk fees continue until the pod is terminated.",
    }, nil
end

function M.terminate_pod(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local pod_id, id_err = url_guard.validate_id(a.pod_id, "pod_id")
    if not pod_id then return nil, id_err end
    local res, r_err = M._api.terminate_pod(conn, pod_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return {
        success = true,
        pod_id = pod_id,
        terminated = true,
    }, nil
end

return M

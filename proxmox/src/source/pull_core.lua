-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for proxmox_guests (complete
-- coverage inventory with reconcile.pull_keys) and proxmox_tasks (delta stream
-- with strict RFC3339 backfill_since and fixed-width UTC source_version).

local ctx = require("ctx")
local time = require("time")
local uuid = require("uuid")
local service = require("service")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_LIMIT = 100
local MAX_LIMIT = 500
local EMPTY_PAGE_RETRY_MS = 250
local MAX_OFFSET_CEILING = 10000
local TASK_OVERLAP_LOOKBACK_SECONDS = 300
-- 24-hour in-flight task duration ceiling: tasks running longer than 24 hours
-- before completing after the watermark are outside the incremental pushdown window.
local TASK_STARTTIME_STOP_MARGIN_SECONDS = 86400
local FIXED_RFC3339_UTC = "2006-01-02T15:04:05.000000000Z"

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function parse_rfc3339_strict(raw: any): string?
    local s = trim(raw)
    if s == "" then return "" end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed:utc():format(FIXED_RFC3339_UTC)
    end
    return nil
end

function M.normalize_iso(raw: any): string
    return parse_rfc3339_strict(raw) or ""
end

function M.epoch_to_fixed_utc(epoch_sec: any): string?
    local n = tonumber(epoch_sec)
    if not n or n ~= n or n < 0 then return nil end
    local sec = math.floor(n)
    local t = time.unix(sec, 0)
    if not t then return nil end
    return t:utc():format(FIXED_RFC3339_UTC)
end

local function parse_iso_unix(iso: string): integer?
    if iso == "" then return nil end
    local parsed, err = time.parse(time.RFC3339NANO, iso)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, iso)
    end
    if err or not parsed then return nil end
    return math.floor(parsed:unix())
end

local function subtract_seconds_iso(iso: string, seconds: integer): string
    if iso == "" then return "" end
    local parsed, err = time.parse(time.RFC3339NANO, iso)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, iso)
    end
    if err or not parsed then return iso end
    local shifted_sec = math.max(0, parsed:unix() - seconds)
    local shifted = time.unix(shifted_sec, 0)
    if not shifted then return iso end
    return shifted:utc():format(FIXED_RFC3339_UTC)
end

local function data_failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then err_obj.auth_expired = true end
    if retry_after_ms ~= nil then
        err_obj.retry_after_ms = math.max(0, math.floor(retry_after_ms))
    end
    return { success = false, error = err_obj }
end

local function failure_from_service_err(err: error): ({ [string]: any }?, error?)
    if errors.is(err, errors.PERMISSION_DENIED) then
        return data_failure("permission_denied", tostring(err), false, "flow"), nil
    elseif errors.is(err, errors.RATE_LIMITED) then
        local det = err:details()
        local retry_ms = type(det) == "table" and tonumber((det :: { [string]: any }).retry_after_ms) or nil
        return data_failure("rate_limited", tostring(err), true, "capacity", retry_ms), nil
    elseif errors.is(err, errors.NOT_FOUND) then
        return data_failure("not_found", tostring(err), false, "connection"), nil
    elseif errors.is(err, errors.INVALID) then
        return data_failure("invalid_config", tostring(err), false, "flow"), nil
    end
    return data_failure("provider_unavailable", tostring(err), true, "provider"), nil
end

local function failure_from_api(res: any, action: string): { [string]: any }
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    if r.error_kind == "invalid_response" then
        return data_failure("provider_error", msg, true, "provider")
    end
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "provider", tonumber(r.retry_after_ms))
    end
    if status == 401 then return data_failure("auth_expired", msg, false, "connection") end
    if status == 403 then return data_failure("permission_denied", msg, false, "flow") end
    if status == 404 then return data_failure("not_found", msg, false, "flow") end
    if status >= 500 or status == 0 then return data_failure("provider_unavailable", msg, true, "provider") end
    return data_failure("provider_error", msg, false, "provider")
end

-- Enforces strict ambient component_id binding precedence and rejects mismatched IDs.
local function resolve_connection_id(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): (string?, { [string]: any }?)
    local from_deps = trim(deps.component_id)
    local from_ctx = trim(M._ctx.get("component_id"))
    local from_req = trim(req.component_id)
    local from_cfg = trim(config.connection_id)

    local bound = from_deps ~= "" and from_deps or from_ctx
    if bound ~= "" then
        if (from_req ~= "" and from_req ~= bound) or (from_cfg ~= "" and from_cfg ~= bound) then
            return nil, data_failure("permission_denied", "connection_id does not match the bound component_id", false, "flow")
        end
        return bound, nil
    end
    if from_req ~= "" and from_cfg ~= "" and from_req ~= from_cfg then
        return nil, data_failure("permission_denied", "config.connection_id does not match request component_id", false, "flow")
    end
    local cid = from_req ~= "" and from_req or from_cfg
    if cid == "" then
        return nil, data_failure("invalid_config", "config.connection_id (or component_id context) is required", false, "flow")
    end
    return cid, nil
end

local function resolve_deadline(req: { [string]: any }): string?
    local from_ctx = trim(M._ctx.get("deadline"))
    if from_ctx ~= "" then return from_ctx end
    local from_req = trim(req.deadline)
    if from_req ~= "" then return from_req end
    return nil
end

local function clamp_limit(raw: any): integer
    local n = tonumber(raw) or DEFAULT_LIMIT
    if n ~= n or n < 1 then return DEFAULT_LIMIT end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return math.floor(n)
end

local function parse_since(cursor: { [string]: any }, config: { [string]: any }): (string?, string?)
    if cursor.since ~= nil and type(cursor.since) ~= "string" then
        return nil, "cursor.since must be a valid RFC3339 timestamp"
    end
    local from_cursor = trim(cursor.since)
    if from_cursor ~= "" then
        local norm = parse_rfc3339_strict(from_cursor)
        if not norm then
            return nil, "cursor.since must be a valid RFC3339 timestamp"
        end
        return norm, nil
    end
    if config.backfill_since ~= nil and type(config.backfill_since) ~= "string" then
        return nil, "backfill_since must be a valid RFC3339 timestamp"
    end
    local from_cfg = trim(config.backfill_since)
    if from_cfg ~= "" then
        local norm = parse_rfc3339_strict(from_cfg)
        if not norm then
            return nil, "backfill_since must be a valid RFC3339 timestamp"
        end
        return norm, nil
    end
    return "", nil
end

function M.pull_guests(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}

    local cid, cid_err = resolve_connection_id(r, config, d)
    if cid_err then return cid_err, nil end

    local limit = clamp_limit(r.limit)
    local offset = 0
    if cursor.offset ~= nil then
        local o = tonumber(cursor.offset)
        if not o or o < 0 or o ~= math.floor(o) then
            return data_failure("invalid_config", "cursor.offset must be a non-negative integer", false, "flow"), nil
        end
        offset = math.floor(o)
    end

    local pass_key = trim(cursor.pass_key)
    if pass_key == "" then
        pass_key = "pve-guests-" .. time.now():utc():format("20060102T150405Z") .. "-" .. uuid.v4()
    end

    local filter_node = trim(config.node)
    local filter_type = trim(config.guest_type):lower()
    local filter_status = trim(config.status):lower()
    local scope_key = "proxmox:" .. (cid :: string)
        .. ":" .. (filter_node ~= "" and filter_node or "all")
        .. ":" .. (filter_type ~= "" and filter_type or "all")
        .. ":" .. (filter_status ~= "" and filter_status or "all")

    local svc = d.service or M._service
    local res, err = svc.list_guests(cid, {
        node = filter_node ~= "" and filter_node or nil,
        guest_type = filter_type ~= "" and filter_type or nil,
        status = filter_status ~= "" and filter_status or nil,
    }, resolve_deadline(r), { no_limit = true })
    if err then return failure_from_service_err(err) end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "pull Proxmox VE guests"), nil
    end
    if res.truncated == true then
        return data_failure(
            "provider_error",
            "Proxmox VE guest list was truncated; refusing to emit incomplete complete-coverage pass",
            true,
            "provider"
        ), nil
    end

    local all_guests = type(res.guests) == "table" and (res.guests :: { any }) or {}
    local observed_at = time.now():utc():format(FIXED_RFC3339_UTC)
    local items: { any } = {}
    local start_idx = offset + 1
    local end_idx = math.min(#all_guests, offset + limit)

    for i = start_idx, end_idx do
        local g = all_guests[i]
        if type(g) == "table" then
            local gt = g :: { [string]: any }
            local vmid = math.floor(tonumber(gt.vmid) or 0)
            local gtype = tostring(gt.guest_type or "")
            local node = tostring(gt.node or "")
            if vmid >= 100 and (gtype == "qemu" or gtype == "lxc") and node ~= "" then
                local item_key = "proxmox:guest:" .. gtype .. ":" .. tostring(vmid)
                local fp = table.concat({
                    node,
                    tostring(gt.name or ""),
                    tostring(gt.status or ""),
                    tostring(gt.template == true),
                    tostring(gt.maxcpu or ""),
                    tostring(gt.maxmem or ""),
                    tostring(gt.maxdisk or ""),
                    tostring(gt.pool or ""),
                    tostring(gt.tags or ""),
                    tostring(gt.hastate or ""),
                }, "|")
                items[#items + 1] = {
                    item_key = item_key,
                    dedup_key = item_key .. ":" .. fp,
                    op = "upsert",
                    observed_at = observed_at,
                    payload = {
                        provider = "proxmox",
                        resource = "proxmox_guests",
                        id = gtype .. "/" .. tostring(vmid),
                        vmid = vmid,
                        guest_type = gtype,
                        node = node,
                        name = tostring(gt.name or (gtype .. "-" .. tostring(vmid))),
                        status = tostring(gt.status or "unknown"),
                        template = gt.template == true,
                        cpu = gt.cpu,
                        maxcpu = gt.maxcpu,
                        mem = gt.mem,
                        maxmem = gt.maxmem,
                        disk = gt.disk,
                        maxdisk = gt.maxdisk,
                        uptime = gt.uptime,
                        pool = gt.pool,
                        tags = gt.tags,
                        hastate = gt.hastate,
                    },
                }
            end
        end
    end

    local has_more = end_idx < #all_guests
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = { offset = end_idx, pass_key = pass_key }
    else
        next_cursor = { complete = true, last_pass_key = pass_key }
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = scope_key,
            final = not has_more,
        },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

function M.pull_tasks(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}

    local cid, cid_err = resolve_connection_id(r, config, d)
    if cid_err then return cid_err, nil end

    local since_val, since_err = parse_since(cursor, config)
    if since_err then
        return data_failure("invalid_config", since_err, false, "flow"), nil
    end
    local since = since_val :: string
    local hw = M.normalize_iso(cursor.hw)
    local start_offset = 0
    if cursor.start ~= nil then
        local st = tonumber(cursor.start)
        if not st or st < 0 or st ~= math.floor(st) then
            return data_failure("invalid_config", "cursor.start must be a non-negative integer", false, "flow"), nil
        end
        start_offset = math.floor(st)
    end

    local limit = clamp_limit(r.limit)
    local filter_node = trim(config.node)
    local typefilter = trim(config.typefilter)
    local errors_only = config.errors_only == true

    local server_since: integer? = nil
    if filter_node ~= "" and since ~= "" then
        local su = parse_iso_unix(since)
        if su and su > 0 then
            server_since = math.max(0, su - TASK_STARTTIME_STOP_MARGIN_SECONDS)
        end
    end

    local svc = d.service or M._service
    local res, err = svc.list_tasks(cid, {
        node = filter_node ~= "" and filter_node or nil,
        typefilter = typefilter ~= "" and typefilter or nil,
        errors_only = errors_only,
        since = server_since,
        start = start_offset,
        limit = limit,
    }, resolve_deadline(r))
    if err then return failure_from_service_err(err) end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "pull Proxmox VE tasks"), nil
    end

    local task_list = type(res.tasks) == "table" and (res.tasks :: { any }) or {}
    local raw_count = math.floor(tonumber(res.raw_count) or #task_list)
    local observed_at = time.now():utc():format(FIXED_RFC3339_UTC)
    local max_seen = since
    if hw ~= "" and hw > max_seen then max_seen = hw end

    local items: { any } = {}
    local stop_cutoff = since ~= "" and subtract_seconds_iso(since, TASK_STARTTIME_STOP_MARGIN_SECONDS) or ""
    local older_than_stop_cutoff = 0

    for _, row in ipairs(task_list) do
        if type(row) == "table" then
            local t = row :: { [string]: any }
            local upid = tostring(t.upid or "")
            local node = tostring(t.node or "")
            if upid ~= "" and node ~= "" then
                local started_iso = M.epoch_to_fixed_utc(t.starttime)
                local ended_iso = M.epoch_to_fixed_utc(t.endtime)
                local version_ts = ended_iso or started_iso or ""
                if since == "" or version_ts == "" or version_ts >= since then
                    if version_ts ~= "" and version_ts > max_seen then
                        max_seen = version_ts
                    end
                    local item_key = "proxmox:task:" .. upid
                    local status_str = tostring(t.status or "running")
                    local item: { [string]: any } = {
                        item_key = item_key,
                        dedup_key = item_key .. ":" .. (version_ts ~= "" and version_ts or "v1") .. ":" .. status_str,
                        op = "upsert",
                        observed_at = observed_at,
                        payload = {
                            provider = "proxmox",
                            resource = "proxmox_tasks",
                            upid = upid,
                            node = node,
                            type = tostring(t.type or ""),
                            id = t.id,
                            vmid = t.vmid,
                            user = tostring(t.user or ""),
                            status = t.status,
                            starttime = t.starttime,
                            endtime = t.endtime,
                            started_at = started_iso,
                            ended_at = ended_iso,
                        },
                    }
                    if version_ts ~= "" then
                        item.source_version = version_ts
                        item.occurred_at = version_ts
                    end
                    items[#items + 1] = item
                else
                    -- Because Proxmox orders tasks by starttime DESC, only count a row as
                    -- safely past the completion horizon when its starttime also predates
                    -- (since - 86400s), covering up to 24-hour in-flight tasks started
                    -- before `since` that complete after `since`.
                    if stop_cutoff ~= "" and started_iso ~= nil and started_iso < stop_cutoff then
                        older_than_stop_cutoff = older_than_stop_cutoff + 1
                    end
                end
            end
        end
    end

    -- Advance server pagination using raw_count (pre-allowlist server row count)
    -- so pages filtered out by allowed_vmids/allowed_nodes still drain cleanly.
    -- Only stop early on `since` when every allowed row on the page predates
    -- both `since` and the 24-hour starttime completion margin.
    local all_older_than_since = #task_list > 0 and #items == 0 and older_than_stop_cutoff == #task_list
    local has_more = raw_count >= limit and not all_older_than_since

    local next_cursor: { [string]: any }
    if has_more then
        local next_start = start_offset + raw_count
        if next_start >= MAX_OFFSET_CEILING then
            return data_failure(
                "provider_error",
                "Proxmox task pagination exceeded maximum offset ceiling (" .. tostring(MAX_OFFSET_CEILING) .. ") before reaching stream end",
                true,
                "provider"
            ), nil
        end
        next_cursor = { start = next_start, since = since, hw = max_seen }
    else
        -- Commit final watermark with a 300-second overlap lookback behind max_seen
        -- (clamped >= since) ONLY once the pass genuinely finishes; dedup_key
        -- preserves idempotency across overlap replays.
        local commit_since = max_seen
        if max_seen ~= "" then
            local lookback = subtract_seconds_iso(max_seen, TASK_OVERLAP_LOOKBACK_SECONDS)
            if since ~= "" and lookback < since then
                commit_since = since
            else
                commit_since = lookback
            end
        end
        next_cursor = { since = commit_since }
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

local function to_keys(page: any, err: error?): (any?, error?)
    if err or type(page) ~= "table" then return page, err end
    local pt = page :: { [string]: any }
    if pt.success ~= true then return pt, nil end
    local keys: { any } = {}
    for _, item in ipairs(type(pt.items) == "table" and (pt.items :: { any }) or {}) do
        if type(item) == "table" then
            local it = item :: { [string]: any }
            keys[#keys + 1] = { item_key = it.item_key, dedup_key = it.dedup_key }
        end
    end
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = pt.next_cursor,
        has_more = pt.has_more == true,
    }
    if pt.coverage ~= nil then out.coverage = pt.coverage end
    if pt.retry_after_ms ~= nil then out.retry_after_ms = pt.retry_after_ms end
    return out, nil
end

function M.pull_guests_keys(req: any, deps: any?): (any?, error?)
    local page, err = M.pull_guests(req, deps)
    return to_keys(page, err)
end

return M

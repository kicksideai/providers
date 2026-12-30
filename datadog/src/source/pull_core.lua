-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for datadog_monitors (complete
-- inventory with pass_key/scope_key/final and reconcile.pull_keys) and
-- datadog_events (delta rolling log stream with strict RFC3339 backfill_since,
-- overlap lookback window for late-ingested events, and fixed-width UTC
-- source_version). Skips empty-id rows, enforces ambient component_id precedence
-- and mismatch rejection, and preserves exact 64-bit integer IDs.

local ctx = require("ctx")
local time = require("time")
local service = require("service")

local M = {}
M._service = service
M._ctx = ctx
M._now_unix = function(): number
    return math.floor(time.now():unix())
end

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100
local EMPTY_PAGE_RETRY_MS = 250
local FIXED_RFC3339_UTC = "2006-01-02T15:04:05.000000000Z"
local DEFAULT_EVENTS_LOOKBACK_SECONDS = 24 * 3600
local EVENTS_OVERLAP_SECONDS = 120
local MAX_EVENTS_CHUNK_SECONDS = 7 * 24 * 3600
local EVENTS_FULL_PAGE_THRESHOLD = 1000

M.EVENTS_OVERLAP_SECONDS = EVENTS_OVERLAP_SECONDS

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function exact_id_str(v: any): string
    if v == nil then return "" end
    if type(v) == "number" then
        if v ~= v or v >= math.huge or v <= -math.huge then return "" end
        local i = math.tointeger(v)
        if i ~= nil then return tostring(i) end
        return ""
    end
    return trim(v)
end

-- Strictly parses an RFC3339 timestamp; returns (unix_seconds, fixed_utc_iso) or nil.
local function parse_rfc3339_strict(raw: any): (number?, string?)
    if type(raw) ~= "string" then return nil, nil end
    local s = trim(raw)
    if s == "" then return nil, nil end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if err or not parsed then
        return nil, nil
    end
    return math.floor((parsed :: any):unix()), (parsed :: any):utc():format(FIXED_RFC3339_UTC)
end

function M.normalize_iso(raw: any): string
    local _, iso = parse_rfc3339_strict(raw)
    return iso or ""
end

function M.unix_to_utc_iso(ts: any): string
    local n = tonumber(ts)
    if not n or n ~= n or n < 0 or n >= math.huge then return "" end
    local t = time.unix(math.floor(n), 0)
    return t:utc():format(FIXED_RFC3339_UTC)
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
    if status == 400 or status == 422 then return data_failure("invalid_request", msg, false, "flow") end
    if status >= 500 or status == 0 then return data_failure("provider_unavailable", msg, true, "provider") end
    return data_failure("provider_error", msg, true, "provider")
end

local function failure_from_error(err: error): (any?, error?)
    if errors.is(err, errors.PERMISSION_DENIED) then return nil, err end
    if errors.is(err, errors.RATE_LIMITED) then
        local det = err:details()
        local retry_ms = type(det) == "table" and tonumber((det :: { [string]: any }).retry_after_ms) or nil
        return data_failure("rate_limited", tostring(err), true, "capacity", retry_ms), nil
    end
    if errors.is(err, errors.NOT_FOUND) then return data_failure("not_found", tostring(err), false, "connection"), nil end
    if errors.is(err, errors.INVALID) then return data_failure("invalid_config", tostring(err), false, "flow"), nil end
    return data_failure("provider_unavailable", tostring(err), true, "provider"), nil
end

-- Strict ambient component_id precedence:
--   deps.component_id -> ctx.get("component_id") -> req.component_id -> config.connection_id
-- Rejects mismatches when BOTH ambient and config.connection_id are supplied and disagree.
local function resolve_connection_id(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): (string?, any?)
    local ambient = trim(deps.component_id)
    if ambient == "" then ambient = trim(M._ctx.get("component_id")) end
    if ambient == "" then ambient = trim(req.component_id) end
    local from_cfg = trim(config.connection_id)

    if ambient ~= "" and from_cfg ~= "" and ambient ~= from_cfg then
        return nil, data_failure("invalid_config", "config.connection_id does not match ambient component_id", false, "flow")
    end
    local cid = ambient ~= "" and ambient or from_cfg
    if cid == "" then
        return nil, data_failure("invalid_config", "config.connection_id is required", false, "flow")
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

local function clamp_limit(raw: any): number
    local n = tonumber(raw) or DEFAULT_LIMIT
    if n ~= n or n < 1 then return 1 end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return math.floor(n)
end

local function monitor_markdown(site: string, mon: { [string]: any }): string
    local tags_str = type(mon.tags) == "table" and #(mon.tags :: { string }) > 0
        and table.concat(mon.tags :: { string }, ", ")
        or "none"
    local lines: { string } = {
        "# Monitor " .. tostring(mon.id) .. ": " .. tostring(mon.name or ""),
        "",
        "- **Site:** " .. site,
        "- **State:** " .. tostring(mon.overall_state or "Unknown"),
        "- **Type:** " .. tostring(mon.type or ""),
        "- **Tags:** " .. tags_str,
        "- **Query:** `" .. tostring(mon.query or "") .. "`",
    }
    if type(mon.message) == "string" and mon.message ~= "" then
        lines[#lines + 1] = ""
        lines[#lines + 1] = mon.message
    end
    return table.concat(lines, "\n")
end

local function monitor_to_item(site: string, mon: { [string]: any }): { [string]: any }?
    local id = exact_id_str(mon.id)
    if id == "" then return nil end
    local mod_iso = M.normalize_iso(mon.modified)
    local state_mod_iso = M.normalize_iso(mon.overall_state_modified)
    local created_iso = M.normalize_iso(mon.created)
    local version = mod_iso
    if state_mod_iso ~= "" and state_mod_iso > version then version = state_mod_iso end
    if version == "" then version = created_iso end
    if version == "" then version = "v0" end

    local key = "datadog:monitor:" .. site .. ":" .. id
    local state = tostring(mon.overall_state or "Unknown")
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. version .. ":" .. state,
        op = "upsert",
        source_version = version,
        payload = {
            provider = "datadog",
            site = site,
            id = id,
            name = tostring(mon.name or ""),
            type = tostring(mon.type or ""),
            query = tostring(mon.query or ""),
            overall_state = state,
            overall_state_modified = mon.overall_state_modified,
            priority = mon.priority,
            tags = type(mon.tags) == "table" and mon.tags or {},
            multi = mon.multi == true,
            created = mon.created,
            modified = mon.modified,
            content = monitor_markdown(site, mon),
            content_type = "text/markdown",
        },
    }
    local occ = state_mod_iso ~= "" and state_mod_iso or (mod_iso ~= "" and mod_iso or created_iso)
    if occ ~= "" then
        item.occurred_at = occ
    end
    return item
end

local function monitor_scope_key(config: { [string]: any }): string
    local parts: { string } = {}
    for _, k in ipairs({ "group_states", "name", "tags", "monitor_tags" }) do
        local v = trim(config[k])
        if v ~= "" then
            parts[#parts + 1] = k .. "=" .. v
        end
    end
    if #parts == 0 then return "global" end
    return table.concat(parts, "&")
end

-- Complete inventory enumeration of Datadog monitors with stable pass_key,
-- scope_key, final flag, exact 64-bit monitor IDs, and allowed_tags filtering.
function M.pull_monitors(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page = math.max(0, math.floor(tonumber(cursor.page) or 0))
    local pass_key = trim(cursor.pass_key)
    if pass_key == "" or page == 0 then
        pass_key = "dd-monitors-" .. tostring(time.now():unix_nano())
    end
    local page_size = clamp_limit(r.limit)

    local svc = d.service or M._service
    local res, err = svc.list_monitors(conn_id, {
        group_states = config.group_states ~= "" and config.group_states or nil,
        name = config.name ~= "" and config.name or nil,
        tags = config.tags ~= "" and config.tags or nil,
        monitor_tags = config.monitor_tags ~= "" and config.monitor_tags or nil,
        page = page,
        page_size = page_size,
    }, resolve_deadline(r), { include_raw_count = true })
    if err then return failure_from_error(err) end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "list Datadog monitors"), nil
    end

    local site = tostring(res.site or "datadoghq.com")
    local rows = type(res.monitors) == "table" and (res.monitors :: { any }) or {}
    local raw_count = tonumber(res.raw_count) or #rows

    local items: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local item = monitor_to_item(site, row :: { [string]: any })
            if item then
                items[#items + 1] = item
            end
        end
    end

    local has_more = raw_count >= page_size
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = { page = page + 1, pass_key = pass_key }
    else
        next_cursor = { page = 0 }
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = monitor_scope_key(config),
            final = not has_more,
        },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

-- Items missing from this listing are deleted at the destination, so it drops the
-- filters a monitor can stop matching after it is delivered.
function M.pull_monitors_keys(req: any, deps: any?): (any?, error?)
    local all: { [string]: any } = {}
    for k, v in pairs(type(req) == "table" and (req :: { [string]: any }) or {}) do
        all[k] = v
    end
    local config: { [string]: any } = {}
    for k, v in pairs(type(all.config) == "table" and (all.config :: { [string]: any }) or {}) do
        config[k] = v
    end
    config.group_states, config.name, config.tags, config.monitor_tags = nil, nil, nil, nil
    all.config = config
    local page, err = M.pull_monitors(all, deps)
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
    pt.items = nil
    pt.keys = keys
    return pt, nil
end

local function event_markdown(site: string, ev: { [string]: any }): string
    local tags_str = type(ev.tags) == "table" and #(ev.tags :: { string }) > 0
        and table.concat(ev.tags :: { string }, ", ")
        or "none"
    local lines: { string } = {
        "# " .. tostring(ev.title or ("Event " .. tostring(ev.id))),
        "",
        "- **Site:** " .. site,
        "- **Alert type:** " .. tostring(ev.alert_type or "info"),
        "- **Priority:** " .. tostring(ev.priority or "normal"),
        "- **Source:** " .. tostring(ev.source or "unknown"),
        "- **Tags:** " .. tags_str,
    }
    if type(ev.host) == "string" and ev.host ~= "" then
        lines[#lines + 1] = "- **Host:** `" .. ev.host .. "`"
    end
    if type(ev.text) == "string" and ev.text ~= "" then
        lines[#lines + 1] = ""
        lines[#lines + 1] = ev.text
    end
    return table.concat(lines, "\n")
end

local function event_to_item(site: string, ev: { [string]: any }): { [string]: any }?
    local id = exact_id_str(ev.id)
    if id == "" then return nil end
    local happened = tonumber(ev.date_happened)
    local utc_iso = happened and M.unix_to_utc_iso(happened) or ""
    local version = utc_iso ~= "" and (utc_iso .. ":" .. id) or id
    local key = "datadog:event:" .. site .. ":" .. id
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. version,
        op = "upsert",
        source_version = version,
        payload = {
            provider = "datadog",
            site = site,
            id = id,
            title = tostring(ev.title or ""),
            text = tostring(ev.text or ""),
            date_happened = happened,
            alert_type = ev.alert_type,
            priority = ev.priority,
            source = ev.source,
            host = ev.host,
            monitor_id = ev.monitor_id,
            tags = type(ev.tags) == "table" and ev.tags or {},
            url = ev.url,
            content = event_markdown(site, ev),
            content_type = "text/markdown",
        },
    }
    if utc_iso ~= "" then
        item.occurred_at = utc_iso
    end
    return item
end

-- Rolling delta stream of Datadog events with strict RFC3339 backfill_since,
-- overlap lookback window (EVENTS_OVERLAP_SECONDS) so late-ingested events are
-- never dropped, fixed-width UTC source_version, and NO reconcile.pull_keys.
function M.pull_events(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    -- Validate backfill_since strictly as RFC3339 whenever provided.
    local backfill_unix: number? = nil
    if config.backfill_since ~= nil then
        if type(config.backfill_since) ~= "string" then
            return data_failure("invalid_config", "backfill_since must be a valid RFC3339 timestamp", false, "flow"), nil
        end
        if trim(config.backfill_since) ~= "" then
            local bu = parse_rfc3339_strict(config.backfill_since)
            if not bu then
                return data_failure("invalid_config", "backfill_since must be a valid RFC3339 timestamp", false, "flow"), nil
            end
            backfill_unix = bu
        end
    end

    local now_unix = math.floor(M._now_unix())
    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}

    local window_start: number
    local window_end: number
    local page = 0
    local hw_unix = tonumber(cursor.hw_unix)

    if cursor.window_start ~= nil and cursor.window_end ~= nil then
        window_start = math.max(0, math.floor(tonumber(cursor.window_start) or 0))
        window_end = math.max(window_start + 1, math.floor(tonumber(cursor.window_end) or now_unix))
        page = math.max(0, math.floor(tonumber(cursor.page) or 0))
    elseif hw_unix ~= nil and hw_unix >= 0 then
        -- Apply overlap lookback window on incremental polls so late-ingested events are captured.
        local base_start = math.max(0, math.floor(hw_unix) - EVENTS_OVERLAP_SECONDS)
        if backfill_unix and base_start < backfill_unix then
            base_start = backfill_unix
        end
        window_start = base_start
        window_end = math.min(now_unix, window_start + MAX_EVENTS_CHUNK_SECONDS)
    else
        window_start = backfill_unix or math.max(0, now_unix - DEFAULT_EVENTS_LOOKBACK_SECONDS)
        window_end = math.min(now_unix, window_start + MAX_EVENTS_CHUNK_SECONDS)
    end

    if window_end <= window_start then
        return {
            success = true,
            items = {},
            next_cursor = (backfill_unix and backfill_unix > now_unix) and {} or { hw_unix = now_unix },
            has_more = false,
            coverage = { mode = "delta" },
        }, nil
    end

    local svc = d.service or M._service
    local res, err = svc.list_events(conn_id, {
        start = window_start,
        ["end"] = window_end,
        tags = config.tags ~= "" and config.tags or nil,
        priority = config.priority ~= "" and config.priority or nil,
        sources = config.sources ~= "" and config.sources or nil,
        unaggregated = true,
        page = page,
    }, resolve_deadline(r), { include_raw_count = true })
    if err then return failure_from_error(err) end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "list Datadog events"), nil
    end

    local site = tostring(res.site or "datadoghq.com")
    local rows = type(res.events) == "table" and (res.events :: { any }) or {}
    local raw_count = tonumber(res.raw_count) or #rows

    local items: { any } = {}
    local max_happened = hw_unix or window_start
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local ev = row :: { [string]: any }
            local happened = tonumber(ev.date_happened)
            if not backfill_unix or not happened or happened >= backfill_unix then
                local item = event_to_item(site, ev)
                if item then
                    items[#items + 1] = item
                    if happened and happened > max_happened then
                        max_happened = math.floor(happened)
                    end
                end
            end
        end
    end

    local has_more_in_window = raw_count >= EVENTS_FULL_PAGE_THRESHOLD
    local has_more_chunks = window_end < now_unix
    local has_more = has_more_in_window or has_more_chunks
    local next_cursor: { [string]: any }

    if has_more_in_window then
        next_cursor = {
            window_start = window_start,
            window_end = window_end,
            page = page + 1,
            hw_unix = max_happened,
        }
    elseif has_more_chunks then
        local next_start = math.max(0, window_end - EVENTS_OVERLAP_SECONDS)
        local next_end = math.min(now_unix, window_end + MAX_EVENTS_CHUNK_SECONDS)
        next_cursor = {
            window_start = next_start,
            window_end = next_end,
            page = 0,
            hw_unix = math.max(max_happened, window_end),
        }
    else
        next_cursor = {
            hw_unix = math.max(max_happened, window_end),
        }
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

return M

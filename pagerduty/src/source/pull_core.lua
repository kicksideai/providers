-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for pagerduty_incidents (delta)
-- and pagerduty_oncalls (complete snapshot). Enforces strict ambient component_id
-- precedence (deps -> ctx -> req -> config), req.deadline fallback, strict RFC3339
-- backfill_since / cursor.since validation, backfill via GET /incidents?date_range=all
-- with pinned started_at transitioning to incremental delta via
-- GET /log_entries?since=...&until=<poll_until>&is_overview=true&include[]=incidents
-- (using pre-filter raw max_created_at and pinned poll_until so busy disallowed
-- services and quiet periods advance cleanly without drift or offset shift),
-- exact backfill_since & default statuses parity with pull_incidents_keys,
-- fail-closed config list parsing, non-retriable 400/422 DataError mapping,
-- fail-closed 10000 pagination boundary, malformed empty-ID row skipping,
-- and stably sorted reconcile.pull_keys.

local ctx = require("ctx")
local time = require("time")
local service = require("service")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100
local MAX_PAGINATION_WINDOW = 10000
local EMPTY_PAGE_RETRY_MS = 250
local LOOKBACK_OVERLAP_SECONDS = 60
local FIXED_RFC3339_UTC = "2006-01-02T15:04:05.000000000Z"
local DEFAULT_INCIDENT_STATUSES: { string } = { "triggered", "acknowledged", "resolved" }

M.MAX_PAGINATION_WINDOW = MAX_PAGINATION_WINDOW
M.LOOKBACK_OVERLAP_SECONDS = LOOKBACK_OVERLAP_SECONDS
M.DEFAULT_INCIDENT_STATUSES = DEFAULT_INCIDENT_STATUSES

M._now_utc = function(): string
    return time.now():utc():format(FIXED_RFC3339_UTC)
end

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function parse_rfc3339_obj(raw: any): (any?, string?)
    local s = trim(raw)
    if s == "" then return nil, "" end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed, parsed:utc():format(FIXED_RFC3339_UTC)
    end
    return nil, nil
end

local function parse_rfc3339_strict(raw: any): string?
    local _, norm = parse_rfc3339_obj(raw)
    return norm
end

function M.normalize_iso(raw: any): string
    return parse_rfc3339_strict(raw) or ""
end

local function subtract_seconds_iso(iso_str: string, seconds: number): string
    if iso_str == "" then return "" end
    local parsed = parse_rfc3339_obj(iso_str)
    if not parsed then return iso_str end
    return (parsed :: any):add(-seconds * time.SECOND):utc():format(FIXED_RFC3339_UTC)
end

local function parse_backfill_since(config: { [string]: any }): (string?, string?)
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

local function max_iso(...: any): string
    local best = ""
    local n = select("#", ...)
    for i = 1, n do
        local norm = M.normalize_iso(select(i, ...))
        if norm ~= "" and norm > best then
            best = norm
        end
    end
    return best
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
    if status == 400 or status == 422 then return data_failure("invalid_request", msg, false, "flow") end
    if status == 401 then return data_failure("auth_expired", msg, false, "connection") end
    if status == 403 then return data_failure("permission_denied", msg, false, "flow") end
    if status == 404 then return data_failure("not_found", msg, false, "flow") end
    if status >= 500 or status == 0 then return data_failure("provider_unavailable", msg, true, "provider") end
    return data_failure("provider_error", msg, true, "provider")
end

local function map_service_error(err: error): (any?, error?)
    if errors.is(err, errors.PERMISSION_DENIED) then return nil, err end
    if errors.is(err, errors.RATE_LIMITED) then
        local det = err:details()
        local retry_ms = type(det) == "table" and tonumber((det :: { [string]: any }).retry_after_ms) or nil
        return data_failure("rate_limited", tostring(err), true, "capacity", retry_ms), nil
    end
    if errors.is(err, errors.NOT_FOUND) then return data_failure("not_found", tostring(err), false, "connection"), nil end
    if errors.is(err, errors.INVALID) then
        local msg = tostring(err)
        if msg:find("pagination_limit_exceeded", 1, true) then
            return data_failure("provider_error", msg, false, "flow"), nil
        end
        return data_failure("invalid_config", msg, false, "flow"), nil
    end
    return data_failure("provider_unavailable", tostring(err), true, "provider"), nil
end

-- Strict ambient component_id precedence:
--   deps.component_id -> ctx.get("component_id") -> req.component_id -> config.connection_id
local function resolve_connection_id(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): string
    local from_deps = trim(deps.component_id)
    if from_deps ~= "" then return from_deps end
    local from_ctx = trim(M._ctx.get("component_id"))
    if from_ctx ~= "" then return from_ctx end
    local from_req = trim(req.component_id)
    if from_req ~= "" then return from_req end
    return trim(config.connection_id)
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
    if n < 1 then return 1 end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return math.floor(n)
end

local function parse_offset(raw: any): (number?, string?)
    if raw == nil then return 0, nil end
    local n = tonumber(raw)
    if not n or n ~= n or n < 0 or n ~= math.floor(n) then
        return nil, "cursor.offset must be a non-negative integer"
    end
    return n, nil
end

-- Fail-closed CSV string or string-array parser: rejects non-string/non-array
-- values and non-string array elements so malformed config never silently widens scope.
local function parse_csv_or_list(raw: any, label: string): ({ string }?, string?)
    if raw == nil then return nil, nil end
    local out: { string } = {}
    if type(raw) == "string" then
        for part in (raw :: string):gmatch("[^,]+") do
            local c = trim(part)
            if c ~= "" then out[#out + 1] = c end
        end
        if #out == 0 then return nil, nil end
        return out, nil
    elseif type(raw) == "table" then
        local t = raw :: { [any]: any }
        local n = #t
        local count = 0
        for k, _ in pairs(t) do
            count = count + 1
            if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
                return nil, label .. " must be a comma-separated string or array of strings"
            end
        end
        if count ~= n then
            return nil, label .. " must be a comma-separated string or array of strings"
        end
        for i = 1, n do
            local item = t[i]
            if type(item) ~= "string" then
                return nil, label .. " array elements must be strings"
            end
            local c = trim(item)
            if c ~= "" then out[#out + 1] = c end
        end
        if #out == 0 then return nil, nil end
        return out, nil
    end
    return nil, label .. " must be a comma-separated string or array of strings"
end

local function to_lower_set(list: { string }?): { [string]: boolean }?
    if not list or #list == 0 then return nil end
    local set: { [string]: boolean } = {}
    for _, v in ipairs(list) do
        set[string.lower(v)] = true
    end
    return set
end

local function incident_activity_iso(inc: { [string]: any }): string
    return max_iso(inc.last_status_change_at, inc.updated_at, inc.created_at)
end

local function incident_passes_backfill(inc: { [string]: any }, backfill_since: string): boolean
    if backfill_since == "" then return true end
    local activity = incident_activity_iso(inc)
    return activity == "" or activity >= backfill_since
end

local function incident_markdown(inc: { [string]: any }): string
    local svc = type(inc.service) == "table" and (inc.service :: { [string]: any }) or {}
    local ep = type(inc.escalation_policy) == "table" and (inc.escalation_policy :: { [string]: any }) or nil
    local num_prefix = inc.incident_number ~= nil and ("#" .. tostring(inc.incident_number) .. " ") or ""
    local lines: { string } = {
        "# " .. num_prefix .. tostring(inc.title or "PagerDuty Incident"),
        "",
        "- **Incident ID:** `" .. tostring(inc.id or "") .. "`",
        "- **Status:** " .. tostring(inc.status or "triggered") .. " | **Urgency:** " .. tostring(inc.urgency or "high"),
        "- **Service:** " .. tostring(svc.summary ~= "" and svc.summary or svc.id or ""),
    }
    if ep and type(ep.summary) == "string" and ep.summary ~= "" then
        lines[#lines + 1] = "- **Escalation Policy:** " .. ep.summary
    end
    if type(inc.html_url) == "string" and inc.html_url ~= "" then
        lines[#lines + 1] = "- **PagerDuty URL:** " .. inc.html_url
    end
    return table.concat(lines, "\n")
end

-- Returns nil when row is malformed (missing non-empty incident id).
local function incident_to_item(inc: { [string]: any }): { [string]: any }?
    local inc_id = trim(inc.id)
    if inc_id == "" then return nil end
    local svc = type(inc.service) == "table" and (inc.service :: { [string]: any }) or {}
    local ep = type(inc.escalation_policy) == "table" and (inc.escalation_policy :: { [string]: any }) or nil
    local version = incident_activity_iso(inc)
    if version == "" then version = inc_id end
    local key = "pagerduty:incident:" .. inc_id
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. version .. ":" .. tostring(inc.status or "triggered") .. ":" .. tostring(inc.urgency or "high"),
        op = "upsert",
        source_version = version,
        payload = {
            provider = "pagerduty",
            id = inc_id,
            incident_number = inc.incident_number,
            title = tostring(inc.title or ""),
            status = tostring(inc.status or "triggered"),
            urgency = tostring(inc.urgency or "high"),
            service_id = tostring(svc.id or ""),
            service_summary = tostring(svc.summary or ""),
            escalation_policy_id = ep and ep.id or nil,
            escalation_policy_summary = ep and ep.summary or nil,
            incident_key = inc.incident_key,
            created_at = inc.created_at,
            updated_at = inc.updated_at,
            last_status_change_at = inc.last_status_change_at,
            html_url = inc.html_url,
            content = incident_markdown(inc),
            content_type = "text/markdown",
        },
    }
    local occ = inc.last_status_change_at or inc.updated_at or inc.created_at
    if type(occ) == "string" and occ ~= "" then
        item.occurred_at = occ
    end
    return item
end

-- Returns nil when row is malformed (missing user.id or escalation_policy.id).
local function oncall_to_item(oc: { [string]: any }): { [string]: any }?
    local user = type(oc.user) == "table" and (oc.user :: { [string]: any }) or nil
    local ep = type(oc.escalation_policy) == "table" and (oc.escalation_policy :: { [string]: any }) or nil
    local user_id = user and trim(user.id) or ""
    local ep_id = ep and trim(ep.id) or ""
    if user_id == "" or ep_id == "" then return nil end

    local sched = type(oc.schedule) == "table" and (oc.schedule :: { [string]: any }) or nil
    local level = math.floor(tonumber(oc.escalation_level) or 1)
    local sched_id = sched and trim(sched.id) or ""
    if sched_id == "" then sched_id = "direct" end
    local start_norm = M.normalize_iso(oc.start_time)
    local version = max_iso(oc.end_time, oc.start_time)
    if version == "" then version = "0" end
    local key = "pagerduty:oncall:" .. ep_id .. ":" .. sched_id .. ":" .. tostring(level) .. ":" .. user_id .. ":" .. (start_norm ~= "" and start_norm or "ongoing")
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. version,
        op = "upsert",
        source_version = version,
        payload = {
            provider = "pagerduty",
            escalation_level = level,
            user_id = user_id,
            user_summary = tostring((user :: { [string]: any }).summary or ""),
            schedule_id = sched and sched.id or nil,
            schedule_summary = sched and sched.summary or nil,
            escalation_policy_id = ep_id,
            escalation_policy_summary = tostring((ep :: { [string]: any }).summary or ""),
            start_time = oc.start_time,
            end_time = oc.end_time,
        },
    }
    if type(oc.start_time) == "string" and oc.start_time ~= "" then
        item.occurred_at = oc.start_time
    end
    return item
end

local function build_oncalls_scope_key(schedule_ids: { string }?, ep_ids: { string }?, earliest: boolean): string
    local parts: { string } = {}
    if schedule_ids and #schedule_ids > 0 then
        local sorted: { string } = {}
        for _, v in ipairs(schedule_ids) do sorted[#sorted + 1] = v end
        table.sort(sorted)
        parts[#parts + 1] = "schedules=" .. table.concat(sorted, ",")
    end
    if ep_ids and #ep_ids > 0 then
        local sorted: { string } = {}
        for _, v in ipairs(ep_ids) do sorted[#sorted + 1] = v end
        table.sort(sorted)
        parts[#parts + 1] = "policies=" .. table.concat(sorted, ",")
    end
    if earliest then
        parts[#parts + 1] = "earliest=true"
    end
    if #parts == 0 then return "global" end
    return table.concat(parts, ";")
end

local function clamp_lookback_since(hw: string, backfill_since: string): string
    local overlapped = subtract_seconds_iso(hw, LOOKBACK_OVERLAP_SECONDS)
    if backfill_since ~= "" and overlapped < backfill_since then
        return backfill_since
    end
    return overlapped
end

local function sort_keys(keys: { { item_key: string, dedup_key: string } })
    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)
end

local function parse_incident_filters(config: { [string]: any }): ({ string }?, { string }?, { string }?, string?)
    local statuses, st_err = parse_csv_or_list(config.statuses, "config.statuses")
    if st_err then return nil, nil, nil, st_err end
    local urgencies, ur_err = parse_csv_or_list(config.urgencies, "config.urgencies")
    if ur_err then return nil, nil, nil, ur_err end
    local service_ids, sid_err = parse_csv_or_list(config.service_ids, "config.service_ids")
    if sid_err then return nil, nil, nil, sid_err end
    return statuses or DEFAULT_INCIDENT_STATUSES, urgencies, service_ids, nil
end

-- Two-mode pullable incident stream:
--   1. Backfill (`cursor == nil` or `cursor.mode == "backfill"`):
--      Pins `started_at` on page 1, enumerates GET /incidents?date_range=all,
--      filters by activity_norm >= backfill_since, and transitions on completion
--      to `{ mode = "log_entries", since = started_at - 60s }`.
--   2. Incremental delta (`cursor.mode == "log_entries"`):
--      Pins `poll_until` on page 1 and polls GET /log_entries?since=<cursor.since>&until=<poll_until>
--      with is_overview=true&include[]=incidents. Advances hw_log from pre-filter raw
--      res.max_created_at and commits `max(hw_log, poll_until) - 60s` on completion so
--      busy disallowed services and quiet periods advance cleanly without drift.
function M.pull_incidents(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local conn_id = resolve_connection_id(r, config, d)
    if conn_id == "" then
        return data_failure("invalid_config", "config.connection_id is required", false, "flow"), nil
    end

    local backfill_val, bf_err = parse_backfill_since(config)
    if bf_err then
        return data_failure("invalid_config", bf_err, false, "flow"), nil
    end
    local backfill_since = backfill_val :: string

    local statuses, urgencies, service_ids, filt_err = parse_incident_filters(config)
    if filt_err then
        return data_failure("invalid_config", filt_err, false, "flow"), nil
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local offset_val, off_err = parse_offset(cursor.offset)
    if off_err then
        return data_failure("invalid_config", off_err, false, "flow"), nil
    end
    local offset = offset_val :: number
    local limit = clamp_limit(r.limit)
    if offset + limit > MAX_PAGINATION_WINDOW then
        return data_failure("provider_error", "PagerDuty pagination_limit_exceeded: offset + limit must be <= 10000", false, "flow"), nil
    end

    local svc = d.service or M._service
    local now_fn = d.now_utc or M._now_utc

    local mode = trim(cursor.mode)
    if mode == "" then
        if cursor.since ~= nil and trim(cursor.since) ~= "" then
            mode = "log_entries"
        else
            mode = "backfill"
        end
    end

    if mode == "log_entries" then
        if cursor.since ~= nil and type(cursor.since) ~= "string" then
            return data_failure("invalid_config", "cursor.since must be a valid RFC3339 timestamp", false, "flow"), nil
        end
        local log_since = parse_rfc3339_strict(cursor.since)
        if not log_since or log_since == "" then
            return data_failure("invalid_config", "cursor.since must be a valid RFC3339 timestamp", false, "flow"), nil
        end

        local poll_until = ""
        if cursor.poll_until ~= nil and trim(cursor.poll_until) ~= "" then
            local parsed_u = parse_rfc3339_strict(cursor.poll_until)
            if not parsed_u then
                return data_failure("invalid_config", "cursor.poll_until must be a valid RFC3339 timestamp", false, "flow"), nil
            end
            poll_until = parsed_u :: string
        else
            poll_until = now_fn()
        end
        if poll_until < (log_since :: string) then
            poll_until = log_since :: string
        end

        local res, err = svc.list_log_entries(conn_id, {
            since = log_since,
            ["until"] = poll_until,
            is_overview = true,
            include = { "incidents" },
            service_ids = service_ids,
            limit = limit,
            offset = offset,
        }, resolve_deadline(r), { include_cursor_meta = true })
        if err then
            return map_service_error(err)
        end
        if type(res) ~= "table" or res.success ~= true then
            return failure_from_api(res, "list PagerDuty log entries"), nil
        end

        local status_set = to_lower_set(statuses)
        local urgency_set = to_lower_set(urgencies)
        local entries = type(res.log_entries) == "table" and (res.log_entries :: { any }) or {}
        local raw_count = tonumber(res.raw_count) or #entries
        -- Advance watermark from pre-filter raw max_created_at so disallowed-service bursts never stall progress.
        local hw_log = max_iso(cursor.hw_log, res.max_created_at)

        local by_inc_id: { [string]: { [string]: any } } = {}
        local order: { string } = {}
        for _, entry in ipairs(entries) do
            if type(entry) == "table" then
                local et = entry :: { [string]: any }
                hw_log = max_iso(hw_log, et.created_at)
                local inc = type(et.incident) == "table" and (et.incident :: { [string]: any }) or nil
                if inc then
                    local item = incident_to_item(inc)
                    if item then
                        local st_ok = not status_set or status_set[string.lower(tostring(inc.status or ""))] == true
                        local ur_ok = not urgency_set or urgency_set[string.lower(tostring(inc.urgency or ""))] == true
                        if st_ok and ur_ok then
                            local iid = tostring(item.payload.id)
                            local existing = by_inc_id[iid]
                            if not existing then
                                order[#order + 1] = iid
                                by_inc_id[iid] = item
                            elseif tostring(item.source_version or "") > tostring(existing.source_version or "") then
                                by_inc_id[iid] = item
                            end
                        end
                    end
                end
            end
        end

        local items: { any } = {}
        for _, iid in ipairs(order) do
            items[#items + 1] = by_inc_id[iid]
        end

        local has_more = res.more == true and raw_count > 0
        if has_more then
            local next_offset = offset + raw_count
            if next_offset + limit > MAX_PAGINATION_WINDOW then
                return data_failure(
                    "provider_error",
                    "PagerDuty pagination_limit_exceeded: log_entries delta exceeds 10000 items",
                    false,
                    "flow"
                ), nil
            end
            local out: { [string]: any } = {
                success = true,
                items = items,
                next_cursor = {
                    mode = "log_entries",
                    since = log_since,
                    poll_until = poll_until,
                    offset = next_offset,
                    hw_log = hw_log,
                },
                has_more = true,
                coverage = { mode = "delta" },
            }
            if #items == 0 then
                out.retry_after_ms = EMPTY_PAGE_RETRY_MS
            end
            return out, nil
        end

        local committed_since = clamp_lookback_since(max_iso(hw_log, poll_until), backfill_since)
        return {
            success = true,
            items = items,
            next_cursor = {
                mode = "log_entries",
                since = committed_since,
            },
            has_more = false,
            coverage = { mode = "delta" },
        }, nil
    end

    if mode ~= "backfill" then
        return data_failure("invalid_config", "Unsupported cursor.mode: " .. mode, false, "flow"), nil
    end

    -- Pin started_at on backfill start so transitioning to log_entries never uses a
    -- stale open incident's months-old activity timestamp.
    local started_at = ""
    if cursor.started_at ~= nil and trim(cursor.started_at) ~= "" then
        local parsed_s = parse_rfc3339_strict(cursor.started_at)
        if not parsed_s then
            return data_failure("invalid_config", "cursor.started_at must be a valid RFC3339 timestamp", false, "flow"), nil
        end
        started_at = parsed_s :: string
    else
        started_at = now_fn()
    end

    local res, err = svc.list_incidents(conn_id, {
        statuses = statuses,
        urgencies = urgencies,
        service_ids = service_ids,
        date_range = "all",
        sort_by = "created_at:desc",
        limit = limit,
        offset = offset,
    }, resolve_deadline(r), { include_cursor_meta = true })
    if err then
        return map_service_error(err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "list PagerDuty incidents"), nil
    end

    local inc_list = type(res.incidents) == "table" and (res.incidents :: { any }) or {}
    local raw_count = tonumber(res.raw_count) or #inc_list
    local items: { any } = {}
    for _, inc in ipairs(inc_list) do
        if type(inc) == "table" then
            local it = inc :: { [string]: any }
            local item = incident_to_item(it)
            if item and incident_passes_backfill(it, backfill_since) then
                items[#items + 1] = item
            end
        end
    end

    local has_more = res.more == true and raw_count > 0
    if has_more then
        local next_offset = offset + raw_count
        if next_offset + limit > MAX_PAGINATION_WINDOW then
            return data_failure(
                "provider_error",
                "PagerDuty pagination_limit_exceeded: backfill exceeds 10000 items; narrow service_ids/statuses filters",
                false,
                "flow"
            ), nil
        end
        local out: { [string]: any } = {
            success = true,
            items = items,
            next_cursor = {
                mode = "backfill",
                offset = next_offset,
                started_at = started_at,
            },
            has_more = true,
            coverage = { mode = "delta" },
        }
        if #items == 0 then
            out.retry_after_ms = EMPTY_PAGE_RETRY_MS
        end
        return out, nil
    end

    local next_since = clamp_lookback_since(started_at, backfill_since)
    return {
        success = true,
        items = items,
        next_cursor = {
            mode = "log_entries",
            since = next_since,
        },
        has_more = false,
        coverage = { mode = "delta" },
    }, nil
end

-- Dedicated reconciliation enumeration for pagerduty_incidents:
-- ALWAYS passes date_range="all" to GET /incidents with identical default statuses
-- and identical activity_norm >= backfill_since predicate as pull_incidents backfill.
function M.pull_incidents_keys(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local conn_id = resolve_connection_id(r, config, d)
    if conn_id == "" then
        return data_failure("invalid_config", "config.connection_id is required", false, "flow"), nil
    end

    local backfill_val, bf_err = parse_backfill_since(config)
    if bf_err then
        return data_failure("invalid_config", bf_err, false, "flow"), nil
    end
    local backfill_since = backfill_val :: string

    local statuses, urgencies, service_ids, filt_err = parse_incident_filters(config)
    if filt_err then
        return data_failure("invalid_config", filt_err, false, "flow"), nil
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local offset_val, off_err = parse_offset(cursor.offset)
    if off_err then
        return data_failure("invalid_config", off_err, false, "flow"), nil
    end
    local offset = offset_val :: number
    local limit = clamp_limit(r.limit)
    if offset + limit > MAX_PAGINATION_WINDOW then
        return data_failure("provider_error", "PagerDuty pagination_limit_exceeded: offset + limit must be <= 10000", false, "flow"), nil
    end

    local svc = d.service or M._service
    local res, err = svc.list_incidents(conn_id, {
        statuses = statuses,
        urgencies = urgencies,
        service_ids = service_ids,
        date_range = "all",
        sort_by = "created_at:desc",
        limit = limit,
        offset = offset,
    }, resolve_deadline(r), { include_cursor_meta = true })
    if err then
        return map_service_error(err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "list PagerDuty incident keys"), nil
    end

    local inc_list = type(res.incidents) == "table" and (res.incidents :: { any }) or {}
    local raw_count = tonumber(res.raw_count) or #inc_list
    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, inc in ipairs(inc_list) do
        if type(inc) == "table" then
            local it = inc :: { [string]: any }
            local item = incident_to_item(it)
            if item and incident_passes_backfill(it, backfill_since) then
                keys[#keys + 1] = {
                    item_key = tostring(item.item_key),
                    dedup_key = tostring(item.dedup_key),
                }
            end
        end
    end
    sort_keys(keys)

    local has_more = res.more == true and raw_count > 0
    if has_more then
        local next_offset = offset + raw_count
        if next_offset + limit > MAX_PAGINATION_WINDOW then
            return data_failure(
                "provider_error",
                "PagerDuty pagination_limit_exceeded: reconcile key scan exceeds 10000 items",
                false,
                "flow"
            ), nil
        end
        local out: { [string]: any } = {
            success = true,
            keys = keys,
            next_cursor = { offset = next_offset },
            has_more = true,
            coverage = { mode = "delta" },
        }
        if #keys == 0 then
            out.retry_after_ms = EMPTY_PAGE_RETRY_MS
        end
        return out, nil
    end

    return {
        success = true,
        keys = keys,
        next_cursor = {},
        has_more = false,
        coverage = { mode = "delta" },
    }, nil
end

function M.pull_oncalls(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local conn_id = resolve_connection_id(r, config, d)
    if conn_id == "" then
        return data_failure("invalid_config", "config.connection_id is required", false, "flow"), nil
    end

    local schedule_ids, sc_err = parse_csv_or_list(config.schedule_ids, "config.schedule_ids")
    if sc_err then
        return data_failure("invalid_config", sc_err, false, "flow"), nil
    end
    local ep_ids, ep_err = parse_csv_or_list(config.escalation_policy_ids, "config.escalation_policy_ids")
    if ep_err then
        return data_failure("invalid_config", ep_err, false, "flow"), nil
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local offset_val, off_err = parse_offset(cursor.offset)
    if off_err then
        return data_failure("invalid_config", off_err, false, "flow"), nil
    end
    local offset = offset_val :: number
    local limit = clamp_limit(r.limit)
    if offset + limit > MAX_PAGINATION_WINDOW then
        return data_failure("provider_error", "PagerDuty pagination_limit_exceeded: offset + limit must be <= 10000", false, "flow"), nil
    end

    local now_fn = d.now_utc or M._now_utc
    local pass_key = trim(cursor.pass_key)
    if pass_key == "" then
        pass_key = "oncalls:" .. now_fn()
    end

    local earliest = config.earliest == true or string.lower(trim(config.earliest)) == "true"

    local svc = d.service or M._service
    local res, err = svc.list_oncalls(conn_id, {
        schedule_ids = schedule_ids,
        escalation_policy_ids = ep_ids,
        earliest = earliest,
        limit = limit,
        offset = offset,
    }, resolve_deadline(r))
    if err then
        return map_service_error(err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "list PagerDuty on-calls"), nil
    end

    local rows = type(res.oncalls) == "table" and (res.oncalls :: { any }) or {}
    local items: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local item = oncall_to_item(row :: { [string]: any })
            if item then
                items[#items + 1] = item
            end
        end
    end

    local has_more = res.more == true and #rows > 0
    if has_more then
        local next_offset = offset + #rows
        if next_offset + limit > MAX_PAGINATION_WINDOW then
            return data_failure(
                "provider_error",
                "PagerDuty pagination_limit_exceeded: on-calls result set exceeds 10000 items",
                false,
                "flow"
            ), nil
        end
    end

    local next_cursor: { [string]: any } = has_more
        and { offset = offset + #rows, pass_key = pass_key }
        or {}

    local scope_key = build_oncalls_scope_key(schedule_ids, ep_ids, earliest)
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

function M.pull_oncalls_keys(req: any, deps: any?): (any?, error?)
    local page, err = M.pull_oncalls(req, deps)
    if err or type(page) ~= "table" then return page, err end
    local pt = page :: { [string]: any }
    if pt.success ~= true then return pt, nil end
    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, item in ipairs(type(pt.items) == "table" and (pt.items :: { any }) or {}) do
        if type(item) == "table" then
            local it = item :: { [string]: any }
            keys[#keys + 1] = {
                item_key = tostring(it.item_key or ""),
                dedup_key = tostring(it.dedup_key or ""),
            }
        end
    end
    sort_keys(keys)
    pt.items = nil
    pt.keys = keys
    return pt, nil
end

return M

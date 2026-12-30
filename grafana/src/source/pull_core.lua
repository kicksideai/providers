-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementations for Grafana dashboards,
-- Alertmanager alerts, and annotations:
-- - grafana_dashboards: complete-pass GET /api/search pagination with
--   deterministic SHA-256 source_version and non-bricking page cursor.
-- - grafana_alerts: complete-pass Alertmanager v2 alerts snapshot with
--   deterministic RFC3339NANO+state source_version and non-bricking cursor.
-- - grafana_annotations: incremental millisecond-watermark pull via
--   GET /api/annotations with deterministic bounded seen_at_wm tie tracking.
-- - Dashboards and annotations provide reconcile.pull_keys; all three pass capacity-scoped
--   errors.RATE_LIMITED straight through as typed RPC errors.

local ctx = require("ctx")
local hash = require("hash")
local json = require("json")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")
local data_error = require("data_error")

local M = {}

local DEFAULT_LIMIT = 100
local MAX_LIMIT = 500
local MAX_SOURCE_ALERTS = 5000
local MAX_SEEN_AT_WM = 200
local MAX_INTERNAL_PAGES = 5
local EMPTY_PAGE_RETRY_AFTER_MS = 100
local FIXED_RFC3339NANO = "2006-01-02T15:04:05.000000000Z"

local VALID_ANNOTATION_TYPES: { [string]: boolean } = {
    annotation = true,
    alert = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.fixed_utc_version_ms(unix_ms: any): string
    local n = tonumber(unix_ms)
    if not n or n ~= n or n < 0 then n = 0 end
    local sec = math.floor(n / 1000)
    local rem_ms = math.floor(n) % 1000
    return time.unix(sec, rem_ms * 1000000):utc():format(FIXED_RFC3339NANO)
end

local function ms_to_rfc3339(unix_ms: any): string?
    local n = tonumber(unix_ms)
    if not n or n ~= n or n <= 0 then return nil end
    local sec = math.floor(n / 1000)
    return time.unix(sec, 0):utc():format(time.RFC3339)
end

local function rfc3339_to_fixed_version(raw: any): string
    if type(raw) == "string" and trim(raw) ~= "" then
        local parsed, err = time.parse(time.RFC3339, trim(raw))
        if not err and parsed then
            return parsed:utc():format(FIXED_RFC3339NANO)
        end
    end
    return M.fixed_utc_version_ms(0)
end

local function parse_since_ms(raw: any): (number?, string?)
    if raw == nil then return nil, nil end
    if type(raw) == "number" then
        if raw ~= raw or raw < 0 or raw ~= math.floor(raw) then
            return nil, "config.backfill_since must be a valid RFC3339 timestamp or non-negative Unix timestamp"
        end
        local v = math.floor(raw)
        return v < 100000000000 and (v * 1000) or v, nil
    end
    if type(raw) ~= "string" then
        return nil, "config.backfill_since must be an RFC3339 timestamp or Unix seconds/milliseconds"
    end
    local s = trim(raw)
    if s == "" then
        return nil, "config.backfill_since must not be empty or whitespace-only"
    end
    if s:match("^%d+$") then
        local n = tonumber(s)
        if n and n == n and n >= 0 and n < math.huge then
            local v = math.floor(n)
            return v < 100000000000 and (v * 1000) or v, nil
        end
        return nil, "config.backfill_since must be an RFC3339 timestamp or Unix seconds/milliseconds"
    end
    local parsed, p_err = time.parse(time.RFC3339, s)
    if p_err or not parsed then
        return nil, "config.backfill_since must be an RFC3339 timestamp or Unix seconds/milliseconds"
    end
    return math.floor(parsed:unix_nano() / 1000000), nil
end

local function resolve_component_id(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): string
    local cid = trim(deps.component_id)
    if cid == "" then cid = trim(ctx.get("component_id")) end
    if cid == "" then cid = trim(req.component_id) end
    if cid == "" then cid = trim(config.connection_id) end
    return cid
end

local function resolve_deadline(req: { [string]: any }): string?
    local d = ctx.get("deadline")
    if type(d) ~= "string" or d == "" then
        d = req.deadline
    end
    return (type(d) == "string" and d ~= "") and d or nil
end

local function is_deadline_elapsed(deadline: string?): boolean
    if type(deadline) ~= "string" or deadline == "" then return false end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then return false end
    return parsed:sub(time.now()):seconds() <= 0
end

local function resolve_limit(raw: any): number
    local n = math.floor(tonumber(raw) or DEFAULT_LIMIT)
    if n < 1 then return 1 end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return n
end

local function load_seen_at_wm(raw: any): { [string]: boolean }
    local out: { [string]: boolean } = {}
    if type(raw) ~= "table" then return out end
    local count = 0
    for k, v in pairs(raw :: { [any]: any }) do
        local id = ""
        if type(k) == "number" and type(v) == "string" then
            id = trim(v)
        elseif type(k) == "string" and v == true then
            id = trim(k)
        end
        if id ~= "" and not out[id] then
            out[id] = true
            count = count + 1
            if count >= MAX_SEEN_AT_WM then break end
        end
    end
    return out
end

local function encode_seen_at_wm(seen: { [string]: boolean }): { [string]: boolean }?
    local keys: { string } = {}
    for k, v in pairs(seen) do
        if v == true and type(k) == "string" and k ~= "" then
            keys[#keys + 1] = k
        end
    end
    if #keys == 0 then return nil end
    table.sort(keys)
    local out: { [string]: boolean } = {}
    local start_idx = 1
    if #keys > MAX_SEEN_AT_WM then
        start_idx = #keys - MAX_SEEN_AT_WM + 1
    end
    for i = start_idx, #keys do
        out[keys[i]] = true
    end
    return out
end

local function handle_service_error(err: error): (any?, error?)
    if data_error.is_capacity_rate_limit(err) then
        return nil, err
    end
    if errors.is(err, errors.PERMISSION_DENIED) then
        return data_error.failure("permission_denied", tostring(err), false, "connection"), nil
    end
    if errors.is(err, errors.INVALID) then
        return data_error.invalid_config(tostring(err)), nil
    end
    if errors.is(err, errors.NOT_FOUND) then
        return data_error.failure("not_found", tostring(err), false, "connection"), nil
    end
    return data_error.failure("provider_unavailable", tostring(err), true, "provider"), nil
end

local function sha256_prefix(canonical: string): string
    local digest, err = hash.sha256(canonical)
    if err or type(digest) ~= "string" then
        return "v0"
    end
    return (digest :: string):sub(1, 24)
end

function M.dashboard_item(dash: { [string]: any }): { [string]: any }
    local uid = tostring(dash.uid or "")
    local sorted_tags: { string } = {}
    if type(dash.tags) == "table" then
        for _, t in ipairs(dash.tags :: { any }) do
            if type(t) == "string" then sorted_tags[#sorted_tags + 1] = t end
        end
        table.sort(sorted_tags)
    end
    local canonical = table.concat({
        uid,
        tostring(dash.title or ""),
        tostring(dash.folder_uid or ""),
        tostring(dash.url or ""),
        dash.is_starred == true and "1" or "0",
        table.concat(sorted_tags, ","),
    }, "|")
    local source_version = "sha256:" .. sha256_prefix(canonical)
    local key = "grafana:dashboard:" .. uid
    return {
        item_key = key,
        dedup_key = key .. ":" .. source_version,
        op = "upsert",
        source_version = source_version,
        payload = {
            provider = "grafana",
            id = dash.id,
            uid = uid,
            title = dash.title,
            type = dash.type,
            url = dash.url,
            folder_id = dash.folder_id,
            folder_uid = dash.folder_uid,
            folder_title = dash.folder_title,
            is_starred = dash.is_starred == true,
            tags = sorted_tags,
        },
    }
end

-- Produces a deterministic canonical string over a flat key/value table by
-- sorting keys lexicographically before encoding so multi-label alerts never
-- suffer nondeterministic Lua hash-table iteration churn.
local function canonical_kv_string(tbl: any): string
    if type(tbl) ~= "table" then return "{}" end
    local keys: { string } = {}
    for k, _ in pairs(tbl :: { [any]: any }) do
        keys[#keys + 1] = tostring(k)
    end
    table.sort(keys)
    local parts: { string } = {}
    for _, k in ipairs(keys) do
        local v = (tbl :: { [any]: any })[k]
        local ek = json.encode(k) or k
        local ev = json.encode(v) or tostring(v)
        parts[#parts + 1] = ek .. ":" .. ev
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

function M.alert_item(alert: { [string]: any }): { [string]: any }
    local fp = tostring(alert.fingerprint or "")
    local ts_ver = rfc3339_to_fixed_version(alert.updated_at or alert.starts_at)
    local state = tostring(alert.state or "unknown")
    local labels_enc = canonical_kv_string(alert.labels)
    local source_version = ts_ver .. ":" .. state .. ":" .. sha256_prefix(labels_enc)
    local key = "grafana:alert:" .. fp
    return {
        item_key = key,
        dedup_key = key .. ":" .. source_version,
        op = "upsert",
        source_version = source_version,
        occurred_at = alert.starts_at,
        observed_at = alert.updated_at or alert.starts_at,
        payload = {
            provider = "grafana",
            fingerprint = fp,
            state = alert.state,
            starts_at = alert.starts_at,
            ends_at = alert.ends_at,
            updated_at = alert.updated_at,
            generator_url = alert.generator_url,
            labels = alert.labels or {},
            annotations = alert.annotations or {},
            silenced_by = alert.silenced_by or {},
            inhibited_by = alert.inhibited_by or {},
            receivers = alert.receivers or {},
        },
    }
end

local function annotation_eff_ms(ann: { [string]: any }): number
    local t_start = math.floor(tonumber(ann.time_ms) or 0)
    local t_end = math.floor(tonumber(ann.time_end_ms) or 0)
    return t_end > t_start and t_end or t_start
end

function M.annotation_item(ann: { [string]: any }): { [string]: any }
    local id = tostring(ann.id or "")
    local time_ms = tonumber(ann.time_ms) or 0
    local eff_ms = annotation_eff_ms(ann)
    local source_version = M.fixed_utc_version_ms(eff_ms)
    local key = "grafana:annotation:" .. id
    return {
        item_key = key,
        dedup_key = key .. ":" .. source_version,
        op = "upsert",
        source_version = source_version,
        occurred_at = ms_to_rfc3339(time_ms),
        observed_at = ms_to_rfc3339(eff_ms),
        payload = {
            provider = "grafana",
            id = id,
            dashboard_id = ann.dashboard_id,
            dashboard_uid = ann.dashboard_uid,
            panel_id = ann.panel_id,
            time_ms = ann.time_ms,
            time_end_ms = ann.time_end_ms,
            text = ann.text,
            type = ann.type,
            new_state = ann.new_state,
            prev_state = ann.prev_state,
            login = ann.login,
            email = ann.email,
            tags = ann.tags or {},
        },
    }
end

function M.pull_dashboards(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = resolve_component_id(r, config, d)
    if component_id == "" then
        return data_error.invalid_config("Grafana connection_id is required"), nil
    end

    local folder_uid, fl_err = url_guard.opt_uid(config.folder_uid, "config.folder_uid")
    if fl_err then return data_error.invalid_config(tostring(fl_err)), nil end
    local tag_filter, tag_err = url_guard.opt_string(config.tag, "config.tag", 128)
    if tag_err then return data_error.invalid_config(tostring(tag_err)), nil end
    local query_filter, q_err = url_guard.opt_string(config.query, "config.query", 256)
    if q_err then return data_error.invalid_config(tostring(q_err)), nil end

    local limit = resolve_limit(r.limit)
    local deadline = resolve_deadline(r)
    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}

    local page = math.floor(tonumber(cursor.page) or 1)
    if page < 1 then page = 1 end
    local pass_key = type(cursor.pass_key) == "string" and cursor.pass_key ~= "" and cursor.pass_key
        or ("dashboards:" .. tostring(time.now():unix_nano()))
    local scope_key = "folder:" .. (folder_uid or "*") .. "|tag:" .. (tag_filter or "*") .. "|q:" .. (query_filter or "*")

    local items: { any } = {}
    local next_page: number? = nil

    for _step = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_error.failure("provider_unavailable", "list Grafana dashboards: pull deadline elapsed", true, "provider"), nil
        end

        local res, s_err = svc.list_dashboards(component_id, {
            type = "dash-db",
            folder_uid = folder_uid,
            tag = tag_filter,
            query = query_filter,
            page = page,
            limit = limit,
        }, deadline)
        if s_err then
            return handle_service_error(s_err)
        end
        if type(res) ~= "table" or res.success ~= true then
            return data_error.from_result(res, "list Grafana dashboards"), nil
        end

        local rows = type(res.dashboards) == "table" and (res.dashboards :: { any }) or {}
        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local dash = raw :: { [string]: any }
                if trim(dash.uid) ~= "" then
                    items[#items + 1] = M.dashboard_item(dash)
                end
            end
        end

        if res.has_more == true then
            next_page = page + 1
        else
            next_page = nil
        end

        if #items > 0 or not next_page then
            break
        end
        page = next_page :: number
    end

    local has_more = next_page ~= nil
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = {
            page = next_page,
            pass_key = pass_key,
        }
    else
        next_cursor = {
            page = 1,
        }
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
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

function M.pull_alerts(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = resolve_component_id(r, config, d)
    if component_id == "" then
        return data_error.invalid_config("Grafana connection_id is required"), nil
    end

    if config.active ~= nil and type(config.active) ~= "boolean" then
        return data_error.invalid_config("config.active must be a boolean"), nil
    end
    if config.silenced ~= nil and type(config.silenced) ~= "boolean" then
        return data_error.invalid_config("config.silenced must be a boolean"), nil
    end
    local filter_str, fl_err = url_guard.opt_string(config.filter, "config.filter", 256)
    if fl_err then return data_error.invalid_config(tostring(fl_err)), nil end

    local limit = resolve_limit(r.limit)
    local deadline = resolve_deadline(r)
    if is_deadline_elapsed(deadline) then
        return data_error.failure("provider_unavailable", "list Grafana alerts: pull deadline elapsed", true, "provider"), nil
    end

    local fetch_fn = type(svc.list_alerts_for_source) == "function" and svc.list_alerts_for_source or svc.list_alerts
    local res, s_err = fetch_fn(component_id, {
        active = config.active,
        silenced = config.silenced,
        filter = filter_str and { filter_str :: string } or nil,
        limit = MAX_SOURCE_ALERTS,
    }, deadline)
    if s_err then
        return handle_service_error(s_err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return data_error.from_result(res, "list Grafana alerts"), nil
    end

    -- NEVER claim complete snapshot coverage when upstream alerts were truncated.
    if res.truncated == true then
        return data_error.failure(
            "provider_unavailable",
            "list Grafana alerts: alert snapshot truncated (" .. tostring(res.total_count or "unknown")
                .. " alerts exceed safe snapshot cap); refusing incomplete reconcile snapshot",
            true,
            "provider"
        ), nil
    end

    local rows: { { [string]: any } } = {}
    for _, raw in ipairs(type(res.alerts) == "table" and (res.alerts :: { any }) or {}) do
        if type(raw) == "table" and trim((raw :: { [string]: any }).fingerprint) ~= "" then
            rows[#rows + 1] = raw :: { [string]: any }
        end
    end
    table.sort(rows, function(a: { [string]: any }, b: { [string]: any }): boolean
        return tostring(a.fingerprint or "") < tostring(b.fingerprint or "")
    end)

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    -- Alerts resolve between pages, so the cursor names the last fingerprint sent.
    local after = trim(cursor.after)
    local pass_key = type(cursor.pass_key) == "string" and cursor.pass_key ~= "" and cursor.pass_key
        or ("alerts:" .. tostring(time.now():unix_nano()))
    local scope_key = "active:" .. tostring(config.active) .. "|silenced:" .. tostring(config.silenced) .. "|filter:" .. (filter_str or "*")

    local items: { any } = {}
    local has_more = false
    local last = after
    for _, row in ipairs(rows) do
        local fingerprint = tostring(row.fingerprint)
        if fingerprint > after then
            if #items == limit then
                has_more = true
                break
            end
            items[#items + 1] = M.alert_item(row)
            last = fingerprint
        end
    end

    local next_cursor: { [string]: any } = {}
    if has_more then
        next_cursor = { after = last, pass_key = pass_key }
    end

    return {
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
    }, nil
end

function M.pull_annotations(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = resolve_component_id(r, config, d)
    if component_id == "" then
        return data_error.invalid_config("Grafana connection_id is required"), nil
    end

    local dashboard_uid, du_err = url_guard.opt_uid(config.dashboard_uid, "config.dashboard_uid")
    if du_err then return data_error.invalid_config(tostring(du_err)), nil end
    local tag_filter, tag_err = url_guard.opt_string(config.tag, "config.tag", 128)
    if tag_err then return data_error.invalid_config(tostring(tag_err)), nil end
    local ann_type, at_err = url_guard.opt_string(config.type, "config.type", 32)
    if at_err then return data_error.invalid_config(tostring(at_err)), nil end
    if ann_type then
        local lower = (ann_type :: string):lower()
        if not VALID_ANNOTATION_TYPES[lower] then
            return data_error.invalid_config("config.type must be 'annotation' or 'alert'"), nil
        end
        ann_type = lower
    end
    local backfill_ms, bf_err = parse_since_ms(config.backfill_since)
    if bf_err then return data_error.invalid_config(bf_err), nil end

    local limit = resolve_limit(r.limit)
    local deadline = resolve_deadline(r)
    if is_deadline_elapsed(deadline) then
        return data_error.failure("provider_unavailable", "list Grafana annotations: pull deadline elapsed", true, "provider"), nil
    end

    -- Grafana GET /api/annotations orders rows DESC (epoch_end DESC, epoch DESC LIMIT ?).
    -- Paginate with a backward to_ms walk anchored at pass_floor_ms and commit
    -- watermark_ms = pass_max_ms ONLY once the pass reaches pass_floor_ms so older
    -- rows are never silently dropped when total > limit.
    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local prev_wm = math.floor(tonumber(cursor.watermark_ms) or 0)
    local prev_seen = load_seen_at_wm(cursor.seen_at_wm)

    local in_pass = cursor.walk_to_ms ~= nil and tonumber(cursor.walk_to_ms) ~= nil
    local pass_floor_ms: number
    local walk_to_ms: number? = nil
    local seen_at_walk_to: { [string]: boolean } = {}
    local pass_max_ms: number
    local seen_at_pass_max: { [string]: boolean } = {}

    if in_pass then
        pass_floor_ms = math.floor(tonumber(cursor.pass_floor_ms) or math.max(prev_wm, backfill_ms or 0))
        walk_to_ms = math.floor(tonumber(cursor.walk_to_ms) or 0)
        seen_at_walk_to = load_seen_at_wm(cursor.seen_at_walk_to)
        pass_max_ms = math.floor(tonumber(cursor.pass_max_ms) or pass_floor_ms)
        seen_at_pass_max = load_seen_at_wm(cursor.seen_at_pass_max)
    else
        pass_floor_ms = math.max(prev_wm, backfill_ms or 0)
        pass_max_ms = pass_floor_ms
        if pass_floor_ms == prev_wm then
            for k, v in pairs(prev_seen) do
                seen_at_pass_max[k] = v
            end
        end
    end

    local res, s_err = svc.list_annotations(component_id, {
        from_ms = pass_floor_ms > 0 and pass_floor_ms or nil,
        to_ms = walk_to_ms,
        dashboard_uid = dashboard_uid,
        tags = tag_filter and { tag_filter :: string } or nil,
        type = ann_type,
        limit = limit,
    }, deadline)
    if s_err then
        return handle_service_error(s_err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return data_error.from_result(res, "list Grafana annotations"), nil
    end

    local rows: { { [string]: any } } = {}
    for _, raw in ipairs(type(res.annotations) == "table" and (res.annotations :: { any }) or {}) do
        if type(raw) == "table" and trim((raw :: { [string]: any }).id) ~= "" then
            rows[#rows + 1] = raw :: { [string]: any }
        end
    end
    -- Sort deterministically descending by (eff_ms DESC, numeric id DESC) matching
    -- Grafana's epoch_end DESC, epoch DESC ordering (handles region annotations cleanly).
    table.sort(rows, function(a: { [string]: any }, b: { [string]: any }): boolean
        local ea = annotation_eff_ms(a)
        local eb = annotation_eff_ms(b)
        if ea ~= eb then return ea > eb end
        local sa = tostring(a.id or "")
        local sb = tostring(b.id or "")
        local na = tonumber(sa)
        local nb = tonumber(sb)
        if na ~= nil and nb ~= nil and na ~= nb then
            return na > nb
        end
        return sa > sb
    end)

    local items: { any } = {}
    local min_eff_ms: number? = nil
    local min_eff_ids: { [string]: boolean } = {}

    for _, row in ipairs(rows) do
        local id = trim(row.id)
        local eff = annotation_eff_ms(row)

        if min_eff_ms == nil or eff < (min_eff_ms :: number) then
            min_eff_ms = eff
            min_eff_ids = { [id] = true }
        elseif eff == min_eff_ms then
            min_eff_ids[id] = true
        end

        local skip = false
        if eff < pass_floor_ms then
            skip = true
        elseif eff == prev_wm and prev_seen[id] then
            skip = true
        elseif walk_to_ms ~= nil and eff > (walk_to_ms :: number) then
            skip = true
        elseif walk_to_ms ~= nil and eff == (walk_to_ms :: number) and seen_at_walk_to[id] then
            skip = true
        end

        -- Advance pass_max_ms / seen_at_pass_max ONLY for emitted rows so a
        -- mid-pass region annotation with time <= walk_to_ms and timeEnd > page-1
        -- pass_max_ms never poisons the committed watermark or drops un-emitted rows.
        if not skip then
            if eff > pass_max_ms then
                pass_max_ms = eff
                seen_at_pass_max = { [id] = true }
            elseif eff == pass_max_ms then
                seen_at_pass_max[id] = true
            end
            items[#items + 1] = M.annotation_item(row)
        end
    end

    local has_more = false
    local next_walk_to: number? = nil
    local next_seen_walk_to: { [string]: boolean } = {}

    if #rows >= limit and min_eff_ms ~= nil then
        local floor_hit = (min_eff_ms :: number) < pass_floor_ms
        if not floor_hit then
            if walk_to_ms ~= nil and (min_eff_ms :: number) >= (walk_to_ms :: number) then
                -- Full page could not descend strictly below walk_to_ms (e.g., >= limit
                -- overlapping region annotations or identical-millisecond annotations).
                -- Fail closed cleanly instead of stepping 1 ms at a time or silently
                -- dropping interior annotations with has_more=false.
                return data_error.failure(
                    "stalled",
                    "list Grafana annotations: descending pagination stalled at to_ms=" .. tostring(walk_to_ms)
                        .. " (overlapping region or same-millisecond annotations saturate limit=" .. tostring(limit)
                        .. "; increase pull limit)",
                    false,
                    "flow"
                ), nil
            else
                has_more = true
                next_walk_to = min_eff_ms
                next_seen_walk_to = min_eff_ids
            end
        end
    end

    local next_cursor: { [string]: any }
    if has_more then
        -- Keep committed watermark_ms at prev_wm until the backward walk finishes.
        next_cursor = {
            watermark_ms = prev_wm,
            seen_at_wm = encode_seen_at_wm(prev_seen),
            pass_floor_ms = pass_floor_ms,
            pass_max_ms = pass_max_ms,
            seen_at_pass_max = encode_seen_at_wm(seen_at_pass_max),
            walk_to_ms = next_walk_to,
            seen_at_walk_to = encode_seen_at_wm(next_seen_walk_to),
        }
    else
        local committed_wm = math.max(prev_wm, pass_max_ms)
        local committed_seen = committed_wm == pass_max_ms and seen_at_pass_max or prev_seen
        next_cursor = {
            watermark_ms = committed_wm,
            seen_at_wm = encode_seen_at_wm(committed_seen),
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
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

local function to_keys_page(page: any?, pull_err: error?): (any?, error?)
    if pull_err then return nil, pull_err end
    if type(page) ~= "table" or page.success ~= true then return page, nil end
    local keys: { any } = {}
    for _, item in ipairs(type(page.items) == "table" and (page.items :: { any }) or {}) do
        if type(item) == "table" then
            local it = item :: { [string]: any }
            keys[#keys + 1] = {
                item_key = it.item_key,
                dedup_key = it.dedup_key,
            }
        end
    end
    page.items = nil
    page.keys = keys
    return page, nil
end

-- Items missing from a key listing are deleted at the destination, so the listings
-- drop every filter an item can stop matching after it is delivered.
local function without(req: any, names: { string }): { [string]: any }
    local r: { [string]: any } = {}
    for k, v in pairs(type(req) == "table" and (req :: { [string]: any }) or {}) do
        r[k] = v
    end
    local config: { [string]: any } = {}
    for k, v in pairs(type(r.config) == "table" and (r.config :: { [string]: any }) or {}) do
        config[k] = v
    end
    for _, name in ipairs(names) do
        config[name] = nil
    end
    r.config = config
    return r
end

function M.pull_dashboards_keys(req: any, opts: any?, deps: any?): (any?, error?)
    local page, err = M.pull_dashboards(without(req, { "folder_uid", "tag", "query" }), opts, deps)
    return to_keys_page(page, err)
end

function M.pull_annotations_keys(req: any, opts: any?, deps: any?): (any?, error?)
    local page, err = M.pull_annotations(without(req, { "tag", "backfill_since" }), opts, deps)
    return to_keys_page(page, err)
end

return M

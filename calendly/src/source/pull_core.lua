-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable and reconcile.pull_keys implementation for all 3
-- Calendly scheduling sources using non-lossy complete-pass enumeration:
--   1. calendly_scheduled_events (complete paginated pass over configured or default bounded time window)
--   2. calendly_event_types (complete paginated pass with pass_key + scope_key)
--   3. calendly_invitees (complete paginated pass across scheduled events in window, skipping events with invitees_counter.total == 0)
--
-- Why complete-pass (instead of start_time/created_at watermarks):
--   Calendly GET /scheduled_events cannot filter by updated_at, and events are
--   frequently booked, rescheduled, or canceled out of start_time order.
--   Similarly, invitees on older events can be canceled or marked no-show after
--   newer invitees are created. Complete-pass enumeration with monotonic
--   fixed-width UTC RFC3339NANO + status/no_show source_version guarantees zero
--   silent data loss while engine dedup skips unchanged records.

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100
local EMPTY_PAGE_RETRY_MS = 250
local DEFAULT_LOOKBACK_DAYS = 90
local DEFAULT_LOOKAHEAD_DAYS = 365

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function data_failure(
    code: string,
    message: string,
    retriable: boolean,
    scope: string,
    retry_after_ms: number?,
    provider_code: string?
): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then err_obj.auth_expired = true end
    if type(provider_code) == "string" and provider_code ~= "" then
        err_obj.provider_code = provider_code
    end
    if type(retry_after_ms) == "number" and retry_after_ms >= 0 then
        err_obj.retry_after_ms = math.floor(retry_after_ms)
    end
    return { success = false, error = err_obj }
end

local function failure_from_api(res: any, action: string): { [string]: any }
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "Calendly request failed")
    local retry_ms = tonumber(r.retry_after_ms)
    local pcode = type(r.provider_code) == "string" and r.provider_code or nil
    if r.error_kind == "needs_reauth" or status == 401 then
        return data_failure("auth_expired", msg, false, "connection", nil, pcode)
    end
    if r.error_kind == "invalid_response" then
        return data_failure("provider_unavailable", msg, true, "provider", retry_ms, pcode)
    end
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "provider", retry_ms or 1000, pcode)
    end
    if status == 400 or status == 422 then return data_failure("invalid_request", msg, false, "flow", nil, pcode) end
    if status == 403 then return data_failure("permission_denied", msg, false, "flow", nil, pcode) end
    if status == 404 then return data_failure("not_found", msg, false, "flow", nil, pcode) end
    if status >= 500 or status == 0 then return data_failure("provider_unavailable", msg, true, "provider", retry_ms, pcode) end
    return data_failure("provider_error", msg, true, "provider", retry_ms, pcode)
end

-- Passes capacity-scoped errors.RATE_LIMITED and non-reauth PERMISSION_DENIED
-- through as typed RPC errors (nil, err).
local function map_service_error(err: error): (any?, error?)
    if errors.is(err, errors.PERMISSION_DENIED) then
        local det = err:details()
        if type(det) == "table" and (det :: { [string]: any }).code == "needs_reauth" then
            return data_failure("auth_expired", tostring(err), false, "connection"), nil
        end
        return nil, err
    end
    if errors.is(err, errors.RATE_LIMITED) then return nil, err end
    if errors.is(err, errors.NOT_FOUND) then return data_failure("not_found", tostring(err), false, "connection"), nil end
    if errors.is(err, errors.INVALID) then return data_failure("invalid_config", tostring(err), false, "flow"), nil end
    return data_failure("provider_unavailable", tostring(err), true, "provider"), nil
end

local function resolve_connection_id(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): (string?, { [string]: any }?)
    local deps_cid = trim(deps.component_id)
    local ctx_cid = trim(M._ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(req.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return nil, data_failure("permission_denied", "config.connection_id does not match the bound component_id", false, "flow")
        end
    end

    local cid = ambient_cid
    if cid == "" then cid = req_cid end
    if cid == "" then cid = cfg_cid end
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
    if type(raw) == "boolean" or n ~= n or n < 1 then return DEFAULT_LIMIT end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return math.floor(n)
end

local function scope_id_from_uri(scope_uri: any): string
    if type(scope_uri) == "string" then
        local tail = scope_uri:match("/([A-Za-z0-9_%-]+)$")
        if tail and tail ~= "" then return tail end
    end
    return "default"
end

local function validate_opt_token(raw: any, label: string): (string?, string?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, label .. " must be a string"
    end
    if raw:find("[%c%s]") then
        return nil, label .. " must not contain whitespace or control characters"
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 512 then return nil, label .. " exceeds maximum length" end
    return v, nil
end

-- Resolves and pins the scheduled-event scan window for a complete pass.
-- Uses configured min_start_time/max_start_time when present; when omitted,
-- applies a bounded default window [now - 90d, now + 365d] locked in cursor
-- across all pages of the same complete pass. Rejects min_start_time >= max_start_time.
local function resolve_event_window(config: { [string]: any }, cursor: { [string]: any }): (string?, string?, string?)
    local min_ts: string? = nil
    local min_t: any = nil
    local max_ts: string? = nil
    local max_t: any = nil

    if cursor.window_min_start_time ~= nil and trim(cursor.window_min_start_time) ~= "" then
        local ts, parsed, ts_err = url_guard.validate_rfc3339(cursor.window_min_start_time, "cursor.window_min_start_time")
        if not ts then return nil, nil, tostring(ts_err) end
        min_ts, min_t = ts, parsed
    elseif config.min_start_time ~= nil and trim(config.min_start_time) ~= "" then
        local ts, parsed, ts_err = url_guard.validate_rfc3339(config.min_start_time, "config.min_start_time")
        if not ts then return nil, nil, tostring(ts_err) end
        min_ts, min_t = ts, parsed
    else
        local now_unix = time.now():unix()
        local def_t = time.unix(now_unix - DEFAULT_LOOKBACK_DAYS * 86400, 0):utc()
        min_ts, min_t = def_t:format(time.RFC3339), def_t
    end

    if cursor.window_max_start_time ~= nil and trim(cursor.window_max_start_time) ~= "" then
        local ts, parsed, ts_err = url_guard.validate_rfc3339(cursor.window_max_start_time, "cursor.window_max_start_time")
        if not ts then return nil, nil, tostring(ts_err) end
        max_ts, max_t = ts, parsed
    elseif config.max_start_time ~= nil and trim(config.max_start_time) ~= "" then
        local ts, parsed, ts_err = url_guard.validate_rfc3339(config.max_start_time, "config.max_start_time")
        if not ts then return nil, nil, tostring(ts_err) end
        max_ts, max_t = ts, parsed
    else
        local now_unix = time.now():unix()
        local def_t = time.unix(now_unix + DEFAULT_LOOKAHEAD_DAYS * 86400, 0):utc()
        max_ts, max_t = def_t:format(time.RFC3339), def_t
    end

    if min_t and max_t and (max_t :: any):sub(min_t):seconds() <= 0 then
        return nil, nil, "min_start_time must be strictly before max_start_time"
    end

    return min_ts, max_ts, nil
end

-- Computes the 1-based start index within an events page using UUID-anchored
-- resume state (resume_event_uuid for mid-invitee-page continuation, or
-- after_event_uuid for continuing after a completed event). If an earlier
-- event disappears mid-pass, scanning by UUID + start_time avoids shifting
-- and skipping the next event.
local function find_invitee_resume_position(
    events: { any },
    resume_event_uuid: string?,
    after_event_uuid: string?,
    after_event_start_time: string?,
    invitee_page_token: string?
): (number, string?)
    if resume_event_uuid ~= nil then
        for i, raw in ipairs(events) do
            if type(raw) == "table" and trim((raw :: { [string]: any }).uuid) == resume_event_uuid then
                return i, invitee_page_token
            end
        end
        -- The in-progress event disappeared mid-pass: drop its invitee_page_token
        -- and continue from the first event at or after after_event_start_time.
        if after_event_start_time ~= nil and after_event_start_time ~= "" then
            for i, raw in ipairs(events) do
                if type(raw) == "table" then
                    local st = url_guard.normalize_rfc3339nano_utc((raw :: { [string]: any }).start_time) or ""
                    if st == "" or st >= after_event_start_time then
                        return i, nil
                    end
                end
            end
            return #events + 1, nil
        end
        return 1, nil
    end

    if after_event_uuid ~= nil then
        for i, raw in ipairs(events) do
            if type(raw) == "table" and trim((raw :: { [string]: any }).uuid) == after_event_uuid then
                return i + 1, nil
            end
        end
        -- The completed anchor event dropped out of the page: never shift past
        -- subsequent events! Skip only events strictly earlier than its start_time.
        if after_event_start_time ~= nil and after_event_start_time ~= "" then
            for i, raw in ipairs(events) do
                if type(raw) == "table" then
                    local st = url_guard.normalize_rfc3339nano_utc((raw :: { [string]: any }).start_time) or ""
                    if st == "" or st >= after_event_start_time then
                        return i, nil
                    end
                end
            end
            return #events + 1, nil
        end
        return 1, nil
    end

    return 1, invitee_page_token
end

local function scheduled_event_version(ev: { [string]: any }): (string, string)
    local norm_start = url_guard.normalize_rfc3339nano_utc(ev.start_time) or ""
    local norm_upd = url_guard.normalize_rfc3339nano_utc(ev.updated_at)
        or url_guard.normalize_rfc3339nano_utc(ev.created_at)
        or norm_start
    local status = type(ev.status) == "string" and ev.status ~= "" and ev.status or "unknown"
    local ver = (norm_upd ~= "" and norm_upd or "0000-00-00T00:00:00.000000000Z") .. "|" .. status
    return ver, norm_start
end

local function event_type_version(et: { [string]: any }): string
    local norm_upd = url_guard.normalize_rfc3339nano_utc(et.updated_at)
        or url_guard.normalize_rfc3339nano_utc(et.created_at)
        or ""
    local state = et.active == true and "active" or "inactive"
    return (norm_upd ~= "" and norm_upd or "0000-00-00T00:00:00.000000000Z") .. "|" .. state
end

local function invitee_version(inv: { [string]: any }): (string, string)
    local norm_created = url_guard.normalize_rfc3339nano_utc(inv.created_at) or ""
    local norm_upd = url_guard.normalize_rfc3339nano_utc(inv.updated_at) or norm_created
    local status = type(inv.status) == "string" and inv.status ~= "" and inv.status or "unknown"
    local ns = inv.no_show == true and "noshow" or "ok"
    local ver = (norm_upd ~= "" and norm_upd or "0000-00-00T00:00:00.000000000Z") .. "|" .. status .. "|" .. ns
    return ver, norm_created
end

-- ─── 1. calendly_scheduled_events (non-lossy complete pass) ─────────────

function M.pull_scheduled_events(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page_token, pt_err = validate_opt_token(cursor.page_token, "cursor.page_token")
    if pt_err then return data_failure("invalid_config", pt_err :: string, false, "flow"), nil end

    local win_min, win_max, win_err = resolve_event_window(config, cursor)
    if win_err then return data_failure("invalid_config", win_err, false, "flow"), nil end

    local pass_key = trim(cursor.pass_key)
    if pass_key == "" then
        pass_key = "se-" .. time.now():utc():format(url_guard.FIXED_RFC3339NANO_UTC)
    end

    local limit = clamp_limit(r.limit)
    local svc = d.service or M._service
    local res, err = svc.list_scheduled_events(conn_id, {
        organization = config.organization,
        user = config.user,
        min_start_time = win_min,
        max_start_time = win_max,
        status = config.status,
        sort = "start_time:asc",
        count = limit,
        page_token = page_token,
    }, resolve_deadline(r))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "pull Calendly scheduled events"), nil
    end

    local rt = res :: { [string]: any }
    local scope_id = scope_id_from_uri(rt.scope_uri)
    local events = type(rt.events) == "table" and (rt.events :: { any }) or {}
    local pag = type(rt.pagination) == "table" and (rt.pagination :: { [string]: any }) or {}
    local next_pt = type(pag.next_page_token) == "string" and pag.next_page_token ~= "" and pag.next_page_token or nil

    local items: { any } = {}
    for _, raw in ipairs(events) do
        if type(raw) == "table" then
            local ev = raw :: { [string]: any }
            local uuid = trim(ev.uuid)
            if uuid ~= "" then
                local ver, norm_start = scheduled_event_version(ev)
                local item_key = "calendly:" .. scope_id .. ":scheduled_events:" .. uuid
                local item: { [string]: any } = {
                    item_key = item_key,
                    dedup_key = item_key .. ":" .. ver,
                    op = "upsert",
                    source_version = ver,
                    payload = {
                        provider = "calendly",
                        resource = "calendly_scheduled_events",
                        uri = ev.uri,
                        uuid = uuid,
                        name = ev.name,
                        status = ev.status,
                        start_time = ev.start_time,
                        end_time = ev.end_time,
                        event_type = ev.event_type,
                        location_type = ev.location_type,
                        location = ev.location,
                        join_url = ev.join_url,
                        invitees_total = ev.invitees_total,
                        invitees_active = ev.invitees_active,
                        invitees_limit = ev.invitees_limit,
                        canceled_by = ev.canceled_by,
                        cancel_reason = ev.cancel_reason,
                        created_at = ev.created_at,
                        updated_at = ev.updated_at,
                    },
                }
                if norm_start ~= "" then item.occurred_at = norm_start end
                items[#items + 1] = item
            end
        end
    end

    local has_more = next_pt ~= nil
    local next_cursor: { [string]: any } = has_more and {
        page_token = next_pt,
        pass_key = pass_key,
        window_min_start_time = win_min,
        window_max_start_time = win_max,
    } or {}

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = "calendly:" .. scope_id,
            final = not has_more,
        },
    }
    if has_more and #items == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

function M.pull_scheduled_events_keys(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page_token, pt_err = validate_opt_token(cursor.page_token, "cursor.page_token")
    if pt_err then return data_failure("invalid_config", pt_err :: string, false, "flow"), nil end

    local win_min, win_max, win_err = resolve_event_window(config, cursor)
    if win_err then return data_failure("invalid_config", win_err, false, "flow"), nil end

    local svc = d.service or M._service
    local res, err = svc.list_scheduled_events(conn_id, {
        organization = config.organization,
        user = config.user,
        min_start_time = win_min,
        max_start_time = win_max,
        status = config.status,
        sort = "start_time:asc",
        count = clamp_limit(r.limit),
        page_token = page_token,
    }, resolve_deadline(r))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "list Calendly scheduled events keys"), nil
    end

    local rt = res :: { [string]: any }
    local scope_id = scope_id_from_uri(rt.scope_uri)
    local events = type(rt.events) == "table" and (rt.events :: { any }) or {}
    local pag = type(rt.pagination) == "table" and (rt.pagination :: { [string]: any }) or {}
    local next_pt = type(pag.next_page_token) == "string" and pag.next_page_token ~= "" and pag.next_page_token or nil

    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, raw in ipairs(events) do
        if type(raw) == "table" then
            local ev = raw :: { [string]: any }
            local uuid = trim(ev.uuid)
            if uuid ~= "" then
                local ver = scheduled_event_version(ev)
                local item_key = "calendly:" .. scope_id .. ":scheduled_events:" .. uuid
                keys[#keys + 1] = { item_key = item_key, dedup_key = item_key .. ":" .. ver }
            end
        end
    end
    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)

    local has_more = next_pt ~= nil
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and {
            page_token = next_pt,
            window_min_start_time = win_min,
            window_max_start_time = win_max,
        } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

-- ─── 2. calendly_event_types (complete pass) ────────────────────────────

function M.pull_event_types(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page_token, pt_err = validate_opt_token(cursor.page_token, "cursor.page_token")
    if pt_err then return data_failure("invalid_config", pt_err :: string, false, "flow"), nil end

    local pass_key = trim(cursor.pass_key)
    if pass_key == "" then
        pass_key = "et-" .. time.now():utc():format(url_guard.FIXED_RFC3339NANO_UTC)
    end

    local svc = d.service or M._service
    local res, err = svc.list_event_types(conn_id, {
        organization = config.organization,
        user = config.user,
        active = config.active,
        sort = "name:asc",
        count = clamp_limit(r.limit),
        page_token = page_token,
    }, resolve_deadline(r))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "pull Calendly event types"), nil
    end

    local rt = res :: { [string]: any }
    local scope_id = scope_id_from_uri(rt.scope_uri)
    local event_types = type(rt.event_types) == "table" and (rt.event_types :: { any }) or {}
    local pag = type(rt.pagination) == "table" and (rt.pagination :: { [string]: any }) or {}
    local next_pt = type(pag.next_page_token) == "string" and pag.next_page_token ~= "" and pag.next_page_token or nil

    local items: { any } = {}
    for _, raw in ipairs(event_types) do
        if type(raw) == "table" then
            local et = raw :: { [string]: any }
            local uuid = trim(et.uuid)
            if uuid ~= "" then
                local ver = event_type_version(et)
                local item_key = "calendly:" .. scope_id .. ":event_types:" .. uuid
                local norm_upd = url_guard.normalize_rfc3339nano_utc(et.updated_at)
                    or url_guard.normalize_rfc3339nano_utc(et.created_at)
                local item: { [string]: any } = {
                    item_key = item_key,
                    dedup_key = item_key .. ":" .. ver,
                    op = "upsert",
                    source_version = ver,
                    payload = {
                        provider = "calendly",
                        resource = "calendly_event_types",
                        uri = et.uri,
                        uuid = uuid,
                        name = et.name,
                        active = et.active == true,
                        slug = et.slug,
                        scheduling_url = et.scheduling_url,
                        duration = et.duration,
                        kind = et.kind,
                        type = et.type,
                        pooling_type = et.pooling_type,
                        booking_method = et.booking_method,
                        secret = et.secret == true,
                        admin_managed = et.admin_managed == true,
                        created_at = et.created_at,
                        updated_at = et.updated_at,
                    },
                }
                if norm_upd then item.occurred_at = norm_upd end
                items[#items + 1] = item
            end
        end
    end

    local has_more = next_pt ~= nil
    local next_cursor: { [string]: any } = has_more and {
        page_token = next_pt,
        pass_key = pass_key,
    } or {}

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = "calendly:" .. scope_id,
            final = not has_more,
        },
    }
    if has_more and #items == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

function M.pull_event_types_keys(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page_token, pt_err = validate_opt_token(cursor.page_token, "cursor.page_token")
    if pt_err then return data_failure("invalid_config", pt_err :: string, false, "flow"), nil end

    local svc = d.service or M._service
    local res, err = svc.list_event_types(conn_id, {
        organization = config.organization,
        user = config.user,
        active = config.active,
        sort = "name:asc",
        count = clamp_limit(r.limit),
        page_token = page_token,
    }, resolve_deadline(r))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "list Calendly event types keys"), nil
    end

    local rt = res :: { [string]: any }
    local scope_id = scope_id_from_uri(rt.scope_uri)
    local event_types = type(rt.event_types) == "table" and (rt.event_types :: { any }) or {}
    local pag = type(rt.pagination) == "table" and (rt.pagination :: { [string]: any }) or {}
    local next_pt = type(pag.next_page_token) == "string" and pag.next_page_token ~= "" and pag.next_page_token or nil

    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, raw in ipairs(event_types) do
        if type(raw) == "table" then
            local et = raw :: { [string]: any }
            local uuid = trim(et.uuid)
            if uuid ~= "" then
                local ver = event_type_version(et)
                local item_key = "calendly:" .. scope_id .. ":event_types:" .. uuid
                keys[#keys + 1] = { item_key = item_key, dedup_key = item_key .. ":" .. ver }
            end
        end
    end
    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)

    local has_more = next_pt ~= nil
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { page_token = next_pt } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

-- ─── 3. calendly_invitees (non-lossy complete pass across events) ───────

function M.pull_invitees(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local event_page_token, ept_err = validate_opt_token(cursor.event_page_token, "cursor.event_page_token")
    if ept_err then return data_failure("invalid_config", ept_err :: string, false, "flow"), nil end

    local invitee_page_token, ipt_err = validate_opt_token(cursor.invitee_page_token, "cursor.invitee_page_token")
    if ipt_err then return data_failure("invalid_config", ipt_err :: string, false, "flow"), nil end

    local after_event_uuid, aeu_err = validate_opt_token(cursor.after_event_uuid, "cursor.after_event_uuid")
    if aeu_err then return data_failure("invalid_config", aeu_err :: string, false, "flow"), nil end

    local resume_event_uuid, reu_err = validate_opt_token(cursor.resume_event_uuid, "cursor.resume_event_uuid")
    if reu_err then return data_failure("invalid_config", reu_err :: string, false, "flow"), nil end

    local after_event_start_time: string? = nil
    if cursor.after_event_start_time ~= nil and trim(cursor.after_event_start_time) ~= "" then
        local norm = url_guard.normalize_rfc3339nano_utc(cursor.after_event_start_time)
        if not norm then
            return data_failure("invalid_config", "cursor.after_event_start_time must be a valid RFC3339 timestamp", false, "flow"), nil
        end
        after_event_start_time = norm
    end

    local win_min, win_max, win_err = resolve_event_window(config, cursor)
    if win_err then return data_failure("invalid_config", win_err, false, "flow"), nil end

    local pass_key = trim(cursor.pass_key)
    if pass_key == "" then
        pass_key = "inv-" .. time.now():utc():format(url_guard.FIXED_RFC3339NANO_UTC)
    end

    local limit = clamp_limit(r.limit)
    local dl = resolve_deadline(r)
    local svc = d.service or M._service

    local ev_res, ev_err = svc.list_scheduled_events(conn_id, {
        organization = config.organization,
        user = config.user,
        min_start_time = win_min,
        max_start_time = win_max,
        status = config.status,
        sort = "start_time:asc",
        count = math.min(limit, 25),
        page_token = event_page_token,
    }, dl)
    if ev_err then return map_service_error(ev_err) end
    if type(ev_res) ~= "table" or (ev_res :: { [string]: any }).success ~= true then
        return failure_from_api(ev_res, "pull Calendly scheduled events for invitees"), nil
    end

    local ert = ev_res :: { [string]: any }
    local scope_id = scope_id_from_uri(ert.scope_uri)
    local events = type(ert.events) == "table" and (ert.events :: { any }) or {}
    local ev_pag = type(ert.pagination) == "table" and (ert.pagination :: { [string]: any }) or {}
    local next_ev_pt = type(ev_pag.next_page_token) == "string" and ev_pag.next_page_token ~= "" and ev_pag.next_page_token or nil

    local items: { any } = {}
    local resume_ev_pt: string? = nil
    local next_after_uuid: string? = nil
    local next_resume_uuid: string? = nil
    local next_after_start: string? = nil
    local resume_inv_pt: string? = nil
    local has_more = false

    local start_idx, cur_inv_pt = find_invitee_resume_position(
        events,
        resume_event_uuid,
        after_event_uuid,
        after_event_start_time,
        invitee_page_token
    )
    local last_completed_uuid = after_event_uuid
    local last_completed_start = after_event_start_time

    for idx = start_idx, #events do
        local ev = type(events[idx]) == "table" and (events[idx] :: { [string]: any }) or nil
        if ev and trim(ev.uuid) ~= "" then
            local ev_uuid = trim(ev.uuid)
            local ev_start = url_guard.normalize_rfc3339nano_utc(ev.start_time)
            -- Skip calling list_event_invitees when invitees_counter.total == 0.
            local total_inv = tonumber(ev.invitees_total)
            if total_inv ~= nil and total_inv == 0 then
                cur_inv_pt = nil
                last_completed_uuid = ev_uuid
                last_completed_start = ev_start or last_completed_start
            else
                local ev_uri = tostring(ev.uri or "")
                local remaining = limit - #items
                if remaining <= 0 then
                    has_more = true
                    resume_ev_pt = event_page_token
                    if cur_inv_pt ~= nil then
                        next_resume_uuid = ev_uuid
                        next_after_start = ev_start or last_completed_start
                        resume_inv_pt = cur_inv_pt
                    else
                        next_after_uuid = last_completed_uuid
                        next_after_start = last_completed_start
                    end
                    break
                end

                local inv_res, inv_err = svc.list_event_invitees(conn_id, {
                    event = ev_uri ~= "" and ev_uri or ev_uuid,
                    sort = "created_at:asc",
                    count = remaining,
                    page_token = cur_inv_pt,
                }, dl)
                if inv_err then return map_service_error(inv_err) end
                if type(inv_res) ~= "table" or (inv_res :: { [string]: any }).success ~= true then
                    return failure_from_api(inv_res, "pull Calendly invitees"), nil
                end

                local irt = inv_res :: { [string]: any }
                local invitees = type(irt.invitees) == "table" and (irt.invitees :: { any }) or {}
                local inv_pag = type(irt.pagination) == "table" and (irt.pagination :: { [string]: any }) or {}
                local next_inv_pt = type(inv_pag.next_page_token) == "string" and inv_pag.next_page_token ~= "" and inv_pag.next_page_token or nil

                for _, raw_inv in ipairs(invitees) do
                    if type(raw_inv) == "table" then
                        local inv = raw_inv :: { [string]: any }
                        local inv_uuid = trim(inv.uuid)
                        if inv_uuid ~= "" then
                            local ver, norm_created = invitee_version(inv)
                            local item_key = "calendly:" .. scope_id .. ":invitees:" .. ev_uuid .. ":" .. inv_uuid
                            local item: { [string]: any } = {
                                item_key = item_key,
                                dedup_key = item_key .. ":" .. ver,
                                op = "upsert",
                                source_version = ver,
                                payload = {
                                    provider = "calendly",
                                    resource = "calendly_invitees",
                                    uri = inv.uri,
                                    uuid = inv_uuid,
                                    event_uri = ev_uri,
                                    event_uuid = ev_uuid,
                                    email = inv.email,
                                    name = inv.name,
                                    first_name = inv.first_name,
                                    last_name = inv.last_name,
                                    status = inv.status,
                                    timezone = inv.timezone,
                                    rescheduled = inv.rescheduled == true,
                                    no_show = inv.no_show == true,
                                    no_show_uri = inv.no_show_uri,
                                    canceled_by = inv.canceled_by,
                                    cancel_reason = inv.cancel_reason,
                                    questions_and_answers = inv.questions_and_answers or {},
                                    tracking = inv.tracking,
                                    created_at = inv.created_at,
                                    updated_at = inv.updated_at,
                                },
                            }
                            if norm_created ~= "" then item.occurred_at = norm_created end
                            items[#items + 1] = item
                        end
                    end
                end

                if next_inv_pt ~= nil then
                    has_more = true
                    resume_ev_pt = event_page_token
                    next_resume_uuid = ev_uuid
                    next_after_start = ev_start or last_completed_start
                    resume_inv_pt = next_inv_pt
                    break
                end
                cur_inv_pt = nil
                last_completed_uuid = ev_uuid
                last_completed_start = ev_start or last_completed_start
            end
        end
    end

    if not has_more and next_ev_pt ~= nil then
        has_more = true
        resume_ev_pt = next_ev_pt
        next_after_uuid = nil
        next_resume_uuid = nil
        next_after_start = nil
        resume_inv_pt = nil
    end

    local next_cursor: { [string]: any } = {}
    if has_more then
        next_cursor.pass_key = pass_key
        next_cursor.window_min_start_time = win_min
        next_cursor.window_max_start_time = win_max
        if resume_ev_pt ~= nil then next_cursor.event_page_token = resume_ev_pt end
        if next_after_uuid ~= nil then next_cursor.after_event_uuid = next_after_uuid end
        if next_resume_uuid ~= nil then next_cursor.resume_event_uuid = next_resume_uuid end
        if next_after_start ~= nil then next_cursor.after_event_start_time = next_after_start end
        if resume_inv_pt ~= nil then next_cursor.invitee_page_token = resume_inv_pt end
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = "calendly:" .. scope_id,
            final = not has_more,
        },
    }
    if has_more and #items == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

function M.pull_invitees_keys(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local event_page_token, ept_err = validate_opt_token(cursor.event_page_token, "cursor.event_page_token")
    if ept_err then return data_failure("invalid_config", ept_err :: string, false, "flow"), nil end

    local invitee_page_token, ipt_err = validate_opt_token(cursor.invitee_page_token, "cursor.invitee_page_token")
    if ipt_err then return data_failure("invalid_config", ipt_err :: string, false, "flow"), nil end

    local after_event_uuid, aeu_err = validate_opt_token(cursor.after_event_uuid, "cursor.after_event_uuid")
    if aeu_err then return data_failure("invalid_config", aeu_err :: string, false, "flow"), nil end

    local resume_event_uuid, reu_err = validate_opt_token(cursor.resume_event_uuid, "cursor.resume_event_uuid")
    if reu_err then return data_failure("invalid_config", reu_err :: string, false, "flow"), nil end

    local after_event_start_time: string? = nil
    if cursor.after_event_start_time ~= nil and trim(cursor.after_event_start_time) ~= "" then
        local norm = url_guard.normalize_rfc3339nano_utc(cursor.after_event_start_time)
        if not norm then
            return data_failure("invalid_config", "cursor.after_event_start_time must be a valid RFC3339 timestamp", false, "flow"), nil
        end
        after_event_start_time = norm
    end

    local win_min, win_max, win_err = resolve_event_window(config, cursor)
    if win_err then return data_failure("invalid_config", win_err, false, "flow"), nil end

    local limit = clamp_limit(r.limit)
    local dl = resolve_deadline(r)
    local svc = d.service or M._service

    local ev_res, ev_err = svc.list_scheduled_events(conn_id, {
        organization = config.organization,
        user = config.user,
        min_start_time = win_min,
        max_start_time = win_max,
        status = config.status,
        sort = "start_time:asc",
        count = math.min(limit, 25),
        page_token = event_page_token,
    }, dl)
    if ev_err then return map_service_error(ev_err) end
    if type(ev_res) ~= "table" or (ev_res :: { [string]: any }).success ~= true then
        return failure_from_api(ev_res, "list Calendly scheduled events for invitee keys"), nil
    end

    local ert = ev_res :: { [string]: any }
    local scope_id = scope_id_from_uri(ert.scope_uri)
    local events = type(ert.events) == "table" and (ert.events :: { any }) or {}
    local ev_pag = type(ert.pagination) == "table" and (ert.pagination :: { [string]: any }) or {}
    local next_ev_pt = type(ev_pag.next_page_token) == "string" and ev_pag.next_page_token ~= "" and ev_pag.next_page_token or nil

    local keys: { { item_key: string, dedup_key: string } } = {}
    local has_more = false
    local next_cursor: { [string]: any } = {}

    local start_idx, cur_inv_pt = find_invitee_resume_position(
        events,
        resume_event_uuid,
        after_event_uuid,
        after_event_start_time,
        invitee_page_token
    )
    local last_completed_uuid = after_event_uuid
    local last_completed_start = after_event_start_time

    for idx = start_idx, #events do
        local ev = type(events[idx]) == "table" and (events[idx] :: { [string]: any }) or nil
        if ev and trim(ev.uuid) ~= "" then
            local ev_uuid = trim(ev.uuid)
            local ev_start = url_guard.normalize_rfc3339nano_utc(ev.start_time)
            local total_inv = tonumber(ev.invitees_total)
            if total_inv ~= nil and total_inv == 0 then
                cur_inv_pt = nil
                last_completed_uuid = ev_uuid
                last_completed_start = ev_start or last_completed_start
            else
                local ev_uri = tostring(ev.uri or "")
                local remaining = limit - #keys
                if remaining <= 0 then
                    has_more = true
                    next_cursor.window_min_start_time = win_min
                    next_cursor.window_max_start_time = win_max
                    if event_page_token then next_cursor.event_page_token = event_page_token end
                    if cur_inv_pt ~= nil then
                        next_cursor.resume_event_uuid = ev_uuid
                        if ev_start or last_completed_start then
                            next_cursor.after_event_start_time = ev_start or last_completed_start
                        end
                        next_cursor.invitee_page_token = cur_inv_pt
                    else
                        if last_completed_uuid then next_cursor.after_event_uuid = last_completed_uuid end
                        if last_completed_start then next_cursor.after_event_start_time = last_completed_start end
                    end
                    break
                end
                local inv_res, inv_err = svc.list_event_invitees(conn_id, {
                    event = ev_uri ~= "" and ev_uri or ev_uuid,
                    sort = "created_at:asc",
                    count = remaining,
                    page_token = cur_inv_pt,
                }, dl)
                if inv_err then return map_service_error(inv_err) end
                if type(inv_res) ~= "table" or (inv_res :: { [string]: any }).success ~= true then
                    return failure_from_api(inv_res, "list Calendly invitee keys"), nil
                end
                local irt = inv_res :: { [string]: any }
                local invitees = type(irt.invitees) == "table" and (irt.invitees :: { any }) or {}
                local inv_pag = type(irt.pagination) == "table" and (irt.pagination :: { [string]: any }) or {}
                local next_inv_pt = type(inv_pag.next_page_token) == "string" and inv_pag.next_page_token ~= "" and inv_pag.next_page_token or nil

                for _, raw_inv in ipairs(invitees) do
                    if type(raw_inv) == "table" then
                        local inv = raw_inv :: { [string]: any }
                        local inv_uuid = trim(inv.uuid)
                        if inv_uuid ~= "" then
                            local ver = invitee_version(inv)
                            local item_key = "calendly:" .. scope_id .. ":invitees:" .. ev_uuid .. ":" .. inv_uuid
                            keys[#keys + 1] = { item_key = item_key, dedup_key = item_key .. ":" .. ver }
                        end
                    end
                end

                if next_inv_pt ~= nil then
                    has_more = true
                    next_cursor.window_min_start_time = win_min
                    next_cursor.window_max_start_time = win_max
                    if event_page_token then next_cursor.event_page_token = event_page_token end
                    next_cursor.resume_event_uuid = ev_uuid
                    if ev_start or last_completed_start then
                        next_cursor.after_event_start_time = ev_start or last_completed_start
                    end
                    next_cursor.invitee_page_token = next_inv_pt
                    break
                end
                cur_inv_pt = nil
                last_completed_uuid = ev_uuid
                last_completed_start = ev_start or last_completed_start
            end
        end
    end

    if not has_more and next_ev_pt ~= nil then
        has_more = true
        next_cursor = {
            window_min_start_time = win_min,
            window_max_start_time = win_max,
            event_page_token = next_ev_pt,
        }
    end

    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)

    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = next_cursor,
        has_more = has_more,
    }
    if has_more and #keys == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

return M

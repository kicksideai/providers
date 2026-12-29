-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable and reconcile.pull_keys implementation for all 3
-- Zoom sources:
--   - zoom_meetings:   complete-pass paginated GET /v2/users/{userId}/meetings + reconcile.pull_keys
--   - zoom_recordings: automatic 30-day multi-window chunked GET /v2/users/{userId}/recordings
--                      + watermark + seen_at_wm deduplication + reconcile.pull_keys
--   - zoom_users:      complete-pass paginated GET /v2/users + reconcile.pull_keys
-- Enforces fixed-width UTC RFC3339NANO source_version, ambient component_id
-- precedence & mismatch checks, empty-page retry_after_ms when has_more=true,
-- and typed RPC pass-through for capacity-scoped errors.RATE_LIMITED.

local ctx = require("ctx")
local time = require("time")
local crypto = require("crypto")
local uuid = require("uuid")
local service = require("service")
local url_guard = require("url_guard")

local M = {}
M._service = service
M._ctx = ctx
M._now = function(): any
    return time.now():utc()
end

local DEFAULT_LIMIT = 100
local MAX_LIMIT = 300
local EMPTY_PAGE_RETRY_MS = 250
local FIXED_RFC3339NANO_UTC = "2006-01-02T15:04:05.000000000Z"
local DATE_LAYOUT = "2006-01-02"
local DEFAULT_RECORDINGS_LOOKBACK_DAYS = 29 -- single 30-day inclusive window [today - 29d, today]
local TRAILING_LOOKBACK_DAYS = 3 -- 72h trailing re-scan window for late-arriving cloud transcripts
local TRAILING_LOOKBACK_SECONDS = TRAILING_LOOKBACK_DAYS * 86400
local CHUNK_SPAN_DAYS = 29 -- inclusive 30 calendar days: [d, d + 29]
local MAX_SEEN_MAP = 5000
local VERSION_NS = "kickside.zoom.source.version"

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
    local out: { [string]: any } = { success = false, error = err_obj }
    if type(retry_after_ms) == "number" and retry_after_ms >= 0 then
        local ms = math.floor(retry_after_ms)
        err_obj.retry_after_ms = ms
        out.retry_after_ms = ms
    end
    return out
end

local function failure_from_api(res: any, action: string): { [string]: any }
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "Zoom request failed")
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

-- Normalizes RFC3339 / RFC3339NANO timestamps into fixed-width UTC RFC3339NANO.
function M.normalize_rfc3339nano_utc(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return nil end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed:utc():format(FIXED_RFC3339NANO_UTC)
    end
    return nil
end

local function fingerprint(parts: { string }): string
    local digest = crypto.hmac.sha256(VERSION_NS, table.concat(parts, "\0"))
    return string.lower(tostring(digest or "")):sub(1, 16)
end

local function date_parse_unix(date_str: string): number?
    local parsed, err = time.parse(DATE_LAYOUT, date_str)
    if err or not parsed then return nil end
    return parsed:utc():unix()
end

local function unix_to_date(epoch_sec: number): string
    return time.unix(epoch_sec, 0):utc():format(DATE_LAYOUT)
end

local function add_days(date_str: string, days: number): string?
    local u = date_parse_unix(date_str)
    if not u then return nil end
    return unix_to_date(u + days * 86400)
end

-- Computes the end date of a Zoom 30-day chunk: min(from_date + 29d, range_to).
function M.chunk_end_date(from_date: string, range_to: string): string
    local candidate = add_days(from_date, CHUNK_SPAN_DAYS) or range_to
    if candidate > range_to then return range_to end
    return candidate
end

local function parse_backfill_date(config: { [string]: any }): (string?, string?)
    if config.backfill_since == nil then return nil, nil end
    if type(config.backfill_since) ~= "string" then
        return nil, "config.backfill_since must be a YYYY-MM-DD date or RFC3339 timestamp string"
    end
    local s = trim(config.backfill_since)
    if s == "" then return nil, nil end
    local d_ok = url_guard.validate_date(s, "backfill_since")
    if d_ok then return d_ok, nil end
    local norm = M.normalize_rfc3339nano_utc(s)
    if norm then return (norm :: string):sub(1, 10), nil end
    return nil, "config.backfill_since must be a valid YYYY-MM-DD date or RFC3339 timestamp"
end

local function parse_seen_map(raw: any, label: string): ({ [string]: string }?, string?)
    local out: { [string]: string } = {}
    if raw == nil then return out, nil end
    if type(raw) ~= "table" then
        return nil, label .. " must be an object mapping record key to source_version"
    end
    local count = 0
    for k, v in pairs(raw :: { [any]: any }) do
        count = count + 1
        if count > MAX_SEEN_MAP then
            return nil, label .. " exceeds maximum size of " .. tostring(MAX_SEEN_MAP)
        end
        if type(k) ~= "string" or k == "" or type(v) ~= "string" then
            return nil, label .. " entries must map non-empty string keys to string versions"
        end
        out[k] = v
    end
    return out, nil
end

local function merge_seen_entry(map: { [string]: string }, key: string, ver: string)
    if map[key] ~= nil then
        map[key] = ver
        return
    end
    local count = 0
    for _ in pairs(map) do count = count + 1 end
    if count < MAX_SEEN_MAP then
        map[key] = ver
    end
end

-- ─── Meeting identity & payload ─────────────────────────────────────────

local function meeting_identity(user_id: string, m: { [string]: any }): (string, string, string, string?)
    local id = tostring(m.id or "")
    local m_uuid = type(m.uuid) == "string" and trim(m.uuid) or ""
    local item_key = m_uuid ~= ""
        and ("zoom:" .. user_id .. ":meeting:" .. id .. ":" .. m_uuid)
        or ("zoom:" .. user_id .. ":meeting:" .. id)
    local norm_ts = M.normalize_rfc3339nano_utc(m.created_at) or M.normalize_rfc3339nano_utc(m.start_time)
    local fp = fingerprint({
        id,
        tostring(m.uuid or ""),
        tostring(m.topic or ""),
        tostring(m.start_time or ""),
        tostring(m.duration or ""),
        tostring(m.timezone or ""),
        tostring(m.agenda or ""),
        tostring(m.type or ""),
    })
    local version = norm_ts and (norm_ts .. "|" .. fp) or ("fp:" .. fp)
    return item_key, item_key .. ":" .. version, version, norm_ts
end

local function shape_meeting_payload(user_id: string, m: { [string]: any }): { [string]: any }
    return {
        provider = "zoom",
        resource = "zoom_meetings",
        user_id = user_id,
        id = tostring(m.id or ""),
        uuid = m.uuid,
        host_id = m.host_id,
        topic = m.topic,
        type = m.type,
        start_time = m.start_time,
        duration = m.duration,
        timezone = m.timezone,
        agenda = m.agenda,
        created_at = m.created_at,
        join_url = m.join_url,
    }
end

-- ─── Recording identity & payload ───────────────────────────────────────

local function recording_identity(user_id: string, rec: { [string]: any }): (string, string, string, string?, string)
    local rec_key = (type(rec.uuid) == "string" and trim(rec.uuid) ~= "") and trim(rec.uuid) or tostring(rec.id or "")
    local item_key = "zoom:" .. user_id .. ":recording:" .. rec_key
    local norm_ts = M.normalize_rfc3339nano_utc(rec.start_time)
    local fparts: { string } = {
        rec_key,
        tostring(rec.id or ""),
        tostring(rec.topic or ""),
        tostring(rec.start_time or ""),
        tostring(rec.duration or ""),
        tostring(rec.total_size or ""),
        tostring(rec.recording_count or ""),
        tostring(rec.has_transcript == true),
    }
    if type(rec.recording_files) == "table" then
        for _, f in ipairs(rec.recording_files :: { any }) do
            if type(f) == "table" then
                local ft = f :: { [string]: any }
                fparts[#fparts + 1] = tostring(ft.id or "") .. ":" .. tostring(ft.file_type or "") .. ":" .. tostring(ft.status or "")
            end
        end
    end
    local fp = fingerprint(fparts)
    local version = norm_ts and (norm_ts .. "|" .. fp) or ("fp:" .. fp)
    return item_key, item_key .. ":" .. version, version, norm_ts, rec_key
end

local function shape_recording_payload(user_id: string, rec: { [string]: any }): { [string]: any }
    return {
        provider = "zoom",
        resource = "zoom_recordings",
        user_id = user_id,
        id = rec.id,
        uuid = rec.uuid,
        host_id = rec.host_id,
        topic = rec.topic,
        start_time = rec.start_time,
        timezone = rec.timezone,
        duration = rec.duration,
        total_size = rec.total_size,
        recording_count = rec.recording_count,
        has_transcript = rec.has_transcript == true,
        recording_files = type(rec.recording_files) == "table" and rec.recording_files or {},
        transcript_files = type(rec.transcript_files) == "table" and rec.transcript_files or {},
    }
end

-- ─── User identity & payload ────────────────────────────────────────────

local function user_identity(u: { [string]: any }): (string, string, string, string?)
    local id = tostring(u.id or "")
    local item_key = "zoom:user:" .. id
    local norm_ts = M.normalize_rfc3339nano_utc(u.last_login_time) or M.normalize_rfc3339nano_utc(u.created_at)
    local fp = fingerprint({
        id,
        tostring(u.email or ""),
        tostring(u.display_name or ""),
        tostring(u.status or ""),
        tostring(u.type or ""),
        tostring(u.role_name or ""),
        tostring(u.timezone or ""),
        tostring(u.dept or ""),
    })
    local version = norm_ts and (norm_ts .. "|" .. fp) or ("fp:" .. fp)
    return item_key, item_key .. ":" .. version, version, norm_ts
end

local function shape_user_payload(u: { [string]: any }): { [string]: any }
    return {
        provider = "zoom",
        resource = "zoom_users",
        id = tostring(u.id or ""),
        first_name = u.first_name,
        last_name = u.last_name,
        display_name = u.display_name,
        email = u.email,
        type = u.type,
        status = u.status,
        role_name = u.role_name,
        timezone = u.timezone,
        dept = u.dept,
        created_at = u.created_at,
        last_login_time = u.last_login_time,
    }
end

-- ─── zoom_meetings (complete pass + reconcile.pull_keys) ────────────────

local function pull_meetings_impl(req: { [string]: any }, deps: { [string]: any }, keys_only: boolean): (any?, error?)
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local conn_id, cid_fail = resolve_connection_id(req, config, deps)
    if not conn_id then return cid_fail, nil end

    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local page_token = type(cursor.next_page_token) == "string" and trim(cursor.next_page_token) or ""
    local pass_key = type(cursor.pass_key) == "string" and trim(cursor.pass_key) or ""
    if pass_key == "" then pass_key = "zoom_meetings:" .. uuid.v4() end

    local meeting_type = type(config.meeting_type) == "string" and trim(config.meeting_type) ~= "" and trim(config.meeting_type) or "scheduled"
    local user_id_cfg = type(config.user_id) == "string" and trim(config.user_id) ~= "" and trim(config.user_id) or nil
    local limit = clamp_limit(req.limit)

    local svc = deps.service or M._service
    local res, err = svc.list_meetings(conn_id, {
        user_id = user_id_cfg,
        type = meeting_type,
        page_size = limit,
        next_page_token = page_token ~= "" and page_token or nil,
    }, resolve_deadline(req))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, keys_only and "list Zoom meetings keys" or "pull Zoom meetings"), nil
    end

    local rt = res :: { [string]: any }
    local eff_uid = tostring(rt.user_id or user_id_cfg or "me")
    local rows = type(rt.meetings) == "table" and (rt.meetings :: { any }) or {}
    local next_tok = type(rt.next_page_token) == "string" and trim(rt.next_page_token) or ""
    local has_more = next_tok ~= ""

    if keys_only then
        local keys: { { item_key: string, dedup_key: string } } = {}
        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local m = raw :: { [string]: any }
                if tostring(m.id or "") ~= "" then
                    local ik, dk = meeting_identity(eff_uid, m)
                    keys[#keys + 1] = { item_key = ik, dedup_key = dk }
                end
            end
        end
        table.sort(keys, function(a, b)
            if a.item_key ~= b.item_key then return a.item_key < b.item_key end
            return a.dedup_key < b.dedup_key
        end)
        local out: { [string]: any } = {
            success = true,
            keys = keys,
            next_cursor = has_more and { next_page_token = next_tok } or {},
            has_more = has_more,
        }
        if has_more and #keys == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
        return out, nil
    end

    local items: { any } = {}
    for _, raw in ipairs(rows) do
        if type(raw) == "table" then
            local m = raw :: { [string]: any }
            if tostring(m.id or "") ~= "" then
                local ik, dk, ver, norm_ts = meeting_identity(eff_uid, m)
                local item: { [string]: any } = {
                    item_key = ik,
                    dedup_key = dk,
                    op = "upsert",
                    source_version = ver,
                    payload = shape_meeting_payload(eff_uid, m),
                }
                if norm_ts then item.occurred_at = norm_ts end
                items[#items + 1] = item
            end
        end
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = has_more and { next_page_token = next_tok, pass_key = pass_key } or {},
        has_more = has_more,
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = "zoom:" .. eff_uid .. ":meetings:" .. meeting_type,
            final = not has_more,
        },
    }
    if has_more and #items == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

-- ─── zoom_users (complete pass + reconcile.pull_keys) ───────────────────

local function pull_users_impl(req: { [string]: any }, deps: { [string]: any }, keys_only: boolean): (any?, error?)
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local conn_id, cid_fail = resolve_connection_id(req, config, deps)
    if not conn_id then return cid_fail, nil end

    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local page_token = type(cursor.next_page_token) == "string" and trim(cursor.next_page_token) or ""
    local pass_key = type(cursor.pass_key) == "string" and trim(cursor.pass_key) or ""
    if pass_key == "" then pass_key = "zoom_users:" .. uuid.v4() end

    local user_status = type(config.user_status) == "string" and trim(config.user_status) ~= "" and trim(config.user_status) or "active"
    local limit = clamp_limit(req.limit)

    local svc = deps.service or M._service
    local res, err = svc.list_users(conn_id, {
        status = user_status,
        page_size = limit,
        next_page_token = page_token ~= "" and page_token or nil,
    }, resolve_deadline(req))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, keys_only and "list Zoom users keys" or "pull Zoom users"), nil
    end

    local rt = res :: { [string]: any }
    local rows = type(rt.users) == "table" and (rt.users :: { any }) or {}
    local next_tok = type(rt.next_page_token) == "string" and trim(rt.next_page_token) or ""
    local has_more = next_tok ~= ""

    if keys_only then
        local keys: { { item_key: string, dedup_key: string } } = {}
        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local u = raw :: { [string]: any }
                if tostring(u.id or "") ~= "" then
                    local ik, dk = user_identity(u)
                    keys[#keys + 1] = { item_key = ik, dedup_key = dk }
                end
            end
        end
        table.sort(keys, function(a, b)
            if a.item_key ~= b.item_key then return a.item_key < b.item_key end
            return a.dedup_key < b.dedup_key
        end)
        local out: { [string]: any } = {
            success = true,
            keys = keys,
            next_cursor = has_more and { next_page_token = next_tok } or {},
            has_more = has_more,
        }
        if has_more and #keys == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
        return out, nil
    end

    local items: { any } = {}
    for _, raw in ipairs(rows) do
        if type(raw) == "table" then
            local u = raw :: { [string]: any }
            if tostring(u.id or "") ~= "" then
                local ik, dk, ver, norm_ts = user_identity(u)
                local item: { [string]: any } = {
                    item_key = ik,
                    dedup_key = dk,
                    op = "upsert",
                    source_version = ver,
                    payload = shape_user_payload(u),
                }
                if norm_ts then item.occurred_at = norm_ts end
                items[#items + 1] = item
            end
        end
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = has_more and { next_page_token = next_tok, pass_key = pass_key } or {},
        has_more = has_more,
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = "zoom:users:" .. user_status,
            final = not has_more,
        },
    }
    if has_more and #items == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

-- ─── zoom_recordings (30-day multi-window chunking + watermark + seen_at_wm) ─

local function pull_recordings_impl(req: { [string]: any }, deps: { [string]: any }, keys_only: boolean): (any?, error?)
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local conn_id, cid_fail = resolve_connection_id(req, config, deps)
    if not conn_id then return cid_fail, nil end

    local backfill_date, bf_err = parse_backfill_date(config)
    if bf_err then return data_failure("invalid_config", bf_err, false, "flow"), nil end

    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local today = (deps.now_date and tostring(deps.now_date)) or M._now():format(DATE_LAYOUT)

    local watermark_ts = ""
    if not keys_only and cursor.watermark_ts ~= nil then
        if type(cursor.watermark_ts) ~= "string" then
            return data_failure("invalid_config", "cursor.watermark_ts must be a string", false, "flow"), nil
        end
        if trim(cursor.watermark_ts) ~= "" then
            local norm = M.normalize_rfc3339nano_utc(cursor.watermark_ts)
            if not norm then
                return data_failure("invalid_config", "cursor.watermark_ts must be a valid RFC3339 timestamp", false, "flow"), nil
            end
            watermark_ts = norm :: string
        end
    end

    local seen_at_wm, seen_err = parse_seen_map(not keys_only and cursor.seen_at_wm or nil, "cursor.seen_at_wm")
    if not seen_at_wm then return data_failure("invalid_config", seen_err :: string, false, "flow"), nil end

    local scan_max_ts = ""
    if not keys_only and cursor.scan_max_ts ~= nil then
        if type(cursor.scan_max_ts) ~= "string" then
            return data_failure("invalid_config", "cursor.scan_max_ts must be a string", false, "flow"), nil
        end
        if trim(cursor.scan_max_ts) ~= "" then
            local norm = M.normalize_rfc3339nano_utc(cursor.scan_max_ts)
            if not norm then
                return data_failure("invalid_config", "cursor.scan_max_ts must be a valid RFC3339 timestamp", false, "flow"), nil
            end
            scan_max_ts = norm :: string
        end
    end

    local scan_seen_at_max, scan_seen_err = parse_seen_map(not keys_only and cursor.scan_seen_at_max or nil, "cursor.scan_seen_at_max")
    if not scan_seen_at_max then return data_failure("invalid_config", scan_seen_err :: string, false, "flow"), nil end

    local range_to = today
    if cursor.range_to ~= nil then
        local rt_d, rt_err = url_guard.validate_date(cursor.range_to, "cursor.range_to")
        if not rt_d then return data_failure("invalid_config", tostring(rt_err), false, "flow"), nil end
        range_to = rt_d :: string
    end

    -- Compute bounded 72h trailing lookback cutoff before watermark_ts so late-arriving
    -- transcripts for meetings earlier than watermark_ts are still re-scanned and emitted
    -- when their recording_files / version fingerprint changes.
    local function subtract_lookback_ts(wm_ts: string): string
        if wm_ts == "" then return "" end
        local parsed, err = time.parse(time.RFC3339NANO, wm_ts)
        if err or not parsed then return wm_ts end
        local cutoff_sec = parsed:utc():unix() - TRAILING_LOOKBACK_SECONDS
        return time.unix(cutoff_sec, 0):utc():format(FIXED_RFC3339NANO_UTC)
    end

    local function version_ts_prefix(ver: string): string
        if #ver >= 30 and ver:sub(30, 30) == "Z" then
            return ver:sub(1, 30)
        end
        return ""
    end

    local lookback_cutoff_ts = (not keys_only and watermark_ts ~= "") and subtract_lookback_ts(watermark_ts) or ""

    local window_from: string
    local window_to: string
    if cursor.window_from ~= nil then
        local wf, wf_err = url_guard.validate_date(cursor.window_from, "cursor.window_from")
        if not wf then return data_failure("invalid_config", tostring(wf_err), false, "flow"), nil end
        window_from = wf :: string
        if cursor.window_to ~= nil then
            local wt, wt_err = url_guard.validate_date(cursor.window_to, "cursor.window_to")
            if not wt then return data_failure("invalid_config", tostring(wt_err), false, "flow"), nil end
            window_to = wt :: string
        else
            window_to = M.chunk_end_date(window_from, range_to)
        end
    else
        local start_date: string
        if not keys_only and lookback_cutoff_ts ~= "" then
            start_date = lookback_cutoff_ts:sub(1, 10)
            if backfill_date ~= nil and start_date < backfill_date then
                start_date = backfill_date
            end
        elseif backfill_date ~= nil then
            start_date = backfill_date
        else
            start_date = add_days(range_to, -DEFAULT_RECORDINGS_LOOKBACK_DAYS) or range_to
        end
        if start_date > range_to then start_date = range_to end
        window_from = start_date
        window_to = M.chunk_end_date(window_from, range_to)
    end

    local page_token = type(cursor.next_page_token) == "string" and trim(cursor.next_page_token) or ""
    local user_id_cfg = type(config.user_id) == "string" and trim(config.user_id) ~= "" and trim(config.user_id) or nil
    local limit = clamp_limit(req.limit)

    local svc = deps.service or M._service
    local res, err = svc.list_recordings(conn_id, {
        user_id = user_id_cfg,
        from = window_from,
        to = window_to,
        page_size = limit,
        next_page_token = page_token ~= "" and page_token or nil,
    }, resolve_deadline(req))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, keys_only and "list Zoom recordings keys" or "pull Zoom recordings"), nil
    end

    local rt = res :: { [string]: any }
    local eff_uid = tostring(rt.user_id or user_id_cfg or "me")
    local rows = type(rt.recordings) == "table" and (rt.recordings :: { any }) or {}
    local next_tok = type(rt.next_page_token) == "string" and trim(rt.next_page_token) or ""

    local has_more_in_window = next_tok ~= ""
    local has_next_window = (not has_more_in_window) and (window_to < range_to)
    local has_more = has_more_in_window or has_next_window

    local next_wf = window_from
    local next_wt = window_to
    if has_next_window then
        next_wf = add_days(window_to, 1) or range_to
        next_wt = M.chunk_end_date(next_wf, range_to)
    end

    if keys_only then
        local keys: { { item_key: string, dedup_key: string } } = {}
        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local rec = raw :: { [string]: any }
                if (type(rec.uuid) == "string" and trim(rec.uuid) ~= "") or tostring(rec.id or "") ~= "" then
                    local ik, dk = recording_identity(eff_uid, rec)
                    keys[#keys + 1] = { item_key = ik, dedup_key = dk }
                end
            end
        end
        table.sort(keys, function(a, b)
            if a.item_key ~= b.item_key then return a.item_key < b.item_key end
            return a.dedup_key < b.dedup_key
        end)
        local next_cur: { [string]: any } = {}
        if has_more_in_window then
            next_cur = {
                window_from = window_from,
                window_to = window_to,
                range_to = range_to,
                next_page_token = next_tok,
            }
        elseif has_next_window then
            next_cur = {
                window_from = next_wf,
                window_to = next_wt,
                range_to = range_to,
            }
        end
        local out: { [string]: any } = {
            success = true,
            keys = keys,
            next_cursor = next_cur,
            has_more = has_more,
        }
        if has_more and #keys == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
        return out, nil
    end

    -- Sort page deterministically by (norm_ts, rec_key)
    type RecEntry = {
        raw: { [string]: any },
        rec_key: string,
        item_key: string,
        dedup_key: string,
        version: string,
        norm_ts: string,
    }
    local entries: { RecEntry } = {}
    for _, raw in ipairs(rows) do
        if type(raw) == "table" then
            local rec = raw :: { [string]: any }
            if (type(rec.uuid) == "string" and trim(rec.uuid) ~= "") or tostring(rec.id or "") ~= "" then
                local ik, dk, ver, norm_ts, rk = recording_identity(eff_uid, rec)
                entries[#entries + 1] = {
                    raw = rec,
                    rec_key = rk,
                    item_key = ik,
                    dedup_key = dk,
                    version = ver,
                    norm_ts = norm_ts or "",
                }
            end
        end
    end
    table.sort(entries, function(a: RecEntry, b: RecEntry): boolean
        if a.norm_ts ~= b.norm_ts then return a.norm_ts < b.norm_ts end
        return a.rec_key < b.rec_key
    end)

    local wm_seen = seen_at_wm :: { [string]: string }
    local run_max_ts = scan_max_ts
    local run_seen_at_max = scan_seen_at_max :: { [string]: string }
    local items: { any } = {}

    for _, e in ipairs(entries) do
        local should_emit = true
        if lookback_cutoff_ts ~= "" and e.norm_ts ~= "" and e.norm_ts < lookback_cutoff_ts then
            -- Older than the bounded 72h trailing lookback window: do not re-emit.
            should_emit = false
        elseif wm_seen[e.rec_key] == e.version then
            -- Exact version fingerprint already emitted in a prior poll: skip unchanged recording.
            should_emit = false
        end

        if should_emit and run_seen_at_max[e.rec_key] == e.version then
            -- Already emitted earlier in this multi-page / multi-window scan.
            should_emit = false
        end

        if should_emit then
            local item: { [string]: any } = {
                item_key = e.item_key,
                dedup_key = e.dedup_key,
                op = "upsert",
                source_version = e.version,
                payload = shape_recording_payload(eff_uid, e.raw),
            }
            if e.norm_ts ~= "" then item.occurred_at = e.norm_ts end
            items[#items + 1] = item
        end

        if e.norm_ts ~= "" and (run_max_ts == "" or e.norm_ts > run_max_ts) then
            run_max_ts = e.norm_ts
        end
        if lookback_cutoff_ts == "" or e.norm_ts == "" or e.norm_ts >= lookback_cutoff_ts then
            merge_seen_entry(run_seen_at_max, e.rec_key, e.version)
        end
    end

    local next_cursor: { [string]: any } = {}
    if has_more then
        if watermark_ts ~= "" then next_cursor.watermark_ts = watermark_ts end
        if next(wm_seen) ~= nil then next_cursor.seen_at_wm = wm_seen end
        next_cursor.range_to = range_to
        if has_more_in_window then
            next_cursor.window_from = window_from
            next_cursor.window_to = window_to
            next_cursor.next_page_token = next_tok
        else
            next_cursor.window_from = next_wf
            next_cursor.window_to = next_wt
        end
        if run_max_ts ~= "" then next_cursor.scan_max_ts = run_max_ts end
        if next(run_seen_at_max) ~= nil then next_cursor.scan_seen_at_max = run_seen_at_max end
    else
        local final_wm = watermark_ts
        if run_max_ts ~= "" and (final_wm == "" or run_max_ts > final_wm) then
            final_wm = run_max_ts
        end
        local final_cutoff = final_wm ~= "" and subtract_lookback_ts(final_wm) or ""
        local final_seen: { [string]: string } = {}
        local function retain_if_in_window(k: string, v: string)
            if final_cutoff == "" then
                merge_seen_entry(final_seen, k, v)
                return
            end
            local vts = version_ts_prefix(v)
            if vts == "" or vts >= final_cutoff then
                merge_seen_entry(final_seen, k, v)
            end
        end
        for k, v in pairs(wm_seen) do retain_if_in_window(k, v) end
        for k, v in pairs(run_seen_at_max) do retain_if_in_window(k, v) end
        if final_wm ~= "" then next_cursor.watermark_ts = final_wm end
        if next(final_seen) ~= nil then next_cursor.seen_at_wm = final_seen end
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

function M.pull(kind: string, req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    if kind == "zoom_meetings" then return pull_meetings_impl(r, d, false) end
    if kind == "zoom_recordings" then return pull_recordings_impl(r, d, false) end
    if kind == "zoom_users" then return pull_users_impl(r, d, false) end
    return data_failure("invalid_config", "Unknown Zoom source: " .. tostring(kind), false, "flow"), nil
end

function M.pull_keys(kind: string, req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    if kind == "zoom_meetings" then return pull_meetings_impl(r, d, true) end
    if kind == "zoom_recordings" then return pull_recordings_impl(r, d, true) end
    if kind == "zoom_users" then return pull_users_impl(r, d, true) end
    return data_failure("invalid_config", "Unknown Zoom source: " .. tostring(kind), false, "flow"), nil
end

return M

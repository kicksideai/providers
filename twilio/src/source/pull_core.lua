-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for twilio_messages and
-- twilio_calls.
--
-- Design guarantees against real Twilio API semantics:
--   1. Polls GET /Messages.json and GET /Calls.json in Twilio's native newest-first
--      order WITHOUT DateSent>/StartTime> server-side filters (which exclude
--      date_sent=null queued messages and start_time=null queued/ringing calls),
--      stopping pagination early once a page crosses the watermark/backfill boundary.
--   2. Uses immutable date_created (falling back to date_sent/start_time only if
--      absent) for stable occurred_at and watermark progression, keeping it distinct
--      from mutation source_version (max of date_updated, date_sent/end_time, date_created).
--   3. Tracks up to MAX_SEEN_AT_WM (200) deterministically sorted SIDs at watermark_ts
--      so random-hex same-second SIDs are never dropped and same-second updates emit.
--   4. Tracks up to MAX_PENDING (50) newest-first non-terminal records across polls
--      and re-polls them on page 1 (short-circuiting immediately on HTTP 401/403/429/5xx
--      or errors.UNAVAILABLE outages) so delayed post-midnight transitions are never missed.
--   5. Fails closed on empty account_sid, tampered next_page_uri, non-string cursor/config
--      fields, and passes capacity-scoped errors.RATE_LIMITED through as typed RPC errors
--      so failure_classification.lua never shadows error.code.

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100
local MAX_PENDING = 50
local MAX_SEEN_AT_WM = 200
local EMPTY_PAGE_RETRY_MS = 250
local FIXED_RFC3339_UTC = "2006-01-02T15:04:05.000000000Z"

local VALID_CALL_STATUSES: { [string]: boolean } = {
    queued = true,
    ringing = true,
    ["in-progress"] = true,
    canceled = true,
    completed = true,
    failed = true,
    busy = true,
    ["no-answer"] = true,
}

local TERMINAL_MESSAGE_STATUSES: { [string]: boolean } = {
    delivered = true,
    undelivered = true,
    failed = true,
    received = true,
    canceled = true,
    read = true,
}

local TERMINAL_CALL_STATUSES: { [string]: boolean } = {
    completed = true,
    busy = true,
    failed = true,
    ["no-answer"] = true,
    canceled = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function opt_string(raw: any, label: string): (string?, string?)
    if raw == nil then return "", nil end
    if type(raw) ~= "string" then
        return nil, label .. " must be a string"
    end
    return trim(raw), nil
end

local function is_deadline_elapsed(deadline: string?): boolean
    if type(deadline) ~= "string" or deadline == "" then return false end
    local parsed, err = time.parse(time.RFC3339NANO, deadline)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, deadline)
    end
    if err or not parsed then return false end
    return parsed:sub(time.now()):seconds() <= 0
end

-- Parses Twilio RFC 2822 / RFC 1123Z ("Tue, 29 Dec 2026 12:34:56 +0000"),
-- RFC 1123, RFC 3339NANO, RFC 3339, or YYYY-MM-DD into fixed-width UTC
-- RFC3339NANO ("2006-01-02T15:04:05.000000000Z") for bytewise-monotonic sorting.
function M.normalize_timestamp(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return "" end
    local formats: { string } = {
        time.RFC3339NANO,
        time.RFC3339,
        time.RFC1123Z,
        time.RFC1123,
        "Mon, 02 Jan 2006 15:04:05 -0700",
        "2006-01-02",
    }
    for _, fmt in ipairs(formats) do
        local parsed, err = time.parse(fmt, s)
        if not err and parsed then
            return parsed:utc():format(FIXED_RFC3339_UTC)
        end
    end
    return nil
end

local function max_version(...: any): string
    local best = ""
    local n = select("#", ...)
    for i = 1, n do
        local norm = M.normalize_timestamp(select(i, ...))
        if norm and norm ~= "" and norm > best then
            best = norm
        end
    end
    return best
end

local function first_valid_ts(...: any): string
    local n = select("#", ...)
    for i = 1, n do
        local norm = M.normalize_timestamp(select(i, ...))
        if norm and norm ~= "" then
            return norm
        end
    end
    return ""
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

-- Passes capacity-scoped errors.RATE_LIMITED through as typed RPC errors so
-- failure_classification.lua preserves details.code, scope="capacity", and
-- retry_at_ms without shadowing error.code.
local function map_service_error(err: error): (any?, error?)
    if errors.is(err, errors.PERMISSION_DENIED) then return nil, err end
    if errors.is(err, errors.RATE_LIMITED) then
        local det = err:details()
        if type(det) == "table" and (det :: { [string]: any }).scope == "capacity" then
            return nil, err
        end
        local retry_ms = type(det) == "table" and tonumber((det :: { [string]: any }).retry_after_ms) or nil
        return data_failure("rate_limited", tostring(err), true, "provider", retry_ms), nil
    end
    if errors.is(err, errors.NOT_FOUND) then return data_failure("not_found", tostring(err), false, "connection"), nil end
    if errors.is(err, errors.INVALID) then
        return data_failure("invalid_config", tostring(err), false, "flow"), nil
    end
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
    if n < 1 then return 1 end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return math.floor(n)
end

local function parse_backfill_since(config: { [string]: any }): (string?, string?)
    if config.backfill_since == nil then return "", nil end
    if type(config.backfill_since) ~= "string" then
        return nil, "config.backfill_since must be a valid RFC3339 timestamp or YYYY-MM-DD date"
    end
    local s = trim(config.backfill_since)
    if s == "" then return "", nil end
    local norm = M.normalize_timestamp(s)
    if not norm or norm == "" then
        return nil, "config.backfill_since must be a valid RFC3339 timestamp or YYYY-MM-DD date"
    end
    return norm, nil
end

type PendingEntry = {
    sid: string,
    status: string,
    version: string,
}

type CursorState = {
    watermark_ts: string,
    seen_at_wm: { [string]: string },
    next_page_uri: string,
    page_hw_ts: string,
    page_hw_seen: { [string]: string },
    pending: { PendingEntry },
}

-- Deterministically parses and caps seen_at_wm (sorted by SID key, never arbitrary pairs() order).
local function parse_seen_map(raw: any, label: string): ({ [string]: string }?, string?)
    if raw == nil then return {}, nil end
    if type(raw) ~= "table" then
        return nil, label .. " must be an object mapping SID to version signature"
    end
    local keys: { string } = {}
    for k, v in pairs(raw :: { [any]: any }) do
        if type(k) ~= "string" or type(v) ~= "string" then
            return nil, label .. " keys and values must be strings"
        end
        keys[#keys + 1] = k
    end
    table.sort(keys)
    local out: { [string]: string } = {}
    local limit = math.min(#keys, MAX_SEEN_AT_WM)
    for i = 1, limit do
        local k = keys[i]
        out[k] = (raw :: { [string]: string })[k]
    end
    return out, nil
end

local function encode_seen_map(m: { [string]: string }): { [string]: string }?
    local keys: { string } = {}
    for k, _ in pairs(m) do keys[#keys + 1] = k end
    if #keys == 0 then return nil end
    table.sort(keys)
    local out: { [string]: string } = {}
    local n = math.min(#keys, MAX_SEEN_AT_WM)
    for i = 1, n do
        out[keys[i]] = m[keys[i]]
    end
    return out
end

local function parse_pending_list(raw: any, resource_name: string): ({ PendingEntry }?, string?)
    if raw == nil then return {}, nil end
    if type(raw) ~= "table" then
        return nil, "cursor.pending must be an array of pending record descriptors"
    end
    local out: { PendingEntry } = {}
    local seen: { [string]: boolean } = {}
    for _, entry in ipairs(raw :: { any }) do
        if type(entry) ~= "table" then
            return nil, "cursor.pending entries must be objects"
        end
        local et = entry :: { [string]: any }
        if type(et.sid) ~= "string" or trim(et.sid) == "" then
            return nil, "cursor.pending entry is missing string sid"
        end
        if et.status ~= nil and type(et.status) ~= "string" then
            return nil, "cursor.pending entry status must be a string"
        end
        if et.version ~= nil and type(et.version) ~= "string" then
            return nil, "cursor.pending entry version must be a string"
        end
        local valid_sid: string?
        local sid_err: error?
        if resource_name == "Calls" then
            valid_sid, sid_err = url_guard.validate_call_sid(et.sid)
        else
            valid_sid, sid_err = url_guard.validate_message_sid(et.sid)
        end
        if not valid_sid then
            return nil, "cursor.pending entry has invalid sid: " .. tostring(sid_err)
        end
        local sid = valid_sid :: string
        if not seen[sid] then
            seen[sid] = true
            out[#out + 1] = {
                sid = sid,
                status = trim(et.status),
                version = trim(et.version),
            }
            if #out >= MAX_PENDING then break end
        end
    end
    return out, nil
end

-- Encodes pending entries deterministically newest-first capped at MAX_PENDING.
-- On Page 1 (prefer_carried_first=false), freshly listed records are newer than
-- prior-poll carried entries. On Page 2+ (prefer_carried_first=true), Twilio's
-- newest-first pagination means carried entries from Page 1 are newer than
-- freshly listed older records from Page 2+, so carried entries keep priority.
local function encode_pending_list(
    pending_map: { [string]: PendingEntry },
    fresh_order: { string },
    carried_order: { string },
    prefer_carried_first: boolean
): { PendingEntry }?
    local out: { PendingEntry } = {}
    local seen: { [string]: boolean } = {}
    local function append_order(order: { string })
        for _, sid in ipairs(order) do
            if #out >= MAX_PENDING then return end
            local entry = pending_map[sid]
            if entry and not seen[sid] then
                seen[sid] = true
                out[#out + 1] = entry
            end
        end
    end
    if prefer_carried_first then
        append_order(carried_order)
        append_order(fresh_order)
    else
        append_order(fresh_order)
        append_order(carried_order)
    end
    if #out == 0 then return nil end
    return out
end

local function parse_cursor_state(cursor: { [string]: any }, resource_name: string): (CursorState?, string?)
    local wm_ts = ""
    if cursor.watermark_ts ~= nil then
        if type(cursor.watermark_ts) ~= "string" then
            return nil, "cursor.watermark_ts must be a valid RFC3339 timestamp"
        end
        local trimmed = trim(cursor.watermark_ts)
        if trimmed ~= "" then
            local norm = M.normalize_timestamp(trimmed)
            if not norm or norm == "" then
                return nil, "cursor.watermark_ts must be a valid RFC3339 timestamp"
            end
            wm_ts = norm
        end
    end

    local seen_at_wm, saw_err = parse_seen_map(cursor.seen_at_wm, "cursor.seen_at_wm")
    if not seen_at_wm then return nil, saw_err end

    local next_uri = ""
    if cursor.next_page_uri ~= nil then
        if type(cursor.next_page_uri) ~= "string" then
            return nil, "cursor.next_page_uri must be a string"
        end
        next_uri = trim(cursor.next_page_uri)
        if next_uri ~= "" then
            if next_uri:find("://", 1, true) or next_uri:find("[%c%s@#\\]") then
                return nil, "cursor.next_page_uri must be a relative Twilio API path"
            end
            local path_only = next_uri:match("^([^%?]*)") or ""
            local cursor_acct = path_only:match("^/2010%-04%-01/Accounts/([^/]+)/" .. resource_name .. "%.json$")
            if not cursor_acct or not url_guard.validate_account_sid(cursor_acct) then
                return nil, "cursor.next_page_uri must target /2010-04-01/Accounts/<AccountSid>/" .. resource_name .. ".json"
            end
        end
    end

    local page_hw_ts = wm_ts
    if cursor.page_hw_ts ~= nil then
        if type(cursor.page_hw_ts) ~= "string" then
            return nil, "cursor.page_hw_ts must be a valid RFC3339 timestamp"
        end
        local trimmed = trim(cursor.page_hw_ts)
        if trimmed ~= "" then
            local norm = M.normalize_timestamp(trimmed)
            if not norm or norm == "" then
                return nil, "cursor.page_hw_ts must be a valid RFC3339 timestamp"
            end
            page_hw_ts = norm
        end
    end

    local page_hw_seen: { [string]: string } = {}
    if cursor.page_hw_seen ~= nil then
        local parsed_hws, hws_err = parse_seen_map(cursor.page_hw_seen, "cursor.page_hw_seen")
        if not parsed_hws then return nil, hws_err end
        page_hw_seen = parsed_hws :: { [string]: string }
    elseif page_hw_ts == wm_ts then
        for k, v in pairs(seen_at_wm :: { [string]: string }) do
            page_hw_seen[k] = v
        end
    end

    local pending, pend_err = parse_pending_list(cursor.pending, resource_name)
    if not pending then return nil, pend_err end

    return {
        watermark_ts = wm_ts,
        seen_at_wm = seen_at_wm :: { [string]: string },
        next_page_uri = next_uri,
        page_hw_ts = page_hw_ts,
        page_hw_seen = page_hw_seen,
        pending = pending :: { PendingEntry },
    }, nil
end

local function update_hw(
    hw_ts: string,
    hw_seen: { [string]: string },
    item_ts: string,
    item_sid: string,
    state_sig: string
): (string, { [string]: string })
    if item_ts == "" then return hw_ts, hw_seen end
    if hw_ts == "" or item_ts > hw_ts then
        return item_ts, { [item_sid] = state_sig }
    end
    if item_ts == hw_ts then
        hw_seen[item_sid] = state_sig
    end
    return hw_ts, hw_seen
end

-- Returns: (item, wm_ts, sort_ts, sid, status, version, state_sig)
-- Timestamps:
--   occurred_at = immutable date_created (fallback date_sent only if absent) so
--     queued -> sent transitions never mutate occurred_at.
--   wm_ts = max(date_sent, date_created) so delayed messages created before
--     watermark_ts but sent after watermark_ts are always emitted.
--   sort_ts = date_sent (Twilio's actual descending list sort key; "" when null)
--     used for safe early boundary stop without cutting off interleaved delayed rows.
--   source_version = monotonic mutation timestamp (max of date_updated, date_sent, date_created).
local function message_to_item(msg: { [string]: any }, account_sid: string): ({ [string]: any }?, string, string, string, string, string, string)
    local sid = trim(msg.sid)
    if sid == "" then return nil, "", "", "", "", "", "" end
    local occurred_ts = first_valid_ts(msg.date_created, msg.date_sent)
    local sort_ts = first_valid_ts(msg.date_sent)
    local wm_ts = max_version(msg.date_sent, msg.date_created)
    local version_ts = max_version(msg.date_updated, msg.date_sent, msg.date_created)
    local version = version_ts ~= "" and version_ts or sid
    local status = string.lower(trim(msg.status))
    local state_sig = version .. ":" .. status
    local key = "twilio:message:" .. sid
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. state_sig,
        op = "upsert",
        source_version = version,
        payload = {
            provider = "twilio",
            resource = "message",
            account_sid = tostring(msg.account_sid or account_sid),
            sid = sid,
            to = msg.to,
            from = msg.from,
            messaging_service_sid = msg.messaging_service_sid,
            body = msg.body,
            status = msg.status,
            direction = msg.direction,
            num_segments = msg.num_segments,
            num_media = msg.num_media,
            price = msg.price,
            price_unit = msg.price_unit,
            error_code = msg.error_code,
            error_message = msg.error_message,
            date_created = msg.date_created,
            date_updated = msg.date_updated,
            date_sent = msg.date_sent,
        },
    }
    if occurred_ts ~= "" then
        item.occurred_at = occurred_ts
    end
    return item, wm_ts, sort_ts, sid, status, version, state_sig
end

-- Returns: (item, wm_ts, sort_ts, sid, status, version, state_sig)
-- Timestamps for calls:
--   occurred_at = immutable date_created (fallback start_time only if absent) so
--     queued -> in-progress -> completed transitions never mutate occurred_at.
--   wm_ts = max(start_time, date_created) so delayed calls created before
--     watermark_ts but started after watermark_ts are always emitted.
--   sort_ts = start_time (Twilio's actual descending list sort key; "" when null)
--     used for safe early boundary stop without cutting off interleaved delayed rows.
--   source_version = monotonic mutation timestamp (max of date_updated, end_time, start_time, date_created).
local function call_to_item(call: { [string]: any }, account_sid: string): ({ [string]: any }?, string, string, string, string, string, string)
    local sid = trim(call.sid)
    if sid == "" then return nil, "", "", "", "", "", "" end
    local occurred_ts = first_valid_ts(call.date_created, call.start_time)
    local sort_ts = first_valid_ts(call.start_time)
    local wm_ts = max_version(call.start_time, call.date_created)
    local version_ts = max_version(call.date_updated, call.end_time, call.start_time, call.date_created)
    local version = version_ts ~= "" and version_ts or sid
    local status = string.lower(trim(call.status))
    local state_sig = version .. ":" .. status
    local key = "twilio:call:" .. sid
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. state_sig,
        op = "upsert",
        source_version = version,
        payload = {
            provider = "twilio",
            resource = "call",
            account_sid = tostring(call.account_sid or account_sid),
            sid = sid,
            parent_call_sid = call.parent_call_sid,
            to = call.to,
            from = call.from,
            status = call.status,
            direction = call.direction,
            duration = call.duration,
            price = call.price,
            price_unit = call.price_unit,
            answered_by = call.answered_by,
            start_time = call.start_time,
            end_time = call.end_time,
            date_created = call.date_created,
            date_updated = call.date_updated,
        },
    }
    if occurred_ts ~= "" then
        item.occurred_at = occurred_ts
    end
    return item, wm_ts, sort_ts, sid, status, version, state_sig
end

local function should_emit_record(
    item_ts: string,
    item_sid: string,
    state_sig: string,
    watermark_ts: string,
    seen_at_wm: { [string]: string },
    backfill_since: string
): boolean
    if watermark_ts ~= "" then
        if item_ts == "" then return true end
        if item_ts > watermark_ts then return true end
        if item_ts == watermark_ts then
            return seen_at_wm[item_sid] ~= state_sig
        end
        return false
    end
    -- Initial backfill: inclusive backfill_since (item_ts >= backfill_since).
    if backfill_since ~= "" and item_ts ~= "" then
        return item_ts >= backfill_since
    end
    return true
end

local function crossed_boundary(item_ts: string, watermark_ts: string, backfill_since: string): boolean
    if item_ts == "" then return false end
    if watermark_ts ~= "" then
        return item_ts < watermark_ts
    end
    if backfill_since ~= "" then
        return item_ts < backfill_since
    end
    return false
end

function M.pull_messages(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local backfill_since, bf_err = parse_backfill_since(config)
    if bf_err then return data_failure("invalid_config", bf_err, false, "flow"), nil end

    local to_raw, to_s_err = opt_string(config.to, "config.to")
    if not to_raw then return data_failure("invalid_config", to_s_err :: string, false, "flow"), nil end
    local to_filter: string? = nil
    if (to_raw :: string) ~= "" then
        local vt, t_err = url_guard.validate_e164(to_raw, "config.to")
        if not vt then return data_failure("invalid_config", tostring(t_err), false, "flow"), nil end
        to_filter = vt
    end

    local from_raw, fr_s_err = opt_string(config.from, "config.from")
    if not from_raw then return data_failure("invalid_config", fr_s_err :: string, false, "flow"), nil end
    local from_filter: string? = nil
    if (from_raw :: string) ~= "" then
        local vf, f_err = url_guard.validate_e164(from_raw, "config.from")
        if not vf then return data_failure("invalid_config", tostring(f_err), false, "flow"), nil end
        from_filter = vf
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local cstate, c_err = parse_cursor_state(cursor, "Messages")
    if not cstate then
        return data_failure("invalid_config", c_err :: string, false, "flow"), nil
    end
    local cs = cstate :: CursorState

    local svc = d.service or M._service
    local deadline = resolve_deadline(r)

    local items: { any } = {}
    local emitted_dedup: { [string]: boolean } = {}
    local pending_map: { [string]: PendingEntry } = {}
    local fresh_pending_order: { string } = {}
    local carried_pending_order: { string } = {}

    local function track_pending(sid: string, status: string, version: string, is_fresh: boolean)
        if sid == "" or TERMINAL_MESSAGE_STATUSES[status] then
            pending_map[sid] = nil
            return
        end
        if is_fresh then
            fresh_pending_order[#fresh_pending_order + 1] = sid
        else
            carried_pending_order[#carried_pending_order + 1] = sid
        end
        pending_map[sid] = { sid = sid, status = status, version = version }
    end

    -- Re-poll previously non-terminal messages on page 1 so date_sent=null queued
    -- messages and delayed post-midnight UTC status transitions are never dropped.
    -- Short-circuit immediately on auth/rate-limit/5xx/UNAVAILABLE outages rather
    -- than issuing up to MAX_PENDING sequential failing HTTP requests.
    if cs.next_page_uri == "" then
        for _, entry in ipairs(cs.pending) do
            if is_deadline_elapsed(deadline) then
                return data_failure("provider_unavailable", "Twilio pull deadline elapsed", true, "provider"), nil
            end
            local m_res, m_err = svc.get_message(conn_id, { message_sid = entry.sid }, deadline)
            if m_err then
                if errors.is(m_err, errors.PERMISSION_DENIED) then return nil, m_err end
                if errors.is(m_err, errors.RATE_LIMITED) then return map_service_error(m_err) end
                if errors.is(m_err, errors.NOT_FOUND) then
                    return data_failure("not_found", tostring(m_err), false, "connection"), nil
                end
                if errors.is(m_err, errors.UNAVAILABLE) then
                    return data_failure("provider_unavailable", tostring(m_err), true, "provider"), nil
                end
                if errors.is(m_err, errors.INVALID) then
                    -- Never permanently pin an invalid SID/request in pending.
                    pending_map[entry.sid] = nil
                else
                    track_pending(entry.sid, entry.status, entry.version, false)
                end
            elseif type(m_res) == "table" and m_res.success == true and type(m_res.message) == "table" then
                local acct_id = trim(m_res.account_sid)
                local item, _, _, sid, status, version, state_sig = message_to_item(m_res.message :: { [string]: any }, acct_id)
                if item and sid ~= "" then
                    local prev_sig = entry.version .. ":" .. entry.status
                    if state_sig ~= prev_sig and not emitted_dedup[tostring(item.dedup_key)] then
                        items[#items + 1] = item
                        emitted_dedup[tostring(item.dedup_key)] = true
                    end
                    track_pending(sid, status, version, false)
                else
                    track_pending(entry.sid, entry.status, entry.version, false)
                end
            elseif type(m_res) == "table" then
                local st = tonumber(m_res.status_code) or 0
                if st == 401 or st == 403 or st == 429 or st >= 500 or st == 0 or m_res.error_kind == "invalid_response" then
                    return failure_from_api(m_res, "refresh pending Twilio message"), nil
                elseif st == 404 then
                    pending_map[entry.sid] = nil
                else
                    track_pending(entry.sid, entry.status, entry.version, false)
                end
            else
                return data_failure("provider_unavailable", "Twilio pending message refresh returned no response", true, "provider"), nil
            end
        end
    else
        for _, entry in ipairs(cs.pending) do
            track_pending(entry.sid, entry.status, entry.version, false)
        end
    end

    -- Omit DateSent> server-side filter so date_sent=null queued/accepted/sending
    -- messages are returned on real Twilio and tracked in cursor.pending; stop
    -- paginating early once Twilio's newest-first page crosses watermark/backfill.
    local list_args: { [string]: any } = {
        page_size = clamp_limit(r.limit),
    }
    if cs.next_page_uri ~= "" then
        list_args.next_page_uri = cs.next_page_uri
    else
        list_args.to = to_filter
        list_args.from = from_filter
    end

    local res, err = svc.list_messages(conn_id, list_args, deadline)
    if err then return map_service_error(err) end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "pull Twilio messages"), nil
    end

    local account_sid = trim(res.account_sid)
    local raw_msgs = type(res.messages) == "table" and (res.messages :: { any }) or {}
    local hw_ts: string = cs.page_hw_ts
    local hw_seen: { [string]: string } = {}
    for k, v in pairs(cs.page_hw_seen) do hw_seen[k] = v end

    local last_row_sort_ts = ""
    local last_row_wm_ts = ""
    for _, raw_m in ipairs(raw_msgs) do
        if type(raw_m) == "table" then
            local item, item_wm_ts, item_sort_ts, item_sid, status, version, state_sig = message_to_item(raw_m :: { [string]: any }, account_sid)
            if item and item_sid ~= "" then
                last_row_sort_ts = item_sort_ts
                last_row_wm_ts = item_wm_ts
                if not crossed_boundary(item_wm_ts, cs.watermark_ts, backfill_since :: string) then
                    hw_ts, hw_seen = update_hw(hw_ts, hw_seen, item_wm_ts, item_sid, state_sig)
                    if should_emit_record(item_wm_ts, item_sid, state_sig, cs.watermark_ts, cs.seen_at_wm, backfill_since :: string) then
                        track_pending(item_sid, status, version, true)
                        local dkey = tostring(item.dedup_key)
                        if not emitted_dedup[dkey] then
                            items[#items + 1] = item
                            emitted_dedup[dkey] = true
                        end
                    end
                end
            end
        end
    end

    -- Twilio sorts GET /Messages.json descending by DateSent (not DateCreated).
    -- Only stop pagination early when the actual trailing row on this page has
    -- a non-null DateSent (and wm_ts) strictly below watermark_ts / backfill_since:
    -- if the trailing row has date_sent = null (queued) or is >= watermark, keep
    -- paginating so delayed rows and Page 2+ queued records are never dropped.
    local reached_boundary = last_row_sort_ts ~= ""
        and crossed_boundary(last_row_sort_ts, cs.watermark_ts, backfill_since :: string)
        and crossed_boundary(last_row_wm_ts, cs.watermark_ts, backfill_since :: string)

    local next_uri = ""
    if res.next_page_uri ~= nil then
        if type(res.next_page_uri) ~= "string" then
            return data_failure("provider_error", "Twilio returned non-string next_page_uri", true, "provider"), nil
        end
        next_uri = trim(res.next_page_uri)
    end
    if next_uri ~= "" then
        if account_sid == "" then
            return data_failure("provider_error", "Twilio response missing account_sid required to verify next_page_uri", true, "provider"), nil
        end
        local valid_next, n_err = url_guard.validate_next_page_uri(next_uri, account_sid, "Messages")
        if not valid_next then
            return data_failure("provider_error", "Twilio returned unsafe next_page_uri: " .. tostring(n_err), false, "provider"), nil
        end
        next_uri = valid_next :: string
    end

    local has_more = (next_uri ~= "") and (not reached_boundary)
    local encoded_pending = encode_pending_list(pending_map, fresh_pending_order, carried_pending_order, cs.next_page_uri ~= "")
    local next_cursor: { [string]: any } = {}
    if has_more then
        next_cursor = {
            watermark_ts = cs.watermark_ts,
            seen_at_wm = encode_seen_map(cs.seen_at_wm),
            next_page_uri = next_uri,
            page_hw_ts = hw_ts,
            page_hw_seen = encode_seen_map(hw_seen),
            pending = encoded_pending,
        }
    else
        local final_ts = hw_ts ~= "" and hw_ts or cs.watermark_ts
        local final_seen = hw_ts ~= "" and hw_seen or cs.seen_at_wm
        if final_ts ~= "" then
            next_cursor.watermark_ts = final_ts
            next_cursor.seen_at_wm = encode_seen_map(final_seen)
        end
        if encoded_pending then
            next_cursor.pending = encoded_pending
        end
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

function M.pull_calls(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local backfill_since, bf_err = parse_backfill_since(config)
    if bf_err then return data_failure("invalid_config", bf_err, false, "flow"), nil end

    local to_raw, to_s_err = opt_string(config.to, "config.to")
    if not to_raw then return data_failure("invalid_config", to_s_err :: string, false, "flow"), nil end
    local to_filter: string? = nil
    if (to_raw :: string) ~= "" then
        local vt, t_err = url_guard.validate_e164(to_raw, "config.to")
        if not vt then return data_failure("invalid_config", tostring(t_err), false, "flow"), nil end
        to_filter = vt
    end

    local from_raw, fr_s_err = opt_string(config.from, "config.from")
    if not from_raw then return data_failure("invalid_config", fr_s_err :: string, false, "flow"), nil end
    local from_filter: string? = nil
    if (from_raw :: string) ~= "" then
        local vf, f_err = url_guard.validate_e164(from_raw, "config.from")
        if not vf then return data_failure("invalid_config", tostring(f_err), false, "flow"), nil end
        from_filter = vf
    end

    local status_raw, st_s_err = opt_string(config.status, "config.status")
    if not status_raw then return data_failure("invalid_config", st_s_err :: string, false, "flow"), nil end
    local status_filter: string? = nil
    if (status_raw :: string) ~= "" then
        local st = string.lower(status_raw :: string)
        if not VALID_CALL_STATUSES[st] then
            return data_failure("invalid_config", "config.status must be a valid Twilio call status", false, "flow"), nil
        end
        status_filter = st
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local cstate, c_err = parse_cursor_state(cursor, "Calls")
    if not cstate then
        return data_failure("invalid_config", c_err :: string, false, "flow"), nil
    end
    local cs = cstate :: CursorState

    local svc = d.service or M._service
    local deadline = resolve_deadline(r)

    local items: { any } = {}
    local emitted_dedup: { [string]: boolean } = {}
    local pending_map: { [string]: PendingEntry } = {}
    local fresh_pending_order: { string } = {}
    local carried_pending_order: { string } = {}

    local function track_pending(sid: string, status: string, version: string, is_fresh: boolean)
        if sid == "" or TERMINAL_CALL_STATUSES[status] then
            pending_map[sid] = nil
            return
        end
        if is_fresh then
            fresh_pending_order[#fresh_pending_order + 1] = sid
        else
            carried_pending_order[#carried_pending_order + 1] = sid
        end
        pending_map[sid] = { sid = sid, status = status, version = version }
    end

    -- Re-poll previously non-terminal calls on page 1; short-circuit immediately on
    -- auth/rate-limit/5xx/UNAVAILABLE outages.
    if cs.next_page_uri == "" then
        for _, entry in ipairs(cs.pending) do
            if is_deadline_elapsed(deadline) then
                return data_failure("provider_unavailable", "Twilio pull deadline elapsed", true, "provider"), nil
            end
            local c_res, call_err = svc.get_call(conn_id, { call_sid = entry.sid }, deadline)
            if call_err then
                if errors.is(call_err, errors.PERMISSION_DENIED) then return nil, call_err end
                if errors.is(call_err, errors.RATE_LIMITED) then return map_service_error(call_err) end
                if errors.is(call_err, errors.NOT_FOUND) then
                    return data_failure("not_found", tostring(call_err), false, "connection"), nil
                end
                if errors.is(call_err, errors.UNAVAILABLE) then
                    return data_failure("provider_unavailable", tostring(call_err), true, "provider"), nil
                end
                if errors.is(call_err, errors.INVALID) then
                    -- Never permanently pin an invalid SID/request in pending.
                    pending_map[entry.sid] = nil
                else
                    track_pending(entry.sid, entry.status, entry.version, false)
                end
            elseif type(c_res) == "table" and c_res.success == true and type(c_res.call) == "table" then
                local acct_id = trim(c_res.account_sid)
                local item, _, _, sid, status, version, state_sig = call_to_item(c_res.call :: { [string]: any }, acct_id)
                if item and sid ~= "" then
                    local matches_status = (not status_filter) or (status == status_filter)
                    local prev_sig = entry.version .. ":" .. entry.status
                    if matches_status and state_sig ~= prev_sig and not emitted_dedup[tostring(item.dedup_key)] then
                        items[#items + 1] = item
                        emitted_dedup[tostring(item.dedup_key)] = true
                    end
                    track_pending(sid, status, version, false)
                else
                    track_pending(entry.sid, entry.status, entry.version, false)
                end
            elseif type(c_res) == "table" then
                local st = tonumber(c_res.status_code) or 0
                if st == 401 or st == 403 or st == 429 or st >= 500 or st == 0 or c_res.error_kind == "invalid_response" then
                    return failure_from_api(c_res, "refresh pending Twilio call"), nil
                elseif st == 404 then
                    pending_map[entry.sid] = nil
                else
                    track_pending(entry.sid, entry.status, entry.version, false)
                end
            else
                return data_failure("provider_unavailable", "Twilio pending call refresh returned no response", true, "provider"), nil
            end
        end
    else
        for _, entry in ipairs(cs.pending) do
            track_pending(entry.sid, entry.status, entry.version, false)
        end
    end

    -- Omit StartTime> server-side filter so start_time=null queued/ringing calls
    -- are returned on real Twilio and tracked in cursor.pending; stop paginating
    -- early once Twilio's newest-first page crosses watermark/backfill.
    local list_args: { [string]: any } = {
        page_size = clamp_limit(r.limit),
    }
    if cs.next_page_uri ~= "" then
        list_args.next_page_uri = cs.next_page_uri
    else
        list_args.to = to_filter
        list_args.from = from_filter
        list_args.status = status_filter
    end

    local res, err = svc.list_calls(conn_id, list_args, deadline)
    if err then return map_service_error(err) end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "pull Twilio calls"), nil
    end

    local account_sid = trim(res.account_sid)
    local raw_calls = type(res.calls) == "table" and (res.calls :: { any }) or {}
    local hw_ts: string = cs.page_hw_ts
    local hw_seen: { [string]: string } = {}
    for k, v in pairs(cs.page_hw_seen) do hw_seen[k] = v end

    local last_row_sort_ts = ""
    local last_row_wm_ts = ""
    for _, raw_c in ipairs(raw_calls) do
        if type(raw_c) == "table" then
            local item, item_wm_ts, item_sort_ts, item_sid, status, version, state_sig = call_to_item(raw_c :: { [string]: any }, account_sid)
            if item and item_sid ~= "" then
                last_row_sort_ts = item_sort_ts
                last_row_wm_ts = item_wm_ts
                if not crossed_boundary(item_wm_ts, cs.watermark_ts, backfill_since :: string) then
                    hw_ts, hw_seen = update_hw(hw_ts, hw_seen, item_wm_ts, item_sid, state_sig)
                    if should_emit_record(item_wm_ts, item_sid, state_sig, cs.watermark_ts, cs.seen_at_wm, backfill_since :: string) then
                        track_pending(item_sid, status, version, true)
                        local dkey = tostring(item.dedup_key)
                        if not emitted_dedup[dkey] then
                            items[#items + 1] = item
                            emitted_dedup[dkey] = true
                        end
                    end
                end
            end
        end
    end

    -- Twilio sorts GET /Calls.json descending by StartTime (not DateCreated).
    -- Only stop pagination early when the actual trailing row on this page has
    -- a non-null StartTime (and wm_ts) strictly below watermark_ts / backfill_since:
    -- if the trailing row has start_time = null (queued/ringing) or is >= watermark,
    -- keep paginating so delayed rows and Page 2+ queued calls are never dropped.
    local reached_boundary = last_row_sort_ts ~= ""
        and crossed_boundary(last_row_sort_ts, cs.watermark_ts, backfill_since :: string)
        and crossed_boundary(last_row_wm_ts, cs.watermark_ts, backfill_since :: string)

    local next_uri = ""
    if res.next_page_uri ~= nil then
        if type(res.next_page_uri) ~= "string" then
            return data_failure("provider_error", "Twilio returned non-string next_page_uri", true, "provider"), nil
        end
        next_uri = trim(res.next_page_uri)
    end
    if next_uri ~= "" then
        if account_sid == "" then
            return data_failure("provider_error", "Twilio response missing account_sid required to verify next_page_uri", true, "provider"), nil
        end
        local valid_next, n_err = url_guard.validate_next_page_uri(next_uri, account_sid, "Calls")
        if not valid_next then
            return data_failure("provider_error", "Twilio returned unsafe next_page_uri: " .. tostring(n_err), false, "provider"), nil
        end
        next_uri = valid_next :: string
    end

    local has_more = (next_uri ~= "") and (not reached_boundary)
    local encoded_pending = encode_pending_list(pending_map, fresh_pending_order, carried_pending_order, cs.next_page_uri ~= "")
    local next_cursor: { [string]: any } = {}
    if has_more then
        next_cursor = {
            watermark_ts = cs.watermark_ts,
            seen_at_wm = encode_seen_map(cs.seen_at_wm),
            next_page_uri = next_uri,
            page_hw_ts = hw_ts,
            page_hw_seen = encode_seen_map(hw_seen),
            pending = encoded_pending,
        }
    else
        local final_ts = hw_ts ~= "" and hw_ts or cs.watermark_ts
        local final_seen = hw_ts ~= "" and hw_seen or cs.seen_at_wm
        if final_ts ~= "" then
            next_cursor.watermark_ts = final_ts
            next_cursor.seen_at_wm = encode_seen_map(final_seen)
        end
        if encoded_pending then
            next_cursor.pending = encoded_pending
        end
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

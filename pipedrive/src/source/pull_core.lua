-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for Pipedrive CRM API v2
-- (pipedrive_deals, pipedrive_persons, pipedrive_organizations).
--
-- Key invariants:
--   * Uses Pipedrive API v2 cursor pagination + sort_by=update_time + updated_since
--   * Tracks a bounded deterministic seen_at_wm map { [id] = rfc3339nano } at the
--     watermark second across multi-page sweeps so same-second ties are NEVER dropped
--   * Non-bricking bounded cursor strictly <= 256 KiB (auto-trims seen maps if needed)
--   * Deterministic fixed-width UTC RFC3339NANO source_version
--   * Passes capacity-scoped errors.RATE_LIMITED through as typed RPC errors
--   * Supports clean full-key reconcile.pull_keys excluding op == "delete" records

local ctx = require("ctx")
local json = require("json")
local time = require("time")
local service = require("service")
local timestamp = require("timestamp")

local M = {}

local PAGE_SIZE = 100
local MAX_INTERNAL_PAGES = 5
local MAX_SEEN_AT_WM = 500
local MAX_CURSOR_BYTES = 256 * 1024
local MAX_PROVIDER_CURSOR_LEN = 4096
local EMPTY_PAGE_RETRY_AFTER_MS = 100

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function data_failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        auth_expired = (code == "auth_expired"),
        scope = scope,
    }
    if retry_after_ms ~= nil then
        err_obj.retry_after_ms = math.floor(retry_after_ms)
    end
    local out: { [string]: any } = {
        success = false,
        error = err_obj,
    }
    if retry_after_ms ~= nil then
        out.retry_after_ms = math.floor(retry_after_ms)
    end
    return out
end

local function failure_from_result(result: any, action: string): { [string]: any }
    local r = type(result) == "table" and (result :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "capacity", tonumber(r.retry_after_ms) or 1000)
    end
    if status == 401 then
        return data_failure("auth_expired", msg, false, "connection")
    end
    if status == 403 then
        return data_failure("permission_denied", msg, false, "flow")
    end
    if status == 404 then
        return data_failure("not_found", msg, false, "flow")
    end
    if r.error_code == "invalid_response" or r.error_kind == "invalid_response" then
        return data_failure("provider_unavailable", msg, true, "provider")
    end
    if status >= 500 or status == 0 then
        return data_failure("provider_unavailable", msg, true, "provider")
    end
    return data_failure("provider_error", msg, false, "provider")
end

local function is_deadline_elapsed(deadline: string?): boolean
    if type(deadline) ~= "string" or deadline == "" then return false end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then return false end
    return parsed:sub(time.now()):seconds() <= 0
end

local function load_seen_map(raw: any): { [string]: string }
    local out: { [string]: string } = {}
    if type(raw) ~= "table" then return out end
    for k, v in pairs(raw :: { [any]: any }) do
        if type(k) == "string" and k ~= "" and type(v) == "string" and v ~= "" then
            out[k] = v
        end
    end
    return out
end

local function bound_seen_map(map: { [string]: string }, max_entries: number?): { [string]: string }
    local cap = max_entries or MAX_SEEN_AT_WM
    local keys: { string } = {}
    for k, _ in pairs(map) do
        keys[#keys + 1] = k
    end
    if #keys <= cap then
        return map
    end
    table.sort(keys)
    local out: { [string]: string } = {}
    for i = 1, cap do
        local k = keys[i]
        out[k] = map[k]
    end
    return out
end

local function merge_seen_maps(a: { [string]: string }, b: { [string]: string }): { [string]: string }
    local merged: { [string]: string } = {}
    for k, v in pairs(a) do merged[k] = v end
    for k, v in pairs(b) do
        if not merged[k] or v > merged[k] then
            merged[k] = v
        end
    end
    return bound_seen_map(merged)
end

-- Guarantees next_cursor NEVER exceeds MAX_CURSOR_BYTES (256 KiB) and never bricks sync.
local function ensure_bounded_cursor(cursor: { [string]: any }): { [string]: any }
    local encoded, err = json.encode(cursor)
    if not err and type(encoded) == "string" and #(encoded :: string) <= MAX_CURSOR_BYTES then
        return cursor
    end
    if type(cursor.seen_at_wm) == "table" then
        cursor.seen_at_wm = bound_seen_map(cursor.seen_at_wm :: { [string]: string }, 100)
    end
    if type(cursor.prev_seen_at_wm) == "table" then
        cursor.prev_seen_at_wm = bound_seen_map(cursor.prev_seen_at_wm :: { [string]: string }, 100)
    end
    if type(cursor.sweep_seen_at_wm) == "table" then
        cursor.sweep_seen_at_wm = bound_seen_map(cursor.sweep_seen_at_wm :: { [string]: string }, 100)
    end
    local re_enc, re_err = json.encode(cursor)
    if not re_err and type(re_enc) == "string" and #(re_enc :: string) <= MAX_CURSOR_BYTES then
        return cursor
    end
    return {
        wm_sec = cursor.wm_sec or cursor.sweep_wm_sec or cursor.prev_wm_sec,
        seen_at_wm = {},
    }
end

local function record_id_of(row: { [string]: any }): string
    local n = tonumber(row.id)
    if not n or n < 1 or n ~= math.floor(n) then return "" end
    return tostring(math.floor(n))
end

local function entity_prefix(kind: string): string
    if kind == "deals" then return "deal" end
    if kind == "persons" then return "person" end
    return "organization"
end

local function build_item(kind: string, domain: string, row: { [string]: any }, parsed_ts: any?): { [string]: any }
    local id = record_id_of(row)
    local source_version = type(parsed_ts) == "table" and (parsed_ts :: { [string]: any }).rfc3339nano or "1970-01-01T00:00:00.000000000Z"
    local occurred_at = type(parsed_ts) == "table" and (parsed_ts :: { [string]: any }).rfc3339 or nil
    local key = "pipedrive:" .. domain .. ":" .. entity_prefix(kind) .. ":" .. id

    local payload: { [string]: any } = {
        provider = "pipedrive",
        domain = domain,
    }
    for k, v in pairs(row) do
        payload[k] = v
    end

    local is_deleted = (row.is_deleted == true) or (kind == "deals" and row.status == "deleted")
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. source_version,
        op = is_deleted and "delete" or "upsert",
        source_version = source_version,
        payload = payload,
    }
    if occurred_at then
        item.occurred_at = occurred_at
    end
    return item
end

local function fetch_page(
    svc: any,
    kind: string,
    component_id: string,
    config: { [string]: any },
    page_cursor: string?,
    updated_since: string?,
    deadline: string?
): (any?, error?)
    local common: { [string]: any } = {
        limit = PAGE_SIZE,
        cursor = page_cursor,
        updated_since = updated_since,
        sort_by = "update_time",
        sort_direction = "asc",
    }
    if kind == "deals" then
        common.pipeline_id = config.pipeline_id
        common.stage_id = config.stage_id
        common.status = config.status
        return svc.list_deals(component_id, common, deadline)
    elseif kind == "persons" then
        common.org_id = config.org_id
        return svc.list_persons(component_id, common, deadline)
    else
        return svc.list_organizations(component_id, common, deadline)
    end
end

local function extract_rows(kind: string, res: { [string]: any }): { any }
    local raw = res[kind]
    if type(raw) == "table" then return raw :: { any } end
    return {}
end

local function sanitize_provider_cursor(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" or #s > MAX_PROVIDER_CURSOR_LEN then return nil end
    return s
end

local function resolve_component_id(r: { [string]: any }, d: { [string]: any }, config: { [string]: any }): (string?, { [string]: any }?)
    local deps_cid = trim(d.component_id)
    local ctx_cid = trim(ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(r.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return nil, data_failure("permission_denied", "connection_id does not match the bound component_id", false, "flow")
        end
    end

    local cid = ambient_cid
    if cid == "" then cid = req_cid end
    if cid == "" then cid = cfg_cid end
    if cid == "" then
        return nil, data_failure("invalid_config", "Pipedrive connection_id is required", false, "flow")
    end
    return cid, nil
end

function M.pull(kind: string, req: any, deps: any?): (any?, error?)
    if kind ~= "deals" and kind ~= "persons" and kind ~= "organizations" then
        return data_failure("invalid_config", "Unsupported Pipedrive pullable resource kind: " .. tostring(kind), false, "flow"), nil
    end

    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id, cid_fail = resolve_component_id(r, d, config)
    if cid_fail or not component_id then
        return cid_fail, nil
    end

    local backfill_sec: integer? = nil
    if config.backfill_since ~= nil and config.backfill_since ~= "" then
        local parsed_bf = timestamp.parse(config.backfill_since)
        if not parsed_bf then
            return data_failure("invalid_config", "config.backfill_since must be a valid RFC3339 timestamp", false, "flow"), nil
        end
        backfill_sec = parsed_bf.sec
    end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local active_page_cursor = sanitize_provider_cursor(cursor.page_cursor)
    local in_sweep = (active_page_cursor ~= nil)

    local prev_wm_sec: integer? = nil
    local prev_seen: { [string]: string } = {}
    local sweep_wm_sec: integer? = nil
    local sweep_seen: { [string]: string } = {}
    local active_since_sec: integer? = nil

    if in_sweep then
        if tonumber(cursor.prev_wm_sec) ~= nil then
            prev_wm_sec = math.floor(tonumber(cursor.prev_wm_sec) :: number)
        end
        prev_seen = load_seen_map(cursor.prev_seen_at_wm)
        if tonumber(cursor.sweep_wm_sec) ~= nil then
            sweep_wm_sec = math.floor(tonumber(cursor.sweep_wm_sec) :: number)
        end
        sweep_seen = load_seen_map(cursor.sweep_seen_at_wm)
        if tonumber(cursor.active_since_sec) ~= nil then
            active_since_sec = math.floor(tonumber(cursor.active_since_sec) :: number)
        end
    else
        if tonumber(cursor.wm_sec) ~= nil then
            prev_wm_sec = math.floor(tonumber(cursor.wm_sec) :: number)
        end
        prev_seen = load_seen_map(cursor.seen_at_wm)
        sweep_wm_sec = prev_wm_sec
        active_since_sec = prev_wm_sec or backfill_sec
    end

    local updated_since_iso: string? = nil
    if active_since_sec ~= nil then
        updated_since_iso = timestamp.from_unix_sec(active_since_sec).rfc3339
    end

    local items: { any } = {}
    local emitted_in_call: { [string]: boolean } = {}
    local seen_page_cursors: { [string]: boolean } = {}
    if active_page_cursor then
        seen_page_cursors[active_page_cursor] = true
    end
    local has_more = false
    local next_page_cursor: string? = active_page_cursor

    for _iter = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_failure("provider_unavailable", "Pipedrive pull deadline elapsed", true, "provider"), nil
        end

        local res, s_err = fetch_page(svc, kind, component_id, config, next_page_cursor, updated_since_iso, deadline)
        if s_err then
            if errors.is(s_err, errors.RATE_LIMITED) then
                return nil, s_err
            end
            if errors.is(s_err, errors.PERMISSION_DENIED) then
                return nil, s_err
            end
            if errors.is(s_err, errors.INVALID) then
                return data_failure("invalid_config", tostring(s_err), false, "flow"), nil
            end
            if errors.is(s_err, errors.NOT_FOUND) then
                return data_failure("not_found", tostring(s_err), false, "connection"), nil
            end
            return data_failure("provider_unavailable", tostring(s_err), true, "provider"), nil
        end

        if type(res) ~= "table" or res.success ~= true then
            return failure_from_result(res, "list Pipedrive " .. kind), nil
        end

        local rt = res :: { [string]: any }
        local domain = trim(rt.domain)
        if domain == "" then domain = "api.pipedrive.com" end
        local rows = extract_rows(kind, rt)

        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local row = raw :: { [string]: any }
                local rec_id = record_id_of(row)
                if rec_id ~= "" then
                    local parsed_ts = timestamp.parse(row.update_time or row.add_time)
                    local rec_sec: integer? = parsed_ts and parsed_ts.sec or nil
                    local rec_ver = parsed_ts and parsed_ts.rfc3339nano or "1970-01-01T00:00:00.000000000Z"

                    if rec_sec ~= nil then
                        if sweep_wm_sec == nil or rec_sec > sweep_wm_sec then
                            sweep_wm_sec = rec_sec
                            sweep_seen = { [rec_id] = rec_ver }
                        elseif rec_sec == sweep_wm_sec then
                            if not sweep_seen[rec_id] or rec_ver > sweep_seen[rec_id] then
                                sweep_seen[rec_id] = rec_ver
                            end
                        end
                    end

                    local before_backfill = (prev_wm_sec == nil and backfill_sec ~= nil and rec_sec ~= nil and rec_sec < backfill_sec)
                    local already_emitted = false
                    if prev_wm_sec ~= nil and rec_sec ~= nil then
                        if rec_sec < prev_wm_sec then
                            already_emitted = true
                        elseif rec_sec == prev_wm_sec then
                            local seen_ver = prev_seen[rec_id]
                            if seen_ver ~= nil and seen_ver >= rec_ver then
                                already_emitted = true
                            end
                        end
                    end

                    if not before_backfill and not already_emitted and not emitted_in_call[rec_id] then
                        items[#items + 1] = build_item(kind, domain, row, parsed_ts)
                        emitted_in_call[rec_id] = true
                    end
                end
            end
        end

        local nc = sanitize_provider_cursor(rt.next_cursor)
        if nc and not seen_page_cursors[nc] then
            seen_page_cursors[nc] = true
            next_page_cursor = nc
            has_more = true
            if #items > 0 then
                break
            end
        else
            next_page_cursor = nil
            has_more = false
            break
        end
    end

    local next_cursor: { [string]: any }
    if has_more and next_page_cursor then
        next_cursor = {
            page_cursor = next_page_cursor,
            active_since_sec = active_since_sec,
            prev_wm_sec = prev_wm_sec,
            prev_seen_at_wm = bound_seen_map(prev_seen),
            sweep_wm_sec = sweep_wm_sec,
            sweep_seen_at_wm = bound_seen_map(sweep_seen),
        }
    else
        local final_wm = sweep_wm_sec or prev_wm_sec or backfill_sec
        local final_seen: { [string]: string } = {}
        if final_wm ~= nil then
            if prev_wm_sec ~= nil and final_wm == prev_wm_sec then
                final_seen = merge_seen_maps(prev_seen, sweep_seen)
            elseif sweep_wm_sec ~= nil and final_wm == sweep_wm_sec then
                final_seen = bound_seen_map(sweep_seen)
            end
        end
        next_cursor = {
            wm_sec = final_wm,
            seen_at_wm = final_seen,
        }
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = ensure_bounded_cursor(next_cursor),
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

-- Full-key enumeration for Data Sync reconcile (reconcile.pull_keys).
-- Never leaks delta updated_since watermarks and strictly excludes deleted records.
-- Reconcile listings cover every record: source filters are left out because
-- the destination deletes any delivered record the listing omits.
function M.pull_keys(kind: string, req: any, deps: any?): (any?, error?)
    if kind ~= "deals" and kind ~= "persons" and kind ~= "organizations" then
        return data_failure("invalid_config", "Unsupported Pipedrive pullable resource kind: " .. tostring(kind), false, "flow"), nil
    end

    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id, cid_fail = resolve_component_id(r, d, config)
    if cid_fail or not component_id then
        return cid_fail, nil
    end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local archived = cursor.archived == true
    local next_page_cursor = sanitize_provider_cursor(cursor.page_cursor)
    local seen_page_cursors: { [string]: boolean } = {}
    if next_page_cursor then
        seen_page_cursors[next_page_cursor] = true
    end

    local keys: { any } = {}
    local emitted: { [string]: boolean } = {}
    local has_more = false

    for _iter = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_failure("provider_unavailable", "Pipedrive reconcile pull_keys deadline elapsed", true, "provider"), nil
        end

        local res, s_err
        if archived then
            res, s_err = svc.list_archived_deals(component_id, {
                limit = PAGE_SIZE,
                cursor = next_page_cursor,
                sort_by = "update_time",
                sort_direction = "asc",
            }, deadline)
        else
            res, s_err = fetch_page(svc, kind, component_id, {}, next_page_cursor, nil, deadline)
        end
        if s_err then
            if errors.is(s_err, errors.RATE_LIMITED) then
                return nil, s_err
            end
            if errors.is(s_err, errors.PERMISSION_DENIED) then
                return nil, s_err
            end
            if errors.is(s_err, errors.INVALID) then
                return data_failure("invalid_config", tostring(s_err), false, "flow"), nil
            end
            if errors.is(s_err, errors.NOT_FOUND) then
                return data_failure("not_found", tostring(s_err), false, "connection"), nil
            end
            return data_failure("provider_unavailable", tostring(s_err), true, "provider"), nil
        end

        if type(res) ~= "table" or res.success ~= true then
            return failure_from_result(res, "list Pipedrive " .. kind .. " keys"), nil
        end

        local rt = res :: { [string]: any }
        local domain = trim(rt.domain)
        if domain == "" then domain = "api.pipedrive.com" end
        local rows = extract_rows(kind, rt)

        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local row = raw :: { [string]: any }
                local rec_id = record_id_of(row)
                if rec_id ~= "" then
                    local item = build_item(kind, domain, row, timestamp.parse(row.update_time or row.add_time))
                    if item.op ~= "delete" and not emitted[rec_id] then
                        keys[#keys + 1] = {
                            item_key = item.item_key,
                            dedup_key = item.item_key,
                        }
                        emitted[rec_id] = true
                    end
                end
            end
        end

        local nc = sanitize_provider_cursor(rt.next_cursor)
        if nc and seen_page_cursors[nc] then
            return data_failure("provider_error", "Pipedrive " .. kind .. " listing cursor did not advance", true, "provider"), nil
        end
        if nc then
            seen_page_cursors[nc] = true
            next_page_cursor = nc
        elseif kind == "deals" and not archived then
            -- Archived deals are listed by their own endpoint.
            archived = true
            next_page_cursor = nil
            seen_page_cursors = {}
        else
            has_more = false
            break
        end
        has_more = true
        if #keys > 0 then
            break
        end
    end

    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { page_cursor = next_page_cursor, archived = archived } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for Asana REST API v1.0
-- (asana_projects, asana_tasks, asana_users).
--
-- Key invariants:
--   * Bounded non-bricking pagination (limit=100, opaque offset, MAX_INTERNAL_PAGES=5,
--     MAX_SEEN_AT_WM=500, MAX_SWEEP_PAGES=1000 guard against infinite offset loops)
--   * Deterministic source_version: fixed-width UTC RFC3339NANO for projects/tasks
--     and deterministic SHA-256 content digest for users
--   * Exact same-second/sub-second watermark tie tracking (seen_at_wm) across
--     multi-page sweeps so ties are never dropped
--   * Full-key reconcile.pull_keys sweeps without leaking delta watermarks
--   * Passes capacity-scoped errors.RATE_LIMITED through as typed RPC errors

local ctx = require("ctx")
local hash = require("hash")
local time = require("time")
local service = require("service")
local timestamp = require("timestamp")
local url_guard = require("url_guard")

local M = {}

local PAGE_SIZE = 100
local MAX_INTERNAL_PAGES = 5
local MAX_SEEN_AT_WM = 500
local MAX_SWEEP_PAGES = 1000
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
    if r.error_code == "invalid_response" or r.error_kind == "invalid_response" or status >= 500 or status == 0 then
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

local function bound_seen_map(map: { [string]: string }): { [string]: string }
    local keys: { string } = {}
    for k, _ in pairs(map) do
        keys[#keys + 1] = k
    end
    if #keys <= MAX_SEEN_AT_WM then
        return map
    end
    table.sort(keys)
    local out: { [string]: string } = {}
    for i = 1, MAX_SEEN_AT_WM do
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

local function entity_singular(kind: string): string
    if kind == "projects" then return "project" end
    if kind == "tasks" then return "task" end
    return "user"
end

local function deterministic_user_version(row: { [string]: any }): string
    local canonical = tostring(row.gid or "") .. "|" .. tostring(row.name or "") .. "|" .. tostring(row.email or "")
    local digest, h_err = hash.sha256(canonical)
    if not h_err and type(digest) == "string" and digest ~= "" then
        return "sha256:" .. (digest :: string):lower()
    end
    return "user:" .. tostring(row.gid or "")
end

local function build_item(kind: string, workspace_gid: string, row: { [string]: any }, parsed_ts: any?): { [string]: any }
    local gid = trim(row.gid)
    local ws = trim(row.workspace_gid)
    if ws == "" then ws = workspace_gid end
    local key = "asana:" .. ws .. ":" .. entity_singular(kind) .. ":" .. gid

    local source_version: string
    local occurred_at: string? = nil
    if kind == "users" then
        source_version = deterministic_user_version(row)
    else
        source_version = type(parsed_ts) == "table"
            and (parsed_ts :: { [string]: any }).rfc3339nano
            or "1970-01-01T00:00:00.000000000Z"
        occurred_at = type(parsed_ts) == "table" and (parsed_ts :: { [string]: any }).rfc3339 or nil
    end

    local payload: { [string]: any } = {
        provider = "asana",
        workspace_gid = ws,
    }
    for k, v in pairs(row) do
        payload[k] = v
    end
    payload.workspace_gid = ws

    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. source_version,
        op = "upsert",
        source_version = source_version,
        payload = payload,
    }
    if occurred_at then
        item.occurred_at = occurred_at
    end
    return item
end

local function validate_source_config(kind: string, config: { [string]: any }): (integer?, { [string]: any }?)
    local backfill_sec: integer? = nil
    if config.backfill_since ~= nil and config.backfill_since ~= "" then
        local parsed_bf = timestamp.parse(config.backfill_since)
        if not parsed_bf then
            return nil, data_failure("invalid_config", "config.backfill_since must be a valid RFC3339/ISO-8601 timestamp", false, "flow")
        end
        backfill_sec = parsed_bf.sec
    end
    if kind == "tasks" then
        local has_proj = config.project_gid ~= nil and trim(config.project_gid) ~= ""
        local has_sec = config.section_gid ~= nil and trim(config.section_gid) ~= ""
        if not has_proj and not has_sec then
            return nil, data_failure("invalid_config", "asana_tasks source requires exactly one of config.project_gid or config.section_gid", false, "flow")
        end
        if has_proj and has_sec then
            return nil, data_failure("invalid_config", "asana_tasks accepts either config.project_gid or config.section_gid, not both (mutually exclusive in Asana)", false, "flow")
        end
        if has_proj then
            local _, pg_err = url_guard.validate_gid(config.project_gid, "config.project_gid")
            if pg_err then return nil, data_failure("invalid_config", tostring(pg_err), false, "flow") end
        end
        if has_sec then
            local _, sg_err = url_guard.validate_gid(config.section_gid, "config.section_gid")
            if sg_err then return nil, data_failure("invalid_config", tostring(sg_err), false, "flow") end
        end
    elseif config.workspace_gid ~= nil and trim(config.workspace_gid) ~= "" then
        local _, wg_err = url_guard.validate_gid(config.workspace_gid, "config.workspace_gid")
        if wg_err then return nil, data_failure("invalid_config", tostring(wg_err), false, "flow") end
    end
    return backfill_sec, nil
end

local function fetch_page(
    svc: any,
    kind: string,
    component_id: string,
    config: { [string]: any },
    offset: string?,
    modified_since: string?,
    deadline: string?
): (any?, error?)
    if kind == "projects" then
        return svc.list_projects(component_id, {
            workspace_gid = (config.workspace_gid ~= "" and config.workspace_gid or nil),
            archived = config.archived,
            limit = PAGE_SIZE,
            offset = offset,
        }, deadline)
    elseif kind == "tasks" then
        return svc.list_tasks(component_id, {
            project_gid = (config.project_gid ~= "" and config.project_gid or nil),
            section_gid = (config.section_gid ~= "" and config.section_gid or nil),
            completed_since = (config.completed_since ~= "" and config.completed_since or nil),
            modified_since = modified_since,
            limit = PAGE_SIZE,
            offset = offset,
        }, deadline)
    else
        return svc.list_users(component_id, {
            workspace_gid = (config.workspace_gid ~= "" and config.workspace_gid or nil),
            limit = PAGE_SIZE,
            offset = offset,
        }, deadline)
    end
end

local function extract_rows(kind: string, res: { [string]: any }): { any }
    local raw = res[kind]
    if type(raw) == "table" then return raw :: { any } end
    return {}
end

local function map_service_error(s_err: error): (any?, error?)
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

function M.pull(kind: string, req: any, deps: any?): (any?, error?)
    if kind ~= "projects" and kind ~= "tasks" and kind ~= "users" then
        return data_failure("invalid_config", "Unsupported Asana pullable resource kind: " .. tostring(kind), false, "flow"), nil
    end

    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = trim(d.component_id)
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
    if component_id == "" then component_id = trim(r.component_id) end
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then
        return data_failure("invalid_config", "Asana connection_id is required", false, "flow"), nil
    end

    local backfill_sec, cfg_fail = validate_source_config(kind, config)
    if cfg_fail then return cfg_fail, nil end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local in_sweep = (type(cursor.offset) == "string" and trim(cursor.offset) ~= "")
    local current_offset: string? = in_sweep and trim(cursor.offset) or nil
    local pages_in_sweep: integer = in_sweep and math.max(0, math.floor(tonumber(cursor.pages_in_sweep) or 0)) or 0
    local pass_key: string = (type(cursor.pass_key) == "string" and trim(cursor.pass_key) ~= "")
        and trim(cursor.pass_key)
        or (kind .. ":" .. tostring(time.now():unix_nano()))

    local prev_wm_sec: integer? = nil
    local prev_seen: { [string]: string } = {}
    local sweep_wm_sec: integer? = nil
    local sweep_seen: { [string]: string } = {}
    local active_since_sec: integer? = nil

    if kind ~= "users" then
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
    end

    local modified_since_iso: string? = nil
    if kind == "tasks" and active_since_sec ~= nil then
        modified_since_iso = timestamp.from_unix(active_since_sec, 0).rfc3339
    end

    local items: { any } = {}
    local emitted_in_call: { [string]: boolean } = {}
    local has_more = false
    local next_offset: string? = nil
    local last_workspace_gid = trim(config.workspace_gid)

    for _iter = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_failure("provider_unavailable", "Asana pull deadline elapsed", true, "provider"), nil
        end

        local res, s_err = fetch_page(svc, kind, component_id, config, current_offset, modified_since_iso, deadline)
        if s_err then
            return map_service_error(s_err)
        end
        if type(res) ~= "table" or res.success ~= true then
            return failure_from_result(res, "list Asana " .. kind), nil
        end

        pages_in_sweep = pages_in_sweep + 1
        local rt = res :: { [string]: any }
        local workspace_gid = trim(rt.workspace_gid)
        if workspace_gid == "" then workspace_gid = trim(config.workspace_gid) end
        if workspace_gid == "" then workspace_gid = "unknown" end
        last_workspace_gid = workspace_gid
        local rows = extract_rows(kind, rt)

        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local row = raw :: { [string]: any }
                local rec_gid = trim(row.gid)
                if rec_gid ~= "" then
                    if kind == "users" then
                        -- Complete snapshot streaming: emit every user with a deterministic
                        -- SHA-256 source_version and O(1) cursor (no 500-entry lossy map).
                        if not emitted_in_call[rec_gid] then
                            items[#items + 1] = build_item(kind, workspace_gid, row, nil)
                            emitted_in_call[rec_gid] = true
                        end
                    else
                        local parsed_ts = timestamp.parse(row.modified_at or row.created_at)
                        local rec_sec: integer? = parsed_ts and parsed_ts.sec or nil
                        local rec_ver = parsed_ts and parsed_ts.rfc3339nano or "1970-01-01T00:00:00.000000000Z"

                        if rec_sec ~= nil then
                            if sweep_wm_sec == nil or rec_sec > sweep_wm_sec then
                                sweep_wm_sec = rec_sec
                                sweep_seen = { [rec_gid] = rec_ver }
                            elseif rec_sec == sweep_wm_sec then
                                if not sweep_seen[rec_gid] or rec_ver > sweep_seen[rec_gid] then
                                    sweep_seen[rec_gid] = rec_ver
                                end
                            end
                        end

                        local before_backfill = (prev_wm_sec == nil and backfill_sec ~= nil and rec_sec ~= nil and rec_sec < backfill_sec)
                        local already_emitted = false
                        if prev_wm_sec ~= nil and rec_sec ~= nil then
                            if rec_sec < prev_wm_sec then
                                already_emitted = true
                            elseif rec_sec == prev_wm_sec then
                                local seen_ver = prev_seen[rec_gid]
                                if seen_ver ~= nil and seen_ver >= rec_ver then
                                    already_emitted = true
                                end
                            end
                        end

                        if not before_backfill and not already_emitted and not emitted_in_call[rec_gid] then
                            items[#items + 1] = build_item(kind, workspace_gid, row, parsed_ts)
                            emitted_in_call[rec_gid] = true
                        end
                    end
                end
            end
        end

        local candidate_offset = (type(rt.next_offset) == "string" and trim(rt.next_offset) ~= "") and trim(rt.next_offset) or nil
        -- Bounded non-bricking pagination: stop if Asana stops returning an offset,
        -- repeats the same offset, or exceeds MAX_SWEEP_PAGES.
        if candidate_offset ~= nil and candidate_offset ~= current_offset and pages_in_sweep < MAX_SWEEP_PAGES then
            next_offset = candidate_offset
            current_offset = candidate_offset
            has_more = true
            if #items > 0 then
                break
            end
        else
            next_offset = nil
            has_more = false
            break
        end
    end

    local next_cursor: { [string]: any }
    local coverage: { [string]: any }
    if kind == "users" then
        if has_more and next_offset ~= nil then
            next_cursor = {
                offset = next_offset,
                pages_in_sweep = pages_in_sweep,
                pass_key = pass_key,
            }
        else
            next_cursor = {}
        end
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = last_workspace_gid ~= "" and last_workspace_gid or "global",
            final = not has_more,
        }
    else
        if has_more and next_offset ~= nil then
            next_cursor = {
                offset = next_offset,
                pages_in_sweep = pages_in_sweep,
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
        coverage = { mode = "delta" }
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = coverage,
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

-- Full-key enumeration for Data Sync reconcile (reconcile.lua).
-- Runs a clean offset sweep (never sending modified_since or leaking delta watermark state).
function M.pull_keys(kind: string, req: any, deps: any?): (any?, error?)
    if kind ~= "projects" and kind ~= "tasks" and kind ~= "users" then
        return data_failure("invalid_config", "Unsupported Asana pullable resource kind: " .. tostring(kind), false, "flow"), nil
    end

    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = trim(d.component_id)
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
    if component_id == "" then component_id = trim(r.component_id) end
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then
        return data_failure("invalid_config", "Asana connection_id is required", false, "flow"), nil
    end

    local _, cfg_fail = validate_source_config(kind, config)
    if cfg_fail then return cfg_fail, nil end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local current_offset: string? = (type(cursor.offset) == "string" and trim(cursor.offset) ~= "") and trim(cursor.offset) or nil

    -- Reconcile listings cover the whole workspace or project/section: state and
    -- time filters are left out because the destination deletes any delivered
    -- record the listing omits.
    local scope = {
        workspace_gid = config.workspace_gid,
        project_gid = config.project_gid,
        section_gid = config.section_gid,
    }

    local keys: { any } = {}
    local emitted: { [string]: boolean } = {}
    local has_more = false
    local next_offset: string? = nil

    for _iter = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_failure("provider_unavailable", "Asana reconcile pull_keys deadline elapsed", true, "provider"), nil
        end

        -- Full-key reconcile sweep: pass modified_since = nil (never leak delta watermark).
        local res, s_err = fetch_page(svc, kind, component_id, scope, current_offset, nil, deadline)
        if s_err then
            return map_service_error(s_err)
        end
        if type(res) ~= "table" or res.success ~= true then
            return failure_from_result(res, "list Asana " .. kind .. " keys"), nil
        end

        local rt = res :: { [string]: any }
        local workspace_gid = trim(rt.workspace_gid)
        if workspace_gid == "" then workspace_gid = trim(config.workspace_gid) end
        if workspace_gid == "" then workspace_gid = "unknown" end
        local rows = extract_rows(kind, rt)

        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local row = raw :: { [string]: any }
                local rec_gid = trim(row.gid)
                if rec_gid ~= "" then
                    if not emitted[rec_gid] then
                        local parsed_ts = (kind ~= "users") and timestamp.parse(row.modified_at or row.created_at) or nil
                        local item = build_item(kind, workspace_gid, row, parsed_ts)
                        keys[#keys + 1] = {
                            item_key = item.item_key,
                            dedup_key = item.item_key,
                        }
                        emitted[rec_gid] = true
                    end
                end
            end
        end

        local candidate_offset = (type(rt.next_offset) == "string" and trim(rt.next_offset) ~= "") and trim(rt.next_offset) or nil
        if candidate_offset ~= nil and candidate_offset == current_offset then
            return data_failure("provider_error", "Asana " .. kind .. " offset did not advance", true, "provider"), nil
        end
        if candidate_offset ~= nil then
            next_offset = candidate_offset
            current_offset = candidate_offset
            has_more = true
            if #keys > 0 then
                break
            end
        else
            next_offset = nil
            has_more = false
            break
        end
    end

    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = (has_more and next_offset ~= nil) and { offset = next_offset } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

return M

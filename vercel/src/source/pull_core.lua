-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for Vercel deployment records.
-- Tracks non-terminal deployments across polls (retaining newest MAX_PENDING
-- entries and short-circuiting on 401/403/429) so state transitions
-- (QUEUED/INITIALIZING/BUILDING -> READY/ERROR/CANCELED) are never dropped by
-- Vercel's createdAt-based `since` filter, loops internally across filtered-out
-- pages (emitting retry_after_ms when bounded cap is hit with empty items),
-- honors backfill_since and req.deadline, supports reconcile pull_keys, and
-- maps errors to the canonical kickside.data DataError taxonomy.

local ctx = require("ctx")
local time = require("time")
local service = require("service")

local M = {}

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100
local MAX_PENDING = 50
local MAX_INTERNAL_PAGES = 5
local EMPTY_PAGE_RETRY_AFTER_MS = 100

local TERMINAL_STATES: { [string]: boolean } = {
    READY = true,
    ERROR = true,
    CANCELED = true,
}

local VALID_DEPLOY_STATES: { [string]: boolean } = {
    BUILDING = true,
    BLOCKED = true,
    ERROR = true,
    INITIALIZING = true,
    QUEUED = true,
    READY = true,
    CANCELED = true,
}

local VALID_DEPLOY_TARGETS: { [string]: boolean } = {
    production = true,
    preview = true,
}

local STATE_RANK: { [string]: number } = {
    QUEUED = 1,
    BLOCKED = 2,
    INITIALIZING = 3,
    BUILDING = 4,
    CANCELED = 5,
    ERROR = 6,
    READY = 7,
}

local UNKNOWN_STATE_RANK = 8

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function nonempty(a: any, b: any): string
    if type(a) == "string" and a ~= "" then return a end
    if type(b) == "string" and b ~= "" then return b end
    return ""
end

local function max_positive_ts(a: any, b: any, c: any): number
    local best = 0
    for _, v in ipairs({ a, b, c }) do
        local n = tonumber(v)
        if n and n == n and n > best then
            best = n
        end
    end
    return math.floor(best)
end

local function matches_project_filter(dep: { [string]: any }, project_filter: string?): boolean
    if not project_filter or project_filter == "" then return true end
    local want = project_filter:lower()
    local dep_pid = trim(dep.project_id):lower()
    if dep_pid ~= "" and dep_pid == want then return true end
    if want:sub(1, 4) ~= "prj_" then
        local dep_name = trim(dep.name):lower()
        if dep_name ~= "" and dep_name == want then return true end
    end
    return false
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
        err_obj.retry_after_ms = retry_after_ms
    end
    return {
        success = false,
        error = err_obj,
    }
end

local function failure_from_result(result: any, action: string): { [string]: any }
    local r = type(result) == "table" and (result :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "provider", tonumber(r.retry_after_ms))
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

local function is_project_not_allowed_error(err: error?): boolean
    if not err or not errors.is(err, errors.PERMISSION_DENIED) then return false end
    local ok, details = pcall(function()
        return (err :: any):details()
    end)
    return ok and type(details) == "table" and (details :: { [string]: any }).reason == "project_not_allowed"
end

local function parse_since_ms(raw: any): (number?, string?)
    if raw == nil then return nil, nil end
    if type(raw) == "number" then
        if raw ~= raw or raw < 0 then return nil, "config.backfill_since must be a valid timestamp" end
        return math.floor(raw), nil
    end
    local s = trim(raw)
    if s == "" then return nil, nil end
    local numeric = tonumber(s)
    if numeric and numeric == numeric and numeric >= 0 then
        return math.floor(numeric), nil
    end
    local parsed, p_err = time.parse(time.RFC3339, s)
    if p_err or not parsed then
        return nil, "config.backfill_since must be an RFC3339 timestamp or Unix milliseconds"
    end
    return math.floor(parsed:unix() * 1000), nil
end

local function is_deadline_elapsed(deadline: string?): boolean
    if type(deadline) ~= "string" or deadline == "" then return false end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then return false end
    return parsed:sub(time.now()):seconds() <= 0
end

local function ms_to_rfc3339(ms: any): string?
    local n = tonumber(ms)
    if not n or n ~= n or n <= 0 then
        return nil
    end
    local sec = math.floor(n / 1000)
    local nsec = math.floor((n % 1000) * 1000000)
    return time.unix(sec, nsec):utc():format(time.RFC3339)
end

function M.item_from(dep: { [string]: any }): { [string]: any }
    local id = nonempty(dep.id, dep.uid)
    local state = tostring(dep.state or "UNKNOWN")
    local rank = STATE_RANK[state] or UNKNOWN_STATE_RANK
    local version_int = max_positive_ts(dep.ready_at, dep.building_at, dep.created_at)
    local occurred_at = ms_to_rfc3339(dep.created_at)
    local key = "vercel:deployment:" .. id
    -- Standard Vercel lifecycle progressions (QUEUED -> BLOCKED -> INITIALIZING
    -- -> BUILDING -> CANCELED/ERROR/READY) are bytewise-monotonic by rank first;
    -- dedup_key handles any non-linear edge transitions cleanly.
    local source_version = string.format("%d:%013d:%s", rank, version_int, state)
    return {
        item_key = key,
        dedup_key = key .. ":" .. state .. ":" .. tostring(version_int),
        op = "upsert",
        source_version = source_version,
        occurred_at = occurred_at,
        payload = {
            provider = "vercel",
            id = id,
            uid = nonempty(dep.uid, id),
            name = tostring(dep.name or ""),
            project_id = dep.project_id,
            url = dep.url,
            state = dep.state,
            target = dep.target,
            created_at = dep.created_at,
            ready_at = dep.ready_at,
            creator = dep.creator,
            inspector_url = dep.inspector_url,
            git_ref = dep.git_ref,
            git_sha = dep.git_sha,
            git_repo = dep.git_repo,
            error_code = dep.error_code,
            error_message = dep.error_message,
        },
    }
end

local function load_pending(raw: any): { { id: string, state: string } }
    local out: { { id: string, state: string } } = {}
    if type(raw) ~= "table" then return out end
    local seen: { [string]: boolean } = {}
    for _, entry in ipairs(raw :: { any }) do
        if type(entry) == "table" then
            local et = entry :: { [string]: any }
            local id = trim(et.id)
            local st = trim(et.state)
            if id ~= "" and not seen[id] then
                seen[id] = true
                out[#out + 1] = { id = id, state = st ~= "" and st or "UNKNOWN" }
                if #out >= MAX_PENDING then break end
            end
        end
    end
    return out
end

-- Encodes pending entries newest-first (freshly discovered non-terminal builds
-- first, followed by surviving carried entries) and caps at MAX_PENDING so
-- older stuck builds are evicted instead of starving newly created deployments.
local function encode_pending(
    pending_map: { [string]: string },
    fresh_order: { string },
    carried_order: { string }
): { { id: string, state: string } }?
    local out: { { id: string, state: string } } = {}
    local seen: { [string]: boolean } = {}
    local function append_list(order: { string })
        for _, id in ipairs(order) do
            if #out >= MAX_PENDING then return end
            local st = pending_map[id]
            if st and not seen[id] then
                seen[id] = true
                out[#out + 1] = { id = id, state = st }
            end
        end
    end
    append_list(fresh_order)
    append_list(carried_order)
    if #out == 0 then return nil end
    return out
end

function M.pull(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = trim(d.component_id)
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
    if component_id == "" then component_id = trim(r.component_id) end
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then
        return data_failure("invalid_config", "Vercel connection_id is required", false, "flow"), nil
    end

    local backfill_ms, bf_err = parse_since_ms(config.backfill_since)
    if bf_err then
        return data_failure("invalid_config", bf_err, false, "flow"), nil
    end

    local limit = math.floor(tonumber(r.limit) or DEFAULT_LIMIT)
    if limit < 1 then limit = 1 end
    if limit > MAX_LIMIT then limit = MAX_LIMIT end

    local state_filter = type(config.state) == "string" and trim(config.state) ~= "" and trim(config.state):upper() or nil
    if state_filter and not VALID_DEPLOY_STATES[state_filter] then
        return data_failure("invalid_config", "Invalid deployment state: " .. state_filter, false, "flow"), nil
    end
    local target_filter = type(config.target) == "string" and trim(config.target) ~= "" and trim(config.target):lower() or nil
    if target_filter and not VALID_DEPLOY_TARGETS[target_filter] then
        return data_failure("invalid_config", "target must be production or preview", false, "flow"), nil
    end
    local project_filter = type(config.project_id) == "string" and trim(config.project_id) ~= "" and trim(config.project_id) or nil

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local initial_until = tonumber(cursor.until_ts)
    local high_water = tonumber(cursor.high_water_ms) or 0
    local since_ts: number? = nil
    if initial_until then
        since_ts = tonumber(cursor.since_ts)
    elseif high_water > 0 then
        -- Subtract 1ms so strict `>` vs `>=` on Vercel `since` never skips
        -- same-millisecond deployments (deduped cleanly via dedup_key).
        since_ts = math.max(0, high_water - 1)
    elseif backfill_ms then
        since_ts = backfill_ms
    end

    -- Prefer ctx deadline; fall back to req.deadline (matches platform round/pull.lua).
    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    local items: { any } = {}
    local emitted_ids: { [string]: boolean } = {}
    local pending_map: { [string]: string } = {}
    local fresh_pending_order: { string } = {}
    local carried_pending_order: { string } = {}

    local function track_pending(id: string, st: string, is_fresh: boolean)
        if id == "" or TERMINAL_STATES[st] then
            pending_map[id] = nil
            return
        end
        if is_fresh then
            fresh_pending_order[#fresh_pending_order + 1] = id
        else
            carried_pending_order[#carried_pending_order + 1] = id
        end
        pending_map[id] = st
    end

    -- Re-poll previously non-terminal deployments on fresh poll cycles so state
    -- transitions (BUILDING -> READY/ERROR/CANCELED) are never missed when
    -- high_water_ms advances past their createdAt timestamp.
    local prev_pending = load_pending(cursor.pending)
    if initial_until == nil then
        for _, entry in ipairs(prev_pending) do
            if is_deadline_elapsed(deadline) then
                return data_failure("provider_unavailable", "Vercel pull deadline elapsed", true, "provider"), nil
            end
            local dep_res, dep_err = svc.get_deployment(component_id, { deployment_id = entry.id }, deadline)
            if dep_err then
                if is_project_not_allowed_error(dep_err) then
                    -- Project removed from allowed_project_ids: drop from pending.
                elseif errors.is(dep_err, errors.PERMISSION_DENIED) then
                    return nil, dep_err
                elseif errors.is(dep_err, errors.NOT_FOUND) then
                    return data_failure("not_found", tostring(dep_err), false, "connection"), nil
                elseif errors.is(dep_err, errors.UNAVAILABLE) and is_deadline_elapsed(deadline) then
                    -- Short-circuit immediately when the pull deadline has elapsed.
                    return data_failure("provider_unavailable", tostring(dep_err), true, "provider"), nil
                else
                    -- Per-deployment transient hiccup: retain entry in pending and continue poll.
                    track_pending(entry.id, entry.state, false)
                end
            elseif type(dep_res) == "table" and dep_res.success == true and type(dep_res.deployment) == "table" then
                local dep = dep_res.deployment :: { [string]: any }
                local dep_id = nonempty(dep.id, dep.uid)
                local dep_state = trim(dep.state)
                if dep_id == "" or dep_state == "" then
                    -- Incomplete deployment payload: keep previous pending entry intact.
                    track_pending(entry.id, entry.state, false)
                elseif matches_project_filter(dep, project_filter) then
                    if dep_state ~= entry.state then
                        local matches_state = (not state_filter) or (dep_state == state_filter)
                        local matches_target = (not target_filter) or (tostring(dep.target or ""):lower() == target_filter)
                        if matches_state and matches_target then
                            items[#items + 1] = M.item_from(dep)
                            emitted_ids[entry.id] = true
                        end
                    end
                    if not TERMINAL_STATES[dep_state] then
                        track_pending(entry.id, dep_state, false)
                    end
                end
            elseif type(dep_res) == "table" then
                local st = tonumber(dep_res.status_code) or 0
                if st == 401 or st == 403 or st == 429 or dep_res.error_kind == "rate_limited" then
                    -- Short-circuit immediately on auth/rate-limit errors instead of
                    -- burning remaining pending-poll HTTP calls.
                    return failure_from_result(dep_res, "poll Vercel pending deployment"), nil
                elseif st ~= 404 then
                    -- Transient 5xx on single deployment check: keep pending for next cycle.
                    track_pending(entry.id, entry.state, false)
                end
            end
        end
    else
        -- Mid-pagination: preserve previously tracked pending IDs intact.
        for _, entry in ipairs(prev_pending) do
            track_pending(entry.id, entry.state, false)
        end
    end

    -- Floor high_water_ms at backfill_ms so a page containing only older rows
    -- never pins next_cursor.high_water_ms backward before backfill_since.
    local max_created = math.max(high_water, backfill_ms or 0)
    local cur_until = initial_until
    local seen_untils: { [number]: boolean } = {}
    if cur_until then seen_untils[cur_until] = true end

    local next_until: number? = nil
    local reached_backfill_boundary = false

    -- Loop internally up to MAX_INTERNAL_PAGES when a page is completely
    -- filtered out by allowed_project_ids, state_filter, or backfill_since so
    -- pagination is never silently truncated.
    -- NOTE: We intentionally do NOT pass `state_filter` upstream so non-terminal
    -- deployments (QUEUED/INITIALIZING/BUILDING) are always observed and tracked
    -- in `cursor.pending`, ensuring later transitions into `state_filter` are
    -- never missed after `high_water_ms` advances.
    for _page = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_failure("provider_unavailable", "Vercel pull deadline elapsed", true, "provider"), nil
        end
        local res, s_err = svc.list_deployments(component_id, {
            project_id = project_filter,
            target = target_filter,
            limit = limit,
            until_ts = cur_until,
            since_ts = since_ts,
        }, deadline, { include_cursor_meta = true })

        if s_err then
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
            return failure_from_result(res, "list Vercel deployments"), nil
        end

        local raw_max = tonumber(res.raw_max_created_ms)
        if raw_max and raw_max > max_created then
            max_created = raw_max
        end

        local deployments = type(res.deployments) == "table" and (res.deployments :: { any }) or {}
        local page_all_before_backfill = backfill_ms ~= nil and #deployments > 0

        for _, raw in ipairs(deployments) do
            if type(raw) == "table" then
                local dep = raw :: { [string]: any }
                local dep_id = nonempty(dep.id, dep.uid)
                local created_ms = tonumber(dep.created_at) or 0
                if not backfill_ms or created_ms == 0 or created_ms >= backfill_ms then
                    page_all_before_backfill = false
                    if created_ms > max_created then
                        max_created = created_ms
                    end
                    -- Skip malformed rows missing both id and uid (never emit empty item_key).
                    if dep_id ~= "" then
                        local dep_state = tostring(dep.state or "UNKNOWN")
                        track_pending(dep_id, dep_state, true)
                        local matches_state = (not state_filter) or (dep_state == state_filter)
                        if matches_state and not emitted_ids[dep_id] then
                            items[#items + 1] = M.item_from(dep)
                            emitted_ids[dep_id] = true
                        end
                    end
                end
            end
        end

        local candidate_next = tonumber(res.next_until)
        if candidate_next and backfill_ms and candidate_next < backfill_ms then
            reached_backfill_boundary = true
            next_until = nil
            break
        end
        if page_all_before_backfill then
            reached_backfill_boundary = true
            next_until = nil
            break
        end

        if candidate_next and not seen_untils[candidate_next] then
            next_until = candidate_next
        else
            next_until = nil
        end

        if #items > 0 or not next_until then
            break
        end

        -- Page produced zero items after filtering but upstream has older pages;
        -- continue scanning internally up to MAX_INTERNAL_PAGES.
        seen_untils[next_until] = true
        cur_until = next_until
    end

    local has_more = (next_until ~= nil) and (not reached_backfill_boundary)
    local encoded_pending = encode_pending(pending_map, fresh_pending_order, carried_pending_order)
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = {
            until_ts = next_until,
            since_ts = since_ts,
            high_water_ms = max_created,
            pending = encoded_pending,
        }
    else
        next_cursor = {
            high_water_ms = max_created,
            pending = encoded_pending,
        }
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    -- Per kickside.data:pullable contract: has_more=true with empty items requires retry_after_ms.
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

function M.pull_keys(req: any, opts: any?, deps: any?): (any?, error?)
    local page, pull_err = M.pull(req, opts, deps)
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

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for Vercel deployment records.
-- Emits canonical pullable items with cursor pagination, backfill_since support,
-- DataError taxonomy, and reconcile pull_keys.

local ctx = require("ctx")
local time = require("time")
local service = require("service")

local M = {}

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function data_failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then
        err_obj.auth_expired = true
    end
    local out: { [string]: any } = {
        success = false,
        error = err_obj,
    }
    if retry_after_ms ~= nil then
        out.retry_after_ms = retry_after_ms
    end
    return out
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
    if status >= 500 or status == 0 then
        return data_failure("provider_unavailable", msg, true, "provider")
    end
    return data_failure("provider_error", msg, false, "provider")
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

local function ms_to_rfc3339(ms: any): string
    local n = tonumber(ms)
    if not n or n ~= n or n <= 0 then
        return time.now():utc():format(time.RFC3339)
    end
    local sec = math.floor(n / 1000)
    local nsec = math.floor((n % 1000) * 1000000)
    return time.unix(sec, nsec):utc():format(time.RFC3339)
end

function M.item_from(dep: { [string]: any }): { [string]: any }
    local id = tostring(dep.id or dep.uid or "")
    local state = tostring(dep.state or "UNKNOWN")
    local version_ts = tonumber(dep.ready_at) or tonumber(dep.created_at) or 0
    local occurred_at = ms_to_rfc3339(dep.created_at)
    local key = "vercel:deployment:" .. id
    return {
        item_key = key,
        dedup_key = key .. ":" .. state .. ":" .. tostring(math.floor(version_ts)),
        op = "upsert",
        source_version = tostring(math.floor(version_ts)),
        occurred_at = occurred_at,
        payload = {
            provider = "vercel",
            id = id,
            uid = tostring(dep.uid or id),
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

function M.pull(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = trim(d.component_id)
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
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

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local until_ts = tonumber(cursor.until_ts)
    local high_water = tonumber(cursor.high_water_ms) or 0
    local since_ts: number? = nil
    if until_ts then
        since_ts = tonumber(cursor.since_ts)
    elseif high_water > 0 then
        since_ts = high_water
    elseif backfill_ms then
        since_ts = backfill_ms
    end

    local deadline = ctx.get("deadline")
    local res, s_err = svc.list_deployments(component_id, {
        project_id = type(config.project_id) == "string" and trim(config.project_id) ~= "" and trim(config.project_id) or nil,
        target = type(config.target) == "string" and trim(config.target) ~= "" and trim(config.target) or nil,
        state = type(config.state) == "string" and trim(config.state) ~= "" and trim(config.state) or nil,
        limit = limit,
        until_ts = until_ts,
        since_ts = since_ts,
    }, type(deadline) == "string" and deadline or nil)

    if s_err then
        if errors.is(s_err, errors.PERMISSION_DENIED) then
            return nil, s_err
        end
        if errors.is(s_err, errors.INVALID) then
            return data_failure("invalid_config", tostring(s_err), false, "flow"), nil
        end
        if errors.is(s_err, errors.NOT_FOUND) then
            return data_failure("auth_expired", tostring(s_err), false, "connection"), nil
        end
        return data_failure("provider_unavailable", tostring(s_err), true, "provider"), nil
    end

    if type(res) ~= "table" or res.success ~= true then
        return failure_from_result(res, "list Vercel deployments"), nil
    end

    local deployments = type(res.deployments) == "table" and (res.deployments :: { any }) or {}
    local items: { any } = {}
    local max_created = high_water
    for _, raw in ipairs(deployments) do
        if type(raw) == "table" then
            local dep = raw :: { [string]: any }
            local created_ms = tonumber(dep.created_at) or 0
            if not backfill_ms or created_ms == 0 or created_ms >= backfill_ms then
                items[#items + 1] = M.item_from(dep)
                if created_ms > max_created then
                    max_created = created_ms
                end
            end
        end
    end

    local next_until = tonumber(res.next_until)
    local has_more = next_until ~= nil and #items > 0 and next_until ~= until_ts
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = {
            until_ts = next_until,
            since_ts = since_ts,
            high_water_ms = max_created,
        }
    else
        next_cursor = {
            high_water_ms = max_created,
        }
    end

    return {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }, nil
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

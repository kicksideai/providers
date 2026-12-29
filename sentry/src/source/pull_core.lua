-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for sentry_issues and sentry_releases.
-- Enforces strict ambient component_id precedence (deps -> ctx -> req -> config),
-- req.deadline fallback, fixed-width UTC RFC3339 timestamp normalization for exact
-- fractional-second comparison and bytewise-monotonic source_version, descending
-- multi-page high-water mark preservation, DataError retry_after_ms placement,
-- and fail-closed invalid response handling.

local ctx = require("ctx")
local time = require("time")
local service = require("service")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100
local EMPTY_PAGE_RETRY_MS = 250
local MAX_INCREMENTAL_EMPTY_PAGES = 3
local FIXED_RFC3339_UTC = "2006-01-02T15:04:05.000000000Z"
M.MAX_INCREMENTAL_EMPTY_PAGES = MAX_INCREMENTAL_EMPTY_PAGES

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Strictly parses an RFC3339 timestamp to fixed-width UTC YYYY-MM-DDTHH:MM:SS.nnnnnnnnnZ.
-- Returns nil when the input is non-empty and not a valid RFC3339 timestamp.
local function parse_rfc3339_strict(raw: any): string?
    local s = trim(raw)
    if s == "" then return "" end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed:utc():format(FIXED_RFC3339_UTC)
    end
    return nil
end

-- Normalizes any RFC3339 timestamp (with or without fractional seconds or offsets)
-- to fixed-width UTC YYYY-MM-DDTHH:MM:SS.nnnnnnnnnZ so ASCII comparison is exact.
-- Returns "" for non-RFC3339 strings so invalid values never poison watermarks.
function M.normalize_iso(raw: any): string
    return parse_rfc3339_strict(raw) or ""
end

local function parse_since(cursor: { [string]: any }, config: { [string]: any }): (string?, string?)
    if cursor.since ~= nil and type(cursor.since) ~= "string" then
        return nil, "cursor.since must be a valid RFC3339 timestamp"
    end
    local from_cursor = trim(cursor.since)
    if from_cursor ~= "" then
        local norm = parse_rfc3339_strict(from_cursor)
        if not norm then
            return nil, "cursor.since must be a valid RFC3339 timestamp"
        end
        return norm, nil
    end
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

-- Vararg max over RFC3339 timestamps (safe with nil holes in any position).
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
    if status == 401 then return data_failure("auth_expired", msg, false, "connection") end
    if status == 403 then return data_failure("permission_denied", msg, false, "flow") end
    if status == 404 then return data_failure("not_found", msg, false, "flow") end
    if status >= 500 or status == 0 then return data_failure("provider_unavailable", msg, true, "provider") end
    return data_failure("provider_error", msg, true, "provider")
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

local function issue_markdown(issue: { [string]: any }): string
    local proj = type(issue.project) == "table" and (issue.project :: { [string]: any }) or {}
    local lines: { string } = {
        "# " .. tostring(issue.short_id ~= "" and (issue.short_id .. ": " .. issue.title) or issue.title),
        "",
        "- **Project:** " .. tostring(proj.slug or ""),
        "- **Level:** " .. tostring(issue.level or "error"),
        "- **Status:** " .. tostring(issue.status or "unresolved"),
        "- **Events:** " .. tostring(issue.count or 0) .. " | **Users:** " .. tostring(issue.user_count or 0),
    }
    if type(issue.culprit) == "string" and issue.culprit ~= "" then
        lines[#lines + 1] = "- **Culprit:** `" .. issue.culprit .. "`"
    end
    if type(issue.permalink) == "string" and issue.permalink ~= "" then
        lines[#lines + 1] = "- **Permalink:** " .. issue.permalink
    end
    return table.concat(lines, "\n")
end

local function issue_to_item(org: string, issue: { [string]: any }): { [string]: any }
    local proj = type(issue.project) == "table" and (issue.project :: { [string]: any }) or {}
    local version = max_iso(issue.last_seen, issue.first_seen)
    if version == "" then version = tostring(issue.id) end
    local key = "sentry:issue:" .. org .. ":" .. tostring(issue.id)
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. version .. ":" .. tostring(issue.status or "unresolved") .. ":" .. tostring(tonumber(issue.count) or 0),
        op = "upsert",
        source_version = version,
        payload = {
            provider = "sentry",
            id = tostring(issue.id or ""),
            short_id = tostring(issue.short_id or ""),
            title = tostring(issue.title or ""),
            culprit = tostring(issue.culprit or ""),
            level = tostring(issue.level or "error"),
            status = tostring(issue.status or "unresolved"),
            count = tonumber(issue.count) or 0,
            user_count = tonumber(issue.user_count) or 0,
            project_slug = tostring(proj.slug or ""),
            project_name = tostring(proj.name or proj.slug or ""),
            first_seen = issue.first_seen,
            last_seen = issue.last_seen,
            permalink = issue.permalink,
            is_unhandled = issue.is_unhandled == true,
            content = issue_markdown(issue),
            content_type = "text/markdown",
        },
    }
    local occ = issue.last_seen or issue.first_seen
    if type(occ) == "string" and occ ~= "" then
        item.occurred_at = occ
    end
    return item
end

local function release_to_item(org: string, rel: { [string]: any }): { [string]: any }
    local ld = type(rel.last_deploy) == "table" and (rel.last_deploy :: { [string]: any }) or nil
    local version_ts = max_iso(ld and ld.date_finished or nil, rel.last_event, rel.date_released, rel.date_created)
    if version_ts == "" then version_ts = tostring(rel.version) end
    local key = "sentry:release:" .. org .. ":" .. tostring(rel.version)
    local dedup_suffix = version_ts .. ":" .. tostring(rel.deploy_count or 0) .. ":" .. tostring(rel.new_groups or 0)
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. dedup_suffix,
        op = "upsert",
        source_version = version_ts,
        payload = {
            provider = "sentry",
            version = tostring(rel.version or ""),
            short_version = tostring(rel.short_version or rel.version or ""),
            date_created = rel.date_created,
            date_released = rel.date_released,
            new_groups = tonumber(rel.new_groups) or 0,
            commit_count = tonumber(rel.commit_count) or 0,
            deploy_count = tonumber(rel.deploy_count) or 0,
            projects = type(rel.projects) == "table" and rel.projects or {},
            last_deploy_environment = ld and ld.environment or nil,
            last_deploy_date = ld and ld.date_finished or nil,
            url = rel.url,
        },
    }
    local occ = rel.date_released or rel.date_created
    if type(occ) == "string" and occ ~= "" then
        item.occurred_at = occ
    end
    return item
end

function M.pull_issues(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local conn_id = resolve_connection_id(r, config, d)
    if conn_id == "" then
        return data_failure("invalid_config", "config.connection_id is required", false, "flow"), nil
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local since_val, since_err = parse_since(cursor, config)
    if since_err then
        return data_failure("invalid_config", since_err, false, "flow"), nil
    end
    local since = since_val :: string
    local hw = M.normalize_iso(cursor.hw)
    local page_cursor = trim(cursor.page_cursor)

    local svc = d.service or M._service
    local res, err = svc.list_issues(conn_id, {
        project = trim(config.project) ~= "" and trim(config.project) or nil,
        query = trim(config.query) ~= "" and trim(config.query) or "is:unresolved",
        environment = trim(config.environment) ~= "" and trim(config.environment) or nil,
        stats_period = trim(config.stats_period) ~= "" and trim(config.stats_period) or "14d",
        sort = "date",
        limit = clamp_limit(r.limit),
        cursor = page_cursor ~= "" and page_cursor or nil,
    }, resolve_deadline(r), { include_cursor_meta = true })
    if err then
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
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "list Sentry issues"), nil
    end

    local org = tostring(res.organization or "org")
    local issues_list = type(res.issues) == "table" and (res.issues :: { any }) or {}
    local raw_count = tonumber(res.raw_count) or #issues_list
    local items: { any } = {}
    local max_seen = max_iso(hw, since)
    local filtered_by_since = 0
    for _, issue in ipairs(issues_list) do
        if type(issue) == "table" then
            local it = issue :: { [string]: any }
            local seen = max_iso(it.last_seen, it.first_seen)
            if since == "" or seen == "" or seen >= since then
                items[#items + 1] = issue_to_item(org, it)
                if seen ~= "" and seen > max_seen then max_seen = seen end
            else
                filtered_by_since = filtered_by_since + 1
            end
        end
    end

    local next_page = type(res.next_cursor) == "string" and res.next_cursor ~= "" and res.next_cursor or nil
    -- Issues are ordered by date DESC (last_seen), so stopping when all rows predate since is safe;
    -- continue draining when rows were filtered by allowed_projects (raw_count > 0, filtered_by_since == 0).
    local has_more = next_page ~= nil and (#items > 0 or (raw_count > 0 and filtered_by_since == 0))
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = { page_cursor = next_page, since = since, hw = max_seen }
    else
        next_cursor = { since = max_seen }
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

function M.pull_releases(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local conn_id = resolve_connection_id(r, config, d)
    if conn_id == "" then
        return data_failure("invalid_config", "config.connection_id is required", false, "flow"), nil
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local since_val, since_err = parse_since(cursor, config)
    if since_err then
        return data_failure("invalid_config", since_err, false, "flow"), nil
    end
    local since = since_val :: string
    local hw = M.normalize_iso(cursor.hw)
    local page_cursor = trim(cursor.page_cursor)
    local empty_pages = math.max(0, math.floor(tonumber(cursor.empty_pages) or 0))
    local is_reconcile = d.reconcile == true

    local svc = d.service or M._service
    local res, err = svc.list_releases(conn_id, {
        project = trim(config.project) ~= "" and trim(config.project) or nil,
        query = trim(config.query) ~= "" and trim(config.query) or nil,
        limit = clamp_limit(r.limit),
        cursor = page_cursor ~= "" and page_cursor or nil,
    }, resolve_deadline(r), { include_cursor_meta = true })
    if err then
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
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "list Sentry releases"), nil
    end

    local org = tostring(res.organization or "org")
    local rel_list = type(res.releases) == "table" and (res.releases :: { any }) or {}
    local raw_count = tonumber(res.raw_count) or #rel_list
    local items: { any } = {}
    local max_seen = max_iso(hw, since)
    local filtered_by_since = 0
    for _, rel in ipairs(rel_list) do
        if type(rel) == "table" then
            local rt = rel :: { [string]: any }
            local ld = type(rt.last_deploy) == "table" and (rt.last_deploy :: { [string]: any }) or nil
            local ts = max_iso(ld and ld.date_finished or nil, rt.last_event, rt.date_released, rt.date_created)
            if since == "" or ts == "" or ts >= since then
                items[#items + 1] = release_to_item(org, rt)
                if ts ~= "" and ts > max_seen then max_seen = ts end
            else
                filtered_by_since = filtered_by_since + 1
            end
        end
    end

    local next_page = type(res.next_cursor) == "string" and res.next_cursor ~= "" and res.next_cursor or nil
    -- Only count an incremental page toward MAX_INCREMENTAL_EMPTY_PAGES when at least one
    -- allowed release was filtered by `since` or the upstream page was truly empty (raw_count == 0).
    -- Disallowed-project pages (raw_count > 0, #items == 0, filtered_by_since == 0) drain cleanly
    -- with retry_after_ms without consuming the historical lookback budget.
    local next_empty_pages: number
    if #items > 0 then
        next_empty_pages = 0
    elseif filtered_by_since > 0 or raw_count == 0 then
        next_empty_pages = empty_pages + 1
    else
        next_empty_pages = empty_pages
    end
    -- Sentry orders releases by dateCreated DESC (NOT lastDeploy.dateFinished or lastEvent).
    -- Initial backfill (since == "") and reconcile passes walk all pages; incremental delta
    -- passes (since ~= "") bound consecutive all-filtered-out pages to MAX_INCREMENTAL_EMPTY_PAGES
    -- so late deploys on recent older releases are caught without rescanning ancient history.
    local has_more = false
    if next_page ~= nil then
        if since == "" or is_reconcile then
            has_more = true
        else
            has_more = next_empty_pages < MAX_INCREMENTAL_EMPTY_PAGES
        end
    end
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = { page_cursor = next_page, since = since, hw = max_seen }
        if next_empty_pages > 0 then
            next_cursor.empty_pages = next_empty_pages
        end
    else
        next_cursor = { since = max_seen }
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

local function to_keys(page: any, err: error?): (any?, error?)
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

function M.pull_issues_keys(req: any, deps: any?): (any?, error?)
    local page, err = M.pull_issues(req, deps)
    return to_keys(page, err)
end

function M.pull_releases_keys(req: any, deps: any?): (any?, error?)
    local merged: { [string]: any } = { reconcile = true }
    if type(deps) == "table" then
        for k, v in pairs(deps :: { [string]: any }) do
            merged[k] = v
        end
    end
    local page, err = M.pull_releases(req, merged)
    return to_keys(page, err)
end

return M

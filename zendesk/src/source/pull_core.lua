-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable source implementation for Zendesk tickets
-- (/api/v2/incremental/tickets/cursor.json for O(delta) pull_tickets,
-- /api/v2/tickets.json for active-only reconcile pull_tickets_keys) and
-- Zendesk Help Center articles (KB10 kickside.docs compatible).
-- Enforces ambient component_id precedence & mismatch rejection, req.deadline
-- fallback, allowed_group_ids scoping, fixed-width UTC RFC3339 timestamp
-- normalization, strict '<' watermark filtering, filtered-only pass_max
-- advancement, fail-closed missing/non-advancing cursor rejection, sanitized
-- https:// html_url, and active-only reconcile keys (excluding tombstones).

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")
local markdown = require("markdown")
local data_error = require("data_error")

local M = {}

type Deps = {
    service: any?,
    component_id: string?,
}

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100
local EMPTY_PAGE_RETRY_MS = 250
local FIXED_UTC_LAYOUT = "2006-01-02T15:04:05.000000000Z"

local VALID_STATUSES: { [string]: boolean } = {
    new = true, open = true, pending = true, hold = true, solved = true, closed = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function str_id(v: any): string
    if v == nil then return "" end
    if type(v) == "number" then
        if v ~= v or v >= math.huge or v <= -math.huge then return "" end
        local i = math.tointeger(v)
        if i ~= nil then return tostring(i) end
        return string.format("%.0f", v)
    end
    return trim(v)
end

local function clamp_limit(v: any): number
    local n = tonumber(v)
    if not n or n ~= n or n >= math.huge then return DEFAULT_LIMIT end
    local i = math.floor(n)
    if i < 1 then return 1 end
    if i > MAX_LIMIT then return MAX_LIMIT end
    return i
end

local function resolve_deadline(req: any): string?
    local from_ctx = ctx.get("deadline")
    if type(from_ctx) == "string" and from_ctx ~= "" then
        return from_ctx
    end
    if type(req) == "table" and type((req :: { [string]: any }).deadline) == "string" and (req :: { [string]: any }).deadline ~= "" then
        return (req :: { [string]: any }).deadline
    end
    return nil
end

local function parse_rfc3339(ts: any): any?
    if type(ts) ~= "string" then return nil end
    local s = trim(ts)
    if s == "" then return nil end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if err or not parsed then return nil end
    return parsed
end

-- Normalizes any valid RFC3339 / RFC3339Nano timestamp (including non-UTC
-- offsets like +02:00 or variable fractional digits) into fixed-width UTC
-- YYYY-MM-DDTHH:MM:SS.nnnnnnnnnZ so lexicographical comparisons and
-- source_version ordering are strictly monotonic.
local function normalize_rfc3339(ts: any): string?
    local parsed = parse_rfc3339(ts)
    if not parsed then return nil end
    return (parsed :: any):utc():format(FIXED_UTC_LAYOUT)
end

-- Ambient component_id precedence:
-- deps.component_id -> ctx.get("component_id") -> req.component_id -> config.connection_id.
-- Rejects mismatches when BOTH ambient and config.connection_id are supplied and disagree.
local function resolve_connection(req: any, deps: Deps?): (any?, any?, error?)
    local d = type(deps) == "table" and (deps :: Deps) or {}
    local svc = d.service or service
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}

    local ambient = trim(d.component_id)
    if ambient == "" then ambient = trim(ctx.get("component_id")) end
    if ambient == "" then ambient = trim((req :: { [string]: any }).component_id) end
    local from_cfg = trim(config.connection_id)

    if ambient ~= "" and from_cfg ~= "" and ambient ~= from_cfg then
        return nil, data_error.invalid_config("config.connection_id does not match ambient component_id"), nil
    end

    local cid = ambient ~= "" and ambient or from_cfg
    if cid == "" then
        return nil, data_error.invalid_config("config.connection_id is required"), nil
    end

    local conn, cerr = svc.load_connection(cid, false)
    if cerr then
        if errors.is(cerr, errors.PERMISSION_DENIED) then
            return nil, nil, cerr
        end
        if errors.is(cerr, errors.NOT_FOUND) then
            return nil, data_error.failure("not_found", tostring(cerr), false, "connection"), nil
        end
        if errors.is(cerr, errors.UNAVAILABLE) or errors.is(cerr, errors.INTERNAL) then
            return nil, data_error.failure("provider_unavailable", tostring(cerr), true, "provider"), nil
        end
        return nil, data_error.invalid_config(tostring(cerr)), nil
    end
    if not conn then
        return nil, data_error.failure("not_found", "Zendesk connection unavailable", false, "connection"), nil
    end
    return conn, nil, nil
end

local function max_utc(current: string, candidate: string?): string
    if type(candidate) ~= "string" or candidate == "" then
        return current
    end
    if current == "" or candidate > current then
        return candidate
    end
    return current
end

local function parse_ticket_filters(config: { [string]: any }): ({ group_id: string?, status: string?, since_utc: string?, since_unix: number? }?, any?)
    local filter_group: string? = nil
    if config.group_id ~= nil and config.group_id ~= "" then
        local gid, g_err = url_guard.validate_numeric_id(config.group_id, "config.group_id")
        if not gid then return nil, data_error.invalid_config(tostring(g_err)) end
        filter_group = gid
    end

    local filter_status: string? = nil
    if config.status ~= nil and config.status ~= "" then
        if type(config.status) ~= "string" then
            return nil, data_error.invalid_config("config.status must be a string")
        end
        local st = trim(config.status):lower()
        if not VALID_STATUSES[st] then
            return nil, data_error.invalid_config("config.status must be one of: new, open, pending, hold, solved, closed")
        end
        filter_status = st
    end

    local since_utc: string? = nil
    local since_unix: number? = nil
    if config.backfill_since ~= nil and config.backfill_since ~= "" then
        local parsed = parse_rfc3339(config.backfill_since)
        if not parsed then
            return nil, data_error.invalid_config("config.backfill_since must be a valid RFC3339 timestamp")
        end
        since_utc = (parsed :: any):utc():format(FIXED_UTC_LAYOUT)
        since_unix = math.max(0, math.floor((parsed :: any):unix()))
    end

    return {
        group_id = filter_group,
        status = filter_status,
        since_utc = since_utc,
        since_unix = since_unix,
    }, nil
end

local function ticket_item(conn: any, row: { [string]: any }): { [string]: any }
    local id = str_id(row.id)
    local updated_raw = trim(row.updated_at)
    local created_raw = trim(row.created_at)
    local updated_utc = normalize_rfc3339(updated_raw)
    local created_utc = normalize_rfc3339(created_raw)
    local occurred_ts: string? = updated_utc or created_utc
    local op = trim(row.status):lower() == "deleted" and "delete" or "upsert"
    local key = "zendesk:ticket:" .. id
    local version_tag = updated_utc or occurred_ts or "v0"
    local subject = type(row.subject) == "string" and row.subject or ("Ticket #" .. id)
    local description = type(row.description) == "string" and row.description or ""
    local url = "https://" .. tostring(conn.subdomain) .. ".zendesk.com/agent/tickets/" .. id

    local payload = {
        id = id,
        entity = "ticket",
        subject = subject,
        title = subject,
        description = description,
        content = description ~= "" and (subject .. "\n\n" .. description) or subject,
        content_type = "text/plain",
        status = type(row.status) == "string" and row.status or nil,
        priority = type(row.priority) == "string" and row.priority or nil,
        type = type(row.type) == "string" and row.type or nil,
        requester_id = str_id(row.requester_id) ~= "" and str_id(row.requester_id) or nil,
        assignee_id = str_id(row.assignee_id) ~= "" and str_id(row.assignee_id) or nil,
        group_id = str_id(row.group_id) ~= "" and str_id(row.group_id) or nil,
        organization_id = str_id(row.organization_id) ~= "" and str_id(row.organization_id) or nil,
        tags = type(row.tags) == "table" and row.tags or {},
        source_url = url,
        created_at = created_raw ~= "" and created_raw or nil,
        updated_at = updated_raw ~= "" and updated_raw or nil,
        properties = row,
    }

    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. op .. ":" .. version_tag,
        op = op,
        payload = op == "upsert" and payload or nil,
    }
    if updated_utc then
        item.source_version = updated_utc
    end
    if occurred_ts then
        item.occurred_at = occurred_ts
    end
    return item
end

-- Uses Zendesk /api/v2/incremental/tickets/cursor.json for true O(delta)
-- incremental sync with start_time on initial sync, persistent after_cursor
-- across polls, and native status="deleted" tombstones.
function M.pull_tickets(req: any, deps: Deps?): (any?, error?)
    req = type(req) == "table" and req or {}
    local d = type(deps) == "table" and (deps :: Deps) or {}
    local svc = d.service or service
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}

    local filters, f_fail = parse_ticket_filters(config)
    if not filters then return f_fail, nil end
    local flt = filters :: { group_id: string?, status: string?, since_utc: string?, since_unix: number? }

    local conn, conn_fail, perm_err = resolve_connection(req, deps)
    if perm_err then return nil, perm_err end
    if conn_fail then return conn_fail, nil end

    if conn.allowed_group_ids and flt.group_id and not conn.allowed_group_ids[flt.group_id] then
        return data_error.failure(
            "permission_denied",
            "config.group_id " .. (flt.group_id :: string) .. " is not permitted by connection allowed_group_ids",
            false,
            "flow"
        ), nil
    end

    local limit = clamp_limit(req.limit)
    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local committed_hw = normalize_rfc3339(cursor.hw) or ""
    local pass_max = normalize_rfc3339(cursor.pass_max) or committed_hw
    local prev_cursor = type(cursor.after_cursor) == "string" and trim(cursor.after_cursor) ~= "" and trim(cursor.after_cursor) or nil

    local start_time: number? = nil
    if not prev_cursor then
        local raw_start = flt.since_unix or 0
        -- Zendesk rejects incremental start_time values within the last 60 seconds with HTTP 422.
        local now_unix = math.floor(time.now():unix())
        local max_start = math.max(0, now_unix - 60)
        start_time = math.min(raw_start, max_start)
    end

    local res, api_err = svc._api.incremental_tickets(conn, {
        cursor = prev_cursor,
        start_time = start_time,
        per_page = limit,
    }, resolve_deadline(req))
    if api_err then
        if errors.is(api_err, errors.PERMISSION_DENIED) then return nil, api_err end
        return data_error.failure("provider_unavailable", tostring(api_err), true, "provider"), nil
    end
    if type(res) ~= "table" or not res.success then
        return data_error.from_result(res, "incremental Zendesk tickets"), nil
    end

    local data = res.data :: { [string]: any }
    local end_of_stream = data.end_of_stream == true
    local has_more = not end_of_stream
    local next_after = type(data.after_cursor) == "string" and trim(data.after_cursor) ~= "" and trim(data.after_cursor) or nil

    -- Fail closed when Zendesk indicates more pages remain without a valid advancing cursor.
    if has_more then
        if not next_after then
            return data_error.failure("provider_error", "Zendesk incremental tickets response missing after_cursor while end_of_stream is false", true, "provider"), nil
        end
        if prev_cursor ~= nil and next_after == prev_cursor then
            return data_error.failure("provider_error", "Zendesk incremental tickets cursor did not advance", true, "provider"), nil
        end
    end

    local rows = data.tickets :: { any }
    local items: { any } = {}
    for _, raw in ipairs(rows) do
        if type(raw) == "table" then
            local row = raw :: { [string]: any }
            if str_id(row.id) ~= "" then
                local updated_utc = normalize_rfc3339(row.updated_at)
                local gid = str_id(row.group_id)
                local status_lower = trim(row.status):lower()
                local is_deleted = status_lower == "deleted"

                local matches_filter = true
                if conn.allowed_group_ids and (gid == "" or not conn.allowed_group_ids[gid]) then matches_filter = false end
                if flt.group_id and gid ~= flt.group_id then matches_filter = false end
                if flt.status and not is_deleted and status_lower ~= flt.status then matches_filter = false end

                local keep = matches_filter
                if keep and flt.since_utc and updated_utc and updated_utc < (flt.since_utc :: string) then keep = false end
                -- Zendesk incremental cursor streams order by internal generated_timestamp
                -- (not monotonically by updated_at), so legitimate updates and deleted
                -- tombstones after after_cursor may carry an earlier updated_at. Only
                -- apply committed_hw filtering when starting without a persisted cursor.
                if keep and prev_cursor == nil and committed_hw ~= "" and updated_utc and updated_utc < committed_hw then keep = false end

                if keep then
                    local item = ticket_item(conn, row)
                    items[#items + 1] = item
                    pass_max = max_utc(pass_max, item.source_version)
                end
            end
        end
    end

    local persisted_cursor = next_after or prev_cursor
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = {
            hw = committed_hw ~= "" and committed_hw or nil,
            pass_max = pass_max ~= "" and pass_max or nil,
            after_cursor = persisted_cursor,
        }
    else
        next_cursor = {
            hw = pass_max ~= "" and pass_max or nil,
            after_cursor = persisted_cursor,
        }
    end

    local page: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then
        page.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return page, nil
end

-- Full active ticket enumeration via /api/v2/tickets.json for Data Sync
-- reconcile. Excludes deleted tombstones and fails closed on missing or
-- non-advancing meta.after_cursor when meta.has_more is true.
function M.pull_tickets_keys(req: any, deps: Deps?): (any?, error?)
    req = type(req) == "table" and req or {}
    local d = type(deps) == "table" and (deps :: Deps) or {}
    local svc = d.service or service
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}

    local filters, f_fail = parse_ticket_filters(config)
    if not filters then return f_fail, nil end
    local flt = filters :: { group_id: string?, status: string?, since_utc: string?, since_unix: number? }

    local conn, conn_fail, perm_err = resolve_connection(req, deps)
    if perm_err then return nil, perm_err end
    if conn_fail then return conn_fail, nil end

    if conn.allowed_group_ids and flt.group_id and not conn.allowed_group_ids[flt.group_id] then
        return data_error.failure(
            "permission_denied",
            "config.group_id " .. (flt.group_id :: string) .. " is not permitted by connection allowed_group_ids",
            false,
            "flow"
        ), nil
    end

    local limit = clamp_limit(req.limit)
    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local after = type(cursor.after) == "string" and trim(cursor.after) ~= "" and trim(cursor.after) or nil

    local res, api_err = svc._api.list_tickets(conn, {
        per_page = limit,
        cursor = after,
        sort = "id",
    }, resolve_deadline(req))
    if api_err then
        if errors.is(api_err, errors.PERMISSION_DENIED) then return nil, api_err end
        return data_error.failure("provider_unavailable", tostring(api_err), true, "provider"), nil
    end
    if type(res) ~= "table" or not res.success then
        return data_error.from_result(res, "list Zendesk ticket keys"), nil
    end

    local data = res.data :: { [string]: any }
    local meta = type(data.meta) == "table" and (data.meta :: { [string]: any }) or {}
    local has_more = meta.has_more == true
    local next_after = type(meta.after_cursor) == "string" and trim(meta.after_cursor) ~= "" and trim(meta.after_cursor) or nil

    -- Fail closed when meta.has_more == true without a valid advancing cursor.
    if has_more then
        if not next_after then
            return data_error.failure("provider_error", "Zendesk tickets response missing meta.after_cursor while has_more is true", true, "provider"), nil
        end
        if after ~= nil and next_after == after then
            return data_error.failure("provider_error", "Zendesk tickets cursor did not advance", true, "provider"), nil
        end
    end

    local rows = data.tickets :: { any }
    local keys: { any } = {}
    for _, raw in ipairs(rows) do
        if type(raw) == "table" then
            local row = raw :: { [string]: any }
            local status_lower = trim(row.status):lower()
            if str_id(row.id) ~= "" and status_lower ~= "deleted" then
                local updated_utc = normalize_rfc3339(row.updated_at)
                local gid = str_id(row.group_id)
                local keep = true
                if conn.allowed_group_ids and (gid == "" or not conn.allowed_group_ids[gid]) then keep = false end
                if flt.group_id and gid ~= flt.group_id then keep = false end
                if flt.status and status_lower ~= flt.status then keep = false end
                if keep and flt.since_utc and updated_utc and updated_utc < (flt.since_utc :: string) then keep = false end
                if keep then
                    local item = ticket_item(conn, row)
                    keys[#keys + 1] = {
                        item_key = item.item_key,
                        dedup_key = item.dedup_key,
                    }
                end
            end
        end
    end

    local page: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { after = next_after } or {},
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #keys == 0 then
        page.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return page, nil
end

local function article_item(conn: any, row: { [string]: any }): { [string]: any }
    local id = str_id(row.id)
    local updated_raw = trim(row.updated_at)
    local created_raw = trim(row.created_at)
    local updated_utc = normalize_rfc3339(updated_raw)
    local created_utc = normalize_rfc3339(created_raw)
    local occurred_ts: string? = updated_utc or created_utc
    local key = "zendesk:article:" .. id
    local version_tag = updated_utc or occurred_ts or "v0"
    local title = type(row.title) == "string" and trim(row.title) ~= "" and trim(row.title) or ("Article " .. id)
    local body_md = markdown.from_html(row.body)
    local content = body_md ~= "" and ("# " .. title .. "\n\n" .. body_md) or ("# " .. title)

    local source_url: string? = nil
    if row.html_url ~= nil then
        source_url = url_guard.sanitize_https_url(row.html_url)
    elseif id ~= "" then
        source_url = "https://" .. tostring(conn.subdomain) .. ".zendesk.com/hc/articles/" .. id
    end

    local payload: { [string]: any } = {
        id = id,
        entity = "article",
        title = title,
        content = content,
        content_type = "text/markdown",
        source_url = source_url,
        locale = type(row.locale) == "string" and row.locale or nil,
        section_id = str_id(row.section_id) ~= "" and str_id(row.section_id) or nil,
        draft = row.draft == true,
        outdated = row.outdated == true,
        label_names = type(row.label_names) == "table" and row.label_names or {},
        updated_at = updated_raw ~= "" and updated_raw or nil,
        properties = row,
    }

    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":upsert:" .. version_tag,
        op = "upsert",
        payload = payload,
    }
    if updated_utc then
        item.source_version = updated_utc
    end
    if occurred_ts then
        item.occurred_at = occurred_ts
    end
    return item
end

local function parse_article_filters(config: { [string]: any }): ({ locale: string?, include_drafts: boolean, since_utc: string? }?, any?)
    local locale, l_err = url_guard.validate_locale(config.locale)
    if l_err then return nil, data_error.invalid_config(tostring(l_err)) end

    if config.include_drafts ~= nil and type(config.include_drafts) ~= "boolean" then
        return nil, data_error.invalid_config("config.include_drafts must be a boolean")
    end

    local since_utc: string? = nil
    if config.backfill_since ~= nil and config.backfill_since ~= "" then
        since_utc = normalize_rfc3339(config.backfill_since)
        if not since_utc then
            return nil, data_error.invalid_config("config.backfill_since must be a valid RFC3339 timestamp")
        end
    end

    return {
        locale = locale,
        include_drafts = config.include_drafts == true,
        since_utc = since_utc,
    }, nil
end

-- Uses Zendesk Help Center Cursor-Based Pagination
-- (/api/v2/help_center[/<locale>]/articles.json?page[size]=...&sort_by=updated_at&sort_order=desc)
-- so all locales work without offset limits or 60s rewind windows. Tracks
-- pass_max across pages and stops early once rows cross strictly below cutoff
-- (committed_hw / backfill_since), promoting hw = max(committed_hw, pass_max).
function M.pull_help_center_articles(req: any, deps: Deps?): (any?, error?)
    req = type(req) == "table" and req or {}
    local d = type(deps) == "table" and (deps :: Deps) or {}
    local svc = d.service or service
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}

    local filters, f_fail = parse_article_filters(config)
    if not filters then return f_fail, nil end
    local flt = filters :: { locale: string?, include_drafts: boolean, since_utc: string? }

    local conn, conn_fail, perm_err = resolve_connection(req, deps)
    if perm_err then return nil, perm_err end
    if conn_fail then return conn_fail, nil end

    local limit = clamp_limit(req.limit)
    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local include_drafts = flt.include_drafts
    local prev_cursor = type(cursor.after_cursor) == "string" and trim(cursor.after_cursor) ~= "" and trim(cursor.after_cursor) or nil
    local committed_hw = normalize_rfc3339(cursor.hw) or ""
    local pass_max = normalize_rfc3339(cursor.pass_max) or ""

    local cutoff = committed_hw
    if flt.since_utc and (cutoff == "" or (flt.since_utc :: string) > cutoff) then
        cutoff = flt.since_utc :: string
    end

    local res, api_err = svc._api.list_help_center_articles(conn, {
        locale = flt.locale,
        per_page = limit,
        cursor = prev_cursor,
        sort_by = "updated_at",
        sort_order = "desc",
    }, resolve_deadline(req))
    if api_err then
        if errors.is(api_err, errors.PERMISSION_DENIED) then return nil, api_err end
        return data_error.failure("provider_unavailable", tostring(api_err), true, "provider"), nil
    end
    if type(res) ~= "table" or not res.success then
        return data_error.from_result(res, "list Zendesk Help Center articles"), nil
    end

    local data = res.data :: { [string]: any }
    local has_more, next_after = svc._api.extract_hc_cursor(data)

    local rows = data.articles :: { any }
    local items: { any } = {}
    local crossed_cutoff = false
    for _, raw in ipairs(rows) do
        if type(raw) == "table" then
            local row = raw :: { [string]: any }
            local updated_utc = normalize_rfc3339(row.updated_at)
            if cutoff ~= "" and updated_utc and updated_utc < cutoff then
                crossed_cutoff = true
            elseif str_id(row.id) ~= "" then
                local keep = true
                if row.draft == true and not include_drafts then keep = false end
                if keep then
                    local item = article_item(conn, row)
                    items[#items + 1] = item
                    pass_max = max_utc(pass_max, item.source_version)
                end
            end
        end
    end

    local continue_pass = has_more and not crossed_cutoff
    if continue_pass then
        if not next_after then
            return data_error.failure("provider_error", "Zendesk Help Center response missing after_cursor while has_more is true", true, "provider"), nil
        end
        if prev_cursor ~= nil and next_after == prev_cursor then
            return data_error.failure("provider_error", "Zendesk Help Center cursor did not advance", true, "provider"), nil
        end
    end

    local next_cursor: { [string]: any }
    if continue_pass then
        next_cursor = {
            after_cursor = next_after,
            hw = committed_hw ~= "" and committed_hw or nil,
            pass_max = pass_max ~= "" and pass_max or nil,
        }
    else
        local promoted_hw = max_utc(committed_hw, pass_max)
        next_cursor = {
            hw = promoted_hw ~= "" and promoted_hw or nil,
        }
    end

    local page: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = continue_pass,
        coverage = { mode = "delta" },
    }
    if continue_pass and #items == 0 then
        page.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return page, nil
end

-- Dedicated cursor-paginated active-key enumerator for Help Center article
-- reconciliation. Sorts by immutable created_at ascending with page[after]
-- cursors (no offset limits, no deletion-induced page shifts, no hw watermark
-- filtering/leakage, and no HTML->Markdown conversion).
function M.pull_help_center_articles_keys(req: any, deps: Deps?): (any?, error?)
    req = type(req) == "table" and req or {}
    local d = type(deps) == "table" and (deps :: Deps) or {}
    local svc = d.service or service
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}

    local filters, f_fail = parse_article_filters(config)
    if not filters then return f_fail, nil end
    local flt = filters :: { locale: string?, include_drafts: boolean, since_utc: string? }

    local conn, conn_fail, perm_err = resolve_connection(req, deps)
    if perm_err then return nil, perm_err end
    if conn_fail then return conn_fail, nil end

    local limit = clamp_limit(req.limit)
    local cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: any }) or {}
    local after = type(cursor.after) == "string" and trim(cursor.after) ~= "" and trim(cursor.after) or nil
    local include_drafts = flt.include_drafts
    local since_utc = flt.since_utc

    local res, api_err = svc._api.list_help_center_articles(conn, {
        locale = flt.locale,
        per_page = limit,
        cursor = after,
        sort_by = "created_at",
        sort_order = "asc",
    }, resolve_deadline(req))
    if api_err then
        if errors.is(api_err, errors.PERMISSION_DENIED) then return nil, api_err end
        return data_error.failure("provider_unavailable", tostring(api_err), true, "provider"), nil
    end
    if type(res) ~= "table" or not res.success then
        return data_error.from_result(res, "list Zendesk Help Center article keys"), nil
    end

    local data = res.data :: { [string]: any }
    local has_more, next_after = svc._api.extract_hc_cursor(data)
    if has_more then
        if not next_after then
            return data_error.failure("provider_error", "Zendesk Help Center keys response missing after_cursor while has_more is true", true, "provider"), nil
        end
        if after ~= nil and next_after == after then
            return data_error.failure("provider_error", "Zendesk Help Center keys cursor did not advance", true, "provider"), nil
        end
    end

    local rows = data.articles :: { any }
    local keys: { any } = {}
    for _, raw in ipairs(rows) do
        if type(raw) == "table" then
            local row = raw :: { [string]: any }
            local id = str_id(row.id)
            if id ~= "" then
                local updated_utc = normalize_rfc3339(row.updated_at)
                local keep = true
                if row.draft == true and not include_drafts then keep = false end
                if keep and since_utc and updated_utc and updated_utc < (since_utc :: string) then keep = false end
                if keep then
                    local created_utc = normalize_rfc3339(row.created_at)
                    local version_tag = updated_utc or created_utc or "v0"
                    local key = "zendesk:article:" .. id
                    keys[#keys + 1] = {
                        item_key = key,
                        dedup_key = key .. ":upsert:" .. version_tag,
                    }
                end
            end
        end
    end

    local page: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { after = next_after } or {},
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #keys == 0 then
        page.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return page, nil
end

return M

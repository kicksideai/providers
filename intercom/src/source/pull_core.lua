-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementations for Intercom conversations,
-- contacts, and Help Center articles.
-- - intercom_conversations & intercom_contacts: ascending updated_at search
--   with starting_after pagination and bounded deterministic seen_at_wm tie
--   tracking at the watermark second so same-second updates are never dropped.
-- - intercom_articles: GET /articles paginated complete pass with
--   reconcile.pull_keys.
-- - Fixed-width UTC RFC3339NANO source_version (30 chars, bytewise-monotonic).
-- - Passes capacity-scoped errors.RATE_LIMITED straight through as typed RPC errors.

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")
local data_error = require("data_error")

local M = {}

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 150
local MAX_SEEN_AT_WM = 200
local MAX_INTERNAL_PAGES = 5
local EMPTY_PAGE_RETRY_AFTER_MS = 100
local FIXED_RFC3339NANO = "2006-01-02T15:04:05.000000000Z"

local VALID_CONV_STATES: { [string]: boolean } = {
    open = true,
    closed = true,
    snoozed = true,
}

local VALID_CONTACT_ROLES: { [string]: boolean } = {
    user = true,
    lead = true,
}

local VALID_ARTICLE_STATES: { [string]: boolean } = {
    published = true,
    draft = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.fixed_utc_version(unix_sec: any): string
    local n = tonumber(unix_sec)
    if not n or n ~= n or n < 0 then n = 0 end
    return time.unix(math.floor(n), 0):utc():format(FIXED_RFC3339NANO)
end

local function unix_to_rfc3339(unix_sec: any): string?
    local n = tonumber(unix_sec)
    if not n or n ~= n or n <= 0 then return nil end
    return time.unix(math.floor(n), 0):utc():format(time.RFC3339)
end

local function parse_since_sec(raw: any): (number?, string?)
    if raw == nil then return nil, nil end
    if type(raw) == "number" then
        if raw ~= raw or raw < 0 or raw ~= math.floor(raw) then
            return nil, "config.backfill_since must be a valid RFC3339 timestamp or nonnegative integer Unix seconds"
        end
        return math.floor(raw), nil
    end
    if type(raw) ~= "string" then
        return nil, "config.backfill_since must be an RFC3339 timestamp or Unix seconds"
    end
    local s = trim(raw)
    if s == "" then
        return nil, "config.backfill_since must not be empty or whitespace-only"
    end
    if s:match("^%d+$") then
        local n = tonumber(s)
        if n and n >= 0 then return math.floor(n), nil end
    end
    local parsed, p_err = time.parse(time.RFC3339, s)
    if p_err or not parsed then
        return nil, "config.backfill_since must be an RFC3339 timestamp or Unix seconds"
    end
    return math.floor(parsed:unix()), nil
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
        local id: string = ""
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

-- Serializes seen_at_wm deterministically as a sorted, bounded map { [id] = true }
-- (sorted keys before truncation at MAX_SEEN_AT_WM so cursor evolution is deterministic).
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
        return nil, err
    end
    if errors.is(err, errors.INVALID) then
        return data_error.invalid_config(tostring(err)), nil
    end
    if errors.is(err, errors.NOT_FOUND) then
        return data_error.failure("not_found", tostring(err), false, "connection"), nil
    end
    return data_error.failure("provider_unavailable", tostring(err), true, "provider"), nil
end

function M.conversation_item(conv: { [string]: any }): { [string]: any }
    local id = tostring(conv.id or "")
    local updated_at = tonumber(conv.updated_at) or tonumber(conv.created_at) or 0
    local source_version = M.fixed_utc_version(updated_at)
    local key = "intercom:conversation:" .. id
    return {
        item_key = key,
        dedup_key = key .. ":" .. source_version,
        op = "upsert",
        source_version = source_version,
        occurred_at = unix_to_rfc3339(conv.created_at or updated_at),
        observed_at = unix_to_rfc3339(updated_at),
        payload = {
            provider = "intercom",
            id = id,
            title = conv.title,
            state = conv.state,
            open = conv.open == true,
            read = conv.read == true,
            priority = conv.priority,
            admin_assignee_id = conv.admin_assignee_id,
            team_assignee_id = conv.team_assignee_id,
            created_at = conv.created_at,
            updated_at = conv.updated_at,
            source_type = conv.source_type,
            source_subject = conv.source_subject,
            source_body = conv.source_body,
            author_id = conv.author_id,
            author_type = conv.author_type,
            author_name = conv.author_name,
            author_email = conv.author_email,
            contact_ids = conv.contact_ids or {},
            tags = conv.tags or {},
        },
    }
end

function M.contact_item(contact: { [string]: any }): { [string]: any }
    local id = tostring(contact.id or "")
    local updated_at = tonumber(contact.updated_at) or tonumber(contact.created_at) or 0
    local source_version = M.fixed_utc_version(updated_at)
    local key = "intercom:contact:" .. id
    return {
        item_key = key,
        dedup_key = key .. ":" .. source_version,
        op = "upsert",
        source_version = source_version,
        occurred_at = unix_to_rfc3339(contact.created_at or updated_at),
        observed_at = unix_to_rfc3339(updated_at),
        payload = {
            provider = "intercom",
            id = id,
            external_id = contact.external_id,
            role = contact.role,
            email = contact.email,
            phone = contact.phone,
            name = contact.name,
            workspace_id = contact.workspace_id,
            created_at = contact.created_at,
            updated_at = contact.updated_at,
            last_seen_at = contact.last_seen_at,
            unsubscribed_from_emails = contact.unsubscribed_from_emails == true,
        },
    }
end

function M.article_item(article: { [string]: any }): { [string]: any }
    local id = tostring(article.id or "")
    local updated_at = tonumber(article.updated_at) or tonumber(article.created_at) or 0
    local source_version = M.fixed_utc_version(updated_at)
    local key = "intercom:article:" .. id
    return {
        item_key = key,
        dedup_key = key .. ":" .. source_version,
        op = "upsert",
        source_version = source_version,
        occurred_at = unix_to_rfc3339(article.created_at or updated_at),
        observed_at = unix_to_rfc3339(updated_at),
        payload = {
            provider = "intercom",
            id = id,
            workspace_id = article.workspace_id,
            title = article.title,
            description = article.description,
            body = article.body,
            author_id = article.author_id,
            state = article.state,
            url = article.url,
            parent_id = article.parent_id,
            parent_type = article.parent_type,
            default_locale = article.default_locale,
            created_at = article.created_at,
            updated_at = article.updated_at,
        },
    }
end

-- Generic watermark + starting_after incremental pull engine for Intercom
-- search endpoints sorted by updated_at ascending.
local function pull_incremental_search(
    req: any,
    deps: any?,
    search_fn: (svc: any, component_id: string, floor_sec: number, starting_after: string?, limit: number, deadline: string?) -> (any?, error?),
    rows_field: string,
    action_label: string,
    to_item: (row: { [string]: any }) -> { [string]: any },
    backfill_sec: number?
): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = resolve_component_id(r, config, d)
    if component_id == "" then
        return data_error.invalid_config("Intercom connection_id is required"), nil
    end

    local limit = resolve_limit(r.limit)
    local deadline = resolve_deadline(r)

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local prev_wm = math.floor(tonumber(cursor.watermark_sec) or 0)
    local prev_seen = load_seen_at_wm(cursor.seen_at_wm)
    local cur_starting_after: string? = nil
    if type(cursor.starting_after) == "string" and cursor.starting_after ~= "" then
        cur_starting_after = cursor.starting_after
    end
    local page_floor_sec: number
    if cur_starting_after ~= nil and tonumber(cursor.page_floor_sec) ~= nil then
        page_floor_sec = math.floor(tonumber(cursor.page_floor_sec) or 0)
    elseif prev_wm > 0 then
        page_floor_sec = prev_wm
    elseif backfill_sec ~= nil then
        page_floor_sec = backfill_sec
    else
        page_floor_sec = 0
    end

    local max_wm = math.max(prev_wm, backfill_sec or 0)
    local next_seen: { [string]: boolean } = {}
    if max_wm == prev_wm then
        for k, v in pairs(prev_seen) do
            next_seen[k] = v
        end
    end

    local items: { any } = {}
    local next_starting_after: string? = nil
    local seen_cursors: { [string]: boolean } = {}
    if cur_starting_after then seen_cursors[cur_starting_after] = true end

    for _page = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_error.failure("provider_unavailable", action_label .. ": pull deadline elapsed", true, "provider"), nil
        end

        local res, s_err = search_fn(svc, component_id, page_floor_sec, cur_starting_after, limit, deadline)
        if s_err then
            return handle_service_error(s_err)
        end
        if type(res) ~= "table" or res.success ~= true then
            return data_error.from_result(res, action_label), nil
        end

        local rows = type(res[rows_field]) == "table" and (res[rows_field] :: { any }) or {}
        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local row = raw :: { [string]: any }
                local id = trim(row.id)
                local upd = math.floor(tonumber(row.updated_at) or tonumber(row.created_at) or 0)
                if id ~= "" then
                    local skip = false
                    if upd < max_wm then
                        skip = true
                    elseif upd == max_wm and next_seen[id] then
                        skip = true
                    end
                    if not skip then
                        if upd > max_wm then
                            max_wm = upd
                            next_seen = { [id] = true }
                        elseif upd == max_wm then
                            next_seen[id] = true
                        end
                        items[#items + 1] = to_item(row)
                    end
                end
            end
        end

        local candidate = type(res.starting_after) == "string" and res.starting_after ~= "" and res.starting_after or nil
        if candidate and not seen_cursors[candidate] then
            next_starting_after = candidate
        else
            next_starting_after = nil
        end

        if #items > 0 or not next_starting_after then
            break
        end

        seen_cursors[next_starting_after] = true
        cur_starting_after = next_starting_after
    end

    local has_more = next_starting_after ~= nil
    local next_cursor: { [string]: any } = {
        watermark_sec = max_wm,
        seen_at_wm = encode_seen_at_wm(next_seen),
    }
    if has_more then
        next_cursor.starting_after = next_starting_after
        next_cursor.page_floor_sec = page_floor_sec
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

function M.pull_conversations(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local state_filter, st_err = url_guard.opt_string(config.state, "config.state", 32)
    if st_err then return data_error.invalid_config(tostring(st_err)), nil end
    if state_filter then
        local lower = (state_filter :: string):lower()
        if not VALID_CONV_STATES[lower] then
            return data_error.invalid_config("config.state must be open, closed, or snoozed"), nil
        end
        state_filter = lower
    end

    local team_id, ta_err = url_guard.opt_id(config.team_assignee_id, "config.team_assignee_id")
    if ta_err then return data_error.invalid_config(tostring(ta_err)), nil end

    local backfill_sec, bf_err = parse_since_sec(config.backfill_since)
    if bf_err then return data_error.invalid_config(bf_err), nil end

    return pull_incremental_search(
        req,
        deps,
        function(svc: any, component_id: string, floor_sec: number, starting_after: string?, limit: number, deadline: string?): (any?, error?)
            return svc.search_conversations(component_id, {
                state = state_filter,
                team_assignee_id = team_id,
                updated_after = floor_sec,
                sort_field = "updated_at",
                sort_order = "ascending",
                per_page = limit,
                starting_after = starting_after,
            }, deadline)
        end,
        "conversations",
        "search Intercom conversations",
        M.conversation_item,
        backfill_sec
    )
end

function M.pull_contacts(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local role_filter, r_err = url_guard.opt_string(config.role, "config.role", 16)
    if r_err then return data_error.invalid_config(tostring(r_err)), nil end
    if role_filter then
        local lower = (role_filter :: string):lower()
        if not VALID_CONTACT_ROLES[lower] then
            return data_error.invalid_config("config.role must be user or lead"), nil
        end
        role_filter = lower
    end

    local backfill_sec, bf_err = parse_since_sec(config.backfill_since)
    if bf_err then return data_error.invalid_config(bf_err), nil end

    return pull_incremental_search(
        req,
        deps,
        function(svc: any, component_id: string, floor_sec: number, starting_after: string?, limit: number, deadline: string?): (any?, error?)
            return svc.search_contacts(component_id, {
                role = role_filter,
                updated_after = floor_sec,
                sort_order = "ascending",
                per_page = limit,
                starting_after = starting_after,
            }, deadline)
        end,
        "contacts",
        "search Intercom contacts",
        M.contact_item,
        backfill_sec
    )
end

function M.pull_articles(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = resolve_component_id(r, config, d)
    if component_id == "" then
        return data_error.invalid_config("Intercom connection_id is required"), nil
    end

    local state_filter, st_err = url_guard.opt_string(config.state, "config.state", 32)
    if st_err then return data_error.invalid_config(tostring(st_err)), nil end
    if state_filter then
        local lower = (state_filter :: string):lower()
        if not VALID_ARTICLE_STATES[lower] then
            return data_error.invalid_config("config.state must be published or draft"), nil
        end
        state_filter = lower
    end

    local parent_filter, p_err = url_guard.opt_id(config.parent_id, "config.parent_id")
    if p_err then return data_error.invalid_config(tostring(p_err)), nil end

    local limit = resolve_limit(r.limit)
    local deadline = resolve_deadline(r)
    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}

    local page = math.floor(tonumber(cursor.page) or 1)
    if page < 1 then page = 1 end
    local pass_key = type(cursor.pass_key) == "string" and cursor.pass_key ~= "" and cursor.pass_key
        or ("articles:" .. tostring(time.now():unix_nano()))
    local scope_key = "global"
    if state_filter or parent_filter then
        scope_key = "state:" .. (state_filter or "*") .. "|parent:" .. (parent_filter or "*")
    end

    local items: { any } = {}
    local next_page: number? = nil

    for _step = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_error.failure("provider_unavailable", "list Intercom articles: pull deadline elapsed", true, "provider"), nil
        end

        local res, s_err = svc.list_articles(component_id, {
            page = page,
            per_page = limit,
        }, deadline)
        if s_err then
            return handle_service_error(s_err)
        end
        if type(res) ~= "table" or res.success ~= true then
            return data_error.from_result(res, "list Intercom articles"), nil
        end

        local rows = type(res.articles) == "table" and (res.articles :: { any }) or {}
        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local art = raw :: { [string]: any }
                local id = trim(art.id)
                local ok_state = (not state_filter) or (tostring(art.state or ""):lower() == state_filter)
                local ok_parent = (not parent_filter) or (tostring(art.parent_id or "") == parent_filter)
                if id ~= "" and ok_state and ok_parent then
                    items[#items + 1] = M.article_item(art)
                end
            end
        end

        local candidate = tonumber(res.next_page)
        if candidate and candidate > page then
            next_page = math.floor(candidate)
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

-- Reconcile listings cover every record: source filters are left out because
-- the destination deletes any delivered record the listing omits.
local function unfiltered(req: any): { [string]: any }
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local out: { [string]: any } = {}
    for k, v in pairs(r) do out[k] = v end
    out.config = { connection_id = config.connection_id }
    out.cursor = { starting_after = cursor.starting_after, page = cursor.page, pass_key = cursor.pass_key }
    return out
end

function M.pull_conversations_keys(req: any, opts: any?, deps: any?): (any?, error?)
    local page, err = M.pull_conversations(unfiltered(req), opts, deps)
    return to_keys_page(page, err)
end

function M.pull_articles_keys(req: any, opts: any?, deps: any?): (any?, error?)
    local page, err = M.pull_articles(unfiltered(req), opts, deps)
    return to_keys_page(page, err)
end

return M

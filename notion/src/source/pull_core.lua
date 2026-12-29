-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for Notion Automation Sources:
-- workspace pages (via POST /v1/search, descending last_edited_time with incremental watermark)
-- and data-source rows (via POST /v1/data_sources/{id}/query).
local ctx = require("ctx")
local service = require("service")
local types = require("types")

local M = {}

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100

type Deps = {
    driver: any?,
    component_id: string?,
}

local function trim(value: unknown): string
    if type(value) ~= "string" then return "" end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clamp_limit(v: unknown): integer
    local n = tonumber(v) or DEFAULT_LIMIT
    n = math.floor(n)
    if n < 1 then return 1 end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return n
end

local function data_error(code: string, message: string, retriable: boolean, scope: string, extra: { [string]: unknown }?): { [string]: unknown }
    local err_obj: { [string]: unknown } = {
        code = code,
        message = message,
        retriable = retriable,
        scope = scope,
    }
    if type(extra) == "table" then
        for k, v in pairs(extra) do err_obj[k] = v end
    end
    return { success = false, error = err_obj }
end

local function classify_result_error(res: any, err: error?): { [string]: unknown }
    if err then
        if errors.is(err, errors.PERMISSION_DENIED) then
            return data_error("permission_denied", tostring(err), false, "connection", nil)
        elseif errors.is(err, errors.NOT_FOUND) then
            return data_error("not_found", tostring(err), false, "flow", nil)
        elseif errors.is(err, errors.INVALID) then
            return data_error("invalid_config", tostring(err), false, "flow", nil)
        end
        return data_error("provider_unavailable", tostring(err), err:retryable() == true, "provider", nil)
    end
    local r = type(res) == "table" and (res :: { [string]: unknown }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = tostring(r.error or "Notion request failed")
    local extra: { [string]: unknown } = {}
    if type(r.retry_after_ms) == "number" then extra.retry_after_ms = math.floor(r.retry_after_ms) end
    if status == 401 then
        extra.auth_expired = true
        return data_error("auth_expired", msg, false, "connection", extra)
    elseif status == 403 then
        return data_error("permission_denied", msg, false, "connection", extra)
    elseif status == 404 then
        return data_error("not_found", msg, false, "flow", extra)
    elseif status == 429 then
        return data_error("rate_limited", msg, true, "capacity", extra)
    elseif status >= 500 then
        return data_error("provider_unavailable", msg, true, "provider", extra)
    end
    return data_error("provider_error", msg, false, "flow", extra)
end

local function extract_title(row: { [string]: unknown }): string
    local props = row.properties
    if type(props) == "table" then
        for _, prop in pairs(props :: { [string]: unknown }) do
            if type(prop) == "table" and (prop :: { type: unknown }).type == "title" then
                local title_arr = (prop :: { title: unknown }).title
                if type(title_arr) == "table" then
                    local parts: { string } = {}
                    for _, seg in ipairs(title_arr :: { { plain_text: unknown?, text: { content: unknown? }? } }) do
                        local pt = seg.plain_text
                        if type(pt) ~= "string" and type(seg.text) == "table" then
                            pt = (seg.text :: { content: unknown? }).content
                        end
                        if type(pt) == "string" then parts[#parts + 1] = pt end
                    end
                    local joined = table.concat(parts)
                    if joined ~= "" then return joined end
                end
            end
        end
    end
    if type(row.title) == "table" then
        local parts: { string } = {}
        for _, seg in ipairs(row.title :: { { plain_text: unknown? } }) do
            if type(seg.plain_text) == "string" then parts[#parts + 1] = seg.plain_text end
        end
        local joined = table.concat(parts)
        if joined ~= "" then return joined end
    end
    return tostring(row.id or "Untitled")
end

-- Ambient component_id wins over config.connection_id to match kickside.data:pullable.
local function resolve_component_id(req: { [string]: unknown }, deps: Deps?): string?
    local config = type(req.config) == "table" and (req.config :: { [string]: unknown }) or {}
    local from_deps = trim(deps and deps.component_id)
    if from_deps ~= "" then return from_deps end
    local from_ctx = trim(ctx.get("component_id"))
    if from_ctx ~= "" then return from_ctx end
    local from_cfg = trim(config.connection_id)
    if from_cfg ~= "" then return from_cfg end
    return nil
end

local function run_read(action: string, params: types.Object, req: { [string]: unknown }, deps: Deps?): (types.Result?, error?)
    local drv = (deps and deps.driver) or service.new()
    local cid = resolve_component_id(req, deps)
    local deadline = ctx.get("deadline")
    return drv.run(action, params, cid, false, type(deadline) == "string" and deadline or nil)
end

local function to_page_item(prefix: string, row: { [string]: unknown }): { [string]: unknown }
    local id = tostring(row.id or "")
    local key = prefix .. id
    local edited = type(row.last_edited_time) == "string" and row.last_edited_time ~= "" and (row.last_edited_time :: string) or nil
    local created = type(row.created_time) == "string" and row.created_time ~= "" and (row.created_time :: string) or nil
    local version = edited or created or id
    local archived = row.archived == true or row.in_trash == true
    local item: { [string]: unknown } = {
        item_key = key,
        dedup_key = archived and (key .. ":delete:" .. version) or (key .. ":" .. version),
        op = archived and "delete" or "upsert",
        source_version = version,
    }
    if not archived then
        item.payload = {
            provider = "notion",
            id = id,
            object = tostring(row.object or "page"),
            title = extract_title(row),
            url = row.url,
            parent = row.parent,
            created_time = created,
            last_edited_time = edited,
            archived = false,
            properties = row.properties,
        }
    end
    if edited then item.occurred_at = edited elseif created then item.occurred_at = created end
    return item
end

local function iso_max(a: string, b: string): string
    if a == "" then return b end
    if b == "" then return a end
    return a < b and b or a
end

-- Search results are ordered descending by last_edited_time.
-- Cursor carries:
--   since:         committed ISO watermark from completed passes (stops pagination once rows <= since)
--   pending_since: highest last_edited_time observed so far in an active multi-page pass
--   start_cursor:  Notion pagination cursor for the active pass
local function pull_pages(req: { [string]: unknown }, deps: Deps?, keys_only: boolean): { [string]: unknown }
    local config = type(req.config) == "table" and (req.config :: { [string]: unknown }) or {}
    local raw_cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: unknown }) or nil
    local start_cursor = raw_cursor and type(raw_cursor.start_cursor) == "string" and raw_cursor.start_cursor ~= "" and (raw_cursor.start_cursor :: string) or nil
    local since = (not keys_only and raw_cursor and type(raw_cursor.since) == "string") and (raw_cursor.since :: string) or ""
    local pending_since = (not keys_only and raw_cursor and type(raw_cursor.pending_since) == "string") and (raw_cursor.pending_since :: string) or ""

    local params: types.Object = {
        filter = { property = "object", value = "page" },
        sort = { direction = "descending", timestamp = "last_edited_time" },
        page_size = clamp_limit(req.limit),
    }
    local query = trim(config.query)
    if query ~= "" then params.query = query end
    if start_cursor then params.start_cursor = start_cursor end

    local res, err = run_read("search", params, req, deps)
    if err or not res or res.success ~= true then
        return classify_result_error(res, err)
    end
    local data = type(res.data) == "table" and (res.data :: { [string]: unknown }) or {}
    local rows = type(data.results) == "table" and (data.results :: { { [string]: unknown } }) or {}
    local api_has_more = res.has_more == true and type(res.next_cursor) == "string" and res.next_cursor ~= ""

    if keys_only then
        local keys: { { item_key: string, dedup_key: string } } = {}
        for _, row in ipairs(rows) do
            if type(row.id) == "string" and row.id ~= "" and row.archived ~= true and row.in_trash ~= true then
                local key = "notion:page:" .. row.id
                keys[#keys + 1] = { item_key = key, dedup_key = key }
            end
        end
        local next_cursor: { [string]: unknown } = api_has_more and { start_cursor = res.next_cursor } or {}
        local out: { [string]: unknown } = { success = true, keys = keys, next_cursor = next_cursor, has_more = api_has_more }
        if api_has_more and #keys == 0 then out.retry_after_ms = 0 end
        return out
    end

    local items: { { [string]: unknown } } = {}
    local high_edited = pending_since
    local hit_watermark = false
    for _, row in ipairs(rows) do
        if type(row.id) == "string" and row.id ~= "" then
            local edited = type(row.last_edited_time) == "string" and (row.last_edited_time :: string) or ""
            -- Notion truncates last_edited_time to 1-minute precision; use strict `<`
            -- so other pages edited within the same minute as `since` are never skipped
            -- (already-delivered versions are deduplicated via dedup_key).
            if since ~= "" and edited ~= "" and edited < since then
                hit_watermark = true
                break
            end
            if edited ~= "" then high_edited = iso_max(high_edited, edited) end
            items[#items + 1] = to_page_item("notion:page:", row)
        end
    end

    local has_more = api_has_more and not hit_watermark
    local next_cursor: { [string]: unknown } = {}
    if has_more then
        next_cursor.start_cursor = res.next_cursor
        if since ~= "" then next_cursor.since = since end
        if high_edited ~= "" then next_cursor.pending_since = high_edited end
    else
        local promoted = iso_max(since, high_edited)
        if promoted ~= "" then next_cursor.since = promoted end
    end

    local out: { [string]: unknown } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
    }
    if has_more and #items == 0 then out.retry_after_ms = 0 end
    return out
end

local function pull_data_source_items(req: { [string]: unknown }, deps: Deps?, keys_only: boolean): { [string]: unknown }
    local config = type(req.config) == "table" and (req.config :: { [string]: unknown }) or {}
    local ds_id = trim(config.data_source_id)
    if ds_id == "" then
        return data_error("invalid_config", "source config.data_source_id is required", false, "flow", nil)
    end
    local raw_cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: unknown }) or nil
    local start_cursor = raw_cursor and type(raw_cursor.start_cursor) == "string" and raw_cursor.start_cursor ~= "" and (raw_cursor.start_cursor :: string) or nil

    local params: types.Object = {
        data_source_id = ds_id,
        page_size = clamp_limit(req.limit),
    }
    if start_cursor then params.start_cursor = start_cursor end

    local res, err = run_read("query_data_source", params, req, deps)
    if err or not res or res.success ~= true then
        return classify_result_error(res, err)
    end
    local data = type(res.data) == "table" and (res.data :: { [string]: unknown }) or {}
    local rows = type(data.results) == "table" and (data.results :: { { [string]: unknown } }) or {}
    local has_more = res.has_more == true and type(res.next_cursor) == "string" and res.next_cursor ~= ""
    local next_cursor: { [string]: unknown } = has_more and { start_cursor = res.next_cursor } or {}
    local prefix = "notion:data_source:" .. ds_id .. ":"

    if keys_only then
        local keys: { { item_key: string, dedup_key: string } } = {}
        for _, row in ipairs(rows) do
            if type(row.id) == "string" and row.id ~= "" and row.archived ~= true and row.in_trash ~= true then
                local key = prefix .. row.id
                keys[#keys + 1] = { item_key = key, dedup_key = key }
            end
        end
        local out: { [string]: unknown } = { success = true, keys = keys, next_cursor = next_cursor, has_more = has_more }
        if has_more and #keys == 0 then out.retry_after_ms = 0 end
        return out
    end

    local items: { { [string]: unknown } } = {}
    for _, row in ipairs(rows) do
        if type(row.id) == "string" and row.id ~= "" then
            local item = to_page_item(prefix, row)
            if type(item.payload) == "table" then
                (item.payload :: { [string]: unknown }).data_source_id = ds_id
            end
            items[#items + 1] = item
        end
    end
    local out: { [string]: unknown } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
    }
    if has_more and #items == 0 then out.retry_after_ms = 0 end
    return out
end

function M.pull(kind: string, req: unknown, deps: Deps?): { [string]: unknown }
    local r = type(req) == "table" and (req :: { [string]: unknown }) or {}
    if kind == "pages" then return pull_pages(r, deps, false) end
    if kind == "data_source_items" then return pull_data_source_items(r, deps, false) end
    return data_error("invalid_config", "unknown Notion source kind: " .. tostring(kind), false, "flow", nil)
end

function M.pull_keys(kind: string, req: unknown, deps: Deps?): { [string]: unknown }
    local r = type(req) == "table" and (req :: { [string]: unknown }) or {}
    if kind == "pages" then return pull_pages(r, deps, true) end
    if kind == "data_source_items" then return pull_data_source_items(r, deps, true) end
    return data_error("invalid_config", "unknown Notion source kind: " .. tostring(kind), false, "flow", nil)
end

return M

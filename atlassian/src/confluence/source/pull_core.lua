local ctx = require("ctx")
local confluence = require("confluence")
local data_error = require("data_error")
local transport = require("transport")
local markdown = require("markdown")

local M = {}

type Deps = { transport: any?, confluence: any?, component_id: string? }

local MAX_LIMIT = 100
local DEFAULT_LIMIT = 50

local CONTENT_TYPES: { [string]: boolean } = { page = true, blogpost = true }

local function trim(value: any): string
    if type(value) ~= "string" then return "" end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function cql_quote(value: string): string
    return '"' .. value:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

local function resolve_type(config: any): string?
    local typ = trim(config.content_type)
    if typ == "" then typ = "page" end
    if CONTENT_TYPES[typ] then return typ end
    return nil
end

local function build_cql(config: any, cursor: any, content_type: string, status: string, since: string?): string
    local clauses: { string } = {
        "space = " .. cql_quote(trim(config.space_key)),
        "type = " .. content_type,
        "status = " .. status,
    }
    local hw_field = status == "trashed" and (cursor.trashed_hw) or (cursor.active_hw)
    local start = since
    local live = cursor.phase == "live_active" or cursor.phase == "live_trashed"
    if live and type(hw_field) == "string" and hw_field ~= "" then start = hw_field end
    if type(start) == "string" and start ~= "" then
        clauses[#clauses + 1] = "lastmodified " .. (live and ">" or ">=") .. " " .. cql_quote(start)
    end
    return table.concat(clauses, " AND ") .. " ORDER BY lastmodified ASC"
end

local function version_of(row: any): string
    local version = type(row.version) == "table" and row.version or {}
    local when = trim((version :: any).when)
    if when ~= "" then return when end
    local number = (version :: any).number
    if number ~= nil then return tostring(number) end
    return tostring(row.id or "")
end

local function version_number(row: any): integer?
    local version = type(row.version) == "table" and row.version or {}
    local n = tonumber((version :: any).number)
    return n and (n :: integer) or nil
end

local function content_body(api: any, row: any): string
    return tostring(api.page_body(row) or "")
end

local function source_url(conn: any, row: any): string
    return confluence.web_url(conn, row) or ("confluence://content/" .. tostring(row.id or ""))
end

local function item_from(api: any, conn: any, row: any, content_type: string, op: string): any
    local id = tostring(row.id or "")
    local version = version_of(row)
    local key = "confluence:content:" .. id
    local title = markdown.from_storage(row.title)
    if title == "" then title = content_type .. " " .. id end
    local body = markdown.from_storage(content_body(api, row))
    local payload = {
        id = id,
        confluence_type = content_type,
        entity = "content",
        title = title,
        content = body ~= "" and ("# " .. title .. "\n\n" .. body) or ("# " .. title),
        content_type = "text/markdown",
        source_url = source_url(conn, row),
        properties = row,
        space_key = type(row.space) == "table" and (row.space :: any).key or nil,
        version = version_number(row),
        updated_at = version,
    }
    return {
        item_key = key,
        dedup_key = key .. ":" .. op .. ":" .. version,
        op = op,
        source_version = version ~= "" and version or nil,
        occurred_at = version ~= "" and version or nil,
        payload = op == "upsert" and payload or nil,
    }
end

local function max_version(hw: any, items: { any }): string
    local max = type(hw) == "string" and hw or ""
    for _, item in ipairs(items) do
        local v = type(item.source_version) == "string" and item.source_version or ""
        if v > max then max = v end
    end
    return max
end

local function decode_query_value(value: string): string
    return (value:gsub("+", " "):gsub("%%(%x%x)", function(hex: string): string
        return string.char(tonumber(hex, 16) :: number)
    end))
end

local function next_page_marker(data: any, current_start: integer, current_token: string?): (integer?, string?)
    if type(data) ~= "table" then return nil, nil end
    local links = type(data._links) == "table" and data._links or nil
    local next_link = links and type((links :: any).next) == "string" and ((links :: any).next :: string) or nil
    if next_link and next_link ~= "" then
        local cursor_tok = next_link:match("[?&]cursor=([^&]+)")
        if cursor_tok and cursor_tok ~= "" then
            local decoded = decode_query_value(cursor_tok)
            if decoded ~= "" and decoded ~= current_token then
                return nil, decoded
            end
            return nil, nil
        end
        local link_start = tonumber(next_link:match("[?&]start=(%d+)"))
        if link_start and link_start > current_start then
            return math.floor(link_start) :: integer, nil
        end
    end
    local size = tonumber(data.size)
    local start = tonumber(data.start) or current_start
    local total = tonumber(data.totalSize) or tonumber(data.total)
    if total and size and size > 0 and (start + size) < total then
        return math.floor(start + size) :: integer, nil
    end
    if next_link and next_link ~= "" and size and size > 0 and (start + size) > current_start then
        return math.floor(start + size) :: integer, nil
    end
    return nil, nil
end

local function search_page(api: any, conn: any, cql: string, limit: number, cursor: any): (any?, error?)
    local token = type(cursor.next_page_token) == "string" and cursor.next_page_token ~= "" and cursor.next_page_token or nil
    if token ~= nil then
        return api.search(conn, cql, limit, nil, token)
    end
    local start = tonumber(cursor.start) or 0
    return api.search(conn, cql, limit, start, nil)
end

local function pull_status(api: any, conn: any, content_type: string, req: any, config: any, cursor: any, limit: number, status: string, op: string, since: string?): (any?, error?)
    local start: integer = math.floor(tonumber(cursor.start) or 0) :: integer
    local token = type(cursor.next_page_token) == "string" and cursor.next_page_token ~= "" and cursor.next_page_token or nil
    local res, search_err = search_page(api, conn, build_cql(config, cursor, content_type, status, since), limit, cursor)
    if search_err then return nil, search_err end
    if type(res) ~= "table" or not res.success then return data_error.from_result(res, "search Confluence content") end
    local data = type(res.data) == "table" and res.data or {}
    local rows = type((data :: any).results) == "table" and (data :: any).results or {}
    local items: { any } = {}
    for _, row in ipairs(rows :: { any }) do
        local full = row
        if op == "upsert" then
            local gr, page_err = api.get_page(conn, tostring(row.id or ""))
            if page_err then return nil, page_err end
            if type(gr) ~= "table" or not gr.success then return data_error.from_result(gr, "get Confluence content") end
            full = gr.data
        end
        items[#items + 1] = item_from(api, conn, full, content_type, op)
    end
    local ns, next_token = next_page_marker(data, start, token)
    local active_hw = cursor.active_hw
    local trashed_hw = cursor.trashed_hw
    if status == "trashed" then trashed_hw = max_version(trashed_hw, items) else active_hw = max_version(active_hw, items) end
    if next_token ~= nil then
        return {
            success = true,
            items = items,
            next_cursor = { phase = cursor.phase, next_page_token = next_token, active_hw = active_hw, trashed_hw = trashed_hw },
            has_more = true,
            coverage = { mode = "delta" },
            retry_after_ms = #items == 0 and 0 or nil,
        }
    end
    if ns ~= nil and ns > start then
        return {
            success = true,
            items = items,
            next_cursor = { phase = cursor.phase, start = ns, active_hw = active_hw, trashed_hw = trashed_hw },
            has_more = true,
            coverage = { mode = "delta" },
            retry_after_ms = #items == 0 and 0 or nil,
        }
    end
    if status == "current" then
        local next_phase = cursor.phase == "live_active" and "live_trashed" or "backfill_trashed"
        return { success = true, items = items, next_cursor = { phase = next_phase, start = 0, active_hw = active_hw, trashed_hw = trashed_hw }, has_more = true, coverage = { mode = "delta" }, retry_after_ms = #items == 0 and 0 or nil }
    end
    return { success = true, items = items, next_cursor = { phase = "live_active", start = 0, active_hw = active_hw, trashed_hw = trashed_hw }, has_more = false, coverage = { mode = "delta" } }
end

local function connect_and_validate(req: any, deps: Deps?): (any?, any?, any?, string?, any?, error?)
    local r = type(req) == "table" and req or {}
    local d = type(deps) == "table" and deps or {}
    local tp = d.transport or transport
    local api: any = d.confluence or confluence
    local config = type(r.config) == "table" and r.config or {}
    local content_type = resolve_type(config)
    if not content_type then return nil, nil, nil, nil, data_error.invalid_config("config.content_type must be page or blogpost"), nil end
    if trim(config.space_key) == "" then return nil, nil, nil, nil, data_error.invalid_config("config.space_key is required"), nil end

    local component_id = trim(d.component_id)
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
    local conn, cerr = tp.connect(component_id)
    if cerr and errors.is(cerr, errors.PERMISSION_DENIED) then return nil, nil, nil, nil, nil, cerr end
    if cerr or not conn then return nil, nil, nil, nil, data_error.connection(tostring(cerr or "no connection")), nil end
    return api, conn, config, content_type, nil, nil
end

function M.pull(req: any, deps: Deps?): (any?, error?)
    req = type(req) == "table" and req or {}
    local api, conn, config, content_type, fail_env, typed_err = connect_and_validate(req, deps)
    if typed_err then return nil, typed_err end
    if fail_env then return fail_env end

    local limit = tonumber(req.limit) or DEFAULT_LIMIT
    if limit < 1 then limit = 1 end
    if limit > MAX_LIMIT then limit = MAX_LIMIT end
    local cursor: any = type(req.cursor) == "table" and req.cursor or { phase = "backfill_active", start = 0 }
    local since: string? = nil
    if type(config.backfill_since) == "string" then since = config.backfill_since end
    local phase = cursor.phase or "backfill_active"
    if phase == "backfill_trashed" or phase == "live_trashed" then
        return pull_status(api, conn, content_type :: string, req, config, cursor, limit, "trashed", "delete", since)
    end
    return pull_status(api, conn, content_type :: string, req, config, cursor, limit, "current", "upsert", since)
end

-- Reconcile key enumerator: lists ONLY live (status = current) content without
-- applying backfill_since and without N+1 get_page calls.
function M.pull_keys(req: any, deps: Deps?): (any?, error?)
    req = type(req) == "table" and req or {}
    local api, conn, config, content_type, fail_env, typed_err = connect_and_validate(req, deps)
    if typed_err then return nil, typed_err end
    if fail_env then return fail_env end

    local limit = tonumber(req.limit) or DEFAULT_LIMIT
    if limit < 1 then limit = 1 end
    if limit > MAX_LIMIT then limit = MAX_LIMIT end
    -- A key listing pages in creation order, which edits leave unchanged.
    local cursor: any = type(req.cursor) == "table" and req.cursor.order == "created" and req.cursor or { start = 0 }
    local start: integer = math.floor(tonumber(cursor.start) or 0) :: integer
    local token = type(cursor.next_page_token) == "string" and cursor.next_page_token ~= "" and cursor.next_page_token or nil

    local cql = table.concat({
        "space = " .. cql_quote(trim(config.space_key)),
        "type = " .. (content_type :: string),
        "status = current",
    }, " AND ") .. " ORDER BY created ASC"

    local res, search_err = search_page(api, conn, cql, limit, cursor)
    if search_err then return nil, search_err end
    if type(res) ~= "table" or not res.success then return data_error.from_result(res, "search Confluence content") end
    local data = type(res.data) == "table" and res.data or {}
    local rows = type((data :: any).results) == "table" and (data :: any).results or {}
    local keys: { any } = {}
    for _, row in ipairs(rows :: { any }) do
        if type(row) == "table" then
            local id = tostring(row.id or "")
            if id ~= "" then
                local version = version_of(row)
                local key = "confluence:content:" .. id
                keys[#keys + 1] = { item_key = key, dedup_key = key .. ":upsert:" .. version }
            end
        end
    end
    local ns, next_token = next_page_marker(data, start, token)
    if next_token ~= nil then
        return {
            success = true,
            keys = keys,
            next_cursor = { next_page_token = next_token, order = "created" },
            has_more = true,
            retry_after_ms = #keys == 0 and 0 or nil,
        }
    end
    if ns ~= nil and ns > start then
        return {
            success = true,
            keys = keys,
            next_cursor = { start = ns, order = "created" },
            has_more = true,
            retry_after_ms = #keys == 0 and 0 or nil,
        }
    end
    return {
        success = true,
        keys = keys,
        next_cursor = { start = 0, order = "created" },
        has_more = false,
    }
end

return M

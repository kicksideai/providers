-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local api = require("api")
local ctx = require("ctx")
local hash = require("hash")
local output = require("output")
local records = require("records")
local time = require("time")
local transport = require("transport")
local writable = require("writable")

local M = {}
type Map = { [string]: any }
local PER_PAGE = 20
local OVERLAP_SECONDS = 60
-- WordPress filters the site's post_modified column, not post_modified_gmt.
-- Widen the remote filter by a day, then apply the exact UTC bounds locally.
local FILTER_MARGIN = 24 * 60 * 60
local FORMAT = "2006-01-02T15:04:05Z"
local ZERO = "0001-01-01T00:00:00Z"

local function failure(result: any, err: any): Map
    if result then
        local status = result.status_code
        if status == 429 then
            local out = writable.fail(result.error, "rate_limited", true, "provider", {retry_after_ms = result.retry_after_ms})
            out.retry_after_ms = result.retry_after_ms
            return out
        end
        if status == 401 then return writable.fail(result.error, "auth_expired", false, "connection") end
        if status == 403 then return writable.fail(result.error, "permission_denied", false, "connection") end
        return writable.fail(result.error, "wordpress_upstream", status >= 500 or status < 300, "provider")
    end
    local denied = err and errors.is(err, errors.PERMISSION_DENIED)
    return writable.fail(denied and "WordPress connection or egress was denied" or "WordPress request could not complete",
        denied and "permission_denied" or "wordpress_unavailable", not denied, denied and "connection" or "provider")
end

local function selected(req: Map): (any?, any)
    local config = type(req.config) == "table" and req.config or {}
    local component = ctx.get("component_id") or req.component_id
    if component ~= nil and config.connection_id ~= nil and component ~= config.connection_id then
        return nil, writable.fail("Source connection does not match its binding context")
    end
    local conn, err = transport.connect(component or config.connection_id)
    if not conn then return nil, failure(nil, err) end
    local viewer, auth_err = account.get(conn, ctx.get("deadline"))
    if not viewer then return nil, failure(nil, auth_err) end
    return conn
end

local function limit_for(requested: any): integer
    return math.min(PER_PAGE, math.max(1, math.tointeger(tonumber(requested)) or PER_PAGE)) :: integer
end

local function stamp(value: any): string
    return value:utc():format(FORMAT)
end

local function shifted(value: string, seconds: integer): string
    local parsed = time.parse(time.RFC3339, value)
    if not parsed then return ZERO end
    return stamp(parsed:add(seconds * time.SECOND))
end

local function modified_filters(conn: any, path: string, deadline: string?): (boolean?, Map?)
    local result, err = api.request_json(conn, "OPTIONS", path, nil, nil, deadline)
    if not result then return nil, failure(nil, err) end
    if not result.success then
        if result.status_code == 404 or result.status_code == 405 then return false end
        return nil, failure(result, nil)
    end
    local available = type(result.data) == "table" and result.data.endpoints or {}
    for _, endpoint in ipairs(type(available) == "table" and available or {}) do
        if type(endpoint) == "table" and type(endpoint.args) == "table"
            and endpoint.args.modified_after and endpoint.args.modified_before then return true end
    end
    return false
end

local function page_rows(result: any, page: integer, size: integer, previous_total: any, last_id: integer, kind: string, status: string): (integer?, integer?, integer?)
    local total = api.header_integer(result.headers, "X-WP-Total")
    local pages = api.header_integer(result.headers, "X-WP-TotalPages")
    if not total or not pages or type(result.data) ~= "table" or pages ~= math.ceil(total / size)
        or (previous_total ~= nil and total ~= previous_total)
        or page > math.max(1, pages) or #result.data ~= math.min(size, math.max(0, total - (page - 1) * size)) then
        return nil
    end
    for _, row in ipairs(result.data) do
        local id = type(row) == "table" and output.id(row.id)
        if not id or id <= last_id or row.type ~= kind or row.status ~= status then return nil end
        last_id = id
    end
    return pages, total, last_id
end

local function next_page(cursor: Map, total: integer, last_id: integer): Map
    cursor.page, cursor.total, cursor.last_id = cursor.page + 1, total, last_id
    return cursor
end

local function empty_reconcile(scope: string, size: integer): Map
    return {scope = scope, size = size, page = 1, last_id = 0, digest = "", pass = 1}
end

local function restart_reconcile(scope: string, size: integer): Map
    return {success = true, keys = {}, next_cursor = empty_reconcile(scope, size), has_more = true, retry_after_ms = 1000}
end

local function pull(req: Map, kind: string): Map
    local conn, failed = selected(req)
    if not conn then return failed end
    local path = records.path(kind) :: string
    local scope = conn.component_id .. "\0" .. conn.site_url .. "#" .. kind
    local deadline = ctx.get("deadline")
    local cursor = type(req.cursor) == "table" and req.cursor or {}
    local size = limit_for(req.limit)
    if cursor.scope and cursor.scope ~= scope then return writable.fail("WordPress source scope changed; create a new Sync") end
    if not cursor.page then
        local filters, probe_err = modified_filters(conn, path, deadline)
        if probe_err then return probe_err end
        local cutoff = stamp(time.now())
        local previous = records.timestamp(cursor.watermark)
        local lower = previous and shifted(previous, -OVERLAP_SECONDS) or ZERO
        local config = type(req.config) == "table" and req.config or {}
        if not previous and config.backfill_since ~= nil then
            local since = type(config.backfill_since) == "string" and time.parse(time.RFC3339, config.backfill_since)
            if not since then return writable.fail("WordPress backfill_since must be an RFC 3339 timestamp") end
            lower = stamp(since)
        end
        cursor = {scope = scope, page = 1, last_id = 0, size = size, cutoff = cutoff,
            lower = lower, watermark = previous,
            filters = filters == true, status = "publish"}
    end
    if cursor.size ~= size then cursor.page, cursor.last_id, cursor.total, cursor.size = 1, 0, nil, size end
    local status = cursor.status
    local query: Map = {status = status, per_page = size, page = cursor.page, order = "asc", orderby = "id",
        _fields = status == "trash" and "id,type,status,modified_gmt" or records.FIELDS}
    if status == "trash" then query.context = "edit" end
    if cursor.filters then
        query.modified_before = shifted(cursor.cutoff, FILTER_MARGIN)
        if cursor.lower ~= ZERO then query.modified_after = shifted(cursor.lower, -FILTER_MARGIN) end
    end
    local result, err = api.request_json(conn, "GET", path, query, nil, deadline)
    if not result then return failure(nil, err) end
    if not result.success then
        if status == "trash" and (result.status_code == 403 or result.status_code == 400 or result.status_code == 401) then
            if result.status_code == 401 then
                local auth, auth_err = api.request_json(conn, "GET", "/users/me", { _fields = "id" }, nil, deadline)
                if not auth or not auth.success then return failure(auth, auth_err) end
                if type(auth.data) ~= "table" or not output.id(auth.data.id) then
                    return writable.fail("WordPress did not authenticate the connection", "auth_expired", false, "connection")
                end
            end
            return {success = true, items = {}, next_cursor = {scope = scope, watermark = cursor.cutoff}, has_more = false}
        end
        if result.upstream_code ~= "rest_post_invalid_page_number" or cursor.page == 1 then return failure(result, nil) end
    end
    local pages, total, last_id = page_rows(result, cursor.page, size, cursor.total, cursor.last_id or 0, kind, status)
    if not pages or not total or not last_id then
        cursor.page, cursor.total, cursor.last_id = 1, nil, 0
        return {success = true, items = {}, next_cursor = cursor, has_more = true, retry_after_ms = 1000}
    end
    local items = {}
    for _, row in ipairs(result.data) do
        local modified = records.timestamp(row.modified_gmt)
        if not modified then return writable.fail("WordPress returned an invalid modification time", "wordpress_response", true, "provider") end
        if modified >= cursor.lower and modified <= cursor.cutoff then
            local id = row.id
            if status == "trash" then
                local key = records.key(conn.site_url, kind, id)
                items[#items + 1] = {item_key = key, source_version = modified .. ":trash",
                    dedup_key = key .. ":delete:" .. modified, op = "delete"}
            elseif records.published(row) then
                local data, record_err = records.compile(conn, kind, row)
                if not data or record_err then return writable.fail("WordPress returned an invalid published record", "wordpress_response", true, "provider") end
                items[#items + 1] = {item_key = data.key, source_version = data.version, op = "upsert",
                    dedup_key = data.key .. ":upsert:" .. data.version,
                    payload = {title = data.title, source_url = data.source_url, external_source = "wordpress",
                        external_id = data.key, external_version = data.version, source_version = data.version,
                        attachment = {source = "wordpress", component_id = conn.component_id,
                            ref = {id = id, kind = kind, site = conn.site_url, version = data.version}}}}
            end
        end
    end
    local next_cursor, more
    if cursor.page < pages then
        next_cursor, more = next_page(cursor, total, last_id), true
    elseif status == "publish" then
        cursor.status, cursor.page, cursor.total, cursor.last_id = "trash", 1, nil, 0
        next_cursor, more = cursor, true
    else
        next_cursor, more = {scope = scope, watermark = cursor.cutoff}, false
    end
    return {success = true, items = items, next_cursor = next_cursor, has_more = more,
        retry_after_ms = more and #items == 0 and 0 or nil}
end

local function reconcile(req: Map, kind: string): Map
    local conn, failed = selected(req)
    if not conn then return failed end
    local path = records.path(kind) :: string
    local scope = conn.component_id .. "\0" .. conn.site_url .. "#" .. kind
    local size = limit_for(req.limit)
    local cursor = type(req.cursor) == "table" and req.cursor or {}
    if cursor.scope and cursor.scope ~= scope then return writable.fail("WordPress reconcile scope changed; create a new Sync") end
    if cursor.size ~= size then return restart_reconcile(scope, size) end

    local result, err = api.request_json(conn, "GET", path, {status = "publish", order = "asc", orderby = "id",
        per_page = size, page = cursor.page, _fields = records.KEY_FIELDS}, nil, req.deadline)
    if not result then return failure(nil, err) end
    if not result.success then
        if result.upstream_code == "rest_post_invalid_page_number" and cursor.page > 1 then return restart_reconcile(scope, size) end
        return failure(result, nil)
    end
    local pages, total, last_id = page_rows(result, cursor.page, size, cursor.total, cursor.last_id or 0, kind, "publish")
    if not pages or not total or not last_id then return restart_reconcile(scope, size) end
    local keys = {}
    for _, row in ipairs(result.data) do
        if type(row.content) ~= "table" or type(row.content.protected) ~= "boolean" then
            return writable.fail("WordPress omitted its content visibility flag", "wordpress_response", true, "provider")
        end
        if records.published(row) then keys[#keys + 1] = records.key(conn.site_url, kind, row.id) end
    end
    local digest, digest_err = hash.sha256(cursor.digest .. "\0" .. table.concat(keys, "\0"))
    if not digest or digest_err then return writable.fail("Could not verify WordPress reconciliation page", "wordpress_response", true, "provider") end
    cursor.digest = digest
    local more = cursor.page < pages
    if more then
        cursor = next_page(cursor, total, last_id)
    elseif cursor.pass == 1 then
        cursor = empty_reconcile(scope, size)
        cursor.pass, cursor.expected = 2, digest
        more = true
    elseif cursor.expected ~= digest then
        return restart_reconcile(scope, size)
    end
    return { success = true, keys = keys, next_cursor = cursor, has_more = more, retry_after_ms = more and #keys == 0 and 0 or nil }
end

function M.pull_posts(req: Map): Map return pull(req, "post") end
function M.pull_pages(req: Map): Map return pull(req, "page") end
function M.post_keys(req: Map): Map return reconcile(req, "post") end
function M.page_keys(req: Map): Map return reconcile(req, "page") end

return M

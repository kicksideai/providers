-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local api = require("api")
local canonical = require("canonical")
local ctx = require("ctx")
local output = require("output")
local records = require("records")
local routes = require("routes")
local text = require("text")
local transport = require("transport")
local types = require("types")
local writable = require("writable")

local M = {}
local KINDS = {
    media = {path = "/media", fields = "id,title,caption,description,mime_type,source_url,link,modified_gmt"},
    comments = {path = "/comments", fields = "id,post,parent,link,content,date_gmt,status", query = {status = "approve"}},
    terms = {fields = "id,name,slug,link,description,parent,taxonomy", query = {hide_empty = false}},
    custom_posts = {fields = records.FIELDS, query = {status = "publish"}},
}

local failure = api.failure

local function path(conn: types.Conn, kind: string, selection: string?, deadline: string?): (string?, error?)
    if kind == "custom_posts" then
        if selection == "post" or selection == "page" or selection == "attachment" or not routes.slug(selection) then
            return nil, errors.new({kind = errors.INVALID, message = "Choose an exposed custom WordPress post type"})
        end
        local endpoint, _, err = routes.collection(conn, "/types", selection, false, deadline)
        return endpoint, err
    end
    if kind == "terms" then
        local endpoint, _, err = routes.collection(conn, "/taxonomies", selection, false, deadline)
        return endpoint, err
    end
    return KINDS[kind].path
end

local function cleaned(conn: types.Conn, value: unknown, limit: integer): string
    if type(value) == "table" then value = value.rendered end
    return output.visible(conn, text.to_text(output.visible(conn, value, 256 * 1024)), limit)
end

local function compile(conn: types.Conn, kind: string, selection: string?, row: {[string]: unknown}): (types.SourceRecord?, error?)
    local id = output.id(row.id)
    if not id then return nil, errors.new({kind = errors.INVALID, message = "WordPress record has no ID"}) end
    if kind == "custom_posts" then
        if not records.published(row) then return nil end
        if not selection then return nil, errors.new({kind = errors.INVALID, message = "A WordPress custom post type is required"}) end
        return records.compile(conn, selection, row)
    end
    if kind == "comments" and row.status ~= "approved" then return nil, errors.new({kind = errors.INVALID, message = "WordPress comment was not approved"}) end
    if kind == "terms" and row.taxonomy ~= selection then return nil, errors.new({kind = errors.INVALID, message = "WordPress returned a term from another taxonomy"}) end
    local title = cleaned(conn, row.title or row.name, 512)
    if title == "" then title = (kind == "comments" and "WordPress comment " or "WordPress item ") .. tostring(id) end
    local body = cleaned(conn, row.content or row.description or row.caption, 128 * 1024)
    local file_url = kind == "media" and api.link(conn, output.visible(conn, row.source_url, 2048)) or nil
    local link = api.link(conn, output.visible(conn, row.link, 2048)) or file_url or conn.site_url
    local version, err = canonical.hash({title, body, link, file_url or "", row.modified_gmt or "", row.parent or 0,
        row.post or 0, row.mime_type or ""})
    if not version then return nil, err end
    return {id = id, key = records.key(conn.site_url, kind == "terms" and "taxonomy:" .. selection or kind, id), title = title, version = version,
        bytes = title .. "\n\n" .. body, source_url = link, file_url = file_url, mime = output.visible(conn, row.mime_type, 128)}
end

local function selection_for(req: types.PullRequest, kind: string): string?
    local config = type(req.config) == "table" and req.config or {}
    if kind == "custom_posts" then return config.post_type end
    if kind == "terms" then return config.taxonomy end
    return nil
end

local function restart(scope: string, limit: integer, reconcile: boolean)
    local out = {success = true, has_more = true,
        next_cursor = {scope = scope, page = 1, last_id = 0, digest = "", first = true, size = limit}, retry_after_ms = 1000}
    if reconcile then out.keys = {} else out.items = {} end
    return out
end

local function run(req: types.PullRequest, kind: string, reconcile: boolean)
    local spec = KINDS[kind]
    local config = type(req.config) == "table" and req.config or {}
    local id = ctx.get("component_id") or req.component_id
    if id ~= nil and config.connection_id ~= nil and id ~= config.connection_id then
        return writable.fail("WordPress source connection does not match its binding")
    end
    local conn, conn_err = transport.connect(id or config.connection_id)
    if not conn then return failure(nil, conn_err) end
    local deadline = req.deadline or ctx.get("deadline")
    local auth_err = account.authenticate(conn, deadline)
    if auth_err then return failure(nil, auth_err) end
    local selection = selection_for(req, kind)
    local endpoint, path_err = path(conn, kind, selection, deadline)
    if not endpoint then return failure(nil, path_err) end
    local scope = conn.component_id .. "#" .. conn.site_url .. "#" .. kind .. "#" .. (selection or "")
    local limit = math.min(output.id(req.limit) or 20, 20)
    local cursor = type(req.cursor) == "table" and req.cursor or {}
    if cursor.scope and cursor.scope ~= scope then return writable.fail("WordPress source scope changed; create a new Sync") end
    if cursor.size ~= limit then cursor = restart(scope, limit, reconcile).next_cursor end
    local page = cursor.page or 1
    local q: types.Query = {orderby = "id", order = "asc", page = page, per_page = limit, _fields = spec.fields or ""}
    for key, value in pairs(spec.query or {}) do q[key] = value end
    local response, request_err = api.request_json(conn, "GET", endpoint, q, nil, deadline)
    if not response then return failure(nil, request_err) end
    if not response.success then
        if page > 1 and response.upstream_code == "rest_post_invalid_page_number" then return restart(scope, limit, reconcile) end
        return failure(response, nil)
    end
    local total = api.header_integer(response.headers, "X-WP-Total")
    local pages = api.header_integer(response.headers, "X-WP-TotalPages")
    if not total or not pages or type(response.data) ~= "table" or (cursor.total ~= nil and total ~= cursor.total)
        or pages ~= math.ceil(total / limit) or page > math.max(1, pages)
        or #response.data ~= math.min(limit, math.max(0, total - (page - 1) * limit)) then
        return restart(scope, limit, reconcile)
    end
    local keys, items = {}, {}
    for _, row in ipairs(response.data) do
        local row_id = type(row) == "table" and output.id(row.id)
        if not row_id or row_id <= cursor.last_id then return restart(scope, limit, reconcile) end
        cursor.last_id = row_id
        local data, compile_err = compile(conn, kind, selection, row)
        if compile_err then return writable.fail("Invalid WordPress source record", "provider_error", true, "provider") end
        if data then
            if reconcile then keys[#keys + 1] = data.key
            else
                items[#items + 1] = {item_key = data.key, source_version = data.version, op = "upsert",
                    dedup_key = data.key .. ":upsert:" .. data.version, payload = {
                        title = data.title, source_url = data.source_url,
                        external_source = "wordpress", external_id = data.key, external_version = data.version, source_version = data.version,
                        attachment = {source = "wordpress", component_id = conn.component_id,
                            ref = {id = data.id, kind = kind, site = conn.site_url, version = data.version, selection = selection}},
                    }}
            end
        end
    end
    if reconcile then
        local digest = canonical.hash({cursor.digest, keys})
        if not digest then return writable.fail("Could not verify WordPress reconciliation keys") end
        cursor.digest = digest
        if page >= pages then
            if cursor.first then
                cursor = restart(scope, limit, true).next_cursor
                cursor.first, cursor.expected = false, digest
                return {success = true, keys = keys, next_cursor = cursor, has_more = true, retry_after_ms = #keys == 0 and 1000 or nil}
            end
            if cursor.expected ~= digest then return restart(scope, limit, true) end
        end
    end
    cursor.page, cursor.total = page + 1, total
    local out = {success = true, has_more = page < pages, next_cursor = page < pages and cursor or {scope = scope}}
    if reconcile then out.keys = keys else out.items = items end
    if out.has_more and #keys + #items == 0 then out.retry_after_ms = 1000 end
    return out
end

function M.current(conn: types.Conn, ref: types.AttachmentRef, deadline: string?): (types.SourceRecord?, error?)
    local kind = ref.kind
    local id = output.id(ref.id)
    if not id or not kind or not KINDS[kind] then return nil, errors.new({kind = errors.INVALID, message = "Invalid WordPress attachment"}) end
    local endpoint, path_err = path(conn, kind, ref.selection, deadline)
    if not endpoint then return nil, path_err end
    local response, read_err = api.request_json(conn, "GET", endpoint .. "/" .. tostring(id), {_fields = KINDS[kind].fields}, nil, deadline)
    if read_err then return nil, read_err end
    if response and not response.success then return nil, api.response_error(response) end
    local row = response and response.success and response.data
    if type(row) ~= "table" or row.id ~= id then return nil, errors.new({kind = errors.NOT_FOUND, message = "WordPress attachment is unavailable"}) end
    local data, err = compile(conn, kind, ref.selection, row)
    if err then return nil, err end
    if not data or data.version ~= ref.version then
        return nil, errors.new({kind = errors.CONFLICT, message = "WordPress attachment changed since it was listed"})
    end
    return data
end

function M.pull_media(req: types.PullRequest) return run(req, "media", false) end
function M.pull_comments(req: types.PullRequest) return run(req, "comments", false) end
function M.pull_terms(req: types.PullRequest) return run(req, "terms", false) end
function M.pull_custom_posts(req: types.PullRequest) return run(req, "custom_posts", false) end
function M.media_keys(req: types.PullRequest) return run(req, "media", true) end
function M.comment_keys(req: types.PullRequest) return run(req, "comments", true) end
function M.term_keys(req: types.PullRequest) return run(req, "terms", true) end
function M.custom_post_keys(req: types.PullRequest) return run(req, "custom_posts", true) end

return M

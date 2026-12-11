-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local api = require("api")
local canonical = require("canonical")
local ctx = require("ctx")
local output = require("output")
local time = require("time")
local receipts = require("receipts")
local routes = require("routes")
local transport = require("transport")
local writable = require("writable")

local M = {}
local DRAFT = {draft = true, pending = true, private = true}
local PUBLIC = {publish = true, future = true}
local MAX_KEY = 2048

local function key(value: any): boolean
    return type(value) == "string" and #value > 0 and #value <= MAX_KEY and not value:find("%c")
end

local function plain(value: string): string
    return (value:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function text(value: any, max: number): boolean
    return type(value) == "string" and #value <= max
end

local function term_ids(value: any): boolean
    if type(value) ~= "table" or #value > 100 then return false end
    for i, id in pairs(value) do
        if not output.id(i) or i > #value or not output.id(id) then return false end
    end
    return true
end

local function compile(input: any, status: string): (any?, string?)
    if type(input) ~= "table" or not text(input.title, 512) or input.title == ""
        or not text(input.content, 131072) or input.content == "" then
        return nil, "A title and content within the WordPress limits are required"
    end
    local format = input.format or "text"
    if format ~= "text" and format ~= "html" then return nil, "WordPress content format must be text or html" end
    local body = {title = plain(input.title), content = format == "text" and plain(input.content) or input.content, status = status}
    for field, limit in pairs({excerpt = 2048, slug = 200, template = 200}) do
        if input[field] ~= nil then
            if not text(input[field], limit) then return nil, "Invalid WordPress " .. field end
            body[field] = field == "excerpt" and plain(input[field]) or input[field]
        end
    end
    for _, field in ipairs({"featured_media", "parent", "author", "refreshes_post_id"}) do
        if input[field] ~= nil then
            if not output.id(input[field]) then return nil, "Invalid WordPress " .. field end
            if field ~= "refreshes_post_id" then body[field] = input[field] end
        end
    end
    for _, field in ipairs({"categories", "tags"}) do
        if input[field] ~= nil then
            if not term_ids(input[field]) then return nil, "Invalid WordPress " .. field end
            body[field] = input[field]
        end
    end
    if input.sticky ~= nil then
        if type(input.sticky) ~= "boolean" then return nil, "WordPress sticky must be a boolean" end
        body.sticky = input.sticky
    end
    if status == "future" then
        if type(input.date_gmt) ~= "string" or not input.date_gmt:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ?$") then
            return nil, "Scheduled content needs date_gmt in UTC"
        end
        local gmt = input.date_gmt:gsub("Z$", "")
        local scheduled = time.parse(time.RFC3339, gmt .. "Z")
        if not scheduled or scheduled:unix() < time.now():unix() + 300 then
            return nil, "Schedule WordPress content at least five minutes in the future"
        end
        body.date_gmt = gmt
    elseif input.date_gmt ~= nil then
        return nil, "date_gmt is only accepted for scheduled content"
    end
    return body
end

local function required(account_row: any, capabilities: any, body: any): error?
    if type(capabilities) ~= "table" or type(capabilities.create_posts) ~= "string" then
        return errors.new({kind = errors.PERMISSION_DENIED, message = "WordPress did not expose the type's create capability"})
    end
    local capability = capabilities.create_posts
    local denied = account.require_capability(account_row, capability)
    if denied then return denied end
    if body.status == "publish" or body.status == "future" or body.status == "private" then
        if type(capabilities.publish_posts) ~= "string" then
            return errors.new({kind = errors.PERMISSION_DENIED, message = "WordPress did not expose the type's publish capability"})
        end
        denied = account.require_capability(account_row, capabilities.publish_posts)
        if denied then return denied end
    end
    if body.sticky == true or (body.author ~= nil and body.author ~= account_row.id) then
        return account.require_capability(account_row, capabilities.edit_others_posts or "edit_others_posts")
    end
    return nil
end

local function create(req: any, mode: string, bound_connection: string?): any
    local input = req.input
    if type(input) ~= "table" then return writable.fail("WordPress content input is required") end
    if not key(req.identity_key) or not key(req.idempotency_key) then return writable.fail("WordPress delivery requires identity_key and idempotency_key") end
    local status = input.status or (mode == "publish" and "publish" or "draft")
    if (mode == "draft" and status ~= "draft") or (mode == "editor" and not DRAFT[status])
        or (mode == "publish" and not PUBLIC[status]) then
        return writable.fail("The WordPress tool grant does not permit that status")
    end
    local body, body_err = compile(input, status)
    if not body then return writable.fail(body_err :: string) end
    local config = type(req.config) == "table" and req.config or {}
    if bound_connection ~= nil and config.connection_id ~= nil and config.connection_id ~= bound_connection then
        return writable.fail("WordPress connection does not match its binding context")
    end
    local conn, conn_err = transport.connect(bound_connection or config.connection_id, true)
    if not conn then return writable.fail(tostring(conn_err), "permission_denied", false, "connection") end
    if req.dest_ref ~= nil and (type(req.dest_ref) ~= "table" or req.dest_ref.site ~= conn.site_url
        or req.dest_ref.component_id ~= conn.component_id or req.dest_ref.origin ~= req.origin) then
        return writable.fail("WordPress destination belongs to another origin, site or connection")
    end
    local encoded = canonical.encode({body, input.post_type or "post", req.identity_key, req.idempotency_key, req.origin})
    if not encoded or output.contains_secret(conn, encoded) or output.contains_secret(conn, input.title) or output.contains_secret(conn, input.content) then
        return writable.fail("Invalid WordPress delivery input")
    end
    local viewer, viewer_err = account.get(conn)
    if not viewer then return writable.fail(tostring(viewer_err), "connection_denied", false, "connection") end
    local kind = input.post_type or "post"
    if kind == "attachment" then return writable.fail("Media uses a separate WordPress operation") end
    local standard_capability = kind == "post" and "edit_posts" or kind == "page" and "edit_pages" or nil
    if standard_capability then
        local missing = account.require_capability(viewer, standard_capability)
        if missing then return writable.fail(tostring(missing), "wordpress_capability", false, "connection") end
    end
    local path, type_info = routes.collection(conn, "/types", kind, true)
    if not path then return writable.fail(type_info, "wordpress_type_unavailable") end
    local denied = required(viewer, type_info.capabilities, body)
    if denied then return writable.fail(tostring(denied), "wordpress_capability", false, "connection") end
    local reservation, err = receipts.reserve(conn, req, {kind, body, input.refreshes_post_id or false, mode})
    if not reservation then return writable.fail(err :: string, "wordpress_delivery_conflict") end
    if reservation.result then
        local prior = reservation.result
        prior.replayed = true
        return prior
    end
    local result = api.request_json(conn, "POST", path,
        {_fields = "id,link,status,modified_gmt,date_gmt"}, body)
    local row = result and result.success and result.data
    local post_id = type(row) == "table" and output.id(row.id)
    if not post_id or row.status ~= status then
        -- Only an explicitly rejected write can be marked final. Network and
        -- shape failures may have happened after WordPress committed the POST.
        if result and (result.status_code == 400 or result.status_code == 401 or result.status_code == 403 or result.status_code == 404) then
            local rejected = writable.fail(result.error or "WordPress rejected the write", "wordpress_rejected")
            if receipts.settle(reservation.key, rejected) then return rejected end
        end
        return writable.fail("WordPress delivery is uncertain and will not be sent again", "destination_receipt_uncertain")
    end
    local published_link = api.link(conn, output.visible(conn, row.link, 2048))
    local ref = {
        site = conn.site_url, component_id = conn.component_id, origin = req.origin, post_type = kind,
        id = post_id, status = status, edit_link = conn.site_url .. "/wp-admin/post.php?post=" .. tostring(post_id) .. "&action=edit",
        url = status == "publish" and published_link or nil,
        refreshes_post_id = input.refreshes_post_id,
    }
    local response = {success = true, dest_ref = ref, dest_version = output.visible(conn, row.modified_gmt, 30)}
    if not receipts.settle(reservation.key, response) then
        return writable.fail("WordPress delivered the write but the receipt is uncertain", "destination_receipt_uncertain")
    end
    return response
end

local function write(request: any, mode: string): any
    local req = type(request) == "table" and request or {}
    local origin, failed = writable.origin(req)
    if not origin then return failed end
    if req.sink_op ~= "upsert" then return writable.fail("This WordPress sink creates immutable drafts") end
    local bound_connection = ctx.get("component_id")
    return create({config = req.config, origin = origin, operation = req.sink_op, input = req.input,
        identity_key = req.identity_key, idempotency_key = req.idempotency_key, dest_ref = req.dest_ref}, mode, bound_connection)
end

function M.draft(request: any): any return write(request, "draft") end
function M.content(request: any): any return write(request, "editor") end

function M.tool(args: any, mode: string): any
    local actor = receipts.actor()
    if not actor then return writable.fail("A live KickSide actor is required") end
    local id = ctx.get("connection_id")
    if id ~= nil and args.connection_id ~= nil and args.connection_id ~= id then
        return writable.fail("WordPress connection does not match its bound context")
    end
    return create({config = {connection_id = id or args.connection_id}, origin = "tool:" .. actor, operation = mode,
        input = args.payload, identity_key = args.proposal_id, idempotency_key = args.idempotency_key}, mode)
end

return M

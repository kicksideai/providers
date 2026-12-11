-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local types = require("types")
local account = require("account")
local approval = require("approval")
local api = require("api")
local canonical = require("canonical")
local ctx = require("ctx")
local data_error = require("data_error")
local json = require("json")
local output = require("output")
local manage = require("manage")
local version = require("version")
local fields = require("fields")
local receipts = require("receipts")
local routes = require("routes")
local transport = require("transport")
local writable = require("writable")

local M = {}
local DRAFT = {draft = true, pending = true, private = true}
local PUBLIC = {publish = true, future = true}
local MAX_KEY = 2048

local function key(value: unknown): boolean
    return type(value) == "string" and #value > 0 and #value <= MAX_KEY and not value:find("%c")
end

local function required(account_row: types.Account, capabilities: table?, body: table): error?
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

local function create(req: table, mode: string, bound_connection: string?)
    local input = req.input
    if type(input) ~= "table" then return writable.fail("WordPress content input is required") end
    if not key(req.identity_key) or not key(req.idempotency_key) then return writable.fail("WordPress delivery requires identity_key and idempotency_key") end
    local status = input.status or (mode == "publish" and "publish" or "draft")
    if (mode == "draft" and status ~= "draft") or (mode == "editor" and not DRAFT[status])
        or (mode == "publish" and not PUBLIC[status]) then
        return writable.fail("The WordPress tool grant does not permit that status")
    end
    local body, body_err = fields.compile(input, status)
    if not body then return writable.fail(body_err :: string) end
    local config = type(req.config) == "table" and req.config or {}
    if bound_connection ~= nil and config.connection_id ~= nil and config.connection_id ~= bound_connection then
        return writable.fail("WordPress connection does not match its binding context")
    end
    local conn, conn_err = transport.connect(bound_connection or config.connection_id, true)
    if not conn then return data_error.from_error(conn_err) end
    if req.dest_ref ~= nil and (type(req.dest_ref) ~= "table" or req.dest_ref.site ~= conn.site_url
        or req.dest_ref.component_id ~= conn.component_id or req.dest_ref.origin ~= req.origin) then
        return writable.fail("WordPress destination belongs to another origin, site or connection")
    end
    local encoded = canonical.encode({body, input.post_type or "post", req.identity_key, req.idempotency_key, req.origin})
    if not encoded or output.contains_secret(conn, encoded) or output.contains_secret(conn, input.title) or output.contains_secret(conn, input.content) then
        return writable.fail("Invalid WordPress delivery input")
    end
    local review_err = approval.check(conn, req.review_id, mode, {origin = req.origin, identity_key = req.identity_key,
        idempotency_key = req.idempotency_key, input = input})
    if review_err then return data_error.from_error(review_err) end
    local viewer, viewer_err = account.get(conn, req.deadline)
    if not viewer then return data_error.response(nil, viewer_err) end
    local kind = input.post_type or "post"
    if kind == "attachment" then return writable.fail("Media uses a separate WordPress operation") end
    local standard_capability = kind == "post" and "edit_posts" or kind == "page" and "edit_pages" or nil
    if standard_capability then
        local missing = account.require_capability(viewer, standard_capability)
        if missing then return data_error.from_error(missing) end
    end
    local path, type_info, route_err = routes.collection(conn, "/types", kind, true, req.deadline)
    if not path then return data_error.response(nil, route_err) end
    local denied = required(viewer, type_info.capabilities, body)
    if denied then return data_error.from_error(denied) end
    local reservation, err = receipts.reserve(conn, {origin = req.origin, operation = req.operation,
        identity_key = req.identity_key, idempotency_key = req.idempotency_key, stable = true},
        {kind, body, input.refreshes_post_id or false, mode})
    if not reservation then return data_error.response(nil, err) end
    if reservation.stored then
        local prior = json.decode(reservation.stored)
        if type(prior) ~= "table" then return writable.fail("Could not read WordPress delivery receipt", "effect_pending") end
        if prior.success then prior.result = "noop" end
        return prior
    end
    local result, send_err = api.request_json(conn, "POST", path,
        {_fields = manage.FIELDS, context = "edit"}, body, req.deadline)
    local preflight_code = send_err and send_err:details() and send_err:details().code
    if (result and result.status_code == 429) or preflight_code == "connection_capacity_wait"
        or preflight_code == "wordpress_deadline_elapsed" then
        if receipts.abandon(reservation.key) then return data_error.response(result, send_err) end
    end
    local row = result and result.success and result.data
    local post_id = type(row) == "table" and output.id(row.id)
    if not post_id or row.status ~= status then
        -- Only an explicitly rejected write can be marked final. Network and
        -- shape failures may have happened after WordPress committed the POST.
        if result and (result.status_code == 400 or result.status_code == 401 or result.status_code == 403 or result.status_code == 404) then
            local rejected = data_error.response(result)
            if receipts.settle(reservation.key, rejected) then return rejected end
        end
        return writable.fail("WordPress delivery is uncertain and will not be sent again", "effect_pending")
    end
    local published_link = api.link(conn, output.visible(conn, row.link, 2048))
    local ref = {
        site = conn.site_url, component_id = conn.component_id, origin = req.origin, post_type = kind,
        id = post_id, status = status, edit_link = conn.site_url .. "/wp-admin/post.php?post=" .. tostring(post_id) .. "&action=edit",
        url = status == "publish" and published_link or nil,
        refreshes_post_id = input.refreshes_post_id,
    }
    local response = {success = true, result = "created", dest_ref = ref, dest_version = version.of(row, manage.FIELDS)}
    if not receipts.settle(reservation.key, response, {target = path .. "/" .. tostring(post_id), after_status = status}) then
        return writable.fail("WordPress delivered the write but the receipt is uncertain", "effect_pending")
    end
    return response
end

local function write(request: table, mode: string)
    local req = type(request) == "table" and request or {}
    local origin, failed = writable.origin(req)
    if not origin then return failed end
    if req.sink_op ~= "upsert" then return writable.fail("This WordPress sink creates immutable drafts") end
    local config = type(req.config) == "table" and req.config or {}
    local bound_connection = ctx.get("component_id")
    return create({config = req.config, origin = origin, operation = req.sink_op, input = req.input,
        identity_key = req.identity_key, idempotency_key = req.idempotency_key, dest_ref = req.dest_ref, deadline = req.deadline, review_id = config.review_id}, mode, bound_connection)
end

function M.draft(request: table) return write(request, "draft") end
function M.content(request: table) return write(request, "editor") end

function M.tool(args: table, mode: string)
    local actor = receipts.actor()
    if not actor then return writable.fail("A live KickSide actor is required") end
    local id = ctx.get("connection_id")
    if id ~= nil and args.connection_id ~= nil and args.connection_id ~= id then
        return writable.fail("WordPress connection does not match its bound context")
    end
    return create({config = {connection_id = id or args.connection_id}, origin = "tool:" .. actor, operation = mode,
        input = args.payload, identity_key = args.proposal_id, idempotency_key = args.idempotency_key, review_id = args.review_id}, mode)
end

return M

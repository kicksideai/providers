-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local api = require("api")
local effect = require("effect")
local shapes = require("shapes")
local fields = require("fields")
local manage = require("manage")
local output = require("output")
local reader = require("reader")
local result = require("result")
local routes = require("routes")
local time = require("time")
local version = require("version")

local M = {}
local STATUSES = {draft = true, pending = true, private = true, publish = true, future = true}
local PUBLISHED = {publish = true, future = true}
local EDITOR_STATUS = {draft = true, pending = true, private = true}
local EDITOR = {update = true, restore_revision = true}

local function required(viewer, capabilities, key): error?
    local capability = capabilities and capabilities[key]
    if type(capability) ~= "string" then
        return errors.new({kind = errors.PERMISSION_DENIED, message = "WordPress did not expose the type's " .. key .. " capability"})
    end
    return account.require_capability(viewer, capability)
end

function M.authorize(viewer, capabilities, row, mode, status, body): error?
    if mode == "editor" and not EDITOR_STATUS[row.status] then
        return errors.new({kind = errors.PERMISSION_DENIED, message = "The Publisher grant is required to edit public or trashed WordPress content"})
    end
    local delete = mode == "delete" or mode == "trash"
    local capability = delete and "delete_posts" or "edit_posts"
    local denied = required(viewer, capabilities, capability)
    if denied then return denied end
    if row.author ~= viewer.id or body.sticky ~= nil or (body.author and body.author ~= viewer.id) then
        denied = required(viewer, capabilities, delete and "delete_others_posts" or "edit_others_posts")
        if denied then return denied end
    end
    if PUBLISHED[row.status] then
        denied = required(viewer, capabilities, delete and "delete_published_posts" or "edit_published_posts")
        if denied then return denied end
    elseif row.status == "private" and row.author ~= viewer.id then
        denied = required(viewer, capabilities, delete and "delete_private_posts" or "edit_private_posts")
        if denied then return denied end
    end
    if PUBLISHED[status] or status == "private" then return required(viewer, capabilities, "publish_posts") end
    return nil
end

local function revision(conn, args: shapes.ContentMutation, path, body)
    local rev = output.id(args.revision_id)
    if not rev then return nil, errors.new({kind = errors.INVALID, message = "An existing WordPress revision ID is required"}) end
    local response, err = api.request_json(conn, "GET", path .. "/revisions/" .. tostring(rev),
        {context = "edit", _fields = "parent,title,content,excerpt"}, nil, args.deadline)
    if not response then return nil, err end
    if not response.success then return nil, api.response_error(response) end
    local row = response.data
    if type(row) ~= "table" or row.parent ~= args.id then
        return nil, errors.new({kind = errors.INVALID, message = "The revision does not belong to this record"})
    end
    for _, key in ipairs({"title", "content", "excerpt"}) do
        local field = row[key]
        if type(field) == "table" and type(field.raw) == "string" then body[key] = field.raw end
    end
    if type(body.content) ~= "string" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "WordPress did not expose the revision's raw content"})
    end
    return body
end

local function change(args: shapes.ContentMutation, grant: string, delivery)
    local conn, viewer, err = effect.open(args)
    if not conn then return nil, err end
    local id, post_type, action = output.id(args.id), args.post_type or "post", args.action
    if not id or post_type == "attachment" then return result.domain_error("Choose a WordPress post, page or custom content record") end
    local permitted = (grant == "editor" and EDITOR[action])
        or (grant == "publisher" and (action == "status" or action == "trash" or action == "restore" or action == "update" or action == "restore_revision"))
        or (grant == "administrator" and action == "delete")
    if not permitted then return result.domain_error("The WordPress tool grant does not permit this action") end
    local collection, info, route_err = routes.collection(conn, "/types", post_type, true, args.deadline)
    if not collection then return nil, route_err end
    local path = collection .. "/" .. tostring(id)
    local status, method, mode, body, body_err = nil, "POST", grant, {}
    if action == "status" or action == "restore" then
        status = action == "restore" and (args.status or "draft") or args.status
        if not STATUSES[status] then return result.domain_error("Choose a supported WordPress status") end
        body, body_err = fields.compile({date_gmt = args.date_gmt}, status, true)
    elseif action == "update" then
        status = delivery and args.payload.status or nil
        if status and not EDITOR_STATUS[status] then return result.domain_error("Content upsert accepts draft, pending and private status") end
        body, body_err = fields.compile(args.payload, status, true)
    elseif action == "restore_revision" then
        local restored, revision_err = revision(conn, args, path, body)
        if not restored then return nil, revision_err end
    else
        method, mode = "DELETE", action
    end
    if not body then return result.domain_error(body_err) end
    if method == "POST" and next(body) == nil then return result.domain_error("Provide fields to update") end
    return effect.change(conn, args, {
        operation = "content_" .. action, path = path, method = method, body = method == "POST" and body or nil,
        delivery = delivery,
        query = action == "delete" and {force = true} or action == "trash" and {force = false} or {},
        check_fields = manage.FIELDS, fields = action ~= "delete" and manage.FIELDS or "deleted,previous",
        version = function(row) return version.of(row, manage.FIELDS) end,
        authorize = function(row)
            if action == "restore" and row.status ~= "trash" then
                return errors.new({kind = errors.CONFLICT, message = "The WordPress record is already out of Trash"})
            end
            local denied = M.authorize(viewer, info.capabilities, row, mode, status, body)
            if denied then return denied end
            if status == "publish" and type(row.date_gmt) == "string" then
                local scheduled = time.parse(time.RFC3339, row.date_gmt:gsub("Z$", "") .. "Z")
                local now = time.now():utc()
                if scheduled and scheduled:unix() > now:unix() then
                    body.date_gmt = now:format("2006-01-02T15:04:05")
                end
            end
            return nil
        end,
    }, function(row)
        if type(row) ~= "table" then return nil end
        if action == "delete" then
            if row.deleted == true then return {id = id, deleted = true} end
            return nil
        end
        if row.id ~= id or (status and row.status ~= status) or (action == "trash" and row.status ~= "trash") then
            return nil
        end
        local shaped = reader.shape(conn, row, manage.FIELDS)
        shaped.version = version.of(row, manage.FIELDS)
        return shaped
    end)
end

function M.edit(args) return change(args, "editor", nil) end
function M.upsert(args, delivery) return change(args, "editor", delivery) end
function M.publish(args) return change(args, "publisher", nil) end
function M.delete(args) return change(args, "administrator", nil) end

return M

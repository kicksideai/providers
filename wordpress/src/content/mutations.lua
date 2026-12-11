-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local delivery = require("delivery")
local effect = require("effect")
local fields = require("fields")
local manage = require("manage")
local output = require("output")
local reader = require("reader")
local routes = require("routes")
local shapes = require("shapes")
local time = require("time")
local types = require("types")
local version = require("version")

local M = {}
local STATUSES = {draft = true, pending = true, private = true, publish = true, future = true}
local EDIT = {update = true, restore_revision = true}
local LIFECYCLE = {update = true, restore_revision = true, status = true, trash = true, restore = true}

function M.nonpublic(row: shapes.RemoteRecord): error?
    if not delivery.NONPUBLIC[row.status] then
        return errors.new({kind = errors.PERMISSION_DENIED, message = "Only nonpublic WordPress content can be edited by this operation"})
    end
end

local function revision(conn: types.Conn, args: shapes.ContentMutation, path: string)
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
    local body = {}
    for _, key in ipairs({"title", "content", "excerpt"}) do
        local field = row[key]
        if type(field) == "table" and type(field.raw) == "string" then body[key] = field.raw end
    end
    if type(body.content) ~= "string" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "WordPress did not expose the revision's raw content"})
    end
    return body
end

local function change(conn: types.Conn, args: shapes.ContentMutation, nonpublic: boolean, status: string?)
    local id, action = output.id(args.id), args.action
    if not id then return nil, errors.new({kind = errors.INVALID, message = "Choose an existing WordPress record"}) end
    local collection, _, err = routes.writable(conn, "/types", args.post_type or "post", args.deadline)
    if not collection then return nil, err end
    local path, body, body_err = collection .. "/" .. tostring(id), nil, nil
    local deleting = action == "delete" or action == "trash"
    if action == "restore_revision" then
        body, body_err = revision(conn, args, path)
    elseif not deleting then
        local input = action == "update" and args.payload or {date_gmt = args.date_gmt}
        body, body_err = fields.compile(input, status, true)
    end
    if body_err then return nil, body_err end
    if not deleting and (not body or next(body) == nil) then
        return nil, errors.new({kind = errors.INVALID, message = "Provide fields to update"})
    end
    return effect.change(conn, args, {
        path = path, method = deleting and "DELETE" or "POST", body = body,
        query = deleting and {force = action == "delete"} or nil,
        check_fields = manage.FIELDS, fields = action == "delete" and "deleted" or manage.FIELDS,
        version = function(row) return version.of(row, manage.FIELDS) end,
        before_send = function(row)
            if nonpublic then return M.nonpublic(row) end
            if action == "restore" and row.status ~= "trash" then
                return errors.new({kind = errors.CONFLICT, message = "The WordPress record is already out of Trash"})
            end
            if status == "publish" and type(row.date_gmt) == "string" then
                local scheduled = time.parse(time.RFC3339, row.date_gmt:gsub("Z$", "") .. "Z")
                local now = time.now():utc()
                if scheduled and scheduled:unix() > now:unix() then
                    body.date_gmt = now:format("2006-01-02T15:04:05")
                end
            end
        end,
    }, function(row)
        if action == "delete" then return row.deleted == true and {id = id, deleted = true} or nil end
        if row.id ~= id or (status and row.status ~= status) or (action == "trash" and row.status ~= "trash") then
            return nil
        end
        return reader.shape(conn, row, manage.FIELDS)
    end)
end

local function run(args: shapes.ContentMutation, actions: {[string]: boolean}, nonpublic: boolean)
    if not actions[args.action] then
        return nil, errors.new({kind = errors.INVALID, message = "The requested WordPress content action is unavailable"})
    end
    local status = args.action == "restore" and (args.status or "draft") or args.status
    if (args.action == "status" or args.action == "restore") and not STATUSES[status] then
        return nil, errors.new({kind = errors.INVALID, message = "Choose a supported WordPress status"})
    end
    if args.action ~= "status" and args.action ~= "restore" then status = nil end
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    return change(conn, args, nonpublic, status)
end

function M.edit(args: shapes.ContentMutation) return run(args, EDIT, true) end
function M.publish(args: shapes.ContentMutation) return run(args, LIFECYCLE, false) end
function M.delete(args: shapes.ContentMutation)
    args.action = "delete"
    return run(args, {delete = true}, false)
end

function M.upsert(conn: types.Conn, args: shapes.ContentMutation)
    local status = args.payload and args.payload.status
    if status and not delivery.NONPUBLIC[status] then
        return nil, errors.new({kind = errors.INVALID, message = "Content upsert accepts draft, pending and private status"})
    end
    args.action = "update"
    return change(conn, args, true, status)
end

return M

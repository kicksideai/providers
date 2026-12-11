-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local output = require("output")
local reader = require("reader")
local result = require("result")

local effect = require("effect")

local api = require("api")
local uuid = require("uuid")
local M = {}

function M.read(args: any): any
    local conn, viewer, err = reader.open(args)
    if not conn then return result.domain_error(tostring(err)) end
    if args.action == "me" then return result.ok({success = true, data = viewer}) end
    local privileged = viewer.capabilities.list_users == true
    local fields = privileged and "id,name,slug,roles" or "id,name,slug"
    local context = privileged and "edit" or "view"
    if args.action == "list" then
        local query = reader.query(args)
        query.context = context
        return reader.get(conn, "/users", query, fields)
    end
    local id = output.id(args.id)
    if args.action == "get" and id then return reader.get(conn, "/users/" .. tostring(id), {context = context}, fields) end
    return result.domain_error("A WordPress user ID is required")
end

function M.create(args: any): any
    local conn, viewer, err = effect.open(args)
    if not conn then return result.domain_error(err) end
    local denied = effect.allowed(viewer, "create_users")
    if denied then return denied end
    local username, email = output.visible(conn, args.username, 60), output.visible(conn, args.email, 254)
    if not username:match("^[a-zA-Z0-9_.%-]+$") or not email:match("^[^%s@]+@[^%s@]+$") then
        return result.domain_error("A valid WordPress username and email are required")
    end
    if args.role ~= nil then
        denied = effect.allowed(viewer, "promote_users")
        if denied then return denied end
        if type(args.role) ~= "string" or not args.role:match("^[%w_%-]+$") then return result.domain_error("Invalid WordPress role") end
    end
    local body = {username = username, email = email, name = args.name, roles = {args.role or "subscriber"}}
    return effect.perform(conn, args, "create_user", username, body, function()
        local request = {username = body.username, email = body.email, name = body.name, roles = body.roles,
            password = uuid.v4() .. uuid.v4()}
        return api.request_json(conn, "POST", "/users", {_fields = "id,roles"}, request)
    end, function(row: any)
        if type(row) ~= "table" or not output.id(row.id) then return nil end
        return reader.shape(conn, row, "id,roles")
    end)
end

function M.delete(args: any): any
    local conn, viewer, err = effect.open(args)
    if not conn then return result.domain_error(err) end
    local denied = effect.allowed(viewer, "delete_users")
    if denied then return denied end
    local id, reassign = output.id(args.id), output.id(args.reassign_user_id)
    if not id or not reassign or id == reassign or id == viewer.id then
        return result.domain_error("Choose a different user to delete and a valid reassignment user")
    end
    local path = "/users/" .. tostring(id)
    return effect.perform(conn, args, "delete_user", path, {reassign}, function()
        return api.request_json(conn, "DELETE", path, {force = true, reassign = reassign, _fields = "deleted"})
    end, function(row: any)
        if type(row) ~= "table" or row.deleted ~= true then return nil end
        return {id = id, deleted = true, reassign_user_id = reassign}
    end)
end

return M

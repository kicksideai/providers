-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local output = require("output")
local version = require("version")
local account = require("account")
local reader = require("reader")
local result = require("result")

local effect = require("effect")
local shapes = require("shapes")

local M = {}
local FIELDS = "id,post,parent,author,author_name,date_gmt,content,link,status,type"
local STATUSES = {approve = true, hold = true, spam = true, trash = true, all = true}

function M.read(args: any): any
    local conn, viewer, err = reader.open(args)
    if not conn then return nil, err end
    if args.action == "list" then
        local query = reader.query(args)
        if args.post_id ~= nil then
            local post = output.id(args.post_id)
            if not post then return result.domain_error("Invalid WordPress post ID") end
            query.post = post
        end
        if args.status and not STATUSES[args.status] then return result.domain_error("Invalid WordPress comment status") end
        query.status = args.status or "approve"
        if query.status ~= "approve" then
            if not viewer.capabilities.moderate_comments then
                return result.domain_error("The connected WordPress account lacks moderate_comments")
            end
            query.context = "edit"
        end
        return reader.get(conn, "/comments", query, FIELDS)
    end
    local id = output.id(args.id)
    if args.action == "get" and id then
        return reader.get(conn, "/comments/" .. tostring(id), {context = viewer.capabilities.moderate_comments and "edit" or "view"}, FIELDS)
    end
    return result.domain_error("A WordPress comment ID is required")
end

function M.reply(args: any): any
    local conn, viewer, err = effect.open(args)
    if not conn then return result.domain_error(err) end
    local denied = effect.allowed(viewer, "moderate_comments")
    if denied then return denied end
    local post_id, parent = output.id(args.post_id), output.id(args.comment_id)
    local content = output.visible(conn, args.content, 16384)
    if not post_id or not parent or content == "" then return result.domain_error("Post ID, parent comment ID and reply text are required") end
    local escaped = content:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
    return effect.post(conn, args, "reply_comment", "/comments", {post = post_id, parent = parent, content = escaped},
        "id,parent,post,status,link", function(row: any)
            if type(row) ~= "table" or not output.id(row.id) then return nil end
            return reader.shape(conn, row, "id,parent,post,status,link")
        end)
end

local MODERATION = {approve = "approve", unapprove = "hold", spam = "spam", trash = "trash"}

local function moderate(args: shapes.CommentMutation, delete: boolean)
    local conn, viewer, err = effect.open(args)
    if not conn then return nil, err end
    local denied = account.require_capability(viewer, "moderate_comments")
    if denied then return nil, denied end
    local id = output.id(args.id)
    local status = MODERATION[args.action]
    if not id or (not delete and not status) then return result.domain_error("Choose a WordPress comment and moderation action") end
    return effect.change(conn, args, {operation = "comment_" .. args.action, path = "/comments/" .. tostring(id),
        check_fields = FIELDS, fields = delete and "deleted" or FIELDS,
        method = delete and "DELETE" or "POST", query = delete and {force = true} or {},
        body = status and {status = status} or nil, version = function(row) return version.of(row, FIELDS) end,
    }, function(row)
        if type(row) ~= "table" then return nil end
        if delete then return row.deleted == true and {id = id, deleted = true} or nil end
        if row.id == id then return reader.shape(conn, row, FIELDS) end
        return nil
    end)
end

function M.moderate(args) return moderate(args, false) end
function M.delete(args)
    args.action = "delete"
    return moderate(args, true)
end

return M

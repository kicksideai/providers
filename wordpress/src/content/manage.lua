-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local output = require("output")
local reader = require("reader")
local result = require("result")
local routes = require("routes")
local text = require("text")

local M = {}
local FIELDS = "id,type,status,slug,author,link,date_gmt,modified_gmt,title,content,excerpt,featured_media,template,parent,sticky,categories,tags"
local REVISION_FIELDS = "id,parent,author,date_gmt,modified_gmt,title,content,excerpt"
local STATUSES = {publish = true, draft = true, pending = true, future = true, private = true, trash = true, any = true}

local function shape(conn: any, row: any, fields: string): any
    local item = reader.shape(conn, row, fields)
    local content = type(row.content) == "table" and row.content
    if content then
        item.password_protected = content.protected == true
        item.text = output.visible(conn, text.to_text(output.visible(conn, content.rendered, 131072)), 131072)
    end
    return item
end

function M.read(args: any): any
    local conn, _, err = reader.open(args)
    if not conn then return result.domain_error(tostring(err)) end
    local post_type = args.post_type or "post"
    if post_type == "attachment" then return result.domain_error("Use WordPress Media for attachments") end
    local path, detail = routes.collection(conn, "/types", post_type)
    if not path then return result.domain_error(detail) end
    local view = args.edit_context == true and "edit" or "view"
    if args.action == "list" then
        local query = reader.query(args)
        if args.status and not STATUSES[args.status] then return result.domain_error("Invalid WordPress post status") end
        query.context, query.status, query.slug = view, args.status or "publish", args.slug
        return reader.get(conn, path, query, FIELDS, shape)
    end
    local id = output.id(args.id)
    if not id then return result.domain_error("A WordPress content ID is required") end
    local item_path = path .. "/" .. tostring(id)
    if args.action == "get" then return reader.get(conn, item_path, {context = view}, FIELDS, shape) end
    if args.action == "revisions" then
        local query = reader.query(args)
        query.context = "edit"
        return reader.get(conn, item_path .. "/revisions", query, REVISION_FIELDS, shape)
    end
    return result.domain_error("Unknown WordPress content read")
end

return M

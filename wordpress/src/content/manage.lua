-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local shapes = require("shapes")
local types = require("types")
local output = require("output")
local reader = require("reader")
local result = require("result")
local routes = require("routes")
local text = require("text")

local M = {}
local FIELDS = "id,type,status,slug,author,link,date_gmt,modified_gmt,title,content,excerpt,featured_media,template,parent,sticky,categories,tags"
M.FIELDS = FIELDS
local REVISION_FIELDS = "id,parent,author,date_gmt,modified_gmt,title,content,excerpt"
local STATUSES = {publish = true, draft = true, pending = true, future = true, private = true, trash = true, any = true}

local function shape(conn: types.Conn, row: table, fields: string)
    local item = reader.shape(conn, row, fields)
    local content = type(row.content) == "table" and row.content
    if content then
        item.password_protected = content.protected == true
        item.text = output.visible(conn, text.to_text(output.visible(conn, content.rendered, 131072)), 131072)
    end
    return item
end

function M.fields_for(conn: types.Conn, kind: string, taxonomy: string?, deadline: string?): (string?, string?, error?)
    if not taxonomy then return FIELDS end
    local path, term, err = routes.writable(conn, "/taxonomies", taxonomy, deadline)
    if not path then return nil, nil, err end
    local applies = false
    for _, object_type in ipairs(term.types or {}) do
        if object_type == kind then applies = true end
    end
    if not applies then
        return nil, nil, errors.new({kind = errors.INVALID, message = "This taxonomy is unavailable for this WordPress content type"})
    end
    local field = term.rest_base
    if (field == "categories" and taxonomy == "category") or (field == "tags" and taxonomy == "post_tag") then
        return FIELDS, field
    end
    local occupied = "," .. FIELDS .. ",meta,password,comment_status,ping_status,format,date,modified,permalink_template,generated_slug,"
    if occupied:find("," .. field:lower() .. ",", 1, true) then
        return nil, nil, errors.new({kind = errors.INVALID, message = "The taxonomy REST field overlaps a WordPress content field"})
    end
    return FIELDS .. "," .. field, field
end

function M.read(args: shapes.ReadRequest)
    local conn, _, err = reader.open(args)
    if not conn then return nil, err end
    local post_type = args.post_type or "post"
    if post_type == "attachment" then return result.domain_error("Use WordPress Media for attachments") end
    local path, _, route_err = routes.collection(conn, "/types", post_type, false, args.deadline)
    if not path then return nil, route_err end
    local fields, _, field_err = M.fields_for(conn, post_type, args.taxonomy, args.deadline)
    if not fields then return nil, field_err end
    local view = args.edit_context == true and "edit" or "view"
    if args.action == "list" then
        local query = reader.query(args)
        if args.status and not STATUSES[args.status] then return result.domain_error("Invalid WordPress post status") end
        query.context, query.status, query.slug = view, args.status or "publish", args.slug
        return reader.get(conn, path, query, fields, shape, args.deadline)
    end
    local id = output.id(args.id)
    if not id then return result.domain_error("A WordPress content ID is required") end
    local item_path = path .. "/" .. tostring(id)
    if args.action == "get" then return reader.get(conn, item_path, {context = view}, fields, shape, args.deadline) end
    if args.action == "revisions" then
        local query = reader.query(args)
        query.context = "edit"
        return reader.get(conn, item_path .. "/revisions", query, REVISION_FIELDS, shape, args.deadline)
    end
    return result.domain_error("Unknown WordPress content read")
end

return M

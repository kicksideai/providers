-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local effect = require("effect")
local fields = require("fields")
local manage = require("manage")
local output = require("output")
local routes = require("routes")
local shapes = require("shapes")
local types = require("types")
local version = require("version")

local M = {}
M.NONPUBLIC = {draft = true, pending = true, private = true}
local PUBLIC = {publish = true, future = true}

function M.create(conn: types.Conn, input: shapes.ContentInput?, status: string, deadline: string?): (shapes.MutationResult?, error?)
    local body, err = fields.compile(input, status)
    if not body then return nil, err end
    local kind = (input and input.post_type) or "post"
    local path, _, route_err = routes.writable(conn, "/types", kind, deadline)
    if not path then return nil, route_err end
    local response, send_err = api.request_json(conn, "POST", path, {_fields = manage.FIELDS, context = "edit"}, body, deadline)
    return effect.result(response, send_err, function(row)
        local id = output.id(row.id)
        if not id or row.status ~= status then return nil end
        return {
            id = id, post_type = kind, status = status, version = version.of(row, manage.FIELDS),
            edit_link = conn.site_url .. "/wp-admin/post.php?post=" .. tostring(id) .. "&action=edit",
            url = status == "publish" and api.link(conn, output.visible(conn, row.link, 2048)) or nil,
            refreshes_post_id = input.refreshes_post_id,
        }
    end)
end

local function run(args: shapes.ContentMutation, action: string, default: string, statuses: {[string]: boolean})
    local status = args.payload and args.payload.status or default
    if args.action ~= action or not statuses[status] then
        return nil, errors.new({kind = errors.INVALID, message = "The requested WordPress creation action or status is unavailable"})
    end
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    return M.create(conn, args.payload, status, args.deadline)
end

function M.draft(args: shapes.ContentMutation) return run(args, "create_draft", "draft", M.NONPUBLIC) end
function M.publish(args: shapes.ContentMutation) return run(args, "publish", "publish", PUBLIC) end

return M

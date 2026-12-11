-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local content = require("content")
local content_fields = require("content_fields")
local effect = require("effect")
local manage = require("manage")
local output = require("output")
local reader = require("reader")
local routes = require("routes")
local shapes = require("shapes")
local types = require("types")
local version = require("version")

local M = {}

function M.change(conn: types.Conn, args: shapes.TermMutation)
    local id, kind = output.id(args.id), args.post_type or "post"
    if not id or not args.taxonomy or not content_fields.term_ids(args.terms) then
        return nil, errors.new({kind = errors.INVALID, message = "Choose a WordPress content ID, taxonomy and list of term IDs"})
    end
    local collection, _, route_err = routes.writable(conn, "/types", kind, args.deadline)
    if not collection then return nil, route_err end
    local fields, field, field_err = manage.fields_for(conn, kind, args.taxonomy, args.deadline)
    if not fields then return nil, field_err end
    return effect.change(conn, args, {path = collection .. "/" .. tostring(id),
        fields = fields, method = "POST", body = {[field] = args.terms},
        version = function(row) return version.of(row, fields) end,
        before_send = content.nonpublic,
    }, function(row)
        if row.id == id then return reader.shape(conn, row, fields) end
        return nil
    end)
end

function M.assign(args: shapes.TermMutation)
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    return M.change(conn, args)
end

return M

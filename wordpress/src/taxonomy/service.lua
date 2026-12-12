-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local output = require("output")
local version = require("version")
local reader = require("reader")
local result = require("result")
local routes = require("routes")

local effect = require("effect")
local shapes = require("shapes")

local M = {}
local FIELDS = "id,name,slug,description,count,parent,link,taxonomy"

function M.read(args: shapes.ReadRequest)
    local conn, _, err = reader.open(args)
    if not conn then return nil, err end
    local path, detail, route_err = routes.collection(conn, "/taxonomies", args.taxonomy or "category", false, args.deadline)
    if not path then return nil, route_err end
    if args.action == "list" then return reader.get(conn, path, reader.query(args), FIELDS, nil, args.deadline) end
    local id = output.id(args.id)
    if args.action == "get" and id then return reader.get(conn, path .. "/" .. tostring(id), {}, FIELDS, nil, args.deadline) end
    return result.domain_error("A WordPress term ID is required")
end

function M.create(args: shapes.TermMutation)
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    local taxonomy = args.taxonomy or "category"
    local path, _, route_err = routes.writable(conn, "/taxonomies", taxonomy, args.deadline)
    if not path then return nil, route_err end
    local name = output.visible(conn, args.name, 200)
    if name == "" then return result.domain_error("A WordPress term name is required") end
    local body = {name = name, slug = args.slug, parent = args.parent, description = args.description}
    return effect.post(conn, args, path, body, "id,taxonomy", function(row: table)
        if type(row) ~= "table" or not output.id(row.id) then return nil end
        return {id = row.id, taxonomy = taxonomy}
    end)
end

local function change(args: shapes.TermMutation, delete: boolean)
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    local id, taxonomy = output.id(args.id), args.taxonomy or "category"
    if not id then return result.domain_error("A WordPress term ID is required") end
    local path, _, route_err = routes.writable(conn, "/taxonomies", taxonomy, args.deadline)
    if not path then return nil, route_err end
    local body = {name = args.name, description = args.description, slug = args.slug, parent = args.parent}
    if not delete and next(body) == nil then return result.domain_error("Provide fields to update") end
    return effect.change(conn, args, {path = path .. "/" .. tostring(id),
        check_fields = FIELDS, fields = delete and "deleted" or FIELDS,
        method = delete and "DELETE" or "POST", query = delete and {force = true} or {},
        body = not delete and body or nil, version = function(row) return version.of(row, FIELDS) end,
    }, function(row)
        if type(row) ~= "table" then return nil end
        if delete then return row.deleted == true and {id = id, deleted = true} or nil end
        if row.id == id then return reader.shape(conn, row, FIELDS) end
        return nil
    end)
end

function M.update(args) return change(args, false) end
function M.delete(args) return change(args, true) end

return M

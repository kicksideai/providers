-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local output = require("output")
local version = require("version")
local account = require("account")
local reader = require("reader")
local result = require("result")
local routes = require("routes")

local effect = require("effect")
local shapes = require("shapes")

local M = {}
local FIELDS = "id,name,slug,description,count,parent,link,taxonomy"

function M.read(args: any): any
    local conn, _, err = reader.open(args)
    if not conn then return nil, err end
    local path, detail, route_err = routes.collection(conn, "/taxonomies", args.taxonomy or "category")
    if not path then return nil, route_err end
    if args.action == "list" then return reader.get(conn, path, reader.query(args), FIELDS) end
    local id = output.id(args.id)
    if args.action == "get" and id then return reader.get(conn, path .. "/" .. tostring(id), {}, FIELDS) end
    return result.domain_error("A WordPress term ID is required")
end

function M.create(args: any): any
    local conn, viewer, err = effect.open(args)
    if not conn then return result.domain_error(err) end
    local taxonomy = args.taxonomy or "category"
    if taxonomy == "category" or taxonomy == "post_tag" then
        local denied = effect.allowed(viewer, "manage_categories")
        if denied then return denied end
    end
    local path, detail, route_err = routes.collection(conn, "/taxonomies", taxonomy, true)
    if not path then return nil, route_err end
    local capability = type(detail.capabilities) == "table" and detail.capabilities.edit_terms
    if type(capability) ~= "string" then return result.domain_error("WordPress did not expose the taxonomy's edit_terms capability") end
    local denied = effect.allowed(viewer, capability)
    if denied then return denied end
    local name = output.visible(conn, args.name, 200)
    if name == "" then return result.domain_error("A WordPress term name is required") end
    local body = {name = name, slug = args.slug, parent = args.parent, description = args.description}
    return effect.post(conn, args, "create_term", path, body, "id,taxonomy", function(row: any)
        if type(row) ~= "table" or not output.id(row.id) then return nil end
        return {id = row.id, taxonomy = taxonomy}
    end)
end

local function change(args: shapes.TermMutation, delete: boolean)
    local conn, viewer, err = effect.open(args)
    if not conn then return nil, err end
    local id, taxonomy = output.id(args.id), args.taxonomy or "category"
    if not id then return result.domain_error("A WordPress term ID is required") end
    local path, detail, route_err = routes.collection(conn, "/taxonomies", taxonomy, true, args.deadline)
    if not path then return nil, route_err end
    local caps = detail.capabilities or {}
    local capability = delete and caps.delete_terms or caps.edit_terms
    if type(capability) ~= "string" then return result.domain_error("WordPress did not expose a term capability") end
    local denied = account.require_capability(viewer, capability)
    if denied then return nil, denied end
    local body = {name = args.name, description = args.description, slug = args.slug, parent = args.parent}
    if not delete and next(body) == nil then return result.domain_error("Provide fields to update") end
    return effect.change(conn, args, {operation = delete and "delete_term" or "update_term", path = path .. "/" .. tostring(id),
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

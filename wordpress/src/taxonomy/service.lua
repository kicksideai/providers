-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local output = require("output")
local reader = require("reader")
local result = require("result")
local routes = require("routes")

local effect = require("effect")

local M = {}
local FIELDS = "id,name,slug,description,count,parent,link,taxonomy"

function M.read(args: any): any
    local conn, _, err = reader.open(args)
    if not conn then return result.domain_error(tostring(err)) end
    local path, detail = routes.collection(conn, "/taxonomies", args.taxonomy or "category")
    if not path then return result.domain_error(detail) end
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
    local path, detail = routes.collection(conn, "/taxonomies", taxonomy, true)
    if not path then return result.domain_error(detail) end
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

return M

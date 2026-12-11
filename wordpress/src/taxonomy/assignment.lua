-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local content = require("content")
local content_fields = require("content_fields")
local effect = require("effect")
local shapes = require("shapes")
local manage = require("manage")
local output = require("output")
local reader = require("reader")
local result = require("result")
local routes = require("routes")
local version = require("version")

local M = {}

local function assign(args: shapes.TermMutation, delivery)
    local conn, viewer, err = effect.open(args)
    if not conn then return nil, err end
    local id, kind, taxonomy = output.id(args.id), args.post_type or "post", args.taxonomy
    if not id or kind == "attachment" or not content_fields.term_ids(args.terms) then
        return result.domain_error("Choose a WordPress content ID and a list of term IDs")
    end
    local term_path, term, term_err = routes.collection(conn, "/taxonomies", taxonomy, true, args.deadline)
    if not term_path then return nil, term_err end
    local applies = false
    for _, object_type in ipairs(term.types or {}) do
        if object_type == kind then applies = true end
    end
    if not applies then return result.domain_error("This taxonomy is unavailable for the WordPress content type") end
    local field = term.rest_base
    if (field == "categories" and taxonomy ~= "category") or (field == "tags" and taxonomy ~= "post_tag") then
        return result.domain_error("The taxonomy REST field overlaps a WordPress content field")
    end
    if field ~= "categories" and field ~= "tags"
        and ("," .. manage.FIELDS .. ",meta,password,comment_status,ping_status,format,"):find("," .. field .. ",", 1, true) then
        return result.domain_error("The taxonomy REST field overlaps a WordPress content field")
    end
    local capability = term.capabilities and term.capabilities.assign_terms
    if not capability then return result.domain_error("WordPress did not expose the taxonomy's assign_terms capability") end
    local denied = account.require_capability(viewer, capability)
    if denied then return nil, denied end
    local collection, info, route_err = routes.collection(conn, "/types", kind, true, args.deadline)
    if not collection then return nil, route_err end
    local path = collection .. "/" .. tostring(id)
    return effect.change(conn, args, {operation = "assign_terms", path = path, check_fields = manage.FIELDS,
        fields = manage.FIELDS, method = "POST", body = {[field] = args.terms}, delivery = delivery,
        version = function(row) return version.of(row, manage.FIELDS) end,
        authorize = function(row) return content.authorize(viewer, info.capabilities, row, "editor", nil, {}) end,
    }, function(row)
        if type(row) == "table" and row.id == id then return reader.shape(conn, row, manage.FIELDS) end
        return nil
    end)
end

function M.assign(args) return assign(args, nil) end
function M.deliver(args, delivery) return assign(args, delivery) end

return M

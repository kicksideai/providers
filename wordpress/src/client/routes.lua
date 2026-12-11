-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local output = require("output")
local types = require("types")

local M = {}

function M.slug(value: unknown): string?
    if type(value) == "string" and #value <= 100 and value:match("^[a-zA-Z0-9_%-]+$") then return value end
    return nil
end

function M.collection(conn: types.Conn, group: string, value: unknown, edit: boolean?, deadline: string?): (string?, types.Collection?, error?)
    local slug = M.slug(value)
    if not slug or output.contains_secret(conn, slug) then
        return nil, nil, errors.new({kind = errors.INVALID, message = "A valid WordPress type or taxonomy slug is required"})
    end
    local result, err = api.request_json(conn, "GET", group .. "/" .. slug, {
        context = edit and "edit" or "view", _fields = "slug,rest_base,rest_namespace,types",
    }, nil, deadline)
    if not result then return nil, nil, err end
    if not result.success then return nil, nil, api.response_error(result) end
    local data = result.data
    local base = type(data) == "table" and M.slug(data.rest_base)
    if not base or output.contains_secret(conn, base) or data.slug ~= slug or (data.rest_namespace ~= nil and data.rest_namespace ~= "wp/v2") then
        return nil, nil, errors.new({kind = errors.INVALID, message = "The WordPress collection does not use a supported wp/v2 REST route"})
    end
    return "/" .. base, {slug = slug, rest_base = base, rest_namespace = data.rest_namespace, types = data.types}
end

-- Generic writers own content and terms. Site management owns navigation and
-- other site resources, including aliases advertised by the remote catalog.
local RESERVED = {
    attachment = true, nav_menu = true, nav_menu_item = true, wp_navigation = true,
    wp_template = true, wp_template_part = true, wp_global_styles = true, wp_block = true,
    wp_font_family = true, wp_font_face = true, wp_pattern_category = true,
    media = true, menus = true, ["menu-items"] = true, ["menu-locations"] = true, navigation = true,
    templates = true, ["template-parts"] = true, ["global-styles"] = true, blocks = true,
    ["font-families"] = true, ["font-faces"] = true, ["pattern-categories"] = true,
    users = true, settings = true, plugins = true, themes = true, comments = true,
    types = true, taxonomies = true, statuses = true, search = true, block_directory = true,
}

function M.writable(conn: types.Conn, group: string, value: unknown, deadline: string?): (string?, types.Collection?, error?)
    local slug = M.slug(value)
    if slug and RESERVED[slug:lower()] then
        return nil, nil, errors.new({kind = errors.PERMISSION_DENIED, message = "This WordPress collection uses a dedicated tool"})
    end
    local path, collection, err = M.collection(conn, group, value, false, deadline)
    if not path or not collection then return nil, nil, err end
    local base = collection.rest_base:lower()
    local incompatible = group == "/taxonomies" and (base == "posts" or base == "pages")
        or group == "/types" and (base == "categories" or base == "tags")
    if RESERVED[base] or incompatible then
        return nil, nil, errors.new({kind = errors.PERMISSION_DENIED, message = "This WordPress collection uses a dedicated tool"})
    end
    return path, collection
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local reader = require("reader")
local result = require("result")
local output = require("output")

local effect = require("effect")

local M = {}
local READS = {
    settings = {path = "/settings", capability = "manage_options", fields = "title,description,timezone,date_format,time_format,start_of_week,language,posts_per_page,show_on_front,page_on_front,page_for_posts,default_category,default_post_format,default_ping_status,default_comment_status"},
    types = {path = "/types", map = true, fields = "slug,name,description,rest_base,rest_namespace,hierarchical,taxonomies"},
    statuses = {path = "/statuses", map = true, fields = "slug,name,public,protected,private,queryable"},
    taxonomies = {path = "/taxonomies", map = true, fields = "slug,name,description,rest_base,rest_namespace,hierarchical,types"},
    menus = {path = "/menus", paged = true, fields = "id,name,slug,description,count,parent,locations"},
    menu_items = {path = "/menu-items", paged = true, fields = "id,title,status,type,parent,menu_order,url,menus"},
    menu_locations = {path = "/menu-locations", map = true, capability = "edit_theme_options", fields = "name,description,menu"},
    navigation = {path = "/navigation", paged = true, fields = "id,title,content,modified_gmt,status"},
    plugins = {path = "/plugins", list = true, capability = "activate_plugins", fields = "plugin,status,name,version,description,requires_wp,requires_php"},
    themes = {path = "/themes", list = true, fields = "stylesheet,template,name,status,version,description,requires_wp,requires_php"},
    search = {path = "/search", paged = true, fields = "id,title,url,type,subtype"},
}

local function map(conn: any, data: any, fields: string): any
    local rows = {}
    for name, row in pairs(data) do
        if type(row) == "table" then
            local item = reader.shape(conn, row, fields)
            if type(name) == "string" then item.key = output.visible(conn, name, 100) end
            rows[#rows + 1] = item
        end
    end
    return rows
end

function M.read(args: any): any
    local conn, viewer, err = reader.open(args)
    if not conn then return result.domain_error(tostring(err)) end
    if args.action == "info" then return result.ok({success = true, data = {site_url = conn.site_url, account = viewer}}) end
    if args.action == "health" then
        if not viewer.capabilities.view_site_health_checks and not viewer.capabilities.manage_options then
            return result.domain_error("The connected WordPress account lacks view_site_health_checks")
        end
        local health, health_err = api.site_health(conn)
        if not health or not health.success then return result.domain_error(health and health.error or tostring(health_err)) end
        return result.ok({success = true, data = reader.shape(conn, health.data, "label,status,test")})
    end
    local spec = READS[args.action]
    if not spec then return result.domain_error("Unknown WordPress site read") end
    if spec.capability and not viewer.capabilities[spec.capability] then
        return result.domain_error("The connected WordPress account lacks " .. spec.capability)
    end
    local query = spec.paged and reader.query(args) or {}
    if args.action == "themes" and not viewer.capabilities.switch_themes then query.status = "active" end
    if args.action == "settings" then
        local function settings(c: any, row: any, fields: string): any
            local shaped = reader.shape(c, row, fields)
            shaped.routing_fields = {"show_on_front", "page_on_front", "page_for_posts"}
            return shaped
        end
        return reader.get(conn, spec.path, query, spec.fields, settings)
    end
    return reader.get(conn, spec.path, query, spec.fields, (spec.map or spec.list) and map or nil)
end

function M.plugin(args: any): any
    local conn, viewer, err = effect.open(args)
    if not conn then return result.domain_error(err) end
    local install = args.action == "install"
    local denied = effect.allowed(viewer, install and "install_plugins" or "activate_plugins")
    if denied then return denied end
    local action, plugin = args.action, args.plugin
    if type(plugin) ~= "string" or #plugin > 200 or output.contains_secret(conn, plugin) then return result.domain_error("Invalid WordPress plugin") end
    local path, body
    if install then
        if not plugin:match("^[a-z0-9][a-z0-9_%-]*$") then return result.domain_error("Provide a WordPress.org plugin slug") end
        path, body = "/plugins", {slug = plugin, status = "inactive"}
    elseif action == "activate" or action == "deactivate" then
        if not (plugin:match("^[%w_%-]+/[%w_%-]+$") or plugin:match("^[%w_%-]+$")) then
            return result.domain_error("Provide the plugin identifier from the WordPress plugin list")
        end
        path, body = "/plugins/" .. plugin, {status = action == "activate" and "active" or "inactive"}
    else
        return result.domain_error("Stock WordPress REST does not expose plugin version updates")
    end
    return effect.post(conn, args, "plugin_" .. action, path, body, "plugin,status,version", function(row: any)
        if type(row) ~= "table" or type(row.plugin) ~= "string" then return nil end
        return reader.shape(conn, row, "plugin,status,version")
    end)
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local types = require("types")
local api = require("api")
local version = require("version")
local reader = require("reader")
local result = require("result")
local output = require("output")

local effect = require("effect")
local shapes = require("shapes")

local M = {}
local READS = {
    settings = {path = "/settings", fields = "title,description,timezone,date_format,time_format,start_of_week,language,posts_per_page,show_on_front,page_on_front,page_for_posts,default_category,default_post_format,default_ping_status,default_comment_status"},
    types = {path = "/types", map = true, fields = "slug,name,description,rest_base,rest_namespace,hierarchical,taxonomies"},
    statuses = {path = "/statuses", map = true, fields = "slug,name,public,protected,private,queryable"},
    taxonomies = {path = "/taxonomies", map = true, fields = "slug,name,description,rest_base,rest_namespace,hierarchical,types"},
    menus = {path = "/menus", paged = true, fields = "id,name,slug,description,count,parent,locations,auto_add"},
    menu_items = {path = "/menu-items", paged = true, fields = "id,title,description,status,type,object,object_id,parent,menu_order,url,menus"},
    menu_locations = {path = "/menu-locations", map = true, fields = "name,description,menu"},
    navigation = {path = "/navigation", paged = true, fields = "id,title,content,modified_gmt,status"},
    plugins = {path = "/plugins", list = true, fields = "plugin,status,name,version,description,requires_wp,requires_php"},
    themes = {path = "/themes", list = true, fields = "stylesheet,template,name,status,version,description,requires_wp,requires_php"},
    search = {path = "/search", paged = true, fields = "id,title,url,type,subtype"},
}

local function plugin_row(conn, row, fields)
    local shaped = reader.shape(conn, row, fields)
    shaped.installed_version = output.visible(conn, row.version, 100)
    return shaped
end

local function map(conn: types.Conn, data: table, fields: string, project: ((types.Conn, table, string) -> table?)?)
    local rows = {}
    for name, row in pairs(data) do
        if type(row) == "table" then
            local item = (project or reader.shape)(conn, row, fields)
            if type(name) == "string" then item.key = output.visible(conn, name, 100) end
            rows[#rows + 1] = item
        end
    end
    return rows
end

local function read(args: shapes.ReadRequest)
    local conn, viewer, err = reader.open(args)
    if not conn then return nil, err end
    if args.action == "info" then return result.ok({success = true, data = {site_url = conn.site_url, account = viewer}}) end
    if args.action == "health" then
        local health, health_err = api.site_health(conn, args.deadline)
        if not health then return nil, health_err end
        if not health.success then return nil, api.response_error(health) end
        return result.ok({success = true, data = reader.shape(conn, health.data, "label,status,test")})
    end
    local spec = READS[args.action]
    if not spec then return result.domain_error("Unknown WordPress site read") end
    local query = spec.paged and reader.query(args) or {}
    if spec.map then
        local response, read_err = api.request_json(conn, "GET", spec.path, query, nil, args.deadline)
        if not response then return nil, read_err end
        if not response.success then return nil, api.response_error(response) end
        if type(response.data) ~= "table" then return result.domain_error("Invalid WordPress site catalog") end
        return result.ok({success = true, data = map(conn, response.data, spec.fields)})
    end
    if spec.paged and output.id(args.id) then
        return reader.get(conn, spec.path .. "/" .. tostring(args.id), {context = args.edit_context and "edit" or "view"}, spec.fields, nil, args.deadline)
    end
    if spec.paged and args.edit_context then query.context = "edit" end
    if args.action == "themes" and not viewer.capabilities.switch_themes then query.status = "active" end
    if args.action == "settings" then
        local function settings(c: types.Conn, row: table, fields: string)
            local shaped = reader.shape(c, row, fields)
            shaped.routing_fields = {"show_on_front", "page_on_front", "page_for_posts"}
            return shaped
        end
        return reader.get(conn, spec.path, query, spec.fields, settings, args.deadline)
    end
    if args.action == "plugins" then
        return reader.get(conn, spec.path, query, spec.fields, function(c, rows, fields)
            return map(c, rows, fields, plugin_row)
        end, args.deadline)
    end
    return reader.get(conn, spec.path, query, spec.fields, spec.list and map or nil, args.deadline)
end

local ADMIN_READ = {settings = true, plugins = true, health = true}

function M.read(args: shapes.ReadRequest)
    if ADMIN_READ[args.action] then return result.domain_error("Use the WordPress administration reader") end
    return read(args)
end

function M.admin_read(args: shapes.ReadRequest)
    if not ADMIN_READ[args.action] then return result.domain_error("Choose settings, plugins or health") end
    return read(args)
end

function M.plugin(args: shapes.SiteMutation)
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    local install = args.action == "install"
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
    local spec = READS.plugins
    local function project(row)
        if type(row) ~= "table" or type(row.plugin) ~= "string" then return nil end
        return plugin_row(conn, row, spec.fields)
    end
    if install then return effect.post(conn, args, path, body, spec.fields, project) end
    return effect.change(conn, args, {path = path,
        check_fields = spec.fields, fields = spec.fields, method = "POST", body = body,
        version = function(row) return version.of(row, spec.fields) end,
    }, project)
end

function M.settings(args: shapes.SiteMutation)
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    local spec = READS.settings
    if type(args.settings) ~= "table" then return result.domain_error("WordPress settings are required") end
    local body = {}
    for field in spec.fields:gmatch("[^,]+") do
        body[field] = args.settings[field]
    end
    if next(body) == nil then return result.domain_error("Provide WordPress settings to update") end
    return effect.change(conn, args, {path = spec.path, check_fields = spec.fields,
        fields = spec.fields, method = "POST", body = body, version = function(row) return version.of(row, spec.fields) end,
    }, function(row)
        if type(row) ~= "table" then return nil end
        return reader.shape(conn, row, spec.fields)
    end)
end

local NAVIGATION_FIELDS = {
    menus = {"name", "description", "slug", "locations", "auto_add"},
    menu_items = {"title", "description", "status", "type", "object", "object_id", "parent", "menu_order", "url", "menus"},
    navigation = {"title", "content", "status"},
}

function M.navigation(args: shapes.SiteMutation)
    local conn, err = effect.open(args)
    if not conn then return nil, err end
    local names = NAVIGATION_FIELDS[args.collection]
    if not names then return result.domain_error("Choose menus, menu items or navigation") end
    local spec = READS[args.collection]
    if args.payload ~= nil and type(args.payload) ~= "table" then
        return result.domain_error("WordPress navigation payload must be an object")
    end
    local payload = type(args.payload) == "table" and (args.payload :: { [string]: any }) or nil
    local body = {}
    for _, field in ipairs(names) do body[field] = payload and payload[field] end
    local function project(row)
        if type(row) == "table" and output.id(row.id) then return reader.shape(conn, row, spec.fields) end
        return nil
    end
    if args.action == "create" then
        if next(body) == nil then return result.domain_error("Provide fields for the new WordPress menu or navigation item") end
        return effect.post(conn, args, spec.path, body, spec.fields, project)
    end
    local id = output.id(args.id)
    local delete = args.action == "delete"
    if not id or (not delete and args.action ~= "update") then return result.domain_error("Choose an existing WordPress menu or navigation item") end
    if not delete and next(body) == nil then return result.domain_error("Provide fields to update") end
    return effect.change(conn, args, {path = spec.path .. "/" .. tostring(id),
        check_fields = spec.fields, fields = delete and "deleted" or spec.fields,
        method = delete and "DELETE" or "POST", query = delete and {force = true} or {},
        body = not delete and body or nil, version = function(row) return version.of(row, spec.fields) end,
    }, function(row)
        if delete then return type(row) == "table" and row.deleted == true and {id = id, deleted = true} or nil end
        return project(row)
    end)
end

return M

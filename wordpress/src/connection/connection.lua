-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local api = require("api")
local base = require("base")
local transport = require("transport")
local types = require("types")
local output = require("output")
local shapes = require("shapes")

local M = { _base = base, _transport = transport }

local function open(): (types.Conn?, error?)
    local id, err = M._base.component_id()
    if not id then return nil, err end
    return M._transport.connect(tostring(id))
end

function M.test_connection(args: shapes.DiscoveryRequest?): (shapes.TestResult?, error?)
    local conn, err = open()
    if not conn then return nil, err end
    local viewer, request_err = account.get(conn, args and args.deadline)
    if not viewer then
        local details = request_err and request_err:details()
        if details and details.provider_code == "rest_not_logged_in" then
            local username = output.visible(conn, conn.username, 256)
            if username == "" then username = "the configured user" end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = string.format(
                    "WordPress did not accept the application password for %s on %s; "
                        .. "create one under Users > %s > Application Passwords on this site and paste it here.",
                    username, conn.site_url, username),
                details = details,
            })
        end
        return nil, request_err
    end
    local details: {account: types.Account, woocommerce_verified: boolean?} = {account = viewer}
    if type(conn.wc_consumer_key) == "string" and conn.wc_consumer_key ~= ""
        and type(conn.wc_consumer_secret) == "string" and conn.wc_consumer_secret ~= "" then
        local wc_res, wc_err = api.request_wc_json(conn, "GET", "/products", { per_page = 1, _fields = "id" }, nil, args and args.deadline)
        if not wc_res then return nil, wc_err end
        if not wc_res.success then return nil, api.response_error(wc_res) end
        details.woocommerce_verified = true
    end
    return { success = true, account = viewer, details = details }
end

function M.get_status(args: unknown)
    return M._base.get_status(args)
end

local route_slug = require("routes").slug

local function matches(name: string, query: string): boolean
    return query == "" or name:lower():find(query, 1, true) ~= nil
end

function M.discover_resources(args: shapes.DiscoveryRequest?): (shapes.DiscoveryResult?, error?)
    local conn, err = open()
    if not conn then return nil, err end
    local viewer, account_err = account.get(conn, args and args.deadline)
    if not viewer then return nil, account_err end
    args = type(args) == "table" and args or {}
    local search = output.bound(args.q, 200):lower()
    local site = conn.site_url .. "#site"
    local authors = conn.site_url .. "#authors"
    local wc_store = conn.site_url .. "#woocommerce"
    local tax_prefix = conn.site_url .. "#taxonomy:"
    local rows: {shapes.Resource} = {}
    local function add(resource: shapes.Resource)
        if output.contains_secret(conn, resource.id) then return end
        local metadata = resource.metadata or {}
        metadata.account = viewer
        resource.metadata = metadata
        rows[#rows + 1] = resource
    end
    if args.parent_id == nil or args.parent_id == "" then
        if matches(conn.site_url, search) then
            add({ id = site, name = conn.site_url, type = "wordpress_site", url = conn.site_url, selectable = false, drillable = true })
        end
        return { success = true, resources = rows }
    end

    if type(args.parent_id) ~= "string" or output.contains_secret(conn, args.parent_id) then
        return { success = false, error = "Invalid WordPress discovery parent" }
    end
    if args.parent_id == site then
        for _, group in ipairs({
            {path = "/types", kind = "wordpress_post_type", prefix = conn.site_url .. "#post_type:"},
            {path = "/taxonomies", kind = "wordpress_taxonomy", prefix = tax_prefix},
        }) do
            local result, request_err = M._transport.request(conn, "GET", group.path, nil, nil, args.deadline)
            if not result then return nil, request_err end
            if not result.success then return nil, api.response_error(result) end
            if type(result.data) ~= "table" then return { success = false, error = "Invalid WordPress discovery response" } end
            for key, item in pairs(result.data) do
                local slug = route_slug(key)
                if slug and type(item) == "table" and not output.contains_secret(conn, slug) then
                    local base_name = route_slug(item.rest_base)
                    local name = output.visible(conn, item.name, 256)
                    local term_route = group.path == "/taxonomies" and (item.rest_namespace == nil or item.rest_namespace == "wp/v2")
                    if base_name and not output.contains_secret(conn, base_name) and matches(slug .. " " .. name, search) then
                        add({
                            id = group.prefix .. slug .. (term_route and base_name and ":" .. base_name or ""),
                            name = name ~= "" and name or slug, parent_id = site, type = group.kind,
                            selectable = true, drillable = term_route,
                        })
                    end
                end
            end
        end
        if matches("Authors", search) then
            add({ id = authors, name = "Authors", parent_id = site, type = "wordpress_authors", selectable = false, drillable = true })
        end
        local namespaces, ns_err = api.discover_namespaces(conn, args.deadline)
        if ns_err then return nil, ns_err end
        local has_wc = false
        for _, ns in ipairs(type(namespaces) == "table" and namespaces or {}) do
            if ns == "wc/v3" then has_wc = true break end
        end
        if has_wc and matches("WooCommerce store", search) then
            add({ id = wc_store, name = "WooCommerce", parent_id = site, type = "woocommerce_store", selectable = false, drillable = true })
        end
        table.sort(rows, function(a, b) return a.id < b.id end)
        return { success = true, resources = rows }
    end

    if args.parent_id == wc_store then
        for _, col in ipairs({
            { slug = "products", name = "WooCommerce Products" },
            { slug = "orders", name = "WooCommerce Orders" },
            { slug = "customers", name = "WooCommerce Customers" },
            { slug = "coupons", name = "WooCommerce Coupons" },
        }) do
            if matches(col.slug .. " " .. col.name, search) then
                add({
                    id = wc_store .. ":" .. col.slug, name = col.name, parent_id = wc_store,
                    type = "woocommerce_collection", selectable = true, drillable = false,
                })
            end
        end
        table.sort(rows, function(a, b) return a.id < b.id end)
        return { success = true, resources = rows }
    end

    local path, kind
    if args.parent_id == authors then
        path, kind = "/users", "wordpress_author"
    elseif type(args.parent_id) == "string" and args.parent_id:sub(1, #tax_prefix) == tax_prefix then
        local slug, rest_base = args.parent_id:sub(#tax_prefix + 1):match("^([%w_%-]+):([%w_%-]+)$")
        if route_slug(slug) and route_slug(rest_base) then
            -- Resolve the registered taxonomy instead of trusting a caller's REST path.
            local taxonomy, request_err = M._transport.request(conn, "GET", "/taxonomies/" .. slug, { _fields = "rest_base,rest_namespace" }, nil, args.deadline)
            if not taxonomy then return nil, request_err end
            if not taxonomy.success then return nil, api.response_error(taxonomy) end
            local data = taxonomy.data
            if type(data) == "table" and data.rest_base == rest_base and (data.rest_namespace == nil or data.rest_namespace == "wp/v2") then
                path, kind = "/" .. rest_base, "wordpress_term"
            end
        end
    end
    if not path then return { success = false, error = "Unknown WordPress discovery parent" } end
    local page = args.cursor == nil and 1 or math.tointeger(tonumber(args.cursor))
    if not page or page < 1 then return { success = false, error = "Invalid WordPress discovery cursor" } end
    local result, request_err = M._transport.request(conn, "GET", path, {
        _fields = "id,name", page = page, per_page = 50, search = search ~= "" and search or nil,
    }, nil, args.deadline)
    if not result then return nil, request_err end
    if not result.success then return nil, api.response_error(result) end
    if type(result.data) ~= "table" then return { success = false, error = "Invalid WordPress discovery response" } end
    for _, item in ipairs(result.data) do
        if type(item) == "table" and output.id(item.id) then
            add({
                id = args.parent_id .. ":" .. tostring(item.id), name = output.visible(conn, item.name, 256),
                parent_id = args.parent_id, type = kind, selectable = true, drillable = false, metadata = { id = item.id },
            })
        end
    end
    return { success = true, resources = rows, next_cursor = M._transport.next_page(result.headers, page) }
end

function M.delete(_args: unknown): ({ success: boolean }?, error?)
    return M._base.delete()
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local output = require("output")
local types = require("types")

local M = {}

function M.get(conn: types.Conn, deadline: string?): (types.Account?, error?)
    local result, err = api.request_json(conn, "GET", "/users/me", {
        context = "edit", _fields = "id,name,slug,roles,capabilities",
    }, nil, deadline)
    if not result then return nil, err end
    if not result.success then return nil, api.response_error(result) end
    local row = result.data
    if type(row) ~= "table" or not output.id(row.id) then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "WordPress returned an invalid account response"})
    end
    local account = {
        id = row.id, name = output.visible(conn, row.name, 256), slug = output.visible(conn, row.slug, 256),
        roles = {}, capabilities = table.create(0, 1),
    }
    for _, role in ipairs(type(row.roles) == "table" and row.roles or {}) do
        local safe = output.visible(conn, role, 100)
        if safe:match("^[%w_%-]+$") then account.roles[#account.roles + 1] = safe end
    end
    for name, allowed in pairs(type(row.capabilities) == "table" and row.capabilities or {}) do
        local safe = output.visible(conn, name, 100)
        if safe:match("^[%w_%-]+$") then account.capabilities[safe] = allowed == true end
    end
    local caps = account.capabilities
    account.traits = {
        reader = true,
        editor = caps.edit_posts == true or caps.edit_pages == true or caps.upload_files == true or caps.manage_categories == true,
        publisher = caps.publish_posts == true or caps.publish_pages == true or caps.delete_posts == true or caps.delete_pages == true,
        moderator = caps.moderate_comments == true,
        administrator = caps.manage_options == true or caps.list_users == true or caps.activate_plugins == true
            or caps.switch_themes == true or caps.delete_others_posts == true or caps.delete_others_pages == true,
        commerce_reader = caps.manage_woocommerce == true or caps.read_shop_order == true
            or caps.edit_products == true or caps.view_woocommerce_reports == true,
        commerce_manager = caps.manage_woocommerce == true or caps.edit_products == true
            or caps.edit_shop_orders == true or caps.edit_shop_coupons == true,
    }
    return account :: types.Account
end

function M.authenticate(conn: types.Conn, deadline: string?): error?
    local response, err = api.current_user(conn, deadline)
    if not response then return err end
    if not response.success then return api.response_error(response) end
    if type(response.data) ~= "table" or not output.id(response.data.id) then
        return errors.new({kind = errors.PERMISSION_DENIED, message = "WordPress did not authenticate the connection"})
    end
end

return M

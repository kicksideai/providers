-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and kickside.shopify:client contract methods for kickside/shopify.

local base = require("base")
local service = require("service")
local ctx = require("ctx")

local M = {}

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id, deadline_str())
end

function M.discover_resources(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.discover_resources(id, args, deadline_str())
end

function M.get_shop(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_shop(id, args, deadline_str())
end

function M.list_products(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_products(id, args, deadline_str())
end

function M.get_product(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_product(id, args, deadline_str())
end

function M.list_inventory_levels(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_inventory_levels(id, args, deadline_str())
end

function M.list_orders(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_orders(id, args, deadline_str())
end

function M.get_order(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_order(id, args, deadline_str())
end

function M.list_customers(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_customers(id, args, deadline_str())
end

function M.get_customer(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_customer(id, args, deadline_str())
end

function M.get_sales_summary(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_sales_summary(id, args, deadline_str())
end

function M.update_product(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_product(id, args, deadline_str())
end

function M.adjust_inventory(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.adjust_inventory(id, args, deadline_str())
end

function M.create_fulfillment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_fulfillment(id, args, deadline_str())
end

function M.add_order_note_tags(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_order_note_tags(id, args, deadline_str())
end

function M.cancel_order(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.cancel_order(id, args, deadline_str())
end

function M.create_refund(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_refund(id, args, deadline_str())
end

function M.verify_webhook_hmac(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.verify_webhook_hmac(id, args)
end

return M

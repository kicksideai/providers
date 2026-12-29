-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Agent and MCP tool handlers for kickside/shopify.

local ctx = require("ctx")
local service = require("service")
local tool_result = require("tool_result")

local M = {}

local function resolve_connection(args: any): (string?, string?)
    local bound = ctx.get("connection_id")
    local supplied = type(args) == "table" and (args :: { [string]: any }).connection_id or nil
    if type(bound) == "string" and bound ~= "" then
        if type(supplied) == "string" and supplied ~= "" and supplied ~= bound then
            return nil, "connection_id does not match the capability's bound connection"
        end
        return bound, nil
    end
    if type(supplied) == "string" and supplied ~= "" then
        return supplied, nil
    end
    return nil, "connection_id is required"
end

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

local function wrap_result(result: any?, err: error?): (unknown, error?)
    if not result then
        if err and errors.is(err, errors.INVALID) then
            return tool_result.domain_error(tostring(err))
        end
        return nil, err
    end
    if result.success == false then
        return tool_result.domain_error(
            result.error or ("Shopify API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

local function dispatch(fn: (any, any, string?) -> (any?, error?), args: any): (unknown, error?)
    local conn_id, c_err = resolve_connection(args)
    if not conn_id then return tool_result.domain_error(c_err :: string) end
    local res, err = fn(conn_id, args, deadline_str())
    return wrap_result(res, err)
end

function M.get_shop(args: any): (unknown, error?) return dispatch(service.get_shop, args) end
function M.list_products(args: any): (unknown, error?) return dispatch(service.list_products, args) end
function M.get_product(args: any): (unknown, error?) return dispatch(service.get_product, args) end
function M.list_inventory_levels(args: any): (unknown, error?) return dispatch(service.list_inventory_levels, args) end
function M.list_orders(args: any): (unknown, error?) return dispatch(service.list_orders, args) end
function M.get_order(args: any): (unknown, error?) return dispatch(service.get_order, args) end
function M.list_customers(args: any): (unknown, error?) return dispatch(service.list_customers, args) end
function M.get_customer(args: any): (unknown, error?) return dispatch(service.get_customer, args) end
function M.get_sales_summary(args: any): (unknown, error?) return dispatch(service.get_sales_summary, args) end

function M.update_product(args: any): (unknown, error?) return dispatch(service.update_product, args) end
function M.adjust_inventory(args: any): (unknown, error?) return dispatch(service.adjust_inventory, args) end
function M.create_fulfillment(args: any): (unknown, error?) return dispatch(service.create_fulfillment, args) end
function M.add_order_note_tags(args: any): (unknown, error?) return dispatch(service.add_order_note_tags, args) end
function M.cancel_order(args: any): (unknown, error?) return dispatch(service.cancel_order, args) end
function M.create_refund(args: any): (unknown, error?) return dispatch(service.create_refund, args) end

return M

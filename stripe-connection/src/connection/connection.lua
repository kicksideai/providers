-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local base = require("base")
local transport = require("transport")
local config = require("config")
local output = require("output")

local M = { _base = base, _transport = transport }

local RESOURCES = {
    { type = "stripe_resource", id = "customers", name = "Customers", selectable = true },
    { type = "stripe_resource", id = "subscriptions", name = "Subscriptions", selectable = true },
    { type = "stripe_resource", id = "invoices", name = "Invoices", selectable = true },
    { type = "stripe_resource", id = "charges", name = "Charges", selectable = true },
    { type = "stripe_resource", id = "balance_transactions", name = "Balance Transactions", selectable = true },
    { type = "stripe_resource", id = "products", name = "Products", selectable = true },
    { type = "stripe_resource", id = "prices", name = "Prices", selectable = true },
    { type = "stripe_resource", id = "revenue_summary", name = "Revenue Summary (Per-Currency)", selectable = true },
}

local function open()
    local id, err = M._base.component_id()
    if not id then return nil, err end
    return M._transport.connect(tostring(id))
end

local function account_summary(conn: any, data: any): any
    local row = type(data) == "table" and data or {}
    return {
        id = type(row.id) == "string" and row.id or nil,
        mode = conn.mode,
        restricted_key = config.is_restricted_key(conn.api_key),
        default_currency = type(row.default_currency) == "string" and row.default_currency:lower() or nil,
        country = type(row.country) == "string" and row.country or nil,
        business_profile = type(row.business_profile) == "table" and type(row.business_profile.name) == "string"
            and row.business_profile.name or nil,
    }
end

function M.get_status(args: unknown)
    return M._base.get_status(args)
end

function M.test_connection(_args: unknown)
    local conn, err = open()
    if not conn then return nil, err end
    local result, request_err = M._transport.get_account(conn)
    if not result then return nil, request_err end
    if not result.success then
        return {
            success = false,
            error = output.scrub_text(result.error, conn.api_key),
            status_code = result.status_code,
            error_code = result.error_code,
        }
    end
    local account = account_summary(conn, result.data)
    return { success = true, account = account, details = { account = account } }
end

function M.discover_resources(_args: unknown)
    local conn, err = open()
    if not conn then return nil, err end
    -- Confirm credentials work before exposing the pickable Stripe resources.
    local result, request_err = M._transport.get_account(conn)
    if not result then return nil, request_err end
    if not result.success then
        return {
            success = false,
            error = output.scrub_text(result.error, conn.api_key),
            status_code = result.status_code,
            error_code = result.error_code,
        }
    end
    local resources = {}
    for _, item in ipairs(RESOURCES) do
        resources[#resources + 1] = {
            type = item.type,
            id = item.id,
            name = item.name,
            selectable = item.selectable == true,
        }
    end
    return { success = true, resources = resources }
end

function M.delete(_args: unknown)
    return M._base.delete()
end

return M

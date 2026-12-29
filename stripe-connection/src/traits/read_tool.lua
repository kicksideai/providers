-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Read-only agent tools for kickside/stripe-connection.
local ctx = require("ctx")
local transport = require("transport")
local revenue = require("revenue")
local tool_result = require("tool_result")

local M = {}

local function resolve_connection_id(args: any): (string?, string?)
    local configured = ctx.get("connection_id")
    local bound = type(configured) == "string" and configured ~= "" and configured or nil
    local requested = type(args) == "table" and type(args.connection_id) == "string" and args.connection_id ~= ""
        and args.connection_id or nil
    if bound then
        if requested and requested ~= bound then
            return nil, "connection_id is pinned by the trait and cannot be overridden"
        end
        return bound, nil
    end
    return requested, nil
end

local function open_read(args: any)
    local cid, override_err = resolve_connection_id(args)
    if override_err then return nil, nil, override_err end
    local conn, err = transport.connect(cid, false)
    return conn, err, nil
end

local function error_details(result: any): { [string]: any }
    return {
        error_code = result.error_code,
        status_code = result.status_code,
        retryable = result.retryable,
        request_id = result.request_id,
        data = result.data,
    }
end

local function finish(result: any, request_err: any)
    if not result then return nil, request_err end
    if not result.success then return tool_result.domain_error(result.error, error_details(result)) end
    return tool_result.ok(result.data)
end

function M.list_customers(args: any)
    local conn, err, override_err = open_read(args)
    if override_err then return tool_result.domain_error(override_err) end
    if not conn then return nil, err end
    return finish(transport.list_customers(conn, args))
end

function M.get_customer(args: any)
    local conn, err, override_err = open_read(args)
    if override_err then return tool_result.domain_error(override_err) end
    if not conn then return nil, err end
    if type(args) ~= "table" or type(args.customer_id) ~= "string" or args.customer_id == "" then
        return tool_result.domain_error("customer_id is required")
    end
    local res, req_err = transport.get_customer(conn, args.customer_id)
    if not res and req_err then return nil, req_err end
    return finish(res, req_err)
end

function M.list_subscriptions(args: any)
    local conn, err, override_err = open_read(args)
    if override_err then return tool_result.domain_error(override_err) end
    if not conn then return nil, err end
    return finish(transport.list_subscriptions(conn, args))
end

function M.list_invoices(args: any)
    local conn, err, override_err = open_read(args)
    if override_err then return tool_result.domain_error(override_err) end
    if not conn then return nil, err end
    return finish(transport.list_invoices(conn, args))
end

function M.list_charges(args: any)
    local conn, err, override_err = open_read(args)
    if override_err then return tool_result.domain_error(override_err) end
    if not conn then return nil, err end
    return finish(transport.list_charges(conn, args))
end

function M.list_balance_transactions(args: any)
    local conn, err, override_err = open_read(args)
    if override_err then return tool_result.domain_error(override_err) end
    if not conn then return nil, err end
    return finish(transport.list_balance_transactions(conn, args))
end

function M.get_revenue_summary(args: any)
    local conn, err, override_err = open_read(args)
    if override_err then return tool_result.domain_error(override_err) end
    if not conn then return nil, err end
    local ch_opts: { [string]: any }? = nil
    if type(args) == "table" and type(args.created) == "table" then
        ch_opts = { created = args.created }
    end
    local subs, subs_trunc, subs_failed, subs_err = transport.list_all(
        conn,
        transport.list_subscriptions,
        { expand = { "data.discounts.coupon" } }
    )
    if subs_err then return nil, subs_err end
    if subs_failed then return tool_result.domain_error(subs_failed.error, error_details(subs_failed)) end
    local charges, ch_trunc, ch_failed, ch_err = transport.list_all(conn, transport.list_charges, ch_opts)
    if ch_err then return nil, ch_err end
    if ch_failed then return tool_result.domain_error(ch_failed.error, error_details(ch_failed)) end
    local summary = revenue.summarize(subs, charges)
    return tool_result.ok({
        mode = conn.mode,
        currencies = summary.currencies,
        subscriptions_truncated = subs_trunc,
        charges_truncated = ch_trunc,
    })
end

return M

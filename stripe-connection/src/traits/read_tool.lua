-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Read-only agent tools for kickside/stripe-connection.
local ctx = require("ctx")
local transport = require("transport")
local revenue = require("revenue")
local tool_result = require("tool_result")

local M = {}

local function connection_id(args: any): string?
    if type(args) == "table" and type(args.connection_id) == "string" and args.connection_id ~= "" then
        return args.connection_id
    end
    local configured = ctx.get("connection_id")
    if type(configured) == "string" and configured ~= "" then return configured end
    return nil
end

local function open_read(args: any)
    return transport.connect(connection_id(args), false)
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
    local conn, err = open_read(args)
    if not conn then return nil, err end
    return finish(transport.list_customers(conn, args))
end

function M.get_customer(args: any)
    local conn, err = open_read(args)
    if not conn then return nil, err end
    if type(args) ~= "table" or type(args.customer_id) ~= "string" or args.customer_id == "" then
        return tool_result.domain_error("customer_id is required")
    end
    local res, req_err = transport.get_customer(conn, args.customer_id)
    if not res and req_err then return nil, req_err end
    return finish(res, req_err)
end

function M.list_subscriptions(args: any)
    local conn, err = open_read(args)
    if not conn then return nil, err end
    return finish(transport.list_subscriptions(conn, args))
end

function M.list_invoices(args: any)
    local conn, err = open_read(args)
    if not conn then return nil, err end
    return finish(transport.list_invoices(conn, args))
end

function M.list_charges(args: any)
    local conn, err = open_read(args)
    if not conn then return nil, err end
    return finish(transport.list_charges(conn, args))
end

function M.list_balance_transactions(args: any)
    local conn, err = open_read(args)
    if not conn then return nil, err end
    return finish(transport.list_balance_transactions(conn, args))
end

function M.get_revenue_summary(args: any)
    local conn, err = open_read(args)
    if not conn then return nil, err end
    local sub_opts: { [string]: any } = { limit = 100 }
    local ch_opts: { [string]: any } = { limit = 100 }
    if type(args) == "table" and type(args.created) == "table" then
        ch_opts.created = args.created
    end
    local subs_res, subs_err = transport.list_subscriptions(conn, sub_opts)
    if not subs_res then return nil, subs_err end
    if not subs_res.success then return tool_result.domain_error(subs_res.error, error_details(subs_res)) end
    local ch_res, ch_err = transport.list_charges(conn, ch_opts)
    if not ch_res then return nil, ch_err end
    if not ch_res.success then return tool_result.domain_error(ch_res.error, error_details(ch_res)) end
    local subs = type(subs_res.data) == "table" and type(subs_res.data.data) == "table" and subs_res.data.data or {}
    local charges = type(ch_res.data) == "table" and type(ch_res.data.data) == "table" and ch_res.data.data or {}
    local summary = revenue.summarize(subs, charges)
    return tool_result.ok({
        mode = conn.mode,
        currencies = summary.currencies,
        subscriptions_truncated = type(subs_res.data) == "table" and subs_res.data.has_more == true,
        charges_truncated = type(ch_res.data) == "table" and ch_res.data.has_more == true,
    })
end

return M

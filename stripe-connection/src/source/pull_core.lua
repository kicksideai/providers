-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared pull implementation for all 8 kickside.data:pullable Stripe sources.
local ctx = require("ctx")
local transport = require("transport")
local revenue = require("revenue")

local M = {}

local LISTERS = {
    customers = transport.list_customers,
    subscriptions = transport.list_subscriptions,
    invoices = transport.list_invoices,
    charges = transport.list_charges,
    balance_transactions = transport.list_balance_transactions,
    products = transport.list_products,
    prices = transport.list_prices,
}

local function resolve_conn(args: any)
    local cid = nil
    if type(args) == "table" and type(args.connection_id) == "string" and args.connection_id ~= "" then
        cid = args.connection_id
    end
    if not cid then
        local from_ctx = ctx.get("component_id")
        if type(from_ctx) == "string" and from_ctx ~= "" then cid = from_ctx end
    end
    return transport.connect(cid, false)
end

local function normalize_row(kind: string, row: any): any
    local item = type(row) == "table" and row or {}
    item.provider = "stripe-connection"
    item.resource = kind
    return item
end

function M.pull(kind: string, args: any)
    local conn, err = resolve_conn(args)
    if not conn then return nil, err end

    if kind == "revenue_summary" then
        local subs_res, subs_err = transport.list_subscriptions(conn, { limit = 100 })
        if not subs_res then return nil, subs_err end
        if not subs_res.success then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = subs_res.error or "Failed to load Stripe subscriptions" })
        end
        local ch_res, ch_err = transport.list_charges(conn, { limit = 100 })
        if not ch_res then return nil, ch_err end
        if not ch_res.success then
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = ch_res.error or "Failed to load Stripe charges" })
        end
        local subs = type(subs_res.data) == "table" and type(subs_res.data.data) == "table" and subs_res.data.data or {}
        local charges = type(ch_res.data) == "table" and type(ch_res.data.data) == "table" and ch_res.data.data or {}
        local summary = revenue.summarize(subs, charges)
        local records = {}
        for _, bucket in ipairs(summary.currencies) do
            bucket.provider = "stripe-connection"
            bucket.id = bucket.currency
            records[#records + 1] = bucket
        end
        return { records = records, has_more = false }
    end

    local lister = LISTERS[kind]
    if not lister then
        return nil, errors.new({ kind = errors.INVALID, message = "Unknown Stripe source: " .. tostring(kind) })
    end
    local opts: { [string]: any } = { limit = 100 }
    if type(args) == "table" then
        if args.limit then opts.limit = args.limit end
        if type(args.cursor) == "string" and args.cursor ~= "" then
            opts.starting_after = args.cursor
        elseif type(args.starting_after) == "string" and args.starting_after ~= "" then
            opts.starting_after = args.starting_after
        end
    end
    local res, req_err = lister(conn, opts)
    if not res then return nil, req_err end
    if not res.success then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = res.error or ("Failed to pull Stripe " .. kind) })
    end
    local rows = type(res.data) == "table" and type(res.data.data) == "table" and res.data.data or {}
    local records = {}
    local last_id = nil
    for _, row in ipairs(rows) do
        local normalized = normalize_row(kind, row)
        records[#records + 1] = normalized
        if type(normalized.id) == "string" and normalized.id ~= "" then last_id = normalized.id end
    end
    local has_more = type(res.data) == "table" and res.data.has_more == true
    return {
        records = records,
        has_more = has_more,
        next_cursor = has_more and last_id or nil,
    }
end

function M.pull_keys(kind: string, args: any)
    local page, err = M.pull(kind, args)
    if not page then return nil, err end
    local keys = {}
    for _, row in ipairs(page.records or {}) do
        if type(row) == "table" and type(row.id) == "string" and row.id ~= "" then
            keys[#keys + 1] = row.id
        end
    end
    return { keys = keys, has_more = page.has_more, next_cursor = page.next_cursor }
end

return M

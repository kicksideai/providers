-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared pull implementation for all 8 kickside.data:pullable Stripe sources
-- and their reconcile pull_keys enumerators.
-- Conforms strictly to kickside.data:pullable (core/contract/src/data/_index.yaml)
-- and platform/automation/src/round/{pull,reconcile}.lua.

local ctx = require("ctx")
local time = require("time")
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

local function trim(value: unknown): string
    if type(value) ~= "string" then return "" end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function data_error(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: integer?): any
    local err: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then err.auth_expired = true end
    local envelope: { [string]: any } = {
        success = false,
        error = err,
    }
    if retry_after_ms ~= nil then envelope.retry_after_ms = retry_after_ms end
    return envelope
end

local function from_result(res: any, context: string): any
    local status = type(res) == "table" and math.floor(tonumber(res.status_code) or 0) or 0
    local msg = context .. ": " .. tostring((type(res) == "table" and res.error) or "request failed")
    if status == 401 then return data_error("auth_expired", msg, false, "connection") end
    if status == 403 then return data_error("permission_denied", msg, false, "flow") end
    if status == 404 then return data_error("not_found", msg, false, "flow") end
    if status == 409 then return data_error("conflict", msg, false, "item") end
    if status == 429 then return data_error("rate_limited", msg, true, "provider", 1000) end
    if status >= 500 or status == 0 then return data_error("provider_unavailable", msg, true, "provider") end
    return data_error("provider_error", msg, false, "flow")
end

-- resolve_conn respects execution authority:
--   * pull (bound via kickside.data:pullable): ctx.get("component_id") is authoritative,
--     falling back to config.connection_id when invoked without a binding context.
--   * pull_keys (invoked via funcs.call by round/pull.lua): ctx.get("component_id"),
--     then request.component_id, then config.connection_id.
local function resolve_conn(args: any, keys_only: boolean)
    local req = type(args) == "table" and args or {}
    local cfg = type(req.config) == "table" and req.config or {}

    local cid = trim(ctx.get("component_id"))
    if cid == "" and keys_only then
        cid = trim(req.component_id)
    end
    if cid == "" then
        cid = trim(cfg.connection_id)
    end

    local conn, err = transport.connect(cid ~= "" and cid or nil, false)
    if not conn then return nil, err end
    if (not conn.deadline or conn.deadline == "") and type(req.deadline) == "string" and req.deadline ~= "" then
        conn.deadline = req.deadline
    end
    return conn, nil
end

local function rfc3339_of(unix_sec: unknown): string?
    local n = tonumber(unix_sec)
    if not n or n ~= n or n <= 0 or n == math.huge then return nil end
    return time.unix(math.floor(n), 0):utc():format(time.RFC3339)
end

local function normalize_row(kind: string, row: any): { [string]: any }
    local item: { [string]: any } = {}
    if type(row) == "table" then
        for k, v in pairs(row) do item[k] = v end
    end
    item.provider = "stripe-connection"
    item.resource = kind
    return item
end

local function pad_uint(value: unknown, width: integer): string
    local n = tonumber(value)
    if not n or n ~= n or n < 0 or n == math.huge then n = 0 end
    return string.format("%0" .. tostring(width) .. "d", math.floor(n))
end

local function row_version(kind: string, row: { [string]: any }): string
    if kind == "revenue_summary" then
        return table.concat({
            pad_uint(row.mrr_minor, 16),
            pad_uint(row.arr_minor, 16),
            pad_uint(row.gross_charges_minor, 16),
            pad_uint(row.refunded_minor, 16),
            pad_uint(row.net_charges_minor, 16),
            pad_uint(row.active_subscriptions, 12),
            pad_uint(row.trialing_subscriptions, 12),
            pad_uint(row.charge_count, 12),
        }, ":")
    end
    local parts: { string } = {}
    local ts = row.updated or row.created
    parts[#parts + 1] = pad_uint(ts, 16)
    if row.status ~= nil then parts[#parts + 1] = tostring(row.status) end
    if row.active ~= nil then parts[#parts + 1] = tostring(row.active) end
    if row.amount_paid ~= nil then parts[#parts + 1] = pad_uint(row.amount_paid, 16) end
    if row.amount_refunded ~= nil then parts[#parts + 1] = pad_uint(row.amount_refunded, 16) end
    return table.concat(parts, ":")
end

local function build_item(kind: string, row: { [string]: any }): { [string]: any }?
    local id = trim(row.id)
    if id == "" then return nil end
    local item_key = "stripe:" .. kind .. ":" .. id
    local version = row_version(kind, row)
    local item: { [string]: any } = {
        item_key = item_key,
        dedup_key = item_key .. ":upsert:" .. version,
        op = "upsert",
        source_version = version,
        payload = row,
    }
    local occurred_at = rfc3339_of(row.created)
    if occurred_at then item.occurred_at = occurred_at end
    return item
end

local function parse_starting_after(cursor: unknown): (string?, string?)
    -- A string cursor marks no position in these lists, so the sync starts over.
    if cursor == nil or type(cursor) == "string" then return nil, nil end
    if type(cursor) ~= "table" then
        return nil, "cursor must be an object or null"
    end
    local c = cursor :: { [string]: unknown }
    if c.starting_after == nil then return nil, nil end
    if type(c.starting_after) ~= "string" then
        return nil, "cursor.starting_after must be a string"
    end
    local sa = trim(c.starting_after)
    return sa ~= "" and sa or nil, nil
end

local function pull_page(kind: string, args: any, keys_only: boolean)
    if kind ~= "revenue_summary" and not LISTERS[kind] then
        return data_error("invalid_config", "Unknown Stripe source: " .. tostring(kind), false, "flow"), nil
    end

    local req = type(args) == "table" and args or {}
    local starting_after, cursor_err = parse_starting_after(req.cursor)
    if cursor_err then
        return data_error("invalid_request", cursor_err, false, "flow"), nil
    end

    local conn, err = resolve_conn(req, keys_only)
    if not conn then return nil, err end

    if kind == "revenue_summary" then
        local subs, subs_trunc, subs_failed, subs_err = transport.list_all(
            conn,
            transport.list_subscriptions,
            { expand = { "data.discounts.coupon" } }
        )
        if subs_err then return nil, subs_err end
        if subs_failed then return from_result(subs_failed, "pull Stripe subscriptions for revenue_summary"), nil end

        local charges, ch_trunc, ch_failed, ch_err = transport.list_all(conn, transport.list_charges, nil)
        if ch_err then return nil, ch_err end
        if ch_failed then return from_result(ch_failed, "pull Stripe charges for revenue_summary"), nil end

        if keys_only and (subs_trunc or ch_trunc) then
            return data_error("history_unavailable",
                "the Stripe account exceeds the revenue summary read limit, so its currencies cannot be listed in full",
                false, "flow"), nil
        end

        local summary = revenue.summarize(subs, charges)
        local items: { any } = {}
        for _, bucket in ipairs(summary.currencies) do
            bucket.provider = "stripe-connection"
            bucket.id = bucket.currency
            bucket.subscriptions_truncated = subs_trunc
            bucket.charges_truncated = ch_trunc
            local item = build_item(kind, bucket)
            if item then items[#items + 1] = item end
        end
        return {
            success = true,
            items = items,
            next_cursor = { complete = true },
            has_more = false,
            coverage = { mode = "delta" },
        }, nil
    end

    local lister = LISTERS[kind]
    if not lister then
        return data_error("invalid_config", "Unknown Stripe source: " .. tostring(kind), false, "flow"), nil
    end
    local opts: { [string]: any } = { limit = 100 }
    if req.limit ~= nil then opts.limit = req.limit end
    if starting_after then opts.starting_after = starting_after end
    -- Stripe leaves canceled subscriptions out unless asked for every status,
    -- and lists active and inactive prices separately.
    if kind == "subscriptions" then opts.status = "all" end
    local inactive_prices = type(req.cursor) == "table" and req.cursor.active == false
    if kind == "prices" then opts.active = not inactive_prices end

    local res, req_err = lister(conn, opts)
    if not res then return nil, req_err end
    if not res.success then
        return from_result(res, "pull Stripe " .. kind), nil
    end

    local rows = type(res.data) == "table" and type(res.data.data) == "table" and res.data.data or {}
    local items: { any } = {}
    local last_id: string? = nil
    for _, row in ipairs(rows) do
        local normalized = normalize_row(kind, row)
        local item = build_item(kind, normalized)
        if item then
            items[#items + 1] = item
            last_id = normalized.id
        end
    end

    local api_has_more = type(res.data) == "table" and res.data.has_more == true
    local has_more = api_has_more and last_id ~= nil
    local next_cursor: { [string]: any } = has_more and { starting_after = last_id } or { complete = true }
    if kind == "prices" then
        if inactive_prices then
            if has_more then next_cursor.active = false end
        elseif not has_more then
            has_more = true
            next_cursor = { active = false }
        end
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = 1000
    end
    return out, nil
end

function M.pull(kind: string, args: any)
    return pull_page(kind, args, false)
end

function M.pull_keys(kind: string, args: any)
    local page, err = pull_page(kind, args, true)
    if err then return nil, err end
    if type(page) ~= "table" or page.success ~= true then
        return page, nil
    end
    local keys: { any } = {}
    for _, item in ipairs(page.items or {}) do
        if type(item) == "table" and type(item.item_key) == "string" and item.item_key ~= "" then
            keys[#keys + 1] = {
                item_key = item.item_key,
                dedup_key = item.dedup_key,
            }
        end
    end
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = page.next_cursor,
        has_more = page.has_more == true,
    }
    if page.retry_after_ms ~= nil then
        out.retry_after_ms = page.retry_after_ms
    end
    return out, nil
end

return M

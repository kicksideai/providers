-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Resolves per-connection Stripe credentials through kickside/component with
-- strict ACCESS.READ / ACCESS.WRITE enforcement, validates key + API base, and
-- exposes clean wrappers for every Stripe Connection operation.

local component = require("component")
local ctx = require("ctx")
local api = require("api")
local config = require("config")
local output = require("output")
local types = require("types")

local M = {}

local function resolve_context(component_id: string?, write: boolean?): (any?, error?)
    local access_mask = write and component.ACCESS.WRITE or component.ACCESS.READ
    if component_id and component_id ~= "" then
        local stored, err = component.get_runtime_context(component_id, access_mask)
        if err then return nil, err end
        if type(stored) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "Stripe connection context is invalid" })
        end
        return stored, nil
    end
    local stored, err = component.get_runtime_context_by_meta({
        class = config.CONNECTION_CLASS,
        provider = config.PROVIDER,
    }, access_mask)
    if err then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "no Stripe connection selected; configure the trait connection when there is no single default",
        })
    end
    if type(stored) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "Stripe connection context is invalid" })
    end
    return stored, nil
end

function M.connect(component_id: string?, write: boolean?): (types.Conn?, error?)
    local stored, err = resolve_context(component_id, write)
    if not stored then return nil, err end
    local key, mode, key_err = config.validate_api_key(stored.api_key)
    if not key or not mode then
        return nil, errors.new({ kind = errors.INVALID, message = key_err or "Stripe connection has an invalid API key" })
    end
    local base_url, base_err = config.validate_api_base(stored.api_base)
    if not base_url then
        return nil, errors.new({ kind = errors.INVALID, message = base_err or "Stripe connection has an invalid API base URL" })
    end
    local cid = type(stored.component_id) == "string" and stored.component_id or nil
    local deadline = ctx.get("deadline")
    return {
        component_id = cid,
        api_key = key,
        mode = mode,
        api_base = base_url,
        deadline = type(deadline) == "string" and deadline ~= "" and deadline or nil,
    }, nil
end

local function clamp_limit(limit: unknown, default_value: integer): integer
    local n = tonumber(limit) or default_value
    if n < 1 then n = 1 end
    if n > 100 then n = 100 end
    return math.floor(n)
end

local function list_params(opts: any?): { [string]: any }
    local params: { [string]: any } = {
        limit = clamp_limit(opts and opts.limit, 25),
    }
    if type(opts) == "table" then
        if type(opts.starting_after) == "string" and opts.starting_after ~= "" then
            params.starting_after = opts.starting_after
        end
        if type(opts.status) == "string" and opts.status ~= "" then
            params.status = opts.status
        end
        if type(opts.customer) == "string" and opts.customer ~= "" then
            params.customer = opts.customer
        end
        if type(opts.email) == "string" and opts.email ~= "" then
            params.email = opts.email
        end
        if type(opts.type) == "string" and opts.type ~= "" then
            params.type = opts.type
        end
        if type(opts.active) == "boolean" then
            params.active = opts.active
        end
        if type(opts.created) == "table" then
            params.created = opts.created
        end
    end
    return params
end

function M.get_account(conn: types.Conn): (types.Result?, error?)
    return api.get(conn, "/v1/account")
end

function M.list_customers(conn: types.Conn, opts: any?): (types.Result?, error?)
    return api.get(conn, "/v1/customers", list_params(opts))
end

function M.get_customer(conn: types.Conn, customer_id: string): (types.Result?, error?)
    local safe_id = output.bound_id(customer_id, "cus_")
    if not safe_id then
        return nil, errors.new({ kind = errors.INVALID, message = "customer_id must be a valid Stripe customer ID (cus_...)" })
    end
    return api.get(conn, "/v1/customers/" .. api.encode_segment(safe_id))
end

function M.list_subscriptions(conn: types.Conn, opts: any?): (types.Result?, error?)
    return api.get(conn, "/v1/subscriptions", list_params(opts))
end

function M.list_invoices(conn: types.Conn, opts: any?): (types.Result?, error?)
    return api.get(conn, "/v1/invoices", list_params(opts))
end

function M.list_charges(conn: types.Conn, opts: any?): (types.Result?, error?)
    return api.get(conn, "/v1/charges", list_params(opts))
end

function M.list_balance_transactions(conn: types.Conn, opts: any?): (types.Result?, error?)
    return api.get(conn, "/v1/balance_transactions", list_params(opts))
end

function M.list_products(conn: types.Conn, opts: any?): (types.Result?, error?)
    return api.get(conn, "/v1/products", list_params(opts))
end

function M.list_prices(conn: types.Conn, opts: any?): (types.Result?, error?)
    return api.get(conn, "/v1/prices", list_params(opts))
end

function M.create_refund(
    conn: types.Conn,
    params: { charge: string?, payment_intent: string?, amount: integer?, reason: string? },
    idempotency_key: string
): (types.Result?, error?)
    local body: { [string]: any } = {}
    if params.charge and params.charge ~= "" then
        local safe = output.bound_id(params.charge, "ch_")
        if not safe then return nil, errors.new({ kind = errors.INVALID, message = "charge must be a valid Stripe charge ID (ch_...)" }) end
        body.charge = safe
    elseif params.payment_intent and params.payment_intent ~= "" then
        local safe = output.bound_id(params.payment_intent, "pi_")
        if not safe then return nil, errors.new({ kind = errors.INVALID, message = "payment_intent must be a valid Stripe PaymentIntent ID (pi_...)" }) end
        body.payment_intent = safe
    else
        return nil, errors.new({ kind = errors.INVALID, message = "charge or payment_intent is required" })
    end
    if params.amount ~= nil then
        local minor = api.minor_amount(params.amount)
        if not minor or minor <= 0 then
            return nil, errors.new({ kind = errors.INVALID, message = "amount must be a positive integer in minor currency units" })
        end
        body.amount = minor
    end
    if params.reason and params.reason ~= "" then
        body.reason = params.reason
    end
    return api.post(conn, "/v1/refunds", body, { idempotency_key = idempotency_key })
end

function M.cancel_subscription(
    conn: types.Conn,
    subscription_id: string,
    cancel_at_period_end: boolean?,
    idempotency_key: string
): (types.Result?, error?)
    local safe_id = output.bound_id(subscription_id, "sub_")
    if not safe_id then
        return nil, errors.new({ kind = errors.INVALID, message = "subscription_id must be a valid Stripe subscription ID (sub_...)" })
    end
    if cancel_at_period_end == true then
        return api.post(
            conn,
            "/v1/subscriptions/" .. api.encode_segment(safe_id),
            { cancel_at_period_end = true },
            { idempotency_key = idempotency_key }
        )
    end
    return api.delete(
        conn,
        "/v1/subscriptions/" .. api.encode_segment(safe_id),
        nil,
        { idempotency_key = idempotency_key }
    )
end

return M

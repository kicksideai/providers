-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Approval-gated write tools for kickside/stripe-connection.
-- Requires ACCESS.WRITE on the connection, explicit confirm = true, and an
-- idempotency_key so retries can never duplicate refunds or cancellations.
local ctx = require("ctx")
local transport = require("transport")
local tool_result = require("tool_result")

local M = {}

local VALID_REFUND_REASONS = {
    duplicate = true,
    fraudulent = true,
    requested_by_customer = true,
}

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

local function require_confirm_and_key(args: any): (string?, string?)
    if type(args) ~= "table" then
        return nil, "Arguments object is required"
    end
    if args.confirm ~= true then
        return nil, "Explicit confirmation (confirm: true) is required for Stripe write actions"
    end
    if type(args.idempotency_key) ~= "string" then
        return nil, "idempotency_key is required for Stripe write actions"
    end
    local key = args.idempotency_key:match("^%s*(.-)%s*$")
    if not key or #key < 8 or #key > 255 then
        return nil, "idempotency_key must be between 8 and 255 characters"
    end
    return key, nil
end

local function finish(result: any, request_err: any)
    if not result then return nil, request_err end
    if not result.success then
        return tool_result.domain_error(result.error, {
            error_code = result.error_code,
            status_code = result.status_code,
            retryable = result.retryable,
            request_id = result.request_id,
            data = result.data,
        })
    end
    return tool_result.ok(result.data)
end

function M.create_refund(args: any)
    local idem_key, verr = require_confirm_and_key(args)
    if not idem_key then return tool_result.domain_error(verr) end
    local has_charge = type(args.charge) == "string" and args.charge ~= ""
    local has_pi = type(args.payment_intent) == "string" and args.payment_intent ~= ""
    if has_charge and has_pi then
        return tool_result.domain_error("provide either charge or payment_intent, not both")
    end
    if args.reason ~= nil and args.reason ~= "" then
        if type(args.reason) ~= "string" or not VALID_REFUND_REASONS[args.reason] then
            return tool_result.domain_error("reason must be one of: duplicate, fraudulent, requested_by_customer")
        end
    end
    local cid, override_err = resolve_connection_id(args)
    if override_err then return tool_result.domain_error(override_err) end
    local conn, err = transport.connect(cid, true)
    if not conn then return nil, err end
    local res, req_err = transport.create_refund(conn, {
        charge = has_charge and args.charge or nil,
        payment_intent = has_pi and args.payment_intent or nil,
        amount = args.amount,
        reason = type(args.reason) == "string" and args.reason or nil,
    }, idem_key)
    if not res and req_err then return nil, req_err end
    return finish(res, req_err)
end

function M.cancel_subscription(args: any)
    local idem_key, verr = require_confirm_and_key(args)
    if not idem_key then return tool_result.domain_error(verr) end
    if type(args.subscription_id) ~= "string" or args.subscription_id == "" then
        return tool_result.domain_error("subscription_id is required")
    end
    local cid, override_err = resolve_connection_id(args)
    if override_err then return tool_result.domain_error(override_err) end
    local conn, err = transport.connect(cid, true)
    if not conn then return nil, err end
    local res, req_err = transport.cancel_subscription(
        conn,
        args.subscription_id,
        args.cancel_at_period_end == true,
        idem_key
    )
    if not res and req_err then return nil, req_err end
    return finish(res, req_err)
end

return M

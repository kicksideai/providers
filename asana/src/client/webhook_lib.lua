-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated Asana webhook verification (X-Hook-Signature HMAC-SHA256 hex)
-- and X-Hook-Secret handshake validation.
-- Zero HTTP client imports and zero egress policies.

local hash = require("hash")
local crypto = require("crypto")
local config = require("config")

local M = {}
M._config = config

local MAX_HOOK_SECRET_LEN = 512
local MIN_HOOK_SECRET_LEN = 16

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Validates an incoming Asana X-Hook-Secret handshake header token.
-- During webhook registration, Asana POSTs an X-Hook-Secret header that the
-- receiver must echo back in the HTTP 200 response header and persist securely.
function M.validate_handshake(hook_secret: any): (any?, error?)
    if type(hook_secret) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "hook_secret (X-Hook-Secret header) must be a string" })
    end
    local cleaned = trim(hook_secret)
    if #cleaned < MIN_HOOK_SECRET_LEN or #cleaned > MAX_HOOK_SECRET_LEN then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "hook_secret must be between " .. tostring(MIN_HOOK_SECRET_LEN) .. " and " .. tostring(MAX_HOOK_SECRET_LEN) .. " characters",
        })
    end
    if cleaned:find("[%c%s]") then
        return nil, errors.new({ kind = errors.INVALID, message = "hook_secret must not contain whitespace or control characters" })
    end
    return {
        success = true,
        valid = true,
        handshake = true,
        response_headers = {
            ["X-Hook-Secret"] = cleaned,
        },
    }, nil
end

-- Verifies an Asana X-Hook-Signature header (64-character lowercase hex HMAC-SHA256
-- of the raw request body using the stored webhook_secret) with constant-time compare.
function M.verify_signature(webhook_secret: string, payload: string, signature: any): (boolean, error?)
    if type(webhook_secret) ~= "string" or trim(webhook_secret) == "" then
        return false, errors.new({ kind = errors.INVALID, message = "Asana webhook_secret is required" })
    end
    if type(payload) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "Webhook payload must be a string" })
    end
    if type(signature) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "Webhook signature must be a string" })
    end
    local provided = trim(signature):lower()
    if #provided ~= 64 or not provided:match("^[0-9a-f]+$") then
        return false, nil
    end

    local expected_hex, h_err = hash.hmac_sha256(payload, webhook_secret)
    if h_err or type(expected_hex) ~= "string" then
        return false, errors.new({ kind = errors.INTERNAL, message = "Failed to compute HMAC-SHA256 webhook signature" })
    end

    local matched = crypto.constant_time_compare((expected_hex :: string):lower(), provided) == true
    return matched, nil
end

-- Connection-scoped verification supporting both:
--   1) Handshake validation when args.hook_secret (X-Hook-Secret) is provided (no signature required).
--   2) Delivery verification when args.payload + args.signature (X-Hook-Signature) are provided,
--      loading webhook_secret exclusively from private_context or admin workspace settings.
function M.verify_connection_webhook(connection_id: string, args: any): (any?, error?)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "verify_webhook_signature arguments must be an object" })
    end
    local a = args :: { [string]: any }

    if a.hook_secret ~= nil then
        if a.signature ~= nil then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "Provide either hook_secret (handshake) or payload+signature (event delivery), not both",
            })
        end
        -- Enforce caller auth and connection READ access even during initial handshake
        -- (when webhook_secret is not yet persisted on the connection).
        local sec = M._config._security
        if not sec or not sec.actor() then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Asana requires an authenticated caller" })
        end
        local cmp = M._config._component
        local rctx, ctx_err = cmp.get_runtime_context(connection_id, cmp.ACCESS.READ)
        if ctx_err then
            if errors.is(ctx_err, errors.UNAVAILABLE)
                or errors.is(ctx_err, errors.TIMEOUT)
                or errors.is(ctx_err, errors.INTERNAL) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Asana connection context temporarily unavailable: " .. tostring(ctx_err),
                })
            end
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Asana connection not found or inaccessible" })
        end
        if type(rctx) ~= "table" then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Asana connection not found or inaccessible" })
        end
        return M.validate_handshake(a.hook_secret)
    end

    if type(a.payload) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "payload (raw webhook body string) is required" })
    end
    if type(a.signature) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "signature (X-Hook-Signature header) is required" })
    end

    local webhook_secret, k_err = M._config.load_webhook_config(connection_id)
    if k_err or not webhook_secret then
        return nil, k_err
    end

    local valid, v_err = M.verify_signature(webhook_secret, a.payload, a.signature)
    if v_err then return nil, v_err end
    return {
        success = true,
        valid = valid,
        handshake = false,
    }, nil
end

return M

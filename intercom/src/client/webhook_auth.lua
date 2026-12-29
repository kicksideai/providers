-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated constant-time HMAC-SHA1 verification for Intercom webhooks
-- (X-Hub-Signature: sha1=<40-hex>). Imports ZERO HTTP client modules.

local security = require("security")
local hash = require("hash")
local crypto = require("crypto")
local component = require("component")

local M = {}
M._component = component

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Verifies Intercom X-Hub-Signature (sha1=<40-hex>) using hash.hmac_sha1 and
-- crypto.constant_time_compare.
function M.verify_signature(secret: string, payload: string, signature: string): (boolean, error?)
    if type(secret) ~= "string" or secret == "" then
        return false, errors.new({ kind = errors.INVALID, message = "Intercom client_secret is required" })
    end
    if type(payload) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "Webhook payload must be a string" })
    end
    if type(signature) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "Webhook signature must be a string" })
    end
    local provided = trim(signature)
    local algo, hex = provided:match("^([Ss][Hh][Aa]1)=([0-9a-fA-F]+)$")
    if not algo or not hex or #hex ~= 40 then
        return false, nil
    end
    local expected_hex, h_err = hash.hmac_sha1(payload, secret)
    if h_err or type(expected_hex) ~= "string" then
        return false, errors.new({ kind = errors.INTERNAL, message = "Failed to compute HMAC-SHA1 webhook signature" })
    end
    local expected_header = "sha1=" .. (expected_hex :: string):lower()
    local provided_header = "sha1=" .. (hex :: string):lower()
    return crypto.constant_time_compare(expected_header, provided_header) == true, nil
end

-- Connection-scoped verification: reads client_secret strictly from
-- admin-protected private_context via component.get_runtime_context(READ).
function M.verify_for_connection(connection_id: any, args: any): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Intercom requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Intercom connection_id is required" })
    end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if type(a.payload) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "payload (raw webhook body string) is required" })
    end
    if type(a.signature) ~= "string" or trim(a.signature) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "signature (X-Hub-Signature header) is required" })
    end

    local cmp = M._component
    local rctx, err = cmp.get_runtime_context(connection_id, cmp.ACCESS.READ)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Intercom connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Intercom connection not found or inaccessible" })
    end
    local secret = type((rctx :: { [string]: any }).client_secret) == "string"
        and ((rctx :: { [string]: any }).client_secret :: string)
        or ""
    if secret == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Intercom connection does not have client_secret configured" })
    end

    local valid, v_err = M.verify_signature(secret, a.payload :: string, a.signature :: string)
    if v_err then return nil, v_err end
    return {
        success = true,
        valid = valid,
    }, nil
end

return M

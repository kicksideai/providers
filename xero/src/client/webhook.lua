-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated Xero webhook signature verification (x-xero-signature).
-- Computes base64(HMAC-SHA256(payload, webhook_key)) and compares using
-- crypto.constant_time_compare. Zero HTTP client imports or egress policies.

local hash = require("hash")
local base64 = require("base64")
local crypto = require("crypto")
local config = require("config")

local M = {}
M._config = config

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.verify_signature(webhook_key: string, payload: string, signature: any): (boolean, error?)
    if type(webhook_key) ~= "string" or trim(webhook_key) == "" then
        return false, errors.new({ kind = errors.INVALID, message = "Xero webhook_key is required" })
    end
    if type(payload) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "Webhook payload must be a string" })
    end
    if type(signature) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "Webhook signature must be a string" })
    end
    local provided = trim(signature)
    if provided == "" then
        return false, nil
    end

    local raw_mac, h_err = hash.hmac_sha256(payload, webhook_key, true)
    if h_err or type(raw_mac) ~= "string" then
        return false, errors.new({ kind = errors.INTERNAL, message = "Failed to compute HMAC-SHA256 webhook signature" })
    end
    local expected_b64, b_err = base64.encode(raw_mac)
    if b_err or type(expected_b64) ~= "string" then
        return false, errors.new({ kind = errors.INTERNAL, message = "Failed to base64-encode webhook signature" })
    end

    local matched = crypto.constant_time_compare(expected_b64, provided) == true
    return matched, nil
end

function M.verify_connection_webhook(connection_id: string, args: any): (any?, error?)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "verify_webhook_signature arguments must be an object" })
    end
    local a = args :: { [string]: any }
    if type(a.payload) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "payload must be a string" })
    end
    if type(a.signature) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "signature must be a string" })
    end

    local webhook_key, k_err = M._config.load_webhook_config(connection_id)
    if k_err or not webhook_key then
        return nil, k_err
    end

    local valid, v_err = M.verify_signature(webhook_key, a.payload, a.signature)
    if v_err then return nil, v_err end
    return {
        success = true,
        valid = valid,
    }, nil
end

return M

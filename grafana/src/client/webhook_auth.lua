-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated constant-time Grafana Alerting webhook verifier.
-- Supports:
--   1. HMAC-SHA256 signature verification (X-Grafana-Signature or
--      X-Grafana-Alerting-Signature, hex with optional sha256= prefix, and
--      optional anti-replay timestamp header signing "<timestamp>:<raw_body>").
--   2. Authorization: Bearer <webhook_secret> constant-time comparison.
-- Imports ZERO HTTP client modules and ZERO service modules.

local hash = require("hash")
local crypto = require("crypto")
local time = require("time")
local config = require("config")

local M = {}
M._config = config

local DEFAULT_MAX_AGE_SECONDS = 300
local MAX_ALLOWED_AGE_SECONDS = 86400

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function header_lookup(headers: any, name: string): string?
    if type(headers) ~= "table" then return nil end
    local want = name:lower()
    for k, v in pairs(headers :: { [any]: any }) do
        if type(k) == "string" and k:lower() == want then
            if type(v) == "string" and trim(v) ~= "" then
                return trim(v)
            end
            if type(v) == "table" and type((v :: { any })[1]) == "string" and trim((v :: { any })[1]) ~= "" then
                return trim((v :: { any })[1])
            end
        end
    end
    return nil
end

-- Verifies a Grafana HMAC-SHA256 signature (64 hex chars, optional "sha256=" prefix).
-- When timestamp is provided, signs "<timestamp>:<payload>" per Grafana Alerting
-- HMAC webhook spec and optionally validates replay window max_age_seconds.
function M.verify_hmac_sha256(
    secret: string,
    payload: string,
    signature: string,
    timestamp: string?,
    max_age_seconds: number?
): (boolean, string?, error?)
    if type(secret) ~= "string" or secret == "" then
        return false, nil, invalid("Grafana webhook_secret is required")
    end
    if type(payload) ~= "string" then
        return false, nil, invalid("Webhook payload must be a string")
    end
    if type(signature) ~= "string" or trim(signature) == "" then
        return false, nil, invalid("Webhook signature must be a non-empty string")
    end

    local cleaned = trim(signature)
    local hex_part = cleaned:match("^[Ss][Hh][Aa]256=([0-9a-fA-F]+)$") or cleaned:match("^([0-9a-fA-F]+)$")
    if not hex_part or #hex_part ~= 64 then
        return false, "malformed_signature", nil
    end

    local signing_material = payload
    if timestamp ~= nil and trim(timestamp) ~= "" then
        local ts_str = trim(timestamp)
        local ts_num = tonumber(ts_str)
        if not ts_str:match("^%d+$") or not ts_num then
            return false, "invalid_timestamp", nil
        end
        local max_age = max_age_seconds or DEFAULT_MAX_AGE_SECONDS
        if max_age > 0 then
            local now_sec = time.now():unix()
            local delta = math.abs(now_sec - ts_num)
            if delta > max_age then
                return false, "timestamp_expired", nil
            end
        end
        signing_material = ts_str .. ":" .. payload
    end

    local expected_hex, h_err = hash.hmac_sha256(signing_material, secret)
    if h_err or type(expected_hex) ~= "string" then
        return false, nil, errors.new({ kind = errors.INTERNAL, message = "Failed to compute HMAC-SHA256 webhook signature" })
    end
    local ok = crypto.constant_time_compare((expected_hex :: string):lower(), hex_part:lower()) == true
    return ok, ok and nil or "signature_mismatch", nil
end

-- Verifies Authorization: Bearer <webhook_secret> in constant time.
function M.verify_bearer(secret: string, authorization: string): (boolean, string?, error?)
    if type(secret) ~= "string" or secret == "" then
        return false, nil, invalid("Grafana webhook_secret is required")
    end
    if type(authorization) ~= "string" or trim(authorization) == "" then
        return false, nil, invalid("Authorization header must be a non-empty string")
    end
    local provided = trim(authorization)
    local token = provided:match("^[Bb][Ee][Aa][Rr][Ee][Rr]%s+(.+)$")
    if not token or trim(token) == "" then
        return false, "malformed_authorization", nil
    end
    local ok = crypto.constant_time_compare(secret, trim(token)) == true
    return ok, ok and nil or "token_mismatch", nil
end

-- Connection-scoped verification entry called by verify_webhook_request.
function M.verify_for_connection(connection_id: any, args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local headers = type(a.headers) == "table" and (a.headers :: { [any]: any }) or nil

    local sig = type(a.signature) == "string" and trim(a.signature) ~= "" and trim(a.signature)
        or header_lookup(headers, "x-grafana-alerting-signature")
        or header_lookup(headers, "x-grafana-signature")
    local ts = type(a.timestamp) == "string" and trim(a.timestamp) ~= "" and trim(a.timestamp)
        or header_lookup(headers, "x-grafana-alerting-signature-timestamp")
        or header_lookup(headers, "x-grafana-alerting-timestamp")
        or header_lookup(headers, "x-grafana-timestamp")
    local auth_hdr = type(a.authorization) == "string" and trim(a.authorization) ~= "" and trim(a.authorization)
        or header_lookup(headers, "authorization")

    if not sig and not auth_hdr then
        return nil, invalid("Provide signature (X-Grafana-Alerting-Signature / X-Grafana-Signature) or authorization (Bearer) header")
    end

    local max_age: number? = nil
    if a.max_age_seconds ~= nil then
        if type(a.max_age_seconds) ~= "number" or a.max_age_seconds ~= math.floor(a.max_age_seconds)
            or a.max_age_seconds < 0 or a.max_age_seconds > MAX_ALLOWED_AGE_SECONDS
        then
            return nil, invalid("max_age_seconds must be an integer between 0 and " .. tostring(MAX_ALLOWED_AGE_SECONDS))
        end
        max_age = math.floor(a.max_age_seconds)
    end

    local secret, sec_err = M._config.load_webhook_config(connection_id)
    if sec_err or not secret then
        return nil, sec_err
    end

    if sig then
        if type(a.payload) ~= "string" then
            return nil, invalid("payload (raw webhook body string) is required for HMAC signature verification")
        end
        local valid, reason, v_err = M.verify_hmac_sha256(secret :: string, a.payload :: string, sig, ts, max_age)
        if v_err then return nil, v_err end
        return {
            success = true,
            valid = valid,
            method = "hmac_sha256",
            reason = reason,
        }, nil
    end

    local valid, reason, b_err = M.verify_bearer(secret :: string, auth_hdr :: string)
    if b_err then return nil, b_err end
    return {
        success = true,
        valid = valid,
        method = "bearer",
        reason = reason,
    }, nil
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Constant-time HMAC-SHA256 verification for Sentry webhook deliveries
-- (Sentry-Hook-Signature header over the raw UTF-8 request body).

local hash = require("hash")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Constant-time byte comparison to prevent timing side-channels on HMAC digests.
function M.constant_time_eq(a: string, b: string): boolean
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if #a ~= #b then return false end
    local diff = 0
    for i = 1, #a do
        local x = string.byte(a, i)
        local y = string.byte(b, i)
        if x ~= y then diff = 1 end
    end
    return diff == 0
end

-- Verifies a Sentry-Hook-Signature hex digest against raw_body using secret.
-- Never returns the expected digest or secret in outputs or errors.
function M.verify_signature(raw_body: any, signature: any, secret: any): (boolean, error?)
    if type(secret) ~= "string" or secret == "" then
        return false, errors.new({ kind = errors.INVALID, message = "Sentry connection has no webhook_secret configured" })
    end
    if type(raw_body) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "raw_body must be a string" })
    end
    local sig = trim(signature):lower()
    if #sig ~= 64 or not sig:match("^[0-9a-f]+$") then
        return false, nil
    end

    local expected, h_err = hash.hmac_sha256(raw_body, secret)
    if h_err or type(expected) ~= "string" then
        return false, errors.new({ kind = errors.INTERNAL, message = "Failed to compute Sentry webhook HMAC-SHA256" })
    end
    return M.constant_time_eq((expected :: string):lower(), sig), nil
end

return M

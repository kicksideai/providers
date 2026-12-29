-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Constant-time HMAC-SHA256 verification for PagerDuty Webhooks v3 deliveries.
-- X-PagerDuty-Signature carries comma-separated versioned digests such as:
--   v1=<64-hex>,v1=<64-hex>
-- Supports multi-key rotation without leaking the expected digest or secret.

local hash = require("hash")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Constant-time bytewise comparison to prevent timing side-channels on HMAC digests.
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

-- Verifies a PagerDuty Webhooks v3 X-PagerDuty-Signature header against raw_body
-- using webhook_secret. Evaluates every valid v1=<64-hex> token in the header
-- (supporting key rotation) using constant-time bytewise comparison.
function M.verify_signature(raw_body: any, signature_header: any, secret: any): (boolean, error?)
    if type(secret) ~= "string" or secret == "" then
        return false, errors.new({ kind = errors.INVALID, message = "PagerDuty connection has no webhook_secret configured" })
    end
    if type(raw_body) ~= "string" then
        return false, errors.new({ kind = errors.INVALID, message = "raw_body must be a string" })
    end
    if type(signature_header) ~= "string" then
        return false, nil
    end

    local header = trim(signature_header)
    if header == "" then
        return false, nil
    end

    local expected_raw, h_err = hash.hmac_sha256(raw_body, secret)
    if h_err or type(expected_raw) ~= "string" then
        return false, errors.new({ kind = errors.INTERNAL, message = "Failed to compute PagerDuty webhook HMAC-SHA256" })
    end
    local expected = string.lower(expected_raw :: string)

    local matched = false
    for part in header:gmatch("[^,]+") do
        local token = trim(part)
        local ver, hex_digest = token:match("^([Vv]%d+)=(.+)$")
        if ver and string.lower(ver) == "v1" and type(hex_digest) == "string" then
            local clean_hex = string.lower(trim(hex_digest))
            if #clean_hex == 64 and clean_hex:match("^[0-9a-f]+$") then
                if M.constant_time_eq(expected, clean_hex) then
                    matched = true
                end
            end
        end
    end

    return matched, nil
end

return M

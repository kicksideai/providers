-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Constant-time X-Twilio-Signature HMAC-SHA1 verification library for inbound
-- Twilio SMS and Voice webhooks.
--
-- Algorithm (Twilio Request Validation specification):
--   1. Start with the exact full webhook URL (scheme, host, path, query string).
--   2. If POST form parameters are present, sort parameter keys in ascending
--      lexicographical (ASCII byte) order and append each key .. value directly.
--   3. Compute raw 20-byte HMAC-SHA1 using the Twilio Auth Token as key.
--   4. Base64-encode the digest and compare against X-Twilio-Signature using
--      constant-time comparison.

local hash = require("hash")
local base64 = require("base64")
local crypto = require("crypto")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Constant-time equality comparison using Wippy crypto.constant_time_compare.
function M.constant_time_eq(a: any, b: any): boolean
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if #a == 0 or #a ~= #b then return false end
    return crypto.constant_time_compare(a, b) == true
end

-- Computes the canonical base64 HMAC-SHA1 X-Twilio-Signature for a webhook URL
-- and optional POST form params map.
function M.compute_signature(url: any, params: any?, auth_token: any): (string?, error?)
    if type(auth_token) ~= "string" or auth_token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Twilio auth_token is required to compute webhook signature" })
    end
    if type(url) ~= "string" or url == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "webhook url must be a non-empty string" })
    end

    local parts: { string } = { url }
    if params ~= nil then
        if type(params) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "webhook params must be a table when provided" })
        end
        local keys: { string } = {}
        for k, _ in pairs(params :: { [any]: any }) do
            if type(k) ~= "string" then
                return nil, errors.new({ kind = errors.INVALID, message = "webhook params keys must be strings" })
            end
            keys[#keys + 1] = k
        end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local v = (params :: { [string]: any })[k]
            if type(v) == "table" then
                -- Multi-value form fields must be a contiguous array of scalar values.
                local vt = v :: { [any]: any }
                local n = #vt
                local count = 0
                for idx, item in pairs(vt) do
                    count = count + 1
                    if type(idx) ~= "number" or idx < 1 or idx > n or math.floor(idx) ~= idx then
                        return nil, errors.new({ kind = errors.INVALID, message = "webhook param '" .. k .. "' table values must be arrays of scalars" })
                    end
                    if type(item) == "table" or type(item) == "function" or type(item) == "userdata" then
                        return nil, errors.new({ kind = errors.INVALID, message = "webhook param '" .. k .. "' array elements must be scalar values" })
                    end
                end
                if count ~= n then
                    return nil, errors.new({ kind = errors.INVALID, message = "webhook param '" .. k .. "' table values must be contiguous arrays" })
                end
                local vals: { string } = {}
                for i = 1, n do
                    vals[#vals + 1] = tostring(vt[i])
                end
                table.sort(vals)
                for _, item in ipairs(vals) do
                    parts[#parts + 1] = k
                    parts[#parts + 1] = item
                end
            elseif v ~= nil then
                parts[#parts + 1] = k
                parts[#parts + 1] = tostring(v)
            end
        end
    end

    local payload = table.concat(parts)
    local raw_mac, h_err = hash.hmac_sha1(payload, auth_token, true)
    if h_err or type(raw_mac) ~= "string" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to compute Twilio HMAC-SHA1 signature" })
    end
    local encoded = base64.encode(raw_mac :: string)
    if type(encoded) ~= "string" or encoded == "" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to base64-encode Twilio webhook signature" })
    end
    return encoded, nil
end

-- Verifies an inbound X-Twilio-Signature header in constant time against url,
-- optional POST form params, and auth_token. Never leaks the expected signature.
function M.verify_signature(url: any, params: any?, signature_header: any, auth_token: any): (boolean, error?)
    local expected, c_err = M.compute_signature(url, params, auth_token)
    if not expected then
        return false, c_err
    end
    if type(signature_header) ~= "string" then
        return false, nil
    end
    local provided = trim(signature_header)
    if provided == "" then
        return false, nil
    end
    return M.constant_time_eq(expected :: string, provided), nil
end

return M

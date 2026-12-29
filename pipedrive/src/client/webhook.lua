-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Zero-egress Pipedrive Webhooks v2 request verification.
--
-- Verification supports:
--   1. Pipedrive's native HTTP Basic authentication (Authorization: Basic <b64>)
--      compared in constant time via crypto.constant_time_compare against stored
--      webhook_secret (either "user:password" exact match or password-only match).
--   2. Shared webhook secret header (X-Pipedrive-Webhook-Secret / X-Webhook-Secret)
--      or explicit `secret` argument compared in constant time via
--      crypto.constant_time_compare.
--
-- Zero HTTP client imports and zero service imports.

local base64 = require("base64")
local crypto = require("crypto")
local config = require("config")

local M = {}
M._config = config

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function header_value(headers: any, target: string): string?
    if type(headers) ~= "table" then return nil end
    local want = target:lower()
    for k, v in pairs(headers :: { [string]: any }) do
        if type(k) == "string" and k:lower() == want then
            if type(v) == "string" then return v end
            if type(v) == "table" and type((v :: { any })[1]) == "string" then
                return (v :: { any })[1] :: string
            end
        end
    end
    return nil
end

local function constant_time_equal(expected: string, actual: string): boolean
    if #expected == 0 or #actual == 0 then return false end
    return crypto.constant_time_compare(expected, actual) == true
end

local function verify_basic_header(stored_secret: string, raw_auth: string): boolean
    local scheme, b64 = trim(raw_auth):match("^([A-Za-z]+)%s+([^%s]+)$")
    if not scheme or scheme:lower() ~= "basic" or not b64 then
        return false
    end
    if not (b64 :: string):match("^[A-Za-z0-9+/=]+$") then
        return false
    end
    local decoded, d_err = base64.decode(b64 :: string)
    if d_err or type(decoded) ~= "string" or decoded == "" then
        return false
    end
    local dec = decoded :: string
    if stored_secret:find(":", 1, true) then
        return constant_time_equal(stored_secret, dec)
    end
    local colon_pos = dec:find(":", 1, true)
    if not colon_pos then
        return false
    end
    local pass_part = dec:sub(colon_pos + 1)
    return constant_time_equal(stored_secret, pass_part)
end

function M.verify_request(stored_secret: string, args: any): ({ valid: boolean, auth_method: string? }?, error?)
    if type(stored_secret) ~= "string" or trim(stored_secret) == "" then
        return nil, invalid("Pipedrive webhook_secret is required")
    end
    if type(args) ~= "table" then
        return nil, invalid("verify_webhook_request arguments must be an object")
    end
    local a = args :: { [string]: any }
    local expected = trim(stored_secret)

    local auth_hdr: string? = nil
    if a.authorization ~= nil then
        if type(a.authorization) ~= "string" then
            return nil, invalid("authorization must be a string")
        end
        auth_hdr = trim(a.authorization)
    elseif a.headers ~= nil then
        if type(a.headers) ~= "table" then
            return nil, invalid("headers must be an object")
        end
        local h = header_value(a.headers, "authorization")
        if h and trim(h) ~= "" then
            auth_hdr = trim(h)
        end
    end

    if auth_hdr and auth_hdr ~= "" then
        local ok = verify_basic_header(expected, auth_hdr)
        return {
            valid = ok,
            auth_method = "basic",
        }, nil
    end

    local shared_hdr: string? = nil
    if a.secret ~= nil then
        if type(a.secret) ~= "string" then
            return nil, invalid("secret must be a string")
        end
        shared_hdr = trim(a.secret)
    elseif type(a.headers) == "table" then
        local h1 = header_value(a.headers, "x-pipedrive-webhook-secret")
        local h2 = header_value(a.headers, "x-webhook-secret")
        local picked = (h1 and trim(h1) ~= "") and h1 or h2
        if picked and trim(picked) ~= "" then
            shared_hdr = trim(picked)
        end
    end

    if shared_hdr and shared_hdr ~= "" then
        -- If webhook_secret is configured in HTTP Basic "user:password" form,
        -- require HTTP Basic authentication and refuse raw credential replay in shared headers.
        if expected:find(":", 1, true) then
            return {
                valid = false,
                auth_method = "shared_secret",
            }, nil
        end
        local ok = constant_time_equal(expected, shared_hdr)
        return {
            valid = ok,
            auth_method = "shared_secret",
        }, nil
    end

    return {
        valid = false,
        auth_method = nil,
    }, nil
end

function M.verify_connection_webhook(connection_id: string, args: any): (any?, error?)
    if type(args) ~= "table" then
        return nil, invalid("verify_webhook_request arguments must be an object")
    end
    local secret, s_err = M._config.load_webhook_config(connection_id)
    if s_err or not secret then
        return nil, s_err
    end
    local res, v_err = M.verify_request(secret, args)
    if v_err or not res then
        return nil, v_err
    end
    return {
        success = true,
        valid = res.valid,
        auth_method = res.auth_method,
    }, nil
end

return M

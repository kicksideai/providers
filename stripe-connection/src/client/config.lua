-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Stripe Connection endpoint allowlist and API key validation.
-- Strictly allows only https://api.stripe.com (default port 443, no userinfo,
-- no query, no fragment) to eliminate SSRF vectors.

local M = {}

M.CONNECTION_CLASS = "connection"
M.PROVIDER = "stripe-connection"
M.DEFAULT_API_BASE = "https://api.stripe.com"
M.STRIPE_VERSION = "2025-06-30.basil"

local ALLOWED_HOST = "api.stripe.com"

-- validate_api_base permits strictly https://api.stripe.com (optional trailing slash).
function M.validate_api_base(raw: unknown): (string?, string?)
    if raw == nil or raw == "" then
        return M.DEFAULT_API_BASE, nil
    end
    if type(raw) ~= "string" then
        return nil, "Stripe API base URL must be a string"
    end
    local value = raw:match("^%s*(.-)%s*$")
    if not value or value == "" then
        return M.DEFAULT_API_BASE, nil
    end
    -- Reject any control chars, whitespace, query strings, fragments, or userinfo.
    if value:find("[%c%s%?#]") then
        return nil, "Stripe API base URL must not contain whitespace, query parameters, or fragments"
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9+.-]*)://(.*)$")
    if not scheme or scheme:lower() ~= "https" then
        return nil, "Stripe API base URL must use https://"
    end
    if rest:find("@", 1, true) then
        return nil, "Stripe API base URL must not contain credentials"
    end
    local authority, path = rest:match("^([^/]+)(/.*)$")
    if not authority then
        authority, path = rest, ""
    end
    local host, port = authority:match("^([^:]+):(.*)$")
    if host then
        if port ~= "443" then
            return nil, "Stripe API base URL must use the default HTTPS port (443)"
        end
    else
        host = authority
    end
    if host:lower() ~= ALLOWED_HOST then
        return nil, "Stripe API base URL must point to https://api.stripe.com"
    end
    if path ~= "" and path ~= "/" then
        return nil, "Stripe API base URL must not include a custom path"
    end
    return M.DEFAULT_API_BASE, nil
end

-- validate_api_key checks shape and extracts account mode ("live" or "test").
-- Prefers restricted keys (rk_live_ / rk_test_) and also accepts sk_live_ / sk_test_.
function M.validate_api_key(raw: unknown): (string?, string?, string?)
    if type(raw) ~= "string" then
        return nil, nil, "Stripe connection is missing api_key"
    end
    local key = raw:match("^%s*(.-)%s*$")
    if not key or key == "" then
        return nil, nil, "Stripe connection is missing api_key"
    end
    if key:find("[%s%c]") then
        return nil, nil, "Stripe API key must not contain whitespace"
    end
    if key:match("^rk_live_[%w_]+$") or key:match("^sk_live_[%w_]+$") then
        return key, "live", nil
    end
    if key:match("^rk_test_[%w_]+$") or key:match("^sk_test_[%w_]+$") then
        return key, "test", nil
    end
    return nil, nil, "Stripe API key must start with rk_live_, rk_test_, sk_live_, or sk_test_"
end

function M.is_restricted_key(key: string): boolean
    return key:sub(1, 3) == "rk_"
end

return M

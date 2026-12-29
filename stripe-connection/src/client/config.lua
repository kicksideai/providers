-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Stripe Connection endpoint allowlist and API key validation.
-- Strictly allows only https://api.stripe.com (default port 443, no userinfo,
-- no query, no fragment) or an explicit host-configured HTTPS endpoint_api override
-- (blocking plain http://, userinfo, control chars, private/metadata targets).

local registry = require("registry")

local M = {}

M.CONNECTION_CLASS = "connection"
M.PROVIDER = "stripe-connection"
M.DEFAULT_API_BASE = "https://api.stripe.com"
M.STRIPE_VERSION = "2025-06-30.basil"

local ALLOWED_HOST = "api.stripe.com"
local ENDPOINTS_ENTRY = "kickside.stripe_connection:endpoints"

-- Optional test seam for unit tests without registry mutation.
M._endpoint_api_override = nil :: string?

local function strip_trailing_slash(url: string): string
    return (url:gsub("/+$", ""))
end

local function is_numeric_label(label: string): boolean
    return label:match("^%d+$") ~= nil or label:match("^0x[%da-f]+$") ~= nil
end

local function is_blocked_override_host(host: string): boolean
    local h = host:lower()
    if h == "" or h:sub(1, 1) == "." or h:sub(-1) == "." or h:find("..", 1, true) then
        return true
    end
    -- Reject bracketed IPv6 literals, non-DNS chars, or single-label hostnames.
    if h:sub(1, 1) == "[" or not h:find(".", 1, true) or not h:match("^[a-z0-9%.%-]+$") then
        return true
    end
    -- Reject all IPv4 forms (dotted-quad, short-form 127.1, 169.254.43518, octal 0177.0.0.1,
    -- hex 0x7f.0.0.1, single integer 2130706433) via numeric/hex TLD check.
    local last_label = h:match("([^%.]+)$") or ""
    if is_numeric_label(last_label) then
        return true
    end
    if h == "localhost"
        or h:sub(-10) == ".localhost"
        or h:sub(-6) == ".local"
        or h:sub(-9) == ".internal"
        or h:sub(-10) == ".home.arpa"
        or h == "metadata.goog"
        or h:sub(-14) == ".metadata.goog"
        or h == "instance-data"
        or h:sub(-14) == ".instance-data" then
        return true
    end
    return false
end

function M.configured_api_base(): string
    if type(M._endpoint_api_override) == "string" then
        local value = M._endpoint_api_override:match("^%s*(.-)%s*$")
        if value and value ~= "" then
            return strip_trailing_slash(value)
        end
    end
    local ok, entry = pcall(registry.get, ENDPOINTS_ENTRY)
    if ok and type(entry) == "table" then
        local raw = entry :: { data: { endpoints: { api: string? }? }?, endpoints: { api: string? }? }
        local endpoints = (type(raw.data) == "table" and raw.data.endpoints) or raw.endpoints
        if type(endpoints) == "table" and type(endpoints.api) == "string" then
            local value = endpoints.api:match("^%s*(.-)%s*$")
            if value and value ~= "" then
                return strip_trailing_slash(value)
            end
        end
    end
    return M.DEFAULT_API_BASE
end

local function validate_https_url(value: string, configured: string): (string?, string?)
    -- Reject any control chars, whitespace, backslashes, query strings, or fragments.
    if value:find("[%c%s%?#\\]") then
        return nil, "Stripe API base URL must not contain whitespace, query parameters, or fragments"
    end
    local scheme, rest = value:match("^([A-Za-z][A-Za-z0-9+.-]*)://(.*)$")
    if not scheme or not rest or rest == "" then
        return nil, "Stripe API base URL must use https://"
    end
    if scheme:lower() ~= "https" then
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
        if not port:match("^%d+$") then
            return nil, "Stripe API base URL has an invalid port"
        end
    else
        host = authority
        port = nil
    end

    if configured ~= M.DEFAULT_API_BASE and strip_trailing_slash(value) == configured then
        if is_blocked_override_host(host) then
            return nil, "Stripe API base URL override must target a public HTTPS hostname"
        end
        if path:find("..", 1, true) then
            return nil, "Stripe API base URL must not contain path traversal"
        end
        return configured, nil
    end

    if port and port ~= "443" then
        return nil, "Stripe API base URL must use the default HTTPS port (443)"
    end
    if host:lower() ~= ALLOWED_HOST then
        return nil, "Stripe API base URL must point to https://api.stripe.com"
    end
    if path ~= "" and path ~= "/" then
        return nil, "Stripe API base URL must not include a custom path"
    end
    return M.DEFAULT_API_BASE, nil
end

-- validate_api_base permits strictly https://api.stripe.com (optional trailing slash),
-- or an explicit host-configured HTTPS kickside.stripe_connection:endpoint_api override.
function M.validate_api_base(raw: unknown): (string?, string?)
    local configured = M.configured_api_base()
    if raw == nil or raw == "" then
        return validate_https_url(configured, configured)
    end
    if type(raw) ~= "string" then
        return nil, "Stripe API base URL must be a string"
    end
    local value = raw:match("^%s*(.-)%s*$")
    if not value or value == "" then
        return validate_https_url(configured, configured)
    end
    return validate_https_url(value, configured)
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

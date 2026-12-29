-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Output sanitization and Stripe secret scrubbing. Never leak API keys,
-- webhook signing secrets, or Authorization headers into logs, errors, or tools.

type JsonValue = nil | boolean | number | string | { JsonValue } | { [string]: JsonValue }
type JsonObject = { [string]: JsonValue }
type Seen = { [unknown]: boolean }

local M = {}

local REDACTED = "[redacted]"

local function normalized_key(key: unknown): string
    return tostring(key or ""):lower():gsub("[^a-z0-9]", "")
end

local function is_sensitive_key(key: unknown): boolean
    local name = normalized_key(key)
    if name == "" then return false end
    return name:find("token", 1, true) ~= nil
        or name:find("secret", 1, true) ~= nil
        or name:find("password", 1, true) ~= nil
        or name:find("apikey", 1, true) ~= nil
        or name:find("authorization", 1, true) ~= nil
        or name:find("credential", 1, true) ~= nil
        or name:find("cookie", 1, true) ~= nil
end

-- scrub_text strips Stripe key prefixes and any literal secret value from strings.
function M.scrub_text(text: unknown, secret: string?): string
    local value = tostring(text or "")
    if value == "" then return "" end
    if type(secret) == "string" and secret ~= "" then
        value = value:gsub(secret:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"), REDACTED)
    end
    value = value:gsub("[rs]k_live_[%w_]+", REDACTED)
    value = value:gsub("[rs]k_test_[%w_]+", REDACTED)
    value = value:gsub("whsec_[%w_]+", REDACTED)
    value = value:gsub("[Bb]earer%s+[%w_%-%.%+/=]+", "Bearer " .. REDACTED)
    return value
end

function M.sanitize(value: JsonValue, secret: string?, seen: Seen?): JsonValue
    if type(value) == "string" then
        return M.scrub_text(value, secret)
    end
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return "[circular]" end
    seen[value] = true

    local source = value :: JsonObject
    local out: JsonObject = {}
    for key, item in pairs(source) do
        if type(key) == "string" and is_sensitive_key(key) then
            out[key] = REDACTED
        else
            out[key] = M.sanitize(item, secret, seen)
        end
    end

    seen[value] = nil
    return out
end

function M.bound_id(value: unknown, prefix: string?): string?
    if type(value) ~= "string" then return nil end
    local trimmed = value:match("^%s*(.-)%s*$")
    if not trimmed or trimmed == "" or #trimmed > 128 then return nil end
    if not trimmed:match("^[A-Za-z0-9_%-]+$") then return nil end
    if prefix and trimmed:sub(1, #prefix) ~= prefix then return nil end
    return trimmed
end

return M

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

local function scrub_text(text: unknown): string
    local value = tostring(text or "")
    if value == "" then return "" end
    value = value:gsub("[Bb]earer%s+[%w_%-%.%+/=]+", "Bearer " .. REDACTED)
    value = value:gsub("pat%-[%w]+%-[%w%-]+", REDACTED)
    value = value:gsub("hapikey=[^%s&\"']+", "hapikey=" .. REDACTED)
    return value
end

local function sanitize(value: JsonValue, seen: Seen?): JsonValue
    if type(value) == "string" then
        return scrub_text(value)
    end
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return "[circular]" end
    seen[value] = true

    local source = value :: JsonObject
    local out: JsonObject = {}
    for key, item in pairs(source) do
        if is_sensitive_key(key) then
            out[key] = REDACTED
        else
            out[key] = sanitize(item, seen)
        end
    end

    seen[value] = nil
    return out
end

M.scrub_text = scrub_text
M.sanitize = sanitize

return M

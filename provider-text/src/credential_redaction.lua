-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local base64 = require("base64")
local json = require("json")

local M = {}

function M.new(...: any): any
    local values: {string} = {}
    local seen: {[string]: boolean} = {}
    local function add(value: string)
        if value ~= "" and not seen[value] then
            seen[value] = true
            values[#values + 1] = value
        end
    end
    for index = 1, select("#", ...) do
        local secret = select(index, ...)
        if type(secret) == "string" and secret ~= "" then
            add(secret)
            local encoded = secret:gsub("[^%w%-%_%.%~]", function(byte)
                return string.format("%%%02X", string.byte(byte))
            end)
            local lower_hex = encoded:gsub("%%(%x%x)", function(hex) return "%" .. hex:lower() end)
            add(encoded)
            add(lower_hex)
            add((encoded:gsub("%%20", "+")))
            add((lower_hex:gsub("%%20", "+")))
            local quoted = json.encode(secret)
            if quoted then add(quoted:sub(2, -2)) end
        end
    end

    local function text(value: any): string
        local input = tostring(value)
        local parts: {string} = {}
        local cursor = 1
        while true do
            local first, last
            for _, secret in ipairs(values) do
                local start_at, end_at = input:find(secret, cursor, true)
                if start_at and end_at and (not first or start_at < first or (start_at == first and end_at > last)) then
                    first, last = start_at, end_at
                end
            end
            if not first or not last then break end
            parts[#parts + 1] = input:sub(cursor, first - 1)
            parts[#parts + 1] = "[redacted]"
            cursor = last + 1
        end
        if cursor == 1 then return input end
        parts[#parts + 1] = input:sub(cursor)
        return table.concat(parts)
    end

    local function clean(value: any): any
        if type(value) == "string" then return text(value) end
        if type(value) ~= "table" then return value end
        local result, changed = {}, false
        for key, item in pairs(value) do
            local safe_key, safe_item = clean(key), clean(item)
            result[safe_key] = safe_item
            changed = changed or safe_key ~= key or safe_item ~= item
        end
        return changed and result or value
    end

    local function failure(err: any): error | string
        local message = text(err)
        if type(err) == "string" then return message end
        local details = err:details()
        local safe_details = clean(details)
        local cause = err
        if message ~= tostring(err) or safe_details ~= details then
            -- The runtime cannot edit a native error. Rebuild only a leaking
            -- cause, preserving the metadata exposed by the error contract.
            cause = errors.new({message = message, kind = err:kind(), retryable = err:retryable(), details = safe_details})
        end
        return cause
    end

    local function wrap(err: any, context: string): error
        return errors.wrap(failure(err), text(context))
    end

    local function body(raw: any): string
        if type(raw) ~= "string" or raw == "" then return "" end
        local decoded = json.decode(raw)
        if type(decoded) == "table" then
            local value = decoded :: any
            local nested = type(value.error) == "table" and value.error or {}
            local message = value.message or value.error_description or nested.message or value.error
            if type(message) == "string" and message ~= "" then return text(message) end
        end
        return text(raw)
    end
    return {text = text, value = clean, wrap = wrap, failure = failure, body = body}
end

function M.authorization(header: string?, ...: any): any
    local scheme, credential = (header or ""):match("^(%S+)%s+(.+)$")
    if not credential then return M.new(header, ...) end
    if scheme:lower() == "basic" then
        local pair = base64.decode(credential)
        local password = pair and pair:match("^[^:]*:(.*)$")
        return M.new(credential, pair, password, ...)
    end
    return M.new(credential, ...)
end

function M.url(url: string, ...: any): any
    local userinfo = url:match("^https?://([^/?#]+)@")
    if not userinfo then return M.new(...) end
    local decoded = userinfo:gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16) :: integer)
    end)
    local raw_password = userinfo:match("^[^:]*:(.*)$")
    local password = decoded:match("^[^:]*:(.*)$")
    return M.new(userinfo, decoded, raw_password, password, base64.encode(decoded), ...)
end

return M

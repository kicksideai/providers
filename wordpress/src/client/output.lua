-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local base64 = require("base64")
local types = require("types")
local M = {}

-- Bound untrusted strings without splitting a UTF-8 codepoint.
function M.bound(value: unknown, limit: number): string
    if type(value) ~= "string" then return "" end
    if #value <= limit then return value end
    local end_at = limit
    while end_at > 0 and (value:byte(end_at + 1) or 0) >= 128 and (value:byte(end_at + 1) or 0) <= 191 do
        end_at = end_at - 1
    end
    return value:sub(1, end_at)
end

function M.contains_secret(conn: types.Conn, value: string): boolean
    local secret = conn.application_password
    if type(secret) ~= "string" or secret == "" then return false end
    local compact = secret:gsub("%s+", "")
    return value:find(secret, 1, true) ~= nil
        or (compact ~= "" and value:find(compact, 1, true) ~= nil)
        or value:find(base64.encode(conn.username .. ":" .. secret), 1, true) ~= nil
        or value:find(base64.encode(conn.username .. ":" .. compact), 1, true) ~= nil
end

function M.url_contains_secret(conn: types.Conn, url: string): boolean
    local decoded = url:gsub("%%(%x%x)", function(hex: string): string
        return string.char(tonumber(hex, 16) :: number)
    end)
    return M.contains_secret(conn, url) or M.contains_secret(conn, decoded)
end

function M.visible(conn: types.Conn, value: unknown, limit: number): string
    if type(value) ~= "string" or M.contains_secret(conn, value) then return "" end
    return M.bound(value, limit)
end

function M.id(value: unknown): integer?
    local id = type(value) == "number" and math.tointeger(value) or nil
    return id and id > 0 and id or nil
end

return M

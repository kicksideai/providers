-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local base64 = require("base64")
local types = require("types")
local redaction = require("credential_redaction")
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

function M.redactor(conn: types.Conn): any
    local secret = conn.application_password
    if type(secret) ~= "string" or secret == "" then return redaction.new() end
    local compact = secret:gsub("%s+", "")
    local user = conn.username .. ":"
    return redaction.new(secret, compact, base64.encode(user .. secret), base64.encode(user .. compact))
end

function M.contains_secret(conn: types.Conn, value: string): boolean
    return M.redactor(conn).text(value) ~= value
end

function M.url_contains_secret(conn: types.Conn, url: string): boolean
    local decoded = url:gsub("%%(%x%x)", function(hex: string): string
        return string.char(tonumber(hex, 16) :: number)
    end)
    local redact = M.redactor(conn)
    return redact.text(url) ~= url or redact.text(decoded) ~= decoded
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

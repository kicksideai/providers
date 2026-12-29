-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The errors of the module, and what each of its functions asks of its caller first.
local security = require("security")
local time = require("time")

local M = {}

function M.new(kind: string, code: string, message: string, reason: string?, retry: boolean?): error
    return errors.new({ kind = kind, retryable = retry == true, message = message, details = { code = code, reason = reason } })
end

function M.invalid(field: string, message: string): error return M.new(errors.INVALID, "invalid_input", message, field) end

function M.database(): error return M.new(errors.UNAVAILABLE, "not_ready", "The database did not answer.", "database", true) end

function M.settings(cause: error?): error
    return M.new(errors.UNAVAILABLE, "not_ready", "The settings did not answer.", "settings", cause ~= nil and cause:retryable() == true)
end

function M.store(cause: error?): error
    return M.new(errors.UNAVAILABLE, "not_ready", "The store of the sign-ins did not answer.", "session_store", cause ~= nil and cause:retryable() == true)
end

-- full says that a limit is reached.
function M.full(message: string, limit: string): error
    return errors.new({ kind = errors.UNAVAILABLE, retryable = false, message = message, details = { code = "busy", limit = limit } })
end

-- confined tells that the caller has a key for some components only. A visit without a browser is in none of them.
function M.confined(): boolean
    local actor = security.actor()
    local meta = actor ~= nil and actor:meta() or nil
    return type(meta) == "table" and meta.access_filter ~= nil
end

-- person returns the id of the actor, who is a person of the app.
function M.person(): (string?, error?)
    local actor = security.actor()
    local id = actor ~= nil and actor:id() or nil
    if type(id) ~= "string" or id == "" then return nil, M.new(errors.PERMISSION_DENIED, "denied", "No security actor.", "actor") end
    return id, nil
end

function M.iso(seconds: integer): string return time.unix(seconds, 0):utc():format("2006-01-02T15:04:05Z") end

return M

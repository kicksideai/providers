-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Selects the function that runs a connection operation. Its policies decide which
-- addresses the operation reaches; the administrator setting decides the function.

local contract = require("contract")
local funcs = require("funcs")

local M = {}

local SETTINGS = "kickside.settings:settings"
local SETTING = { namespace = "kickside.openapi", key = "allow_internal_services" }

local function unreadable(reason: any): error
    return errors.new({ kind = errors.UNAVAILABLE, message = "The OpenAPI setting Allow internal services cannot be read: " .. tostring(reason) })
end

local function internal_allowed(): (boolean?, error?)
    local def, get_err = contract.get(SETTINGS)
    if not def then return nil, unreadable(get_err) end
    local settings, open_err = def:open()
    if not settings then return nil, unreadable(open_err) end
    local res, call_err = (settings :: any):get(SETTING)
    if call_err or type(res) ~= "table" then return nil, unreadable(call_err) end
    if not res.success then return nil, unreadable(res.error) end
    return res.value == true, nil
end

function M.call(operation: string, connection_id: string, args: any?, deadline: string?): (any?, error?)
    local internal, err = internal_allowed()
    if err then return nil, err end
    local target = internal and "kickside.openapi.client:execute_internal" or "kickside.openapi.client:execute"
    return funcs.call(target, {
        operation = operation,
        connection_id = connection_id,
        args = args,
        deadline = deadline,
    })
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Selects the function that runs a connection operation. Its policies decide which
-- addresses the operation reaches; the administrator setting decides the function.

local contract = require("contract")
local funcs = require("funcs")

local M = {}

local SETTINGS = "kickside.settings:settings"
local SETTING = { namespace = "kickside.openapi", key = "allow_internal_services" }

-- A setting that cannot be read counts as off.
local function internal_allowed(): boolean
    local def, get_err = contract.get(SETTINGS)
    if get_err or not def then return false end
    local settings, open_err = def:open()
    if open_err or not settings then return false end
    local res, call_err = (settings :: any):get(SETTING)
    return not call_err and type(res) == "table" and res.success == true and res.value == true
end

function M.call(operation: string, connection_id: string, args: any?, deadline: string?): (any?, error?)
    local target = internal_allowed() and "kickside.openapi.client:execute_internal" or "kickside.openapi.client:execute"
    return funcs.call(target, {
        operation = operation,
        connection_id = connection_id,
        args = args,
        deadline = deadline,
    })
end

return M

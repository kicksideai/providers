-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local delivery = require("implementation")

local function run(args: any, mode: string, action: string): any
    if type(args) ~= "table" or args.action ~= action then
        return {success = false, error = "The requested WordPress write operation is unavailable"}
    end
    local result = delivery.tool(args, mode)
    if result.success then
        return {success = true, data = result.dest_ref, replayed = result.result == "noop"}
    end
    return {success = false, error = result.error.message}
end

return {
    editor = function(args: any): any return run(args, "editor", "create_draft") end,
    publish = function(args: any): any return run(args, "publish", "publish") end,
}

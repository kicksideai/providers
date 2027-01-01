-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local process = require("process")
local time = require("time")
local GENERATION = 1
local M = { PARENT_NAME = "app.suites.telegram.live_connection.parent" }

function M.get_private_runtime_context(_id: string): (any?, error?)
    return { bot_token = "fixture-token" }, nil
end
function M.delete_webhook(_conn: any): (any?, error?)
    return { success = true, data = true }, nil
end
function M.get_updates(_conn: any, _opts: any): (any?, error?)
    local parent, lookup_err = process.registry.lookup(M.PARENT_NAME, process.registry.CONSISTENT)
    if lookup_err then return nil, lookup_err end
    local _, err = process.send(parent, "live-connection", { generation = GENERATION })
    if err then return nil, err end
    time.sleep("100ms")
    return { success = true, data = {} }, nil
end
return M

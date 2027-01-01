-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local process = require("process")
local GENERATION = 1
local M = {}
for name, member in pairs(process) do M[name] = member end
M.PARENT_NAME = "app.suites.telegram.live_connection.parent"

function M.spawn(_id: string, _host: string, _args: any): (string?, error?)
    return "dispatched", nil
end

function M.get_private_runtime_context(_id: string): (any?, error?)
    return { bot_token = "fixture-token" }, nil
end
function M.delete_webhook(_conn: any): (any?, error?)
    return { success = true, data = true }, nil
end
function M.get_updates(_conn: any, opts: any): (any?, error?)
    local parent, lookup_err = process.registry.lookup(M.PARENT_NAME, process.registry.CONSISTENT)
    if lookup_err then return nil, lookup_err end
    local _, err = process.send(parent, "live-connection", { generation = GENERATION, offset = opts.offset })
    if err then return nil, err end
    local release = process.listen("finish-poll")
    release:receive()
    return { success = true, data = { { update_id = 10, message = { chat = { type = "private" } } } } }, nil
end
return M

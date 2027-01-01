-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local process = require("process")
local channel = require("channel")
local GENERATION = 1
local M = { PARENT_NAME = "app.suites.slack.live_connection.parent" }

local function tell(message: any)
    local parent, lookup_err = process.registry.lookup(M.PARENT_NAME, process.registry.CONSISTENT)
    if lookup_err then error(lookup_err) end
    message.generation = GENERATION
    local _, err = process.send(parent, "live-connection", message)
    if err then error(err) end
end

function M.get_private_runtime_context(_id: string): (any?, error?)
    return { app_token = "xapp-fixture-token" }, nil
end
function M.open_url(_token: string): (string?, string?)
    return "wss://socket.example", nil
end
function M.connect(url: string): (any?, string?)
    tell({ connected = url })
    return { frames = channel.new(1), channel = function(client) return client.frames end }, nil
end
function M.decode(frame: any): (any?, string?)
    return frame, nil
end
function M.close(_client: any, reason: any)
    tell({ closed = reason })
end
return M

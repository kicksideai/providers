-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local process = require("process")
local channel = require("channel")
local GENERATION = 1
local RESUME_URL = "wss://resume.example"
local M = {}
for name, member in pairs(process) do M[name] = member end
M.PARENT_NAME = "app.suites.discord.live_connection.parent"

local function tell(message: any)
    local parent, lookup_err = process.registry.lookup(M.PARENT_NAME, process.registry.CONSISTENT)
    if lookup_err then error(lookup_err) end
    message.generation = GENERATION
    local _, err = process.send(parent, "live-connection", message)
    if err then error(err) end
end

function M.get_private_runtime_context(_id: string): (any?, error?)
    return { bot_token = "fixture-token" }, nil
end
function M.get_application(_conn: any): (any?, error?)
    return { success = true, data = { flags = 262144 } }, nil
end
function M.spawn(_id: string, _host: string, args: any): (string?, error?)
    tell({ message = args.event.id, addressed = args.addressed })
    return "dispatched", nil
end
function M.report(_id: string, reason: string, _message: any, _state: string?): (boolean, error?)
    tell({ health = reason })
    return true, nil
end

function M.connect(url: string): (any?, string?)
    local frames = channel.new(4)
    frames:send({ op = 10, d = { heartbeat_interval = 45000 } })
    return { url = url, frames = frames, channel = function(client) return client.frames end }, nil
end
function M.send(client: any, payload: any): string?
    if payload.op == 1 then
        client.frames:send({ op = 11 })
        return nil
    end
    tell({ op = payload.op, url = client.url, session_id = payload.d.session_id, seq = payload.d.seq })
    if payload.op == 2 then
        client.frames:send({ op = 0, s = 7, t = "READY",
            d = { session_id = "live-session", resume_gateway_url = RESUME_URL, user = { id = "bot" } } })
    elseif payload.op == 6 then
        client.frames:send({ op = 0, s = 8, t = "RESUMED", d = {} })
        client.frames:send({ op = 0, s = 9, t = "MESSAGE_CREATE", d = { id = "m1", guild_id = "g1", channel_id = "c1",
            content = "<@bot> hello", author = { id = "person" }, mentions = { { id = "bot" } } } })
    end
    return nil
end
function M.decode(frame: any): (any?, string?)
    return frame, nil
end
function M.close(_client: any, reason: any): (any?, any?)
    tell({ closed = reason })
    return true, nil
end
return M

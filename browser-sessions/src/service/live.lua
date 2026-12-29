-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tells the open screens that something changed. The message has no content: a screen reads the state again with its own access.
local contract = require("contract")
local logger = require("logger")

local M = {}

local TOPIC = "kickside.browser_sessions.changed"

local function send(user_id: string, data: any): error?
    local def, err = contract.get("kickside.contract:realtime")
    if err ~= nil or def == nil then return err or errors.new("no live messages") end
    local target, open_err = def:open()
    if open_err ~= nil or target == nil then return open_err or errors.new("the live messages did not open") end
    local result, call_err = (target :: any):notify({ user_id = user_id, topic = TOPIC, data = data })
    if call_err ~= nil then return call_err end
    if type(result) ~= "table" or result.success ~= true then return errors.new(tostring(type(result) == "table" and result.error or "no result")) end
    return nil
end

-- changed tells the owner of a browser and the person who acts. The work is stored already, so a message that fails goes to the log.
function M.changed(actor: string, owner: string?, run_id: string?)
    local people = { actor }
    if owner ~= nil and owner ~= actor then people[2] = owner end
    for _, id in ipairs(people) do
        local err = send(id, { run_id = run_id })
        if err ~= nil then logger:error("a live message was not sent", { reason = tostring(err):sub(1, 300) }) end
    end
end

return M

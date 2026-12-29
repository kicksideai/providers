-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The runs of the agents of a person, for the page.
local base64 = require("base64")
local funcs = require("funcs")
local web = require("web")

local M = {}

local FEW, MOST = 50, 200

-- ask calls the history with the access of the person, or answers the request.
local function ask(method: string, input: any): any?
    local result, err = funcs.call("kickside.browser_sessions.history:" .. method, input)
    if result == nil then return web.problem(err) end
    return result
end

function M.list()
    if web.person() == nil then return end
    local limit = math.tointeger(tonumber(web.query("limit") or FEW))
    if limit == nil or limit < 1 or limit > MOST then return web.refuse("limit is a number from 1 to " .. tostring(MOST) .. ".") end
    local result = ask("runs", { limit = limit, session = web.query("browser_id"), before = web.query("before"), icons = true })
    if result ~= nil then web.ok({ runs = result.runs, icons = result.icons, next = result.next }) end
end

function M.get()
    if web.person() == nil then return end
    local result = ask("steps", { page_id = web.param("id") })
    if result ~= nil then web.ok({ steps = result.steps, can_delete = result.can_delete, actor = result.actor }) end
end

function M.picture()
    if web.person() == nil then return end
    local step = math.tointeger(tonumber(web.param("step")))
    if step == nil or step < 1 then return web.refuse("Give the number of the step.") end
    local result = ask("picture", { page_id = web.param("id"), step = step })
    if result ~= nil then web.ok({ picture = base64.encode(result.picture), mime = result.mime }) end
end

function M.delete()
    if web.person() == nil then return end
    local result = ask("delete", { page_id = web.param("id") })
    if result ~= nil then web.ok({ deleted = result.deleted }) end
end

return M

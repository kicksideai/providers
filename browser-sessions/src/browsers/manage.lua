-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The functions of the browsers for the screen and for agents. Each works with the access of its caller.
local security = require("security")
local ctx = require("ctx")
local browsers = require("browsers")

local M = {}

local function with_actor(work: (string, any) -> (any?, error?)): (any) -> (any?, error?)
    return function(input: any): (any?, error?)
        local actor = security.actor()
        local id = actor ~= nil and actor:id() or ""
        if id == "" then return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "No security actor.", details = { code = "denied", reason = "actor" } }) end
        return work(id, type(input) == "table" and input or {})
    end
end

M.list = with_actor(function(actor: string, _input: any): (any?, error?)
    local list, err = browsers.list(actor)
    if list == nil then return nil, err end
    return { browsers = list }, nil
end)
M.get = with_actor(function(actor: string, input: any): (any?, error?) return browsers.get(actor, input.browser_id) end)

-- An agent works as its person, so it reaches these functions. Only the person says, on the screen, which steps wait for them, which
-- websites the browser may show, and what an agent is told: a page could talk an agent into changing them.
local PERSON = { steps = "the steps", sites = "the websites", note = "the words for agents" }
local function by_agent(work: (string, any) -> (any?, error?)): (any) -> (any?, error?)
    return with_actor(function(actor: string, input: any): (any?, error?)
        for field, what in pairs(PERSON) do
            if input[field] ~= nil then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Only the person changes " .. what .. ", on the page Browser.", details = { code = "denied", reason = field } })
            end
        end
        return work(actor, input)
    end)
end

M.create = by_agent(browsers.create)
M.update = by_agent(browsers.update)
M.remove = with_actor(function(actor: string, input: any): (any?, error?) return browsers.remove(actor, input.browser_id) end)

-- teardown is called by the delete job of KickSide, after KickSide has checked the person. Members have no right to call it.
function M.teardown(request: any): any
    local id = ctx.get("component_id") or (type(request) == "table" and request.component_id or nil)
    if type(id) ~= "string" or id == "" then return { success = false, error = "component_id is required" } end
    local err = browsers.erase(id)
    if err ~= nil then return { success = false, error = err:message() } end
    return { success = true }
end

return M

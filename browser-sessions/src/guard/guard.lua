-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The guard of the steps in a page (contract wippy.browser:step_guard). A page of a browser has the steps of its settings, and each other
-- page has the usual ones. A step can name a check of another module, which looks at it before the person does.
local security = require("security")
local contract = require("contract")
local logger = require("logger")
local browsers = require("browsers")
local steps = require("steps")

local M = {}

-- found returns the steps for a page, and the id of its browser.
local function found(session: any): (any, string?, error?)
    if session == nil then return steps.DEFAULTS, nil, nil end
    local actor = security.actor()
    local at, err = browsers.resolve(actor ~= nil and actor:id() or "", session, browsers.ACCESS.WRITE)
    if at == nil then return nil, nil, err end
    if at.id == nil then return steps.DEFAULTS, nil, nil end
    local config, config_err = browsers.config(at.id)
    if config == nil then return nil, nil, config_err end
    return config.steps, at.id, nil
end

function M.rules(input: any): (any?, error?)
    -- A script has no saved sign-in, so it cannot order for the person.
    if input.script == true then return { rules = {} }, nil end
    local list, _, err = found(input.session)
    if list == nil then return nil, err end
    return { rules = steps.rules(list) }, nil
end

-- decide asks the check of the step. Without one, or when it fails, the person decides.
function M.decide(input: any): (any?, error?)
    local list, browser_id, err = found(input.session)
    if list == nil then return nil, err end
    local check: string? = nil
    for _, step in ipairs(list) do
        if step.id == input.rule then check = step.check end
    end
    if check == nil then return { action = "ask" }, nil end
    local def, def_err = contract.get(steps.CHECK)
    if def_err ~= nil or def == nil then return nil, def_err end
    local target, open_err = def:open(check)
    if open_err ~= nil or target == nil then return nil, open_err end
    local asked: { [string]: any } = { browser_id = browser_id }
    for _, field in ipairs({ "page_id", "title", "kind", "control", "url", "show" }) do asked[field] = input[field] end
    local answer, answer_err = (target :: any):check(asked)
    if answer_err ~= nil or type(answer) ~= "table" then
        logger:warn("a check of a step did not answer, so the person decides", { check = check, reason = tostring(answer_err):sub(1, 300) })
        return { action = "ask" }, nil
    end
    return { action = answer.action, message = answer.message, show = answer.show }, nil
end

return M

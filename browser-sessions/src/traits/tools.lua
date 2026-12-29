-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The tools for the browsers, the sign-ins and the history. Sign-ins go through the contract of wippy/browser, so they work with each store that
-- an app chooses. Each call has the access of the person of the agent.
local base64 = require("base64")
local contract = require("contract")
local funcs = require("funcs")

local M = {}

local function invalid(message: string): error return errors.new({ kind = errors.INVALID, message = message }) end

local function sessions(): (any?, error?)
    local def, err = contract.get("wippy.browser:sessions")
    if err ~= nil or def == nil then return nil, err end
    return def:open()
end

local function text(value: any): string? return type(value) == "string" and value ~= "" and value or nil end

-- browsers and history call a function of this module with the access of the person.
local function browsers(name: string, input: any): (any?, error?)
    return funcs.call("kickside.browser_sessions.browsers:" .. name, input)
end

local function history(name: string, input: any): (any?, error?)
    return funcs.call("kickside.browser_sessions.history:" .. name, input)
end

function M.read(input: any): (any?, error?)
    local action = input.action
    if action == "list_browsers" then return browsers("list", {}) end
    if action == "get_browser" then return browsers("get", { browser_id = input.browser_id }) end
    if action == "list_sign_ins" then
        local target, err = sessions()
        if target == nil then return nil, err end
        return target:list({})
    end
    if action == "list_runs" then return history("runs", { limit = input.limit, session = text(input.session), before = text(input.before) }) end
    local page_id = text(input.run_id)
    if page_id == nil then return nil, invalid("run_id is needed, from list_runs") end
    if action == "get_run" then return history("steps", { page_id = page_id }) end
    if action ~= "get_picture" then return nil, invalid("action is not known") end
    if math.type(input.step) ~= "integer" or input.step < 1 then return nil, invalid("step is needed, from get_run") end
    local got, picture_err = history("picture", { page_id = page_id, step = input.step })
    if got == nil then return nil, picture_err end
    return { text = "The page after step " .. tostring(input.step),
        _images = { { type = "image", source = { type = "base64", mime_type = got.mime, data = base64.encode(got.picture) } } } }, nil
end

local CHANGES = { create_browser = "create", update_browser = "update", delete_browser = "remove" }

function M.manage(input: any): (any?, error?)
    local change = CHANGES[input.action]
    if change ~= nil then
        return browsers(change, { browser_id = input.browser_id, title = input.title, start_url = input.start_url, history_days = input.history_days,
            sign_in_days = input.sign_in_days, keep_sign_in = input.keep_sign_in, ask_in_inbox = input.ask_in_inbox,
            screen = input.screen, theme = input.theme, locale = input.locale, timezone = input.timezone })
    end
    if input.action == "delete_sign_in" then
        local name = text(input.name)
        if name == nil then return nil, invalid("name is needed, from list_sign_ins") end
        local target, err = sessions()
        if target == nil then return nil, err end
        return target:delete({ name = name })
    end
    if input.action ~= "delete_run" then return nil, invalid("action is not known") end
    local page_id = text(input.run_id)
    if page_id == nil then return nil, invalid("run_id is needed, from list_runs") end
    return history("delete", { page_id = page_id })
end

return M

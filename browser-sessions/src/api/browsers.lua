-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The browsers of a person over HTTP: list them, make one, read it, change it, delete it, and delete its sign-in.
local browsers = require("browsers")
local web = require("web")

local M = {}

local FIELDS = { "title", "start_url", "history_days", "sign_in_days", "keep_sign_in", "ask_in_inbox", "steps", "sites", "note", "screen", "theme", "locale", "timezone" }

function M.list()
    local actor = web.person()
    if actor == nil then return end
    local list, err = browsers.list(actor, true)
    if list == nil then return web.problem(err) end
    web.ok({ browsers = list })
end

-- defaults gives what the form for a new browser starts with.
function M.defaults()
    if web.person() == nil then return end
    local usual, err = browsers.defaults()
    if usual == nil then return web.problem(err) end
    web.ok({ defaults = usual })
end

function M.create()
    local actor = web.person()
    local input = actor ~= nil and web.body(FIELDS) or nil
    if actor == nil or input == nil then return end
    local made, err = browsers.create(actor, input)
    if made == nil then return web.problem(err) end
    web.created({ browser = made })
end

function M.get()
    local actor = web.person()
    if actor == nil then return end
    local browser, err = browsers.get(actor, web.param("id"))
    if browser == nil then return web.problem(err) end
    web.ok({ browser = browser })
end

function M.update()
    local actor = web.person()
    local input = actor ~= nil and web.body(FIELDS) or nil
    if actor == nil or input == nil then return end
    input.browser_id = web.param("id")
    local browser, err = browsers.update(actor, input)
    if browser == nil then return web.problem(err) end
    web.ok({ browser = browser })
end

function M.delete()
    local actor = web.person()
    if actor == nil then return end
    local done, err = browsers.remove(actor, web.param("id"))
    if done == nil then return web.problem(err) end
    web.ok(done)
end

-- sign_out deletes the sign-in through the contract of the browser module, so it also works with the store of an app.
function M.sign_out()
    if web.person() == nil then return end
    local done, err = web.call("sessions", "delete", { name = web.param("id") })
    if done == nil then return web.problem(err) end
    web.ok({ deleted = done.deleted })
end

return M

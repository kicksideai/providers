-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The events of a browser on its thread. An automation or a workflow can start from them. No event has a part of a page or of a sign-in.
local contract = require("contract")
local security = require("security")
local logger = require("logger")

local M = {}

local KIND = "kickside.browser_sessions:browser"
local EVENTS = "kickside.browser_sessions.events:"

-- open returns the threads with the access of the actor, after it made sure that the browser has its thread.
local function open(browser_id: string): (any, error?)
    local actor = security.actor()
    local def, err = contract.get("kickside.core:threads")
    if err ~= nil or def == nil then return nil, err or errors.new("no threads") end
    local threads, open_err = def:with_actor(actor):with_scope(security.scope()):open()
    if open_err ~= nil or threads == nil then return nil, open_err or errors.new("the threads did not open") end
    local _, ensure_err = threads:ensure_thread({ component_id = browser_id, impl_id = KIND, thread_class = "web_browser" })
    if ensure_err ~= nil then return nil, ensure_err end
    return threads, nil
end

-- start gives a new browser its thread, so an automation can wait for its first event.
function M.start(browser_id: string): error?
    local _, err = open(browser_id)
    return err
end

-- tell appends one event. The same key is stored once.
function M.tell(browser_id: string, name: string, key: string, body: any): error?
    body.schema_version, body.browser_id = 1, browser_id
    local threads, err = open(browser_id)
    if threads == nil then return err end
    local _, append_err = threads:append_events({ thread_id = browser_id, events = { {
        type = EVENTS .. name, body = body, content = { content_type = "application/json", content_mode = "inline" },
        external = { external_source = "kickside.browser_sessions", external_id = name .. ":" .. key, external_version = "1" },
    } } })
    return append_err
end

-- note is tell for work that is done already: a failure goes to the log, and the work stays done.
function M.note(browser_id: string, name: string, key: string, body: any)
    local err = M.tell(browser_id, name, key, body)
    if err ~= nil then logger:error("a browser event was not stored", { event = name, reason = tostring(err):sub(1, 300) }) end
end

return M

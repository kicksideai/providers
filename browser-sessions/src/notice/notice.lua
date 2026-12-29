-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tells that a page waits for a person (contract wippy.browser:handoff_notice): with an event on the thread of its browser, and with a card
-- in the inbox. The event has the fields of an inbox item, so an automation can pass it on as it is, and both make one item. The inbox is
-- reached by its id, so the module also works in an app without one.
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")
local logger = require("logger")
local json = require("json")
local time = require("time")
local pages = require("pages")
local request_rows = require("request_rows")
local browsers = require("browsers")
local feed = require("feed")
local live = require("live")
local types = require("types")

local M = {}

local SINK = "kickside.inbox.sink:inbox_write"
local RESUME = "kickside.browser_sessions.blocks:resume"
local ORIGIN = "kickside.browser_sessions"
local ITEM_TYPE = "kickside_browser_handoff"

-- A request that no flow waits for ends with its page, at most after this time.
local LONGEST = 43200

local TITLES = {
    challenge = "A website asks for a person", sign_in = "A website asks you to sign in",
    approval = "An agent needs your approval in the browser", other = "An agent needs you in the browser",
}

local ENDED = {
    done = "It was given back to the agent.", cancelled = "The request was cancelled.",
    expired = "Its time is over.", page_ended = "The page was closed.",
}

local function problem(reason: string): error
    return errors.new({ kind = errors.UNAVAILABLE, retryable = false, message = "The person was not told.", details = { reason = reason } })
end

local function send(exec: any, op: string, id: string, input: any): boolean
    local key = "browser-handoff:" .. id
    local answer, err = exec:call(SINK, { config = {}, sink_op = op, origin = ORIGIN, identity_key = key, idempotency_key = key .. ":" .. op .. ":" .. tostring(input.status or ""), input = input })
    if err == nil and type(answer) == "table" and answer.success == true then return true end
    local told = type(answer) == "table" and type(answer.error) == "table" and answer.error.message or nil
    logger:warn("the inbox refused a browser card", { op = op, reason = tostring(err or told or "no reason"):sub(1, 300) })
    return false
end

local function actor_id(): string?
    local actor = security.actor()
    return actor ~= nil and actor:id() or nil
end

-- question makes the card of a step that waits. The page says what it costs, so only the card has that.
local function question(input: any, shown: { any }): (string, string)
    local lines: { string } = {}
    if input.message ~= input.step.title then lines[1] = input.message end
    for _, one in ipairs(shown) do lines[#lines + 1] = one.label .. ": " .. one.text end
    lines[#lines + 1] = input.step.control ~= "" and "Nothing is pressed until you confirm." or "Nothing is sent until you confirm."
    return ("Confirm: " .. input.step.title):sub(1, 200), table.concat(lines, "\n")
end

local function installed(): boolean return registry.get(SINK) ~= nil end

-- take_down removes the card. An item of a browser is resolved, so its history stays in the inbox.
local function take_down(browser_id: string?, handoff_id: string): boolean
    if browser_id == nil then return send(funcs.new(), "delete", handoff_id, {}) end
    return send(funcs.new(), "upsert", handoff_id, { source_id = browser_id, aggregate_key = handoff_id, status = "resolved" })
end

function M.started(input: any): (any?, error?)
    local actor = actor_id()
    if actor == nil then return nil, problem("actor") end
    -- The person is already at the screen of a page that they opened there.
    if pages.has(actor, input.page_id) then return { told = true }, nil end
    local page: types.Page = pages.recall(actor, input.page_id) or { actor = actor }
    if input.session ~= nil and page.browser_id == nil then
        local at, at_err = browsers.resolve(actor, input.session, browsers.ACCESS.WRITE)
        if at == nil then return nil, at_err end
        page.browser_id = at.id
        if at.id ~= nil then page.owner = at.owner end
    end
    page = pages.change(actor, input.page_id, true, function(known: types.Page)
        known.browser_id, known.owner, known.handoff_id = page.browser_id, page.owner, input.handoff_id
    end) or page
    local row_err = request_rows.write({ actor = actor, handoff_id = input.handoff_id, page_id = input.page_id, browser_id = page.browser_id, ends = time.now():unix() + LONGEST })
    if row_err ~= nil then return nil, problem("database") end
    local text = input.message ~= "" and ("The agent says: " .. input.message) or "The agent waits until you give the page back."
    local meta = { page_id = input.page_id, handoff_id = input.handoff_id, expires_at = input.expires_at, person = actor, browser_id = page.browser_id }
    local title = TITLES[input.reason] or TITLES.other
    -- The browser asks about a step, and not the agent.
    if input.step ~= nil then title, text = question(input, input.step.show) end
    -- The same component as in the inbox, for a chat or for any place that shows components.
    local card = { tag = "kickside-browser", title = title, props = { ["data-meta"] = tostring(json.encode(meta)) } }
    local item: { [string]: any } = { item_type = ITEM_TYPE, title = title, content = text, priority = "high", source_id = input.handoff_id, metadata = meta }
    local to_inbox = true
    if page.browser_id ~= nil then
        local config, config_err = browsers.config(page.browser_id)
        if config == nil then return nil, config_err end
        to_inbox = config.ask_in_inbox
        local name, name_err = browsers.title(page.browser_id)
        if name == nil then return nil, name_err end
        if name ~= "" then item.title = (name .. ": " .. (input.step ~= nil and input.step.title .. "?" or title)):sub(1, 200) end
        card.title = item.title
        item.source_id, item.aggregate_key, item.status = page.browser_id, input.handoff_id, "pending"
        local body: { [string]: any } = { handoff_id = input.handoff_id, page_id = input.page_id, reason = input.reason, message = input.message, person = actor,
            expires_at = input.expires_at, card = card }
        for field, value in pairs(item) do body[field] = value end
        if input.step ~= nil then _, body.content = question(input, {}) end
        local event_err = feed.tell(page.browser_id, "help.requested", input.handoff_id, body)
        if event_err ~= nil then
            logger:error("a browser event was not stored", { event = "help.requested", reason = tostring(event_err):sub(1, 300) })
            if not to_inbox then return nil, problem("thread") end
        end
    end
    if to_inbox then
        if not installed() then return nil, problem("no_inbox") end
        if not send(funcs.new(), "upsert", input.handoff_id, item) then return nil, problem("inbox") end
    end
    -- The person can be faster than the card: they see the page on the screen, too.
    if pages.over(actor, input.handoff_id) ~= nil and to_inbox then take_down(page.browser_id, input.handoff_id) end
    live.changed(actor, page.owner)
    return { told = true, card = card }, nil
end

-- ended takes the card down. A card that is not there is no error.
function M.ended(input: any): (any?, error?)
    local actor = actor_id()
    if actor == nil then return nil, problem("actor") end
    pages.set_over(actor, input.handoff_id, input.outcome)
    if pages.has(actor, input.page_id) then return { told = true }, nil end
    -- The end can come twice, and only one of them takes the request from the page.
    local wait: types.Wait? = nil
    local mine = false
    local page = pages.change(actor, input.page_id, false, function(known: types.Page)
        wait, mine = nil, known.handoff_id == input.handoff_id
        if known.wait ~= nil and known.wait.handoff_id == input.handoff_id then wait, known.wait = known.wait, nil end
        if mine then known.handoff_id = nil end
    end)
    local browser_id = page ~= nil and page.browser_id or nil
    -- The app started again: only the row knows the request.
    if page == nil then
        local row, row_err = request_rows.read(actor, input.handoff_id)
        if row_err ~= nil then return nil, problem("database") end
        if row then
            browser_id = row.browser_id
            if row.dataflow_id ~= nil and row.signal_id ~= nil then
                wait = { dataflow_id = row.dataflow_id, signal_id = row.signal_id, page_id = row.page_id, handoff_id = row.handoff_id, ends = row.ends }
            end
        end
    end
    local told = true
    if wait ~= nil then
        local _, resume_err = funcs.call(RESUME, { wait = wait, outcome = input.outcome })
        -- A flow whose own time is over needs no word. Before that, the row stays, and the upkeep tells it again.
        if resume_err ~= nil and time.now():unix() < wait.ends then
            told = false
            logger:warn("a flow did not go on after a browser page", { reason = tostring(resume_err):sub(1, 300) })
        end
    end
    if mine and browser_id ~= nil then
        feed.note(browser_id, "help.ended", input.handoff_id, { handoff_id = input.handoff_id, page_id = input.page_id, outcome = input.outcome, person = actor,
            title = "A browser page no longer waits for you", content = ENDED[input.outcome],
            source_id = browser_id, aggregate_key = input.handoff_id, status = "resolved" })
    end
    -- After a restart, only the card itself knows its browser.
    if browser_id == nil and type(input.browser_id) == "string" then browser_id = input.browser_id end
    live.changed(actor, page ~= nil and page.owner or nil)
    if installed() and not take_down(browser_id, input.handoff_id) then return nil, problem("inbox") end
    if told and request_rows.delete(actor, input.handoff_id) ~= nil then return nil, problem("database") end
    return { told = true }, nil
end

return M

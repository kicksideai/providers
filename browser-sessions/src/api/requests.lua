-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The pages that wait for a person: take one over, act on it, and give it back. A person also opens one to sign in. Each function uses the
-- contracts of wippy/browser as the person who is signed in to the app, so each person reaches only their own pages.
local base64 = require("base64")
local time = require("time")
local registry = require("registry")
local pages = require("pages")
local web = require("web")
local notice = require("notice")
local browsers = require("browsers")
local problems = require("problems")

local M = {}

-- The longest time that a handoff takes. The life of the page ends it earlier, and the person can ask for more.
-- A person looks at the button, so they learn soon that no place is free.
local OPEN_WAIT = 2
local SIGN_IN_SECONDS = 43200
-- A page of the screen with no handoff is left over after this time.
local START_SECONDS = 180
local problem, refuse, ok, call, person = web.problem, web.refuse, web.ok, web.call, web.person

-- body reads a request about one page that waits. Its address names the request.
local function body(fields: { string }): any?
    local input = web.body(fields)
    if input ~= nil then input.handoff_id = web.param("id") end
    return input
end

local function close(actor: string, page_id: string)
    call("browser", "close", { page_id = page_id })
    pages.set(actor, page_id, nil)
end

-- plain leaves the parameters out of the address of a step. They can hold a secret.
local function plain_step(step: any)
    if type(step) == "table" then step.url = tostring(step.url):gsub("[?#].*$", "") end
end

-- origin is the site of an address, without its path and its parameters. They can hold a secret.
local function origin(url: string): string
    local scheme, host = url:match("^(https?://)([^/?#]+)")
    if scheme ~= nil then return scheme .. host:gsub("^.*@", "") end
    return url:match("^(%a[%w+.-]*:)") or ""
end

-- timed tells whether a flow waits for the page. A flow has its own time, and the request ends with it.
local function timed(actor: string, page_id: any, handoff_id: any): boolean
    local page = type(page_id) == "string" and pages.recall(actor, page_id) or nil
    return page ~= nil and page.wait ~= nil and page.wait.handoff_id == handoff_id
end

function M.list()
    local actor = person()
    if actor == nil then return end
    local open, err = call("handoff", "list", {})
    if open == nil then return problem(err) end
    local own = pages.all(actor)
    local live: { [string]: boolean } = {}
    for _, one in ipairs(open.handoffs) do
        live[one.page_id] = true
        one.own = own[one.page_id] ~= nil
        one.can_extend = not timed(actor, one.page_id, one.handoff_id)
        one.browser = nil
        plain_step(one.step)
    end
    -- A page of the screen whose handoff is over has no use.
    local now = time.now():unix()
    for id, one in pairs(own) do
        if not live[id] and (one.handoff_id ~= nil or now - one.at > START_SECONDS) then close(actor, id) end
    end
    if #open.handoffs == 0 then return ok({ requests = open.handoffs }) end
    local all, all_err = browsers.list(actor)
    if all == nil then return problem(all_err) end
    local by_session: { [string]: any } = {}
    for _, browser in ipairs(all) do
        by_session[browser.session] = browser
        by_session[browser.browser_id] = browser
    end
    for _, one in ipairs(open.handoffs) do
        local browser = one.session ~= nil and by_session[one.session] or nil
        if browser ~= nil then
            one.browser_id, one.title = browser.browser_id, browser.title
        end
    end
    ok({ requests = open.handoffs })
end

-- site_name makes the name of a session from an address, such as shop.example.
local function site_name(url: string): string?
    local host = url:match("^https?://([%w.-]+)")
    return host ~= nil and host:lower():gsub("^www%.", ""):sub(1, 64) or nil
end

-- start opens a website for the person: the start page of a browser, or an address with a name for its sign-in. With fresh, the website does
-- not know the person yet, and the old sign-in stays until the new one is saved.
function M.start()
    local actor = person()
    local input = actor ~= nil and web.body({ "url", "name", "browser_id", "fresh" }) or nil
    if actor == nil or input == nil then return end
    if input.browser_id ~= nil then
        local browser, browser_err = browsers.get(actor, input.browser_id)
        if browser == nil then return problem(browser_err) end
        input.name = browser.session
        if input.url == nil or input.url == "" then input.url = browser.start_url end
        if input.url == "" then return refuse("Give this browser a start page first.") end
    end
    local address, address_err = browsers.address(input.url)
    if address == nil then return problem(address_err) end
    input.url = address
    local name = input.name
    if name == nil or name == "" then name = site_name(input.url) end
    local page, err = call("browser", "open", { url = input.url, session = name, fresh = input.fresh == true, wait_seconds = OPEN_WAIT })
    if page == nil then return problem(err) end
    pages.set(actor, page.page_id, { at = time.now():unix() })
    local handoff, handoff_err = call("control", "handoff", { page_id = page.page_id, reason = "sign_in", message = "", max_seconds = SIGN_IN_SECONDS })
    if handoff == nil then
        close(actor, page.page_id)
        return problem(handoff_err)
    end
    pages.set(actor, page.page_id, { at = time.now():unix(), handoff_id = handoff.handoff_id })
    web.created({ request = { page_id = page.page_id, handoff_id = handoff.handoff_id, reason = "sign_in", message = "", expires_at = handoff.expires_at, session = name, own = true, can_extend = true } })
end

-- asked reads which tab of which page a GET is about.
local function asked(): any
    return { page_id = web.query("page_id") or "", handoff_id = web.param("id"), tab = math.tointeger(tonumber(web.query("tab"))) }
end

-- controls gives the names of the buttons and the fields, for a person who does not see the picture.
function M.controls()
    if person() == nil then return end
    local found, err = call("handoff", "controls", asked())
    if found == nil then return problem(err) end
    ok(found)
end

function M.view()
    if person() == nil then return end
    local seen, err = call("handoff", "view", asked())
    if seen == nil then return problem(err) end
    for _, tab in ipairs(seen.tabs) do tab.url = origin(tab.url) end
    plain_step(seen.step)
    -- The contract gives bytes, and JSON takes text.
    if seen.picture ~= nil then seen.picture = base64.encode(seen.picture) end
    ok(seen)
end

function M.input()
    local input = person() ~= nil and body({ "page_id", "kind", "tab", "x", "y", "button", "count", "dx", "dy", "text", "key", "ref", "index", "value", "attached", "accept", "path" }) or nil
    if input == nil then return end
    local done, err = call("handoff", "input", input)
    if done == nil then return problem(err) end
    ok({})
end

-- attach takes a part of a file for the page. JSON takes text, and the contract takes bytes.
function M.attach()
    local input = person() ~= nil and body({ "page_id", "file", "mime", "data", "offset", "selection" }) or nil
    if input == nil then return end
    local bytes, bad = nil, nil
    if type(input.data) == "string" then bytes, bad = base64.decode(input.data) end
    if bytes == nil or bad ~= nil then return refuse("data is not a part of a file.") end
    input.data = bytes
    local taken, err = call("handoff", "attach", input)
    if taken == nil then return problem(err) end
    ok(taken)
end

-- extend gives the person the life of the page again, from now.
function M.extend()
    local actor = person()
    local input = actor ~= nil and body({ "page_id" }) or nil
    if actor == nil or input == nil then return end
    if timed(actor, input.page_id, input.handoff_id) then
        return problem(problems.new(errors.CONFLICT, "busy", "A workflow waits for this page, and its time cannot be longer.", "workflow_time"))
    end
    local given, err = call("handoff", "extend", input)
    if given == nil then return problem(err) end
    local own = pages.all(actor)[input.page_id]
    if own ~= nil then pages.set(actor, input.page_id, own) end
    ok({ expires_at = given.expires_at })
end

function M.finish()
    local actor = person()
    local input = actor ~= nil and body({ "page_id", "outcome", "save_session" }) or nil
    if actor == nil or input == nil then return end
    local done, err = call("handoff", "finish", input)
    if done == nil then return problem(err) end
    if pages.has(actor, input.page_id) then close(actor, input.page_id) end
    ok({ outcome = done.outcome, session = done.session })
end

-- tidy takes down the card of a handoff that nobody ended, for example after a restart of the app.
function M.tidy()
    local actor = person()
    local input = actor ~= nil and body({ "page_id", "person", "browser_id" }) or nil
    if actor == nil or input == nil then return end
    -- An automation can bring the card to somebody else. Only the person of the page can act on it, and end it.
    if input.person ~= nil and input.person ~= actor then return ok({ over = false, other = true }) end
    if type(input.page_id) ~= "string" then return refuse("Give the page of the request.") end
    local open, err = call("handoff", "list", {})
    if open == nil then return problem(err) end
    for _, one in ipairs(open.handoffs) do
        if one.handoff_id == input.handoff_id then return ok({ over = false }) end
    end
    -- The person can have answered at another device. An older end is not known any more.
    local outcome = pages.over(actor, input.handoff_id)
    local _, end_err = notice.ended({ page_id = input.page_id, handoff_id = input.handoff_id, outcome = outcome or "expired", browser_id = input.browser_id })
    if end_err ~= nil then return problem(end_err) end
    ok({ over = true, outcome = outcome })
end

return M

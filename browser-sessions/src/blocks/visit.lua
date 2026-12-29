-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The block "Visit a website": opens a page in a browser, does its steps, reads it and closes it. When the page needs a person, it stays
-- open, and the output is the input of the block "Wait for a person in the browser", whose output goes on here.
local funcs = require("funcs")
local time = require("time")
local calls = require("calls")

local M = {}

local BROWSER = "wippy.browser:browser"
-- A website that ended a sign-in shows its form in place of the page.
local SIGN_IN_FIELD = "input[type=password], input[autocomplete~=username] >> visible=true >> nth=0"
local MOST_TEXT = 200000
local USUAL_TEXT = 20000
-- A new version of the browser is built at its first use, and that takes some minutes.
local INSTALL_SECONDS = 600
local INSTALL_LOOK = "5s"
-- What became of a step that a person has decided.
local GONE_ON = { pressed = true, by_person = true }

type Visit = { page_id: string, steps: { any }, results: { any } }
type Stop = { reason: string, message: string, handoff_id: string?, steps: { any } }

local function denied(reason: string, message: string): error
    return errors.new({ kind = errors.PERMISSION_DENIED, retryable = false, message = message, details = { code = "denied", reason = reason } })
end

local function rest(steps: { any }, from: integer): { any }
    local out: { any } = {}
    for i = from, #steps do out[#out + 1] = steps[i] end
    return out
end

-- target returns the address of the page, and whether a person has to sign in first.
local function target(input: any, config: any, browser_id: string?): (string?, boolean, error?)
    local url = calls.text(input.url) or calls.text(config.url)
    local signs_in = false
    if browser_id ~= nil and (url == nil or config.sign_in == true) then
        local browser, err = funcs.call("kickside.browser_sessions.browsers:get", { browser_id = browser_id })
        if browser == nil then return nil, false, err end
        url = url or calls.text(browser.start_url)
        signs_in = config.sign_in == true and browser.signed_in ~= true
    end
    if url == nil then return nil, false, calls.invalid("url", "Give an address, or a browser with a start page.") end
    return url, signs_in, nil
end

local function open(input: any, config: any, steps: { any }): (Visit?, Stop?, error?)
    local browser_id = calls.text(input.browser_id) or calls.text(config.browser_id)
    local url, signs_in, url_err = target(input, config, browser_id)
    if url == nil then return nil, nil, url_err end
    local page, err = calls.open({ url = url, session = browser_id })
    local most = time.now():unix() + INSTALL_SECONDS
    while page == nil and err ~= nil and calls.map(err:details()).reason == "installing" and time.now():unix() < most do
        time.sleep(INSTALL_LOOK)
        page, err = calls.open({ url = url, session = browser_id })
    end
    if page == nil then return nil, nil, err end
    local visit: Visit = { page_id = page.page_id, steps = steps, results = {} }
    if page.challenge == true then return visit, { reason = "challenge", message = "The website asks for a person.", steps = steps }, nil end
    if config.sign_in == true and not signs_in then
        local asks, asks_err = calls.call(BROWSER, "call", { page_id = visit.page_id, fn = "Page.isVisible", args = { SIGN_IN_FIELD } })
        if asks == nil then return visit, nil, asks_err end
        signs_in = asks.value == true
    end
    if signs_in then return visit, { reason = "sign_in", message = "Sign in, and press Done.", steps = steps }, nil end
    return visit, nil, nil
end

-- go_on takes the page that a person had. A step that they let go is not done twice.
local function go_on(input: any, steps: { any }): (Visit, error?)
    local visit: Visit = { page_id = input.page_id, steps = steps, results = {} }
    local handoff_id = calls.text(input.handoff_id)
    if handoff_id == nil then return visit, nil end
    local outcome, step = calls.text(input.outcome), calls.text(input.step)
    if step == nil then
        local event, err = calls.ended(visit.page_id, handoff_id)
        if event == nil then return visit, err end
        outcome, step = event.outcome, event.step
    end
    if outcome ~= "done" then return visit, denied("person", "The person did not finish the request.") end
    if step == "refused" or step == "gone" then return visit, denied(step, "The step that waited for the person was not done.") end
    if step ~= nil and GONE_ON[step] then visit.steps = rest(steps, 2) end
    return visit, nil
end

-- act does the steps. A step that a rule of the app lets go counts once.
local function act(visit: Visit): (Stop?, error?)
    local again = false
    while #visit.steps > 0 do
        local done, err = calls.call(BROWSER, "steps", { page_id = visit.page_id, steps = visit.steps, stop_on_error = true })
        if done == nil then return nil, err end
        local failed: any = nil
        for _, result in ipairs(done.results) do
            if result.ok ~= true then
                failed = result.error
                break
            end
            visit.results[#visit.results + 1] = { value = result.value, text = result.text }
            visit.steps = rest(visit.steps, 2)
            again = false
        end
        if failed == nil then return nil, nil end
        local details = calls.map(failed.details)
        if details.reason == "confirmation" and details.state == "asked" then
            return { reason = "approval", message = failed.message, handoff_id = details.handoff_id, steps = visit.steps }, nil
        elseif details.reason == "confirmation" and details.state == "done" then
            visit.results[#visit.results + 1] = { text = "Done." }
            visit.steps = rest(visit.steps, 2)
            again = false
        elseif details.reason == "confirmation" and details.state == "allowed" and not again then
            again = true
        elseif done.challenge == true then
            -- The check stands where the step wanted to go on.
            return { reason = "challenge", message = "The website asks for a person.", steps = visit.steps }, nil
        else
            details.code, details.step = failed.code, #visit.results + 1
            return nil, errors.new({ kind = errors.INVALID, retryable = failed.retryable == true, details = details,
                message = "Step " .. tostring(#visit.results + 1) .. ": " .. tostring(failed.message) })
        end
    end
    return nil, nil
end

-- cut ends a text at a whole letter.
local function cut(text: string, most: integer): (string, boolean)
    if #text <= most then return text, false end
    local last = most
    while last > 0 and (text:byte(last + 1) or 0) & 0xC0 == 0x80 do last = last - 1 end
    return text:sub(1, last), true
end

local function look(visit: Visit, config: any): (any?, Stop?, error?)
    local out: { [string]: any } = { state = "done", results = visit.results }
    local challenge = false
    local function get(fn: string, args: { any }?): (any?, error?)
        local got, err = calls.call(BROWSER, "call", { page_id = visit.page_id, fn = fn, args = args })
        if got == nil then return nil, err end
        challenge = challenge or got.challenge == true
        return got.value, nil
    end
    for field, fn in pairs({ url = "Page.url", title = "Page.title" }) do
        local value, err = get(fn)
        if err ~= nil then return nil, nil, err end
        out[field] = value or ""
    end
    if challenge then return nil, { reason = "challenge", message = "The website asks for a person.", steps = {} }, nil end
    local kind = config.read or "text"
    if kind == "text" then
        local text, err = get("Page.innerText", { calls.text(config.selector) or "body" })
        if err ~= nil then return nil, nil, err end
        out.text, out.cut = cut(tostring(text or ""), math.min(config.max_length or USUAL_TEXT, MOST_TEXT))
    elseif kind == "structure" then
        local got, err = calls.call(BROWSER, "tool", { page_id = visit.page_id, name = "browser_snapshot", args = {} })
        if got == nil then return nil, nil, err end
        out.text, out.cut = cut(tostring(got.text or ""), math.min(config.max_length or USUAL_TEXT, MOST_TEXT))
    end
    return out, nil, nil
end

function M.visit(args: any): (any?, error?)
    local input, config = calls.map(calls.map(args).input), calls.map(calls.map(args).config)
    -- The steps that come in win, also when none is left: a flow that comes back to this step repeats nothing.
    local steps: { any } = input.steps or config.steps or {}
    local visit: Visit?, stop: Stop?, err: error? = nil, nil, nil
    if calls.text(input.page_id) ~= nil then
        visit, err = go_on(input, steps)
    else
        visit, stop, err = open(input, config, steps)
    end
    if visit == nil then return nil, err end
    if err == nil and stop == nil then stop, err = act(visit) end
    local out: any = nil
    if err == nil and stop == nil then out, stop, err = look(visit, config) end
    if err ~= nil then
        -- The first problem is the one that the flow gets.
        calls.close(visit.page_id)
        return nil, err
    end
    if stop ~= nil then
        return { state = "person", page_id = visit.page_id, reason = stop.reason, message = stop.message, handoff_id = stop.handoff_id, steps = stop.steps, results = visit.results }, nil
    end
    if config.keep_open == true then
        out.page_id = visit.page_id
        return out, nil
    end
    local close_err = calls.close(visit.page_id)
    if close_err ~= nil then return nil, close_err end
    return out, nil
end

return M

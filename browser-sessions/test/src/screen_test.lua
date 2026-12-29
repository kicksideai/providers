-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The screen over HTTP with real Chromium: a sign-in that the person starts, and a page that an agent gives to the person.
local test = require("test")
local time = require("time")
local uuid = require("uuid")
local base64 = require("base64")
local helper = require("helper")

-- New people in each run, so nothing of an earlier run is theirs.
local RUN = uuid.v4()
local ALICE, BOB = "alice-" .. RUN, "bob-" .. RUN
local SHOP = "http://shop.test/"
local BUTTON = { x = 40, y = 20 }

local function ask(actor: string?, method: string, path: string, body: any?, want: integer?): any
    local status, answer = helper.http(actor, method, path, body)
    if status ~= (want or 200) then error(path .. ": " .. tostring(status) .. " " .. tostring(answer and answer.error) .. " " .. tostring(answer and answer.reason)) end
    return answer
end

local function requests(actor: string): { any } return ask(actor, "GET", "/browser-requests").requests end
local function browsers(actor: string): { any } return ask(actor, "GET", "/browsers").browsers end
local function runs(actor: string, browser_id: string?): { any }
    return ask(actor, "GET", "/browser-runs" .. (browser_id ~= nil and "?browser_id=" .. browser_id or "")).runs
end

-- act does one thing with a page that waits.
local function act(actor: string, one: any, what: string, body: any?, want: integer?): any
    local sent: any = { page_id = one.page_id }
    for k, v in pairs(body or {}) do sent[k] = v end
    return ask(actor, "POST", "/browser-requests/" .. one.handoff_id .. "/" .. what, sent, want)
end

local function view(actor: string, one: any, want: integer?): any
    return ask(actor, "GET", "/browser-requests/" .. one.handoff_id .. "/view?page_id=" .. one.page_id, nil, want)
end

local function start(actor: string): any
    for _ = 1, 240 do
        local status, answer = helper.http(actor, "POST", "/browser-requests", { url = SHOP })
        if status == 201 then return answer.request end
        if answer.reason ~= "installing" then error("start: " .. tostring(answer.error)) end
        time.sleep("2s")
    end
    error("Chromium is not installed after 8 minutes")
end

-- same compares two lists of plain values.
local function same(got: { any }, want: { any })
    for i = 1, math.max(#got, #want) do test.eq(got[i], want[i]) end
end

local run = test.run_cases(function()
    test.describe("the screen", function()
        test.it("a person signs in on the screen, and later pages are signed in", function()
            helper.execute("DELETE FROM kickside_browser_sessions")
            test.eq((helper.http(nil, "GET", "/browser-requests")), 401)
            ask(ALICE, "POST", "/browser-requests", { url = "file:///etc/passwd" }, 400)
            local one = start(ALICE)
            same({ one.session, one.own, #helper.inbox(ALICE) }, { "shop.test", true, 0 })
            test.eq(requests(ALICE)[1].handoff_id, one.handoff_id)
            test.eq(#requests(BOB), 0)
            view(BOB, one, 404)
            act(BOB, one, "finish", { outcome = "done" }, 404)
            local seen = view(ALICE, one)
            same({ seen.mime, seen.tabs[1].url, seen.tabs[1].title }, { "image/jpeg", "http://shop.test", "Shop" })
            test.eq(seen.picture:sub(1, 4), "/9j/")
            act(BOB, one, "extend", nil, 404)
            local later = act(ALICE, one, "extend").expires_at
            test.is_true(later > one.expires_at)
            test.eq(view(ALICE, one).expires_at, later)
            act(ALICE, one, "input", { kind = "click", x = BUTTON.x, y = BUTTON.y })
            for _ = 1, 50 do
                if view(ALICE, one).tabs[1].title == "Signed in" then break end
                time.sleep("100ms")
            end
            test.eq(act(ALICE, one, "finish", { outcome = "done", save_session = true }).session, "shop.test")
            local after = browsers(ALICE)
            same({ #requests(ALICE), after[1].name, after[1].signed_in, #browsers(BOB) }, { 0, "shop.test", true, 0 })
            local again = start(ALICE)
            -- A person who does not see the picture has the names.
            local at = "/browser-requests/" .. again.handoff_id .. "/controls?page_id=" .. again.page_id
            ask(BOB, "GET", at, nil, 404)
            local named = ask(ALICE, "GET", at).controls
            same({ #named, named[1].role, named[1].name }, { 1, "button", "Sign in" })
            act(ALICE, again, "input", { kind = "press", ref = named[1].ref })
            for _ = 1, 50 do
                if view(ALICE, again).tabs[1].title == "Signed in" then break end
                time.sleep("100ms")
            end
            test.eq(view(ALICE, again).tabs[1].title, "Signed in")
            act(ALICE, again, "finish", { outcome = "cancelled" })
            -- The old sign-in stays until the person saves the new one.
            local function account(fresh: boolean?): any
                return ask(ALICE, "POST", "/browser-requests", { url = SHOP .. "account", name = "shop.test", fresh = fresh }, 201).request
            end
            local anew = account(true)
            test.eq(view(ALICE, anew).tabs[1].title, "Signed out")
            act(ALICE, anew, "finish", { outcome = "cancelled" })
            local kept = account()
            test.eq(view(ALICE, kept).tabs[1].title, "Signed in")
            act(ALICE, kept, "finish", { outcome = "cancelled" })
            anew = account(true)
            act(ALICE, anew, "finish", { outcome = "done", save_session = true })
            local replaced = account()
            test.eq(view(ALICE, replaced).tabs[1].title, "Signed out")
            act(ALICE, replaced, "finish", { outcome = "cancelled" })
            anew = start(ALICE)
            act(ALICE, anew, "input", { kind = "click", x = BUTTON.x, y = BUTTON.y })
            for _ = 1, 50 do
                if view(ALICE, anew).tabs[1].title == "Signed in" then break end
                time.sleep("100ms")
            end
            act(ALICE, anew, "finish", { outcome = "done", save_session = true })
        end)

        test.it("a person gives a file of their device to the page", function()
            local one = ask(ALICE, "POST", "/browser-requests", { url = SHOP .. "file", name = "file.test" }, 201).request
            local part = { file = "bill.txt", mime = "text/plain", data = base64.encode("made-up "), offset = 0 }
            act(ALICE, one, "attach", part, 422)
            act(ALICE, one, "input", { kind = "click", x = BUTTON.x, y = BUTTON.y })
            local choice: any = nil
            for _ = 1, 50 do
                choice = view(ALICE, one).choice
                if choice ~= nil then break end
                time.sleep("100ms")
            end
            test.eq(choice.file.multiple, false)
            act(BOB, one, "attach", part, 404)
            act(ALICE, one, "attach", { file = "bill.txt", data = "???" }, 400)
            test.eq(act(ALICE, one, "attach", part).bytes, 8)
            test.eq(act(ALICE, one, "attach", { file = "bill.txt", data = base64.encode("bill"), offset = 8 }).bytes, 12)
            act(ALICE, one, "input", { kind = "choose", attached = true })
            for _ = 1, 50 do
                if view(ALICE, one).tabs[1].title ~= "File" then break end
                time.sleep("100ms")
            end
            test.eq(view(ALICE, one).tabs[1].title, "bill.txt made-up bill")
            act(ALICE, one, "finish", { outcome = "cancelled" })
        end)

        test.it("a page that asks for a human tells the agent, shows its place, and the way of the hand solves it", function()
            helper.execute("DELETE FROM kickside_browser_run_steps")
            helper.execute("DELETE FROM kickside_browser_runs")
            local page = assert(helper.browser(ALICE, "open", { url = SHOP .. "check" }))
            test.eq(page.challenge, true)
            local given = assert(helper.browser(ALICE, "handoff", { page_id = page.page_id, reason = "challenge" }))
            test.eq(given.card.tag, "kickside-browser")
            local one = requests(ALICE)[1]
            local seen = view(ALICE, one)
            local box = seen.focus
            test.ok(box.width > 320 and box.width < 500 and box.height < 300)
            -- The margin of the box is 24. The field and the slider stand inside it.
            act(ALICE, one, "input", { kind = "click", x = box.x + 80, y = box.y + 24 + 80 })
            act(ALICE, one, "input", { kind = "type", text = "HELLO" })
            local y = box.y + box.height - 24 - 36
            local from = box.x + 24 + 30
            act(ALICE, one, "input", { kind = "move", x = from, y = y })
            act(ALICE, one, "input", { kind = "down" })
            local path: { any } = {}
            for i = 1, 12 do path[i] = { x = from + i * 24, y = y + i % 3, ms = i * 20 } end
            act(ALICE, one, "input", { kind = "move", x = from + 288, y = y, path = path })
            act(ALICE, one, "input", { kind = "up" })
            local after = view(ALICE, one)
            test.eq(after.tabs[1].title, "Passed")
            test.is_nil(after.focus)
            act(ALICE, one, "finish", { outcome = "done" })
            assert(helper.browser(ALICE, "await", { page_id = page.page_id, wait_id = given.wait_id }))
            test.is_nil(assert(helper.browser(ALICE, "tool", { page_id = page.page_id, name = "browser_snapshot", args = {} })).challenge)
            helper.browser(ALICE, "close", { page_id = page.page_id })

            local all = runs(ALICE)
            same({ #all, all[1].title, all[1].ended, #runs(BOB) }, { 1, "Check", true, 0 })
            local kinds: { string } = {}
            for i, step in ipairs(ask(ALICE, "GET", "/browser-runs/" .. page.page_id).steps) do
                kinds[i] = step.kind
                -- Nothing that the person did is in the history.
                test.is_false(string.find(tostring(step.detail), "HELLO", 1, true) ~= nil)
            end
            same(kinds, { "open", "handoff", "handoff_ended", "tool", "close" })
            test.eq(ask(ALICE, "GET", "/browser-runs/" .. page.page_id .. "/pictures/1").picture:sub(1, 4), "/9j/")
            ask(BOB, "GET", "/browser-runs/" .. page.page_id .. "/pictures/1", nil, 404)
            test.eq(ask(ALICE, "DELETE", "/browser-runs/" .. page.page_id).deleted, true)
        end)

        test.it("a person makes a browser, signs in on its start page, and another person uses it", function()
            local made = ask(ALICE, "POST", "/browsers", { title = "The shop", start_url = SHOP .. "account" }, 201).browser
            ask(BOB, "GET", "/browsers/" .. made.browser_id, nil, 403)
            local one = ask(ALICE, "POST", "/browser-requests", { browser_id = made.browser_id }, 201).request
            test.eq(one.session, "The-shop")
            test.eq(requests(ALICE)[1].title, "The shop")
            act(ALICE, one, "finish", { outcome = "done", save_session = true })
            helper.share(ALICE, made.browser_id, BOB, 3)
            local shared = browsers(BOB)[1]
            same({ shared.title, shared.owner, shared.can_use, shared.signed_in }, { "The shop", false, true, true })
            local page = assert(helper.browser(BOB, "open", { url = SHOP .. "account", session = shared.session }))
            helper.browser(BOB, "close", { page_id = page.page_id })
            test.eq(runs(ALICE, made.browser_id)[1].actor, BOB)
            test.eq(ask(ALICE, "PATCH", "/browsers/" .. made.browser_id, { title = "Shop" }).browser.title, "Shop")
            ask(BOB, "DELETE", "/browsers/" .. made.browser_id, nil, 403)
            ask(ALICE, "DELETE", "/browsers/" .. made.browser_id)
        end)

        test.it("an agent orders only after the yes of its person, who sees what it costs", function()
            local function orders(): string
                local page = assert(helper.browser(BOB, "open", { url = SHOP .. "orders" }))
                local title = assert(helper.browser(BOB, "call", { page_id = page.page_id, fn = "Page.title" })).value
                helper.browser(BOB, "close", { page_id = page.page_id })
                return title
            end
            local function press(page_id: string): any
                local _, err = helper.browser(ALICE, "call", { page_id = page_id, fn = "Page.click", args = { "#go" } })
                return helper.details(err)
            end
            local before = orders()
            local page = assert(helper.browser(ALICE, "open", { url = SHOP .. "checkout" }))
            local asked = press(page.page_id)
            test.eq(asked.state, "asked")
            same({ asked.reason, asked.state, asked.notified, asked.card.tag }, { "confirmation", "asked", true, "kickside-browser" })
            test.eq(helper.inbox(ALICE)[1].title, "Confirm: Place an order or pay")
            local one = requests(ALICE)[1]
            same({ one.reason, one.step.control, one.step.show[1].text, one.step.show[2].text }, { "approval", "Place your order", "Order total $45.10", "Visa ending in 1234" })
            test.eq(view(ALICE, one).step.title, "Place an order or pay")
            -- A no presses nothing.
            act(ALICE, one, "finish", { outcome = "cancelled" })
            test.eq(assert(helper.browser(ALICE, "await", { page_id = page.page_id, wait_id = asked.wait_id })).event.step, "refused")
            test.eq(orders(), before)
            local again = press(page.page_id)
            act(ALICE, { page_id = page.page_id, handoff_id = again.handoff_id }, "finish", { outcome = "done" })
            test.eq(assert(helper.browser(ALICE, "await", { page_id = page.page_id, wait_id = again.wait_id })).event.step, "pressed")
            test.eq(#helper.inbox(ALICE), 0)
            helper.browser(ALICE, "close", { page_id = page.page_id })
            test.eq(orders(), "Orders: " .. tostring((tonumber(before:match("%d+")) or 0) + 1))
        end)

        test.it("a check of another module lets a small order go on, and adds to the question about others", function()
            local shop = assert(helper.browsers(ALICE, "create", { title = "Checked" })).browser_id
            ask(ALICE, "PATCH", "/browsers/" .. shop, { steps = { { title = "Order", pages = { "checkout" }, buttons = { "place your order" }, check = "app:card_check_binding" } } })
            local small = assert(helper.browser(ALICE, "open", { url = SHOP .. "checkout?small", session = "Checked" }))
            local _, err = helper.browser(ALICE, "call", { page_id = small.page_id, fn = "Page.click", args = { "#go" } })
            test.eq(helper.details(err).state, "done")
            helper.browser(ALICE, "close", { page_id = small.page_id })
            local page = assert(helper.browser(ALICE, "open", { url = SHOP .. "checkout", session = "Checked" }))
            helper.browser(ALICE, "call", { page_id = page.page_id, fn = "Page.click", args = { "#go" } })
            local one = requests(ALICE)[1]
            same({ one.message, one.step.show[3].text }, { "Is this the right card?", "Card of the company" })
            act(ALICE, one, "finish", { outcome = "cancelled" })
            helper.browser(ALICE, "close", { page_id = page.page_id })
        end)

        test.it("a page of an agent comes as a card, and the agent goes on after it", function()
            local page = assert(helper.browser(ALICE, "open", { url = SHOP .. "account", session = "shop.test" }))
            local given = assert(helper.browser(ALICE, "handoff", { page_id = page.page_id, reason = "challenge", message = "Please help" }))
            same({ given.notified, #helper.inbox(ALICE) }, { true, 1 })
            local one = requests(ALICE)[1]
            same({ one.own, one.message, one.session }, { false, "Please help", "shop.test" })
            act(ALICE, one, "finish", { outcome = "done", save_session = true })
            test.eq(#helper.inbox(ALICE), 0)
            local again = act(ALICE, one, "tidy", one)
            same({ again.over, again.outcome }, { true, "done" })
            test.eq(assert(helper.browser(ALICE, "await", { page_id = page.page_id, wait_id = given.wait_id })).event.outcome, "done")
            test.eq(assert(helper.browser(ALICE, "call", { page_id = page.page_id, fn = "Page.title" })).value, "Signed in")
            helper.browser(ALICE, "close", { page_id = page.page_id })
            -- A page that closes takes its card with it.
            local lost = assert(helper.browser(ALICE, "open", { url = SHOP }))
            local kept = assert(helper.browser(ALICE, "handoff", { page_id = lost.page_id }))
            local gone = { page_id = lost.page_id, handoff_id = kept.handoff_id }
            test.eq(act(ALICE, gone, "tidy", gone).over, false)
            helper.browser(ALICE, "close", { page_id = lost.page_id })
            test.eq(#helper.inbox(ALICE), 0)
            -- A card that a restart left behind goes when its person opens it, and not when another person does.
            local left = { page_id = "left", handoff_id = "left", person = ALICE }
            assert(helper.notice(ALICE, "started", { page_id = "left", handoff_id = "left", reason = "other", message = "", expires_at = "2030-01-01T00:00:00Z" }))
            test.eq(act(BOB, left, "tidy", left).other, true)
            test.eq(#helper.inbox(ALICE), 1)
            test.eq(act(ALICE, left, "tidy", left).over, true)
            test.eq(#helper.inbox(ALICE), 0)
            for _, one in ipairs(browsers(ALICE)) do
                if one.name == "shop.test" then test.eq(ask(ALICE, "DELETE", "/browsers/" .. one.browser_id .. "/sign-in").deleted, true) end
            end
        end)
    end)
end)

return { run = function(o) return run(o) end }

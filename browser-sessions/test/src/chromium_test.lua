-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- A made-up sign-in in real Chromium. The second suite runs after a restart of the app (see make test-chromium).
local test = require("test")
local time = require("time")
local helper = require("helper")

local ALICE, BOB = "alice", "bob"
local SHOP = "http://shop.test/"

local function must(actor: string, fn: string, input: any): any
    local result, err = helper.browser(actor, fn, input)
    if err ~= nil then error(fn .. ": " .. tostring(err) .. " " .. tostring(helper.details(err).reason)) end
    return result
end

-- ready waits until the image of Chromium is there. The first start builds it.
local function ready()
    for _ = 1, 240 do
        local page, err = helper.browser(ALICE, "open", { url = SHOP, browser = "chromium" })
        if err == nil then
            must(ALICE, "close", { page_id = page.page_id })
            return
        end
        if helper.details(err).reason ~= "installing" then error(tostring(err)) end
        time.sleep("2s")
    end
    error("Chromium is not installed after 8 minutes")
end

local function title(actor: string, id: string): string
    return must(actor, "call", { page_id = id, fn = "Page.title" }).value
end

-- account_title opens the account page and returns its title.
local function account_title(actor: string): string
    local id = must(actor, "open", { url = SHOP .. "account", browser = "chromium", session = "shop" }).page_id
    local seen = title(actor, id)
    must(actor, "close", { page_id = id })
    return seen
end

-- turn_title visits the account that takes only its newest key.
local function turn_title(): string
    local id = must(ALICE, "open", { url = SHOP .. "turn", browser = "chromium", session = "shop" }).page_id
    local seen = title(ALICE, id)
    must(ALICE, "close", { page_id = id })
    return seen
end

-- kept_title returns what a website finds of the things that it kept.
local function kept_title(): string
    local id = must(ALICE, "open", { url = SHOP .. "keep", browser = "chromium", session = "shop" }).page_id
    local seen = "Keep"
    for _ = 1, 50 do
        seen = title(ALICE, id)
        if seen ~= "Keep" then break end
        helper.wait()
    end
    must(ALICE, "close", { page_id = id })
    return seen
end

local sign_in = test.run_cases(function()
    test.describe("before the restart", function()
        test.it("a person signs in, and the session is saved", function()
            helper.execute("DELETE FROM kickside_browser_sessions")
            ready()
            test.eq(account_title(ALICE), "Signed out")
            local id = must(ALICE, "open", { url = SHOP, browser = "chromium", session = "shop" }).page_id
            must(ALICE, "call", { page_id = id, fn = "Page.click", args = { "button" } })
            test.eq(title(ALICE, id), "Signed in")
            test.eq(must(ALICE, "save_session", { page_id = id }).cookies, 1)
            must(ALICE, "close", { page_id = id })
            test.eq(account_title(ALICE), "Signed in")
        end)

        test.it("a website that gives a new key at each visit still knows the browser, without a save", function()
            test.eq(turn_title(), "New")
            for _ = 1, 3 do test.eq(turn_title(), "Known") end
        end)

        test.it("what a website keeps in the browser stays", function()
            local id = must(ALICE, "open", { url = SHOP .. "keep", browser = "chromium", session = "shop" }).page_id
            must(ALICE, "call", { page_id = id, fn = "Page.click", args = { "button" } })
            for _ = 1, 50 do
                if title(ALICE, id) == "Stored" then break end
                helper.wait()
            end
            must(ALICE, "close", { page_id = id })
            test.eq(kept_title(), "Has cookie local database")
        end)

        test.it("a browser that is deleted takes its open page with it, and a new one with its name opens at once", function()
            local function made(): any return assert(helper.browsers(ALICE, "create", { title = "Again", start_url = SHOP })) end
            local first = made()
            local page = must(ALICE, "open", { url = SHOP, browser = "chromium", session = first.session }).page_id
            local other = must(ALICE, "open", { url = SHOP, browser = "chromium" }).page_id
            assert(helper.browsers(ALICE, "delete", { browser_id = first.browser_id }))
            test.eq(must(ALICE, "state", { page_id = page }).state, "closed")
            test.eq(must(ALICE, "state", { page_id = other }).state, "open")
            must(ALICE, "close", { page_id = other })
            for _ = 1, 100 do
                if #assert(helper.query("SELECT 1 FROM kickside_browsers WHERE component_id = $1", { first.browser_id })) == 0 then break end
                helper.wait()
            end
            local second = made()
            test.eq(second.session, first.session)
            must(ALICE, "close", { page_id = must(ALICE, "open", { url = SHOP, browser = "chromium", session = second.session }).page_id })
            assert(helper.browsers(ALICE, "delete", { browser_id = second.browser_id }))
        end)

        test.it("a page that is open ends after its share is taken back", function()
            local id = ""
            for _, one in ipairs(assert(helper.browsers(ALICE, "list", {})).browsers) do
                if one.name == "shop" then id = one.browser_id end
            end
            helper.share(ALICE, id, BOB, 3)
            local page = must(BOB, "open", { url = SHOP .. "account", browser = "chromium", session = id }).page_id
            test.eq(title(BOB, page), "Signed in")
            test.eq(helper.details(select(2, helper.browser(ALICE, "open", { url = SHOP, browser = "chromium", session = "shop" }))).reason, "session_in_use")
            helper.share(ALICE, id, BOB, 0)
            local err: any = nil
            for _ = 1, 40 do
                err = select(2, helper.browser(BOB, "call", { page_id = page, fn = "Page.title" }))
                if err ~= nil then break end
                time.sleep("1s")
            end
            test.eq(helper.details(err).reason, "session_over")
            test.eq(helper.details(select(2, helper.browser(BOB, "call", { page_id = page, fn = "Page.title" }))).reason, "session_over")
            test.eq(helper.details(select(2, helper.browser(BOB, "open", { url = SHOP, browser = "chromium", session = id }))).code, "denied")
            test.eq(account_title(ALICE), "Signed in")
        end)

        test.it("a page stays open while the app stops", function()
            must(ALICE, "open", { url = SHOP .. "left-open", browser = "chromium", session = "left" })
        end)
    end)
end)

local again = test.run_cases(function()
    test.describe("after the restart", function()
        test.it("the run of a page that was open at the stop has ended, and says why", function()
            local got: any = nil
            for _, one in ipairs(assert(helper.history(ALICE, "runs", {})).runs) do
                if one.url == SHOP .. "left-open" then got = one break end
            end
            test.eq(got.ended, true)
            local steps = assert(helper.history(ALICE, "steps", { page_id = got.page_id })).steps
            test.eq(steps[#steps].kind, "close")
            test.eq(steps[#steps].name, "service_stop")
        end)

        test.it("the page of the person is signed in, and the page of another person is not", function()
            helper.execute("DELETE FROM kickside_browser_sessions WHERE actor_id = 'none'")
            test.eq(account_title(ALICE), "Signed in")
            test.eq(account_title(BOB), "Signed out")
            test.eq(kept_title(), "Has cookie local database")
            for _ = 1, 2 do test.eq(turn_title(), "Known") end
        end)
        test.it("after a delete, the next page is signed out", function()
            test.is_true(must(ALICE, "delete_session", { name = "shop" }).deleted)
            test.eq(account_title(ALICE), "Signed out")
        end)
    end)
end)

-- The app of this suite closes a page that nobody used for 10 seconds.
local idle = test.run_cases(function()
    test.describe("a page that nobody closes", function()
        test.it("ends by itself, and its run and its thread say so", function()
            helper.execute("DELETE FROM kickside_browser_sessions")
            ready()
            local id = assert(helper.browsers(ALICE, "create", { title = "Idle " .. tostring(time.now():unix()), start_url = SHOP })).browser_id
            local name = assert(helper.browsers(ALICE, "get", { browser_id = id })).session
            local page = must(ALICE, "open", { url = SHOP, browser = "chromium", session = name }).page_id
            local run: any = nil
            for _ = 1, 30 do
                run = assert(helper.history(ALICE, "runs", { session = name })).runs[1]
                if run.ended then break end
                time.sleep("1s")
            end
            test.eq(run.page_id, page)
            test.eq(run.ended, true)
            local steps = assert(helper.history(ALICE, "steps", { page_id = page })).steps
            test.eq(steps[#steps].kind .. " " .. steps[#steps].name, "close idle")
            local events = helper.events(id)
            test.contains(events[#events].type, "run.ended")
            assert(helper.browsers(ALICE, "delete", { browser_id = id }))
        end)
    end)
end)

-- The app is killed while its page is open (see kill.sh). The upkeep of the next start ends the run.
local kill_open = test.run_cases(function()
    test.describe("before the kill", function()
        test.it("a page opens", function()
            helper.execute("DELETE FROM kickside_browser_sessions")
            ready()
            local id = must(ALICE, "open", { url = SHOP, browser = "chromium" }).page_id
            -- The run is in the history now, and kill.sh waits for this address.
            must(ALICE, "call", { page_id = id, fn = "Page.goto", args = { SHOP .. "kill-me" } })
            time.sleep("60s")
        end)
    end)
end)

local kill_after = test.run_cases(function()
    test.describe("after the kill", function()
        test.it("the upkeep ends the run of the page that is gone", function()
            local id: any = nil
            for _, one in ipairs(assert(helper.history(ALICE, "runs", {})).runs) do
                if not one.ended then id = one.page_id break end
            end
            test.not_nil(id)
            -- The app runs the upkeep at its start, too, and can end the run as soon as it is old enough.
            helper.execute("UPDATE kickside_browser_runs SET last_at = last_at - 700 WHERE ended = 0")
            test.eq(helper.retention().success, true)
            for _, one in ipairs(assert(helper.history(ALICE, "runs", {})).runs) do test.eq(one.ended, true) end
            local steps = assert(helper.history(ALICE, "steps", { page_id = id })).steps
            test.eq(steps[#steps].name, "lost")
        end)
    end)
end)

return { kill_open = function(o) return kill_open(o) end, kill_after = function(o) return kill_after(o) end, idle = function(o) return idle(o) end, sign_in = function(o) return sign_in(o) end, again = function(o) return again(o) end }

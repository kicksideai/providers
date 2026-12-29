-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The steps for workflows in real Chromium: a visit, a page that needs a person, and a wait that the end of the request resumes.
local test = require("test")
local time = require("time")
local helper = require("helper")

local ALICE = "alice"
local SHOP = "http://shop.test/"

local function visit(input: any, config: any): (any?, error?) return helper.block(ALICE, "visit", { input = input, config = config }) end
local function must(input: any, config: any): any
    local out, err = visit(input, config)
    if out == nil then error(tostring(err) .. " " .. tostring(helper.details(err).reason)) end
    return out
end

local function ready()
    for _ = 1, 240 do
        local _, err = visit({}, { url = SHOP })
        if err == nil then return end
        if helper.details(err).reason ~= "installing" then error(tostring(err)) end
        time.sleep("2s")
    end
    error("Chromium is not installed after 8 minutes")
end

local function arm(signal: string, input: any, config: any): (any?, error?)
    return helper.block(ALICE, "arm", { dataflow_id = "flow", signal_id = signal, input = input, config = config })
end

-- resumed waits for the end that a step got.
local function resumed(signal: string): any
    for _ = 1, 100 do
        for _, one in ipairs(helper.resumed()) do
            if one.signal_id == signal then return one.payload end
        end
        helper.wait()
    end
    error("the flow did not go on")
end

local run = test.run_cases(function()
    test.describe("a visit", function()
        test.it("reads a page with the sign-in of a browser, and closes it", function()
            ready()
            local shop = assert(helper.browsers(ALICE, "create", { title = "Shop", start_url = SHOP }))
            local first = must({}, { browser_id = shop.browser_id, steps = { { fn = "Page.click", args = { "button" } } }, keep_open = true })
            test.eq(first.title, "Signed in")
            assert(helper.browser(ALICE, "save_session", { page_id = first.page_id }))
            assert(helper.browser(ALICE, "close", { page_id = first.page_id }))
            local out = must({ url = SHOP .. "account" }, { browser_id = shop.browser_id })
            test.eq(out.state, "done")
            test.eq(out.title, "Signed in")
            test.contains(out.text, "Account")
            test.is_nil(out.page_id)
            assert(helper.browsers(ALICE, "delete", { browser_id = shop.browser_id }))
        end)

        test.it("gives the results of its steps, and cuts a long text at a whole letter", function()
            local out = must({}, { url = SHOP .. "long", steps = { { fn = "Page.title" } }, selector = "main p", max_length = 101 })
            test.eq(out.results[1].value, "Long")
            test.eq(out.text, ("é"):rep(50))
            test.eq(out.cut, true)
        end)

        test.it("closes its page when a step fails, and names the step", function()
            local out, err = visit({}, { url = SHOP, steps = { { fn = "Page.title" }, { tool = "no_such_tool", args = {} } } })
            test.is_nil(out)
            test.contains(tostring(err), "Step 2")
            for _, one in ipairs(helper.query("SELECT ended FROM kickside_browser_runs WHERE actor_id = $1", { ALICE })) do test.eq(tonumber(one.ended), 1) end
        end)

        test.it("needs the permission of the person to use the browser", function()
            local out, err = helper.block(ALICE, "visit", { input = {}, config = { url = SHOP } }, false)
            test.is_nil(out)
            test.eq(err ~= nil and err:kind() or nil, errors.PERMISSION_DENIED)
        end)

        test.it("asks for an address when it has none", function()
            local _, err = visit({}, {})
            test.eq(helper.details(err).reason, "url")
        end)
    end)

    test.describe("a wait for a person", function()
        test.it("goes on with the page after the person, and does the steps that are left", function()
            local first = must({}, { url = SHOP .. "check", steps = { { fn = "Page.title" } } })
            test.eq(first.state, "person")
            test.eq(first.reason, "challenge")
            local armed = assert(arm("w1", first, { timeout = "5m" }))
            test.eq(assert(arm("w1", first, { timeout = "5m" })).handoff_id, armed.handoff_id)
            assert(helper.person(ALICE, "finish", { page_id = first.page_id, handoff_id = armed.handoff_id, outcome = "done" }))
            local payload = resumed("w1")
            test.eq(payload.outcome, "done")
            local last = must(payload, { url = SHOP, read = "nothing" })
            test.eq(last.state, "person")
            assert(helper.browser(ALICE, "close", { page_id = last.page_id }))
        end)

        test.it("asks the person when a check stands in the way of a later step", function()
            local first = must({}, { url = SHOP, steps = { { fn = "Page.goto", args = { SHOP .. "check" } }, { fn = "Page.click", args = { "#later", { timeout = 1000 } } }, { fn = "Page.title" } } })
            test.eq(first.state, "person")
            test.eq(first.reason, "challenge")
            test.eq(#first.results, 1)
            test.eq(#first.steps, 2)
            assert(helper.browser(ALICE, "close", { page_id = first.page_id }))
        end)

        test.it("does its own steps after a wait that brings none, and none twice", function()
            local page = must({}, { url = SHOP, keep_open = true })
            local armed = assert(arm("w9", page, { timeout = "5m" }))
            assert(helper.person(ALICE, "finish", { page_id = page.page_id, handoff_id = armed.handoff_id, outcome = "done" }))
            local payload = resumed("w9")
            test.is_nil(payload.steps)
            local own = { steps = { { fn = "Page.title" } } }
            test.eq(#must(payload, own).results, 1)
            local again = must({}, { url = SHOP, keep_open = true })
            test.eq(#must({ page_id = again.page_id, steps = {} }, own).results, 0)
        end)

        test.it("does an order once when the person says yes", function()
            local function orders(): integer return math.tointeger(tonumber(must({}, { url = SHOP .. "orders" }).title:match("%d+"))) or -1 end
            local before = orders()
            local shop = assert(helper.browsers(ALICE, "create", { title = "Orders", start_url = SHOP .. "checkout" }))
            local first = must({}, { browser_id = shop.browser_id, steps = { { fn = "Page.click", args = { "#go" } }, { fn = "Page.title" } } })
            test.eq(first.reason, "approval")
            test.eq(#first.steps, 2)
            local told = assert(helper.history(ALICE, "steps", { page_id = first.page_id })).steps[2]
            test.eq(told.ok, false)
            test.contains(told.error, "Step 1")
            assert(arm("w2", first, { timeout = "5m" }))
            assert(helper.person(ALICE, "finish", { page_id = first.page_id, handoff_id = first.handoff_id, outcome = "done" }))
            local out = must(resumed("w2"), {})
            test.eq(out.state, "done")
            test.eq(#out.results, 1)
            test.eq(orders(), before + 1)
            assert(helper.browsers(ALICE, "delete", { browser_id = shop.browser_id }))
        end)

        test.it("asks the person when the sign-in that it needs is not there, and goes on after it", function()
            local shop = assert(helper.browsers(ALICE, "create", { title = "Account", start_url = SHOP }))
            local needs = { browser_id = shop.browser_id, sign_in = true, steps = { { fn = "Page.title" } } }
            local first = must({}, needs)
            test.eq(first.state, "person")
            test.eq(first.reason, "sign_in")
            test.eq(#first.steps, 1)
            local armed = assert(arm("w11", first, { timeout = "5m" }))
            assert(helper.person(ALICE, "finish", { page_id = first.page_id, handoff_id = armed.handoff_id, outcome = "done", save_session = true }))
            test.eq(#must(resumed("w11"), needs).results, 1)
            test.eq(must({}, needs).state, "done")
            for _, form in ipairs({ "login", "name-first" }) do
                local out = must({ url = SHOP .. form }, needs)
                test.eq(out.reason, "sign_in")
                test.eq(#out.steps, 1)
                assert(helper.browser(ALICE, "close", { page_id = out.page_id }))
            end
            test.eq(must({ url = SHOP .. "login" }, { browser_id = shop.browser_id }).state, "done")
            assert(helper.browsers(ALICE, "delete", { browser_id = shop.browser_id }))
        end)

        test.it("the history knows that a workflow opened the page", function()
            helper.execute("DELETE FROM kickside_browser_run_steps")
            helper.execute("DELETE FROM kickside_browser_runs")
            must({}, { url = SHOP })
            test.eq(assert(helper.history(ALICE, "runs", {})).runs[1].source, "workflow")
            local page = assert(helper.browser(ALICE, "open", { url = SHOP }))
            assert(helper.browser(ALICE, "close", { page_id = page.page_id }))
            for _, run in ipairs(assert(helper.history(ALICE, "runs", {})).runs) do
                if run.page_id == page.page_id then test.is_nil(run.source) end
            end
            local talked = assert(helper.chat(ALICE, { url = SHOP }))
            assert(helper.browser(ALICE, "close", { page_id = talked.page_id }))
            for _, run in ipairs(assert(helper.history(ALICE, "runs", {})).runs) do
                if run.page_id == talked.page_id then test.eq(run.source, "chat") end
            end
        end)

        test.it("a no of the person goes to the flow and to the history", function()
            local shop = assert(helper.browsers(ALICE, "create", { title = "No", start_url = SHOP .. "checkout" }))
            local first = must({}, { browser_id = shop.browser_id, steps = { { fn = "Page.click", args = { "#go" } } } })
            local function result(): any return assert(helper.history(ALICE, "runs", { session = shop.session })).runs[1].result end
            test.is_nil(result())
            assert(arm("w10", first, { timeout = "5m" }))
            assert(helper.person(ALICE, "finish", { page_id = first.page_id, handoff_id = first.handoff_id, outcome = "cancelled" }))
            local payload = resumed("w10")
            test.eq(payload.outcome, "cancelled")
            test.eq(payload.step, "refused")
            test.eq(result(), "refused")
            local ends = 0
            for _, step in ipairs(assert(helper.history(ALICE, "steps", { page_id = first.page_id })).steps) do
                if step.kind == "handoff_ended" then ends = ends + 1 end
            end
            test.eq(ends, 1)
            assert(helper.browsers(ALICE, "delete", { browser_id = shop.browser_id }))
        end)

        test.it("goes on when the person was faster than the step", function()
            local shop = assert(helper.browsers(ALICE, "create", { title = "Fast", start_url = SHOP .. "checkout" }))
            local first = must({}, { browser_id = shop.browser_id, steps = { { fn = "Page.click", args = { "#go" } } } })
            assert(helper.person(ALICE, "finish", { page_id = first.page_id, handoff_id = first.handoff_id, outcome = "cancelled" }))
            assert(arm("w3", first, { timeout = "5m" }))
            local payload = resumed("w3")
            test.eq(payload.outcome, "cancelled")
            test.eq(assert(helper.browser(ALICE, "state", { page_id = first.page_id })).state, "closed")
            local _, err = visit(payload, {})
            test.eq(helper.details(err).reason, "person")
            assert(helper.browsers(ALICE, "delete", { browser_id = shop.browser_id }))
        end)

        test.it("hears that the page was closed", function()
            local page = must({}, { url = SHOP, keep_open = true })
            assert(arm("w4", page, { timeout = "5m", message = "Look at this" }))
            assert(helper.browser(ALICE, "close", { page_id = page.page_id }))
            test.eq(resumed("w4").outcome, "page_ended")
        end)

        test.it("refuses the flow of somebody else, a wrong time and a page that has gone", function()
            local page = must({}, { url = SHOP, keep_open = true })
            test.not_nil((select(2, helper.block(ALICE, "arm", { dataflow_id = "other", signal_id = "w5", input = page, config = { timeout = "5m" } }))))
            for _, wrong in ipairs({ "", "1s", "13h", "soon" }) do test.eq(helper.details(select(2, arm("w5", page, { timeout = wrong }))).reason, "timeout") end
            assert(helper.browser(ALICE, "close", { page_id = page.page_id }))
            test.not_nil((select(2, arm("w5", page, { timeout = "5m" }))))
        end)

        test.it("a request for a yes ends with the flow, and its person cannot make it longer", function()
            local shop = assert(helper.browsers(ALICE, "create", { title = "Late", start_url = SHOP .. "checkout" }))
            local first = must({}, { browser_id = shop.browser_id, steps = { { fn = "Page.click", args = { "#go" } } } })
            local function can_extend(): any
                for _, one in ipairs(select(2, helper.http(ALICE, "GET", "/browser-requests")).requests) do
                    if one.handoff_id == first.handoff_id then return one.can_extend end
                end
                return "no request"
            end
            test.eq(can_extend(), true)
            assert(arm("w8", first, { timeout = "11s" }))
            test.eq(can_extend(), false)
            local status, answer = helper.http(ALICE, "POST", "/browser-requests/" .. first.handoff_id .. "/extend", { page_id = first.page_id })
            test.eq(status, 409)
            test.eq(answer.reason, "workflow_time")
            time.sleep("13s")
            test.eq(resumed("w8").outcome, "expired")
            test.not_nil((select(2, helper.person(ALICE, "finish", { page_id = first.page_id, handoff_id = first.handoff_id, outcome = "done" }))))
            test.eq(assert(helper.browser(ALICE, "state", { page_id = first.page_id })).state, "closed")
            assert(helper.browsers(ALICE, "delete", { browser_id = shop.browser_id }))
        end)

        test.it("closes the page when nobody answers in time", function()
            local page = must({}, { url = SHOP, keep_open = true })
            assert(arm("w7", page, { timeout = "10s" }))
            time.sleep("12s")
            test.eq(resumed("w7").outcome, "expired")
            test.eq(assert(helper.browser(ALICE, "state", { page_id = page.page_id })).state, "closed")
        end)

        test.it("closes the page when the person says no", function()
            local page = must({}, { url = SHOP, keep_open = true })
            local armed = assert(arm("w6", page, { timeout = "5m" }))
            assert(helper.person(ALICE, "finish", { page_id = page.page_id, handoff_id = armed.handoff_id, outcome = "cancelled" }))
            test.eq(resumed("w6").outcome, "cancelled")
            local heard: { string } = {}
            for _, one in ipairs(helper.resumed()) do
                if one.signal_id == "w6" then heard[#heard + 1] = one.payload.outcome end
            end
            test.eq(table.concat(heard, ","), "cancelled")
            test.eq(assert(helper.browser(ALICE, "state", { page_id = page.page_id })).state, "closed")
        end)
    end)
end)

return { run = function(o) return run(o) end }

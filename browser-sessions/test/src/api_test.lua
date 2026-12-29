-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The endpoints of the screen that need no browser: browsers, runs, and who gets a live message.
local registry = require("registry")
local test = require("test")
local uuid = require("uuid")
local helper = require("helper")

local TOPIC = "kickside.browser_sessions.changed"

local function person(): string return "person-" .. uuid.v4() end

local function ask(actor: string?, method: string, path: string, body: any?, want: integer?): any
    local status, answer = helper.http(actor, method, path, body)
    if status ~= (want or 200) then error(method .. " " .. path .. ": " .. tostring(status) .. " " .. tostring(answer and answer.error)) end
    return answer
end

-- told counts the live messages of a person since the last look.
local function told(actor: string): integer
    local count = 0
    -- KickSide sends messages about the component itself, too.
    for _, one in ipairs(helper.live(actor)) do
        if one.topic == TOPIC then count = count + 1 end
    end
    return count
end

local run = test.run_cases(function()
    test.describe("the browsers over HTTP", function()
        test.it("are made, read, changed and deleted at their own address", function()
            local ann, bob = person(), person()
            ask(nil, "GET", "/browsers", nil, 401)
            local made = ask(ann, "POST", "/browsers", { title = "Mail", start_url = "mail.example" }, 201).browser
            local at = "/browsers/" .. made.browser_id
            test.eq(ask(ann, "GET", "/browsers").browsers[1].browser_id, made.browser_id)
            test.eq(ask(ann, "GET", at).browser.start_url, "https://mail.example")
            test.eq(ask(ann, "PATCH", at, { title = "Post" }).browser.title, "Post")
            ask(ann, "PATCH", at, { title = "" }, 400)
            ask(bob, "GET", at, nil, 403)
            ask(bob, "DELETE", at, nil, 403)
            told(ann)
            ask(ann, "DELETE", at)
            -- KickSide deletes a component after the answer. The second message comes when it is gone.
            local messages = 0
            for _ = 1, 100 do
                messages = messages + told(ann)
                if messages >= 2 then break end
                helper.wait()
            end
            test.eq(messages, 2)
            test.eq(#ask(ann, "GET", "/browsers").browsers, 0)
        end)

        test.it("refuse a wrong value of each field with a reason, and never fail", function()
            local ann = person()
            local one = ask(ann, "POST", "/browsers", { title = "Mail", start_url = "mail.example" }, 201).browser
            local at = "/browsers/" .. one.browser_id
            local WRONG: { any } = { -1, 1.5, 1e300, 99999999999999, true, "", " ", "x", "\0", "\255\254", ("x"):rep(70000), "' OR 1=1 --", {}, { 1 }, { {} }, { { id = {} } }, { a = 1 }, { a = { b = {} } } }
            local browser = { "title", "start_url", "steps", "history_days", "sign_in_days", "keep_sign_in", "ask_in_inbox", "screen", "theme", "locale", "timezone", "sites", "note" }
            local step = { "id", "title", "on", "pages", "buttons", "check" }
            local waiting = { "page_id", "kind", "tab", "x", "y", "button", "count", "dx", "dy", "text", "key", "ref", "index", "value", "attached", "file", "mime", "data", "offset", "accept", "path", "outcome", "save_session", "person", "browser_id" }
            local bad: { string } = {}
            local function try(method: string, path: string, body: any, what: string)
                local status, answer = helper.http(ann, method, path, body)
                -- The app of this suite has no browser that is on.
                if status >= 500 and answer.code ~= "not_configured" or status >= 400 and type(answer.error) ~= "string" then
                    bad[#bad + 1] = method .. " " .. path:gsub(one.browser_id, "ID") .. " " .. what .. " " .. tostring(status) .. " " .. tostring(answer.code)
                end
            end
            for i, value in ipairs(WRONG) do
                local kind = " " .. tostring(i)
                for _, field in ipairs(browser) do try("PATCH", at, { [field] = value }, field .. kind) end
                for _, field in ipairs(step) do try("PATCH", at, { steps = { { title = "Pay", pages = { "pay" }, [field] = value } } }, "step." .. field .. kind) end
                for _, field in ipairs({ "url", "name", "browser_id", "fresh" }) do try("POST", "/browser-requests", { [field] = value }, field .. kind) end
                for _, act in ipairs({ "input", "attach", "extend", "finish", "tidy" }) do
                    for _, field in ipairs(waiting) do try("POST", "/browser-requests/h1/" .. act, { page_id = "p1", [field] = value }, field .. kind) end
                end
                try("PATCH", at, value, "body" .. kind)
                try("POST", "/browser-requests", value, "body" .. kind)
            end
            for _, id in ipairs({ "x", "..", "%2e%2e", "%00", "%27", "-1", ("a"):rep(3000), "00000000-0000-0000-0000-000000000000" }) do
                for _, path in ipairs({ "/browsers/" .. id, "/browser-runs/" .. id, "/browser-runs/" .. id .. "/pictures/1", "/browser-runs/x/pictures/" .. id, "/browser-requests/" .. id .. "/view", "/browser-requests/" .. id .. "/controls", "/browser-runs?limit=" .. id, "/browser-runs?browser_id=" .. id }) do
                    try("GET", path, nil, "")
                end
                try("DELETE", "/browsers/" .. id, nil, "")
                try("DELETE", "/browser-runs/" .. id, nil, "")
                try("DELETE", "/browsers/" .. id .. "/sign-in", nil, "")
            end
            test.eq(table.concat(bad, "\n"), "")
            test.eq(ask(ann, "GET", at).browser.browser_id, one.browser_id)
        end)

        test.it("the tools and traits are public, so a workflow offers the tools as blocks", function()
            local seen = 0
            for _, kind in ipairs({ "tool", "agent.trait" }) do
                for _, entry in ipairs(assert(registry.find({ ["meta.type"] = kind }))) do
                    if string.find(entry.id, "kickside.browser_sessions", 1, true) == 1 then
                        seen = seen + 1
                        test.eq(entry.id .. " " .. tostring(entry.meta.public), entry.id .. " true")
                    end
                end
            end
            test.eq(seen, 5)
        end)

        test.it("the steps for workflows and the key for agents outside name entries that the policy of the tools has", function()
            local allowed: { [string]: boolean } = {}
            for _, id in ipairs(assert(registry.get("kickside.browser_sessions.security:tools")).data.policy.resources) do allowed[id] = true end
            local seen = 0
            for _, entry in ipairs(assert(registry.find({ ["meta.type"] = "kickside.block" }))) do
                seen = seen + 1
                local execution = entry.data.block.execution
                for _, id in ipairs({ entry.id, execution.function_id or execution.arm_id }) do
                    test.not_nil((registry.get(id)))
                    if allowed[id] ~= true then test.eq(id, "in the policy") end
                end
            end
            test.eq(seen, 2)
            local trait = assert(registry.get("kickside.browser_sessions.traits:browsing")).data.tools
            local preset = assert(registry.get("kickside.browser_sessions.traits:mcp_browser")).meta.tool_ids
            test.eq(#trait, #preset)
            for i, id in ipairs(trait) do
                test.eq(preset[i], id)
                test.eq(assert(registry.get(id)).meta.type, "tool")
            end
        end)

        test.it("the tools of an agent answer each wrong value with a reason", function()
            local ann = person()
            local one = ask(ann, "POST", "/browsers", { title = "Mail", start_url = "mail.example" }, 201).browser
            local bad: { string } = {}
            local ACTIONS = { read = { "list_browsers", "get_browser", "list_sign_ins", "list_runs", "get_run", "get_picture", "x" }, manage = { "create_browser", "update_browser", "delete_browser", "delete_sign_in", "delete_run", "x" } }
            for tool, actions in pairs(ACTIONS) do
                for _, action in ipairs(actions) do
                    for _, field in ipairs({ "browser_id", "session", "run_id", "step", "limit", "name", "title", "start_url", "history_days", "sign_in_days", "keep_sign_in", "ask_in_inbox", "screen", "theme", "locale", "timezone" }) do
                        for i, value in ipairs({ -1, 1.5, 1e300, true, "", "x", "5", "\0", {}, { 1 }, { a = 1 } } :: { any }) do
                            local input: { [string]: any } = { action = action, run_id = "r1", step = 1, browser_id = action == "update_browser" and one.browser_id or nil }
                            input[field] = value
                            local ran, result, err = pcall(helper.tool, ann, tool, input)
                            local said = ran and err ~= nil and tostring(err) or tostring(result)
                            if not ran or result == nil and (err == nil or said:match("%.lua:%d") or said:match("_tools?:%d") or said:match(":%d+: ")) then
                                bad[#bad + 1] = action .. "." .. field .. " " .. tostring(i) .. " " .. said:sub(1, 160)
                            end
                        end
                    end
                end
            end
            test.eq(table.concat(bad, "\n"), "")
        end)

        test.it("a sign-in is deleted at the address of its browser", function()
            local ann = person()
            assert(helper.save(ann, "shop.example", "{}"))
            local one = ask(ann, "GET", "/browsers").browsers[1]
            test.eq(one.signed_in, true)
            test.eq(ask(ann, "DELETE", "/browsers/" .. one.browser_id .. "/sign-in").deleted, true)
            test.eq(ask(ann, "GET", "/browsers").browsers[1].signed_in, false)
        end)

        test.it("the form for a new browser knows the usual steps, the checks and the days of the app", function()
            ask(nil, "GET", "/browser-defaults", nil, 401)
            local usual = ask("ann", "GET", "/browser-defaults").defaults
            test.eq(usual.steps[1].id, "order")
            test.eq(usual.history_days, 7)
            test.eq(usual.sign_in_days, 30)
            test.eq(usual.keep_sign_ins, true)
            test.eq(type(usual.checks), "table")
        end)

        test.it("the runs of all browsers or of one come with their steps", function()
            local ann, bob = person(), person()
            local id = ask(ann, "POST", "/browsers", { title = "Mail" }, 201).browser.browser_id
            local page = "p-" .. id
            assert(helper.history(ann, "record", { page_id = page, kind = "open", ok = true, session = "Mail", url = "https://mail.example/", title = "Inbox", picture = "PIC" }))
            assert(helper.history(ann, "record", { page_id = page .. "-other", kind = "open", ok = true, url = "https://news.example/" }))
            test.eq(#ask(ann, "GET", "/browser-runs").runs, 2)
            local runs = ask(ann, "GET", "/browser-runs?browser_id=" .. id).runs
            test.eq(#runs, 1)
            test.eq(runs[1].title, "Inbox")
            test.eq(#ask(ann, "GET", "/browser-runs/" .. page).steps, 1)
            test.not_nil(ask(ann, "GET", "/browser-runs/" .. page .. "/pictures/1").picture)
            ask(ann, "GET", "/browser-runs/" .. page .. "/pictures/none", nil, 400)
            ask(bob, "GET", "/browser-runs?browser_id=" .. id, nil, 403)
            ask(bob, "GET", "/browser-runs/" .. page .. "/pictures/1", nil, 404)
            test.eq(ask(ann, "DELETE", "/browser-runs/" .. page).deleted, true)
            test.eq(#ask(ann, "GET", "/browser-runs").runs, 1)
        end)
    end)

    test.describe("the live messages", function()
        test.it("go to the owner and to the person who acts, and to nobody else", function()
            local ann, bob, eve = person(), person(), person()
            local id = ask(ann, "POST", "/browsers", { title = "Mail" }, 201).browser.browser_id
            test.eq(told(ann), 1)
            helper.share(ann, id, bob, 3)
            assert(helper.history(bob, "record", { page_id = "p-" .. id, kind = "open", ok = true, session = id }))
            test.eq(told(ann), 1)
            test.eq(told(bob), 1)
            assert(helper.notice(bob, "started", { page_id = "p-" .. id, handoff_id = "h-" .. id, reason = "other", message = "", expires_at = "2030-01-01T00:00:00Z", session = id }))
            test.eq(told(ann), 1)
            test.eq(told(bob), 1)
            assert(helper.save(bob, id, "{}"))
            test.eq(told(ann), 1)
            test.eq(told(eve), 0)
        end)

        test.it("carry only the run that grew, and nothing of its page", function()
            local ann = person()
            local page = "p-" .. uuid.v4()
            assert(helper.history(ann, "record", { page_id = page, kind = "open", ok = true, url = "https://mail.example/?token=canary", title = "canary" }))
            local list = helper.live(ann)
            test.eq(#list, 1)
            test.eq(list[1].data.run_id, page)
            for field in pairs(list[1].data) do test.eq(field, "run_id") end
        end)
    end)
end)

return { run = function(o) return run(o) end }

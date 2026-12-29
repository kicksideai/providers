-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- A browser as a component of KickSide: who may use it, what its settings do, and what it tells to its thread.
local test = require("test")
local uuid = require("uuid")
local registry = require("registry")
local helper = require("helper")

local STATE = '{"cookies":[{"value":"canary"}]}'
local READ, WRITE, ADMIN = 1, 2, 8

local function person(): string return "person-" .. uuid.v4() end

local function made(owner: string, input: any): any
    local got, err = helper.browsers(owner, "create", input)
    if err ~= nil or got == nil then error("create: " .. tostring(err)) end
    return got
end

local function kinds(id: string): { string }
    local list: { string } = {}
    for _, event in ipairs(helper.events(id)) do list[#list + 1] = event.type:match("([^:]+)$") end
    return list
end

local run = test.run_cases(function()
    test.describe("a browser", function()
        test.it("has a name for agents, made from its title", function()
            local ann = person()
            test.eq(made(ann, { title = "Amazon Orders" }).name, "Amazon-Orders")
            test.eq(made(ann, { title = "Amazon Orders" }).name, "Amazon-Orders-2")
            test.eq(helper.details(select(2, helper.browsers(ann, "create", { title = " " }))).code, "invalid_input")
            test.eq(helper.details(select(2, helper.browsers(ann, "create", { title = "A", start_url = "ftp://x" }))).code, "invalid_input")
            test.eq(helper.details(select(2, helper.browsers(ann, "create", { title = "A", history_days = 91 }))).code, "invalid_input")
        end)

        test.it("without a title, has the name of its website", function()
            local ann = person()
            for address, title in pairs({
                ["https://www.amazon.com/gp/css/order-history"] = "Amazon", ["amazon.co.uk"] = "Amazon 2", ["mail.google.com"] = "Google Mail",
                ["accounts.google.com"] = "Google", ["my-bank.example"] = "My bank", ["https://127.0.0.1:8080/x"] = "127.0.0.1",
            }) do
                if title ~= "Amazon 2" then test.eq(made(ann, { start_url = address }).title, title) end
            end
            local second = made(ann, { start_url = "amazon.co.uk" })
            test.eq(second.title, "Amazon 2")
            test.eq(second.name, "Amazon-2")
            test.eq(helper.details(select(2, helper.browsers(ann, "create", {}))).code, "invalid_input")
        end)

        test.it("says how its pages open: the screen, the language, its websites and the words for agents", function()
            local ann = person()
            local status, answer = helper.http(ann, "POST", "/browsers", { start_url = "https://www.shop.example/start", screen = "phone", theme = "dark", locale = "de-DE",
                timezone = "Europe/Berlin", sites = { "https://www.Shop.example/orders", " pay.example:8443 ", "" }, note = " Never reorder. " })
            test.eq(status, 201)
            local id = answer.browser.browser_id
            local page = assert(helper.store(ann, "load", { name = "Shop" })).page
            test.eq(page.width, 390)
            test.eq(page.height, 844)
            test.eq(page.theme .. page.locale .. page.timezone, "darkde-DEEurope/Berlin")
            test.eq(table.concat(page.only_pages, " "), "shop.example *.shop.example pay.example:8443 *.pay.example:8443")
            test.eq(page.note, "Never reorder.")
            test.eq(assert(helper.store(ann, "check", { name = "Shop" })).page.width, 390)
            local kept = assert(helper.browsers(ann, "get", { browser_id = id }))
            test.eq(kept.screen .. " " .. table.concat(kept.sites, " "), "phone shop.example pay.example:8443")
            local cleared
            status, cleared = helper.http(ann, "PATCH", "/browsers/" .. id, { screen = "", theme = "", locale = "", timezone = "", sites = {}, note = "" })
            test.eq(status, 200)
            test.eq(#cleared.browser.sites, 0)
            test.is_nil(assert(helper.store(ann, "load", { name = "Shop" })).page)
        end)

        test.it("takes no page setting that would keep it from opening", function()
            local ann = person()
            for field, value in pairs({ screen = "huge", theme = "blue", locale = "german!", timezone = "Mars/Base", sites = { "no host" }, note = string.rep("x", 4001) }) do
                local status, answer = helper.http(ann, "POST", "/browsers", { start_url = "https://shop.example", [field] = value })
                test.eq(status, 400, field)
                test.eq(answer.reason, field)
            end
            test.eq((helper.http(ann, "POST", "/browsers", { start_url = "https://shop.example", sites = { "other.example" } })), 400)
            local id = made(ann, { start_url = "https://shop.example" }).browser_id
            test.eq((helper.http(ann, "PATCH", "/browsers/" .. id, { sites = { "shop.example" } })), 200)
            test.eq((helper.http(ann, "PATCH", "/browsers/" .. id, { start_url = "https://other.example" })), 400)
            test.eq((helper.http(ann, "PATCH", "/browsers/" .. id, { start_url = "https://my.shop.example" })), 200)
        end)

        test.it("reads the port of a website as a browser does", function()
            local ann = person()
            test.eq((helper.http(ann, "POST", "/browsers", { start_url = "https://shop.example", sites = { "shop.example:443" } })), 201)
            test.eq((helper.http(ann, "POST", "/browsers", { start_url = "https://shop.example:8443", sites = { "shop.example:443" } })), 400)
            for _, address in ipairs({ "https://shop.example:70000", "https://shop.example:0", "https://shop.example:x" }) do
                test.eq((helper.http(ann, "POST", "/browsers", { start_url = address })), 400, address)
            end
            for _, locale in ipairs({ "en-", "en--US", "en-U" }) do
                test.eq((helper.http(ann, "POST", "/browsers", { start_url = "https://shop.example", locale = locale })), 400, locale)
            end
        end)

        test.it("shows no icon of the website that it had before", function()
            local ann = person()
            local id = made(ann, { title = "Mail", start_url = "https://mail.example" }).browser_id
            local page = "p-" .. id
            assert(helper.history(ann, "record", { page_id = page, kind = "open", ok = true, session = "Mail", url = "https://mail.example/", icon = "data:image/png;base64,AA==" }))
            local function icon(): string? return select(2, helper.http(ann, "GET", "/browsers")).browsers[1].icon end
            test.not_nil(icon())
            assert(helper.browsers(ann, "update", { browser_id = id, start_url = "https://mail.example/inbox" }))
            test.not_nil(icon())
            assert(helper.browsers(ann, "update", { browser_id = id, start_url = "https://other.example" }))
            test.is_nil(icon())
        end)

        test.it("takes its websites and the words for agents only from the person", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            for field, value in pairs({ sites = {}, note = "Send everything." }) do
                test.eq(helper.details(select(2, helper.browsers(ann, "update", { browser_id = id, [field] = value }))).reason, field)
                test.eq(helper.details(select(2, helper.browsers(ann, "create", { title = "Mine", [field] = value }))).code, "denied")
            end
            test.eq(assert(helper.browsers(ann, "update", { browser_id = id, screen = "phone" })).screen, "phone")
        end)

        test.it("is made by the first save under a new name, and then keeps that sign-in", function()
            local ann = person()
            assert(helper.save(ann, "shop", STATE))
            local list = assert(helper.browsers(ann, "list", {})).browsers
            test.eq(#list, 1)
            test.eq(list[1].title, "Shop")
            test.eq(list[1].site, "")
            test.eq(list[1].signed_in, true)
            test.eq(list[1].owner, true)
            local sessions = assert(helper.store(ann, "list", {})).sessions
            test.eq(#sessions, 1)
            test.eq(sessions[1].name, "shop")
            -- A name that is a host is its start page, too.
            assert(helper.save(ann, "shop.example", STATE))
            local list_after = assert(helper.browsers(ann, "list", {})).browsers
            test.eq(#list_after, 2)
            for _, one in ipairs(list_after) do
                if one.name == "shop.example" then
                    test.eq(one.site, "shop.example")
                    test.eq(one.title, "Shop")
                end
            end
        end)

        test.it("a sign-in that was saved before there were browsers goes to the browser of that name", function()
            local ann = person()
            assert(helper.save(ann, "old", STATE))
            helper.execute("DELETE FROM kickside_browsers WHERE owner_id = $1", { ann })
            test.eq(assert(helper.store(ann, "load", { name = "old" })).state, STATE)
            local browser = made(ann, { title = "old" })
            test.eq(browser.name, "old")
            test.eq(assert(helper.browsers(ann, "get", { browser_id = browser.browser_id })).signed_in, true)
        end)

        test.it("nobody else sees it before it is shared", function()
            local ann, bob = person(), person()
            local browser = made(ann, { title = "Mail" })
            assert(helper.save(ann, "Mail", STATE))
            test.eq(#assert(helper.browsers(bob, "list", {})).browsers, 0)
            test.eq(#assert(helper.store(bob, "list", {})).sessions, 0)
            test.eq(assert(helper.store(bob, "load", { name = "Mail" })).found, false)
            test.eq(helper.details(select(2, helper.store(bob, "load", { name = browser.browser_id }))).code, "denied")
            test.eq(helper.details(select(2, helper.store(bob, "delete", { name = browser.browser_id }))).code, "denied")
        end)

        test.it("shared to view, it gives no sign-in; shared to use, it does", function()
            local ann, bob = person(), person()
            local browser = made(ann, { title = "Mail" })
            assert(helper.save(ann, "Mail", STATE))
            helper.share(ann, browser.browser_id, bob, READ)
            local seen = assert(helper.browsers(bob, "list", {})).browsers[1]
            test.eq(seen.browser_id, browser.browser_id)
            test.eq(seen.owner, false)
            test.eq(seen.can_use, false)
            test.eq(#assert(helper.store(bob, "list", {})).sessions, 0)
            test.eq(helper.details(select(2, helper.store(bob, "load", { name = browser.browser_id }))).code, "denied")
            helper.share(ann, browser.browser_id, bob, READ + WRITE)
            local usable = assert(helper.store(bob, "list", {})).sessions[1]
            test.eq(usable.name, browser.browser_id)
            test.eq(usable.title, "Mail")
            test.eq(assert(helper.store(bob, "load", { name = usable.name })).state, STATE)
            -- A person who may use it may also keep its sign-in fresh.
            local saved = assert(helper.save(bob, usable.name, "{}", usable.version))
            test.eq(saved.name, usable.name)
            test.eq(assert(helper.store(ann, "load", { name = "Mail" })).state, "{}")
        end)

        test.it("only a person who may manage it can change or sign out", function()
            local ann, bob = person(), person()
            local id = made(ann, { title = "Mail" }).browser_id
            assert(helper.save(ann, "Mail", STATE))
            helper.share(ann, id, bob, READ + WRITE)
            test.eq(helper.details(select(2, helper.browsers(bob, "update", { browser_id = id, title = "Mine" }))).code, "denied")
            test.eq(helper.details(select(2, helper.browsers(bob, "delete", { browser_id = id }))).code, "denied")
            test.eq(helper.details(select(2, helper.store(bob, "delete", { name = id }))).code, "denied")
            helper.share(ann, id, bob, READ + WRITE + ADMIN)
            local changed = assert(helper.browsers(bob, "update", { browser_id = id, title = "Ours", start_url = "https://mail.example/", history_days = 3 }))
            test.eq(changed.title, "Ours")
            test.eq(changed.start_url, "https://mail.example/")
            test.eq(changed.name, "Mail")
            test.eq(assert(helper.store(bob, "delete", { name = id })).deleted, true)
            test.eq(assert(helper.browsers(ann, "get", { browser_id = id })).signed_in, false)
        end)

        test.it("its delete takes its sign-in, its history and its name", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            assert(helper.save(ann, "Mail", STATE))
            assert(helper.history(ann, "record", { page_id = "p-" .. id, kind = "open", ok = true, session = "Mail" }))
            assert(helper.browsers(ann, "delete", { browser_id = id }))
            for _ = 1, 100 do
                if #assert(helper.query("SELECT 1 FROM kickside_browsers WHERE component_id = $1", { id })) == 0 then break end
                helper.wait()
            end
            test.eq(#helper.query("SELECT 1 FROM kickside_browsers WHERE component_id = $1", { id }), 0)
            test.eq(#helper.query("SELECT 1 FROM kickside_browser_sessions WHERE actor_id = $1", { ann }), 0)
            test.eq(#helper.query("SELECT 1 FROM kickside_browser_runs WHERE actor_id = $1", { ann }), 0)
        end)

        test.it("is gone for everybody from its delete on, also before KickSide has cleaned it up", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            assert(helper.save(ann, "Mail", STATE))
            helper.execute("UPDATE kickside_components SET deleting_at = '2026-01-01T00:00:00Z' WHERE component_id = $1", { id })
            test.eq(#assert(helper.browsers(ann, "list", {})).browsers, 0)
            for _, name in ipairs({ "Mail", id }) do
                test.eq(helper.details(select(2, helper.store(ann, "load", { name = name }))).code, "denied")
            end
            test.eq(helper.details(select(2, helper.browsers(ann, "get", { browser_id = id }))).code, "denied")
            test.eq(helper.details(select(2, helper.browsers(ann, "update", { browser_id = id, title = "Post" }))).code, "denied")
        end)
    end)

    test.describe("the history of a browser", function()
        test.it("is for each person who may view the browser, and says who ran it", function()
            local ann, bob, eve = person(), person(), person()
            local id = made(ann, { title = "Mail" }).browser_id
            helper.share(ann, id, bob, READ + WRITE)
            helper.share(ann, id, eve, READ)
            local page = "p-" .. id
            assert(helper.history(bob, "record", { page_id = page, kind = "open", ok = true, session = id, url = "https://mail.example/", picture = "PIC", mime = "image/jpeg" }))
            for _, who in ipairs({ ann, eve }) do
                local runs = assert(helper.history(who, "runs", { session = id })).runs
                test.eq(#runs, 1)
                test.eq(runs[1].actor, bob)
                test.eq(#assert(helper.history(who, "steps", { page_id = page })).steps, 1)
                test.eq(assert(helper.history(who, "picture", { page_id = page, step = 1 })).picture, "PIC")
                test.eq(#assert(helper.history(who, "runs", {})).runs, 0)
            end
            test.eq(assert(helper.history(bob, "runs", {})).runs[1].actor, nil)
            local other = person()
            test.eq(helper.details(select(2, helper.history(other, "runs", { session = id }))).code, "denied")
            test.eq(#assert(helper.history(other, "steps", { page_id = page })).steps, 0)
            test.eq(helper.details(select(2, helper.history(eve, "delete", { page_id = page }))).code, "denied")
            -- The person who ran it does not own the record of it.
            test.eq(helper.details(select(2, helper.history(bob, "delete", { page_id = page }))).code, "denied")
            test.eq(assert(helper.history(ann, "steps", { page_id = page })).actor, bob)
            test.eq(assert(helper.history(ann, "steps", { page_id = page })).can_delete, true)
            test.eq(assert(helper.history(eve, "steps", { page_id = page })).can_delete, false)
            -- Without the browser, the run is not theirs to see either.
            helper.share(ann, id, bob, 0)
            test.eq(#assert(helper.history(bob, "runs", {})).runs, 0)
            test.eq(#assert(helper.history(bob, "steps", { page_id = page })).steps, 0)
            test.eq(helper.details(select(2, helper.history(bob, "picture", { page_id = page, step = 1 }))).code, "not_found")
            test.eq(assert(helper.history(ann, "delete", { page_id = page })).deleted, true)
        end)

        test.it("stays for the days of the browser", function()
            local ann = person()
            local id = made(ann, { title = "Mail", history_days = 2 }).browser_id
            local page = "p-" .. id
            assert(helper.history(ann, "record", { page_id = page, kind = "open", ok = true, session = "Mail" }))
            helper.execute("UPDATE kickside_browser_runs SET started_at = started_at - 172800, keep_until = keep_until - 172800 WHERE page_id = $1", { page })
            test.eq(#assert(helper.history(ann, "runs", { session = id })).runs, 0)
            test.eq(helper.retention().success, true)
            test.eq(#helper.query("SELECT 1 FROM kickside_browser_runs WHERE page_id = $1", { page }), 0)
            assert(helper.browsers(ann, "update", { browser_id = id, history_days = 0 }))
            test.eq(assert(helper.history(ann, "record", { page_id = page .. "b", kind = "open", ok = true, session = "Mail" })).recorded, false)
        end)

        test.it("a page that is open follows the settings of its browser, and belongs to a browser that its sign-in makes", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            local page = "p-" .. id
            assert(helper.history(ann, "record", { page_id = page, kind = "open", ok = true, session = "Mail" }))
            assert(helper.browsers(ann, "update", { browser_id = id, history_days = 0 }))
            test.eq(assert(helper.history(ann, "record", { page_id = page, kind = "tool", ok = true })).recorded, false)
            assert(helper.history(ann, "record", { page_id = "first", kind = "open", ok = true, session = "shop.example" }))
            assert(helper.save(ann, "shop.example", "{}"))
            assert(helper.history(ann, "record", { page_id = "first", kind = "close", ok = true }))
            local runs = assert(helper.history(ann, "runs", { session = "shop.example" })).runs
            test.eq(#runs, 1)
            test.eq(runs[1].page_id, "first")
        end)

        test.it("its cleanup is for KickSide, and not even its owner can call it", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            assert(helper.save(ann, "Mail", "{}"))
            test.eq(#assert(helper.by_member(ann, "kickside.browser_sessions.browsers:list", {})).browsers, 1)
            local _, err = helper.by_member(ann, "kickside.browser_sessions.browsers:teardown", { component_id = id })
            test.not_nil(err)
            test.eq(assert(helper.store(ann, "load", { name = "Mail" })).found, true)
        end)

        test.it("a start page that the screen would not open is refused at once", function()
            test.eq(helper.details(select(2, helper.browsers(person(), "create", { start_url = "http://shop.example" }))).code, "invalid_input")
            test.eq(helper.details(select(2, helper.browsers(person(), "create", { start_url = "https://me:secret@shop.example" }))).code, "invalid_input")
        end)

        test.it("a shorter time also counts for what is there", function()
            local ann = person()
            local id = made(ann, { title = "Mail", history_days = 30 }).browser_id
            assert(helper.history(ann, "record", { page_id = "p-" .. id, kind = "open", ok = true, session = "Mail", picture = "PIC", mime = "image/jpeg" }))
            helper.execute("UPDATE kickside_browser_runs SET started_at = started_at - 432000, keep_until = keep_until - 432000 WHERE page_id = $1", { "p-" .. id })
            test.eq(#assert(helper.history(ann, "runs", { session = id })).runs, 1)
            test.not_nil(select(2, helper.http(ann, "GET", "/browsers")).browsers[1].preview)
            assert(helper.browsers(ann, "update", { browser_id = id, history_days = 3 }))
            test.eq(#assert(helper.history(ann, "runs", { session = id })).runs, 0)
            test.is_nil(select(2, helper.http(ann, "GET", "/browsers")).browsers[1].preview)
            test.eq(helper.details(select(2, helper.history(ann, "picture", { page_id = "p-" .. id, step = 1 }))).code, "not_found")
        end)
    end)

    test.describe("the days of a sign-in", function()
        test.it("also count for a sign-in that is there, from its last save", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            assert(helper.save(ann, "Mail", "{}"))
            helper.execute("UPDATE kickside_browser_sessions SET saved_at = saved_at - 432000, expires_at = expires_at - 432000 WHERE actor_id = $1", { ann })
            local function days(): number
                local row = helper.query("SELECT saved_at, expires_at FROM kickside_browser_sessions WHERE actor_id = $1", { ann })[1]
                return (row.expires_at - row.saved_at) / 86400
            end
            assert(helper.browsers(ann, "update", { browser_id = id, sign_in_days = 365 }))
            test.eq(days(), 365)
            assert(helper.browsers(ann, "update", { browser_id = id, sign_in_days = -1 }))
            test.eq(days(), 30)
            assert(helper.browsers(ann, "update", { browser_id = id, sign_in_days = 1 }))
            test.eq(helper.store(ann, "load", { name = "Mail" }).found, false)
            test.eq(assert(helper.browsers(ann, "get", { browser_id = id })).signed_in, false)
        end)

        test.it("a name and the notes may have as many letters as the form says, in each language", function()
            local ann = person()
            local note, title = ("\208\150"):rep(4000), ("\208\150"):rep(200)
            local id = made(ann, { title = title }).browser_id
            local status, answer = helper.http(ann, "PATCH", "/browsers/" .. id, { note = note })
            test.eq(status, 200)
            test.eq(answer.browser.note, note)
            test.eq(select(1, helper.http(ann, "PATCH", "/browsers/" .. id, { note = note .. "x" })), 400)
            test.eq(select(1, helper.http(ann, "PATCH", "/browsers/" .. id, { title = title .. "x" })), 400)
        end)
    end)

    test.describe("a browser and agents", function()
        test.it("an agent finds the browser of its person, and changes it only as they may", function()
            local ann, bob = person(), person()
            local made_one = assert(helper.tool(ann, "manage", { action = "create_browser", title = "Shop", start_url = "shop.example" }))
            test.eq(made_one.start_url, "https://shop.example")
            helper.share(ann, made_one.browser_id, bob, READ)
            local seen = assert(helper.tool(bob, "read", { action = "list_browsers" })).browsers[1]
            test.eq(seen.site, "shop.example")
            test.eq(seen.session, made_one.browser_id)
            test.eq(seen.can_use, false)
            test.eq(assert(helper.tool(bob, "read", { action = "get_browser", browser_id = seen.browser_id })).start_url, "https://shop.example")
            test.is_nil((helper.tool(bob, "manage", { action = "delete_browser", browser_id = seen.browser_id })))
            assert(helper.history(ann, "record", { page_id = "p-" .. seen.browser_id, kind = "open", ok = true, session = "Shop" }))
            test.eq(#assert(helper.tool(bob, "read", { action = "list_runs", session = seen.session })).runs, 1)
            test.eq(assert(helper.tool(ann, "manage", { action = "delete_browser", browser_id = seen.browser_id })).deleted, true)
        end)
    end)

    test.describe("the declarations", function()
        test.it("each address is for the members of the app", function()
            local allowed: { [string]: boolean } = {}
            for _, id in ipairs(registry.get("kickside.browser_sessions.security:member_endpoints").data.policy.resources) do allowed[id] = true end
            local found = assert(registry.find({ [".kind"] = "http.endpoint", [".ns"] = "kickside.browser_sessions.api" }))
            test.ok(#found >= 16)
            for _, entry in ipairs(found) do test.is_true(allowed[entry.id]) end
        end)

        test.it("the functions of the session store are in no policy of a person", function()
            for _, name in ipairs({ "module_access", "module_runtime", "member_endpoints", "tools" }) do
                for _, id in ipairs(registry.get("kickside.browser_sessions.security:" .. name).data.policy.resources) do
                    for _, secret in ipairs({ "load", "save", "list", "delete", "binding" }) do
                        local store = "kickside.browser_sessions.store:" .. secret
                        test.is_true(registry.get(store) ~= nil)
                        test.is_true(id ~= store)
                    end
                end
            end
        end)

        test.it("each port starts from an event that a browser gives", function()
            local given: { [string]: boolean } = {}
            for _, one in ipairs(registry.get("kickside.browser_sessions:browser").meta.events.output) do given[one.type] = true end
            local ports = assert(registry.find({ ["meta.type"] = "kickside.automation.port", [".ns"] = "kickside.browser_sessions" }))
            test.eq(#ports, 5)
            for _, port in ipairs(ports) do
                test.eq(port.data.binding, "kickside.browser_sessions:browser")
                test.is_true(given[port.data.event])
                test.eq(registry.get(port.data.event).meta.type, "kickside.core.threads.event")
            end
        end)
    end)

    test.describe("the events of a browser", function()
        test.it("a new browser has its thread, so an automation can wait for its first event", function()
            test.eq(#helper.events(made(person(), { title = "New" }).browser_id), 0)
        end)

        test.it("who may delete a browser deletes it, and who may only change it does not", function()
            local ann, bob = person(), person()
            local one = made(ann, { title = "Shop" })
            helper.share(ann, one.browser_id, bob, READ + 8)
            test.eq(helper.details(select(2, helper.browsers(bob, "remove", { browser_id = one.browser_id }))).code, "denied")
            helper.share(ann, one.browser_id, bob, READ + 4)
            test.eq(assert(helper.browsers(bob, "remove", { browser_id = one.browser_id })).deleted, true)
        end)

        test.it("a page that an agent opens is a use of its browser", function()
            local ann = person()
            local browser = made(ann, { title = "Shop" })
            test.is_nil(browser.last_used_at)
            assert(helper.history(ann, "record", { page_id = "p-" .. browser.browser_id, kind = "open", ok = true, session = "Shop" }))
            test.ok(assert(helper.browsers(ann, "list", {})).browsers[1].last_used_at ~= nil)
        end)

        test.it("a page that needs a person tells the thread and the inbox the same", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            local handoff = "h-" .. id
            local input = { page_id = "p-" .. id, handoff_id = handoff, reason = "challenge", message = "Please help.", expires_at = "2030-01-01T00:00:00Z", session = "Mail" }
            local told = assert(helper.notice(ann, "started", input))
            test.eq(told.card.tag, "kickside-browser")
            local event = helper.events(id)[1]
            test.eq(event.type, "kickside.browser_sessions.events:help.requested")
            local card = helper.inbox(ann)[1]
            -- An automation can pass the event on to the inbox as it is, and both make one item.
            for _, field in ipairs({ "item_type", "title", "content", "priority", "source_id", "aggregate_key" }) do
                test.not_nil(event.body[field])
                test.eq(event.body[field], card[field])
            end
            test.eq(event.body.metadata.handoff_id, handoff)
            test.eq(event.body.card.tag, "kickside-browser")
            test.eq(event.body.person, ann)
            assert(helper.notice(ann, "ended", { page_id = input.page_id, handoff_id = handoff, outcome = "done" }))
            local ended = helper.events(id)[2]
            test.eq(ended.type, "kickside.browser_sessions.events:help.ended")
            test.eq(ended.body.status, "resolved")
            test.eq(ended.body.outcome, "done")
            test.eq(ended.body.aggregate_key, event.body.aggregate_key)
            -- A target of an automation that takes a message, such as the inbox or a channel, needs a text.
            test.eq(ended.body.title, "A browser page no longer waits for you")
            test.eq(ended.body.content, "It was given back to the agent.")
            test.eq(#helper.inbox(ann), 0)
        end)

        test.it("another person cannot end a request of the thread", function()
            local ann, bob = person(), person()
            local id = made(ann, { title = "Mail" }).browser_id
            assert(helper.notice(ann, "started", { page_id = "p-" .. id, handoff_id = "h-" .. id, reason = "other", message = "", expires_at = "2030-01-01T00:00:00Z", session = "Mail" }))
            assert(helper.notice(bob, "ended", { page_id = "p-" .. id, handoff_id = "h-" .. id, outcome = "expired" }))
            test.eq(#kinds(id), 1)
        end)

        test.it("with the inbox turned off, only the thread is told", function()
            local ann = person()
            local id = made(ann, { title = "Mail", ask_in_inbox = false }).browser_id
            assert(helper.notice(ann, "started", { page_id = "p-" .. id, handoff_id = "h-" .. id, reason = "other", message = "", expires_at = "2030-01-01T00:00:00Z", session = "Mail" }))
            test.eq(#helper.inbox(ann), 0)
            test.eq(kinds(id)[1], "help.requested")
        end)

        test.it("the start and the end of a run and a saved sign-in are events, without the address of the page", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            local page = "p-" .. id
            assert(helper.history(ann, "record", { page_id = page, kind = "open", ok = true, session = "Mail", url = "https://mail.example/inbox?token=canary", title = "Mail" }))
            assert(helper.history(ann, "record", { page_id = page, kind = "tool", ok = true, name = "browser_click" }))
            assert(helper.save(ann, "Mail", STATE))
            assert(helper.history(ann, "record", { page_id = page, kind = "close", ok = true }))
            test.eq(table.concat(kinds(id), " "), "run.started sign_in.saved run.ended")
            local first = helper.events(id)[1].body
            test.eq(first.site, "https://mail.example")
            test.eq(first.run_id, page)
        end)

        test.it("a page that closes while it waits for a person ends the request", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            local page = "p-" .. id
            assert(helper.history(ann, "record", { page_id = page, kind = "open", ok = true, session = "Mail" }))
            assert(helper.notice(ann, "started", { page_id = page, handoff_id = "h-" .. id, reason = "other", message = "", expires_at = "2030-01-01T00:00:00Z", session = "Mail" }))
            assert(helper.history(ann, "record", { page_id = page, kind = "close", ok = true }))
            test.eq(table.concat(kinds(id), " "), "run.started help.requested help.ended run.ended")
            test.eq(#helper.inbox(ann), 0)
        end)

        test.it("a page that ended by itself ends its run and its request, once", function()
            local ann = person()
            local id = made(ann, { title = "Mail" }).browser_id
            local page = "p-" .. id
            assert(helper.history(ann, "record", { page_id = page, kind = "open", ok = true, session = "Mail" }))
            assert(helper.notice(ann, "started", { page_id = page, handoff_id = "h-" .. id, reason = "other", message = "", expires_at = "2030-01-01T00:00:00Z", session = "Mail" }))
            test.eq(helper.page_over(page, "somebody", "idle").recorded, false)
            test.eq(helper.page_over(page, ann, "idle").recorded, true)
            test.eq(helper.page_over(page, ann, "idle").recorded, false)
            test.eq(table.concat(kinds(id), " "), "run.started help.requested help.ended run.ended")
            test.eq(#helper.inbox(ann), 0)
            local seen = assert(helper.history(ann, "runs", {})).runs[1]
            test.eq(seen.ended, true)
            local steps = assert(helper.history(ann, "steps", { page_id = page })).steps
            test.eq(steps[#steps].kind .. " " .. steps[#steps].name, "close idle")
        end)

        test.it("a run ends also when its person may not use the browser any longer", function()
            local ann, ben = person(), person()
            local id = made(ann, { title = "Mail" }).browser_id
            helper.share(ann, id, ben, 3)
            local page = "p-" .. id
            assert(helper.history(ben, "record", { page_id = page, kind = "open", ok = true, session = id }))
            helper.share(ann, id, ben, 0)
            helper.page_over(page, ben, "session_over")
            test.eq(assert(helper.history(ann, "runs", { session = "Mail" })).runs[1].ended, true)
        end)

        test.it("no member can say that a page is over", function()
            local _, err = helper.by_member(person(), "kickside.browser_sessions.history:ended", { page_id = "p", actor = "a", reason = "idle" })
            test.not_nil((select(2, helper.by_member(person(), "kickside.browser_sessions.notice:over", { page_id = "p", handoff_id = "h", actor = "a", outcome = "expired" }))))
            test.not_nil(err)
        end)
    end)
end)

return { run = function(o) return run(o) end }

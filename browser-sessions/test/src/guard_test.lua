-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The steps that wait for the yes of the person: the usual ones, the ones of a browser, and a check of another module.
local test = require("test")
local uuid = require("uuid")
local json = require("json")
local registry = require("registry")
local helper = require("helper")

local USE = 3
local ORDER = { page_id = "p1", rule = "order", title = "Place an order or pay", kind = "press", control = "Place your order", url = "https://shop.example/checkout" }

local function person(): string return "person-" .. uuid.v4() end

local function change(actor: string, id: string, steps: any): (integer, any) return helper.http(actor, "PATCH", "/browsers/" .. id, { steps = steps }) end

local function rules(actor: string, session: string?): any
    return assert(helper.guard(actor, "rules", { session = session, url = "https://shop.example/" })).rules
end

local function decide(actor: string, total: string): any
    local input: { [string]: any } = { session = "Shop", show = { { label = "Total", text = total } } }
    for k, v in pairs(ORDER) do input[k] = v end
    return assert(helper.guard(actor, "decide", input))
end

-- shop makes a browser whose order has the given check.
local function shop(actor: string, check: string?): string
    local id = assert(helper.browsers(actor, "create", { title = "Shop" })).browser_id
    local status, answer = change(actor, id, { { id = "order", title = "Place an order or pay", pages = { "checkout" }, buttons = { "place your order" }, check = check } })
    if status ~= 200 then error("update: " .. tostring(answer.error)) end
    return id
end

local run = test.run_cases(function()
    test.describe("the steps that wait for the person", function()
        test.it("each page asks before an order, also without a browser", function()
            local ann = person()
            assert(helper.browsers(ann, "create", { title = "Shop" }))
            for _, session in ipairs({ "Shop", "new-name", "" }) do
                local list = rules(ann, session ~= "" and session or nil)
                test.eq(list[1].id, "order")
                test.eq(list[1].pages[1], "**checkout**")
                test.eq(list[1].show[1].label, "Total")
                test.eq(#list[2].pages, 0)
            end
        end)

        test.it("the module sets itself as the guard of the browser module", function()
            test.eq(assert(registry.get("wippy.browser.protect:config")).data.binding, "kickside.browser_sessions.guard:binding")
        end)

        test.it("a script has no sign-in, and so no steps", function()
            test.eq(#assert(helper.guard(person(), "rules", { script = true })).rules, 0)
        end)

        test.it("the owner changes them on the screen, for each person who uses the browser", function()
            local ann, bob = person(), person()
            local id = assert(helper.browsers(ann, "create", { title = "Bank" })).browser_id
            helper.share(ann, id, bob, USE)
            local steps = { { title = "Send money", pages = { "/transfer" }, buttons = {} }, { title = "Old", buttons = { "x" }, on = false } }
            test.eq((change(bob, id, steps)), 403)
            local status, answer = change(ann, id, steps)
            test.eq(status, 200)
            test.eq(answer.browser.steps[1].title, "Send money")
            test.eq(answer.browser.steps[2].on, false)
            for actor, session in pairs({ [ann] = "Bank", [bob] = id }) do
                local list = rules(actor, session)
                test.eq(#list, 1)
                test.eq(list[1].pages[1], "**/transfer**")
            end
            -- Without steps, the owner has turned the question off.
            test.eq((change(ann, id, {})), 200)
            test.eq(#rules(ann, "Bank"), 0)
        end)

        test.it("a step without pages and buttons, or with a check that is not there, is refused", function()
            local ann = person()
            local id = shop(ann)
            for _, step in ipairs({ { title = "Nothing" }, { title = "", buttons = { "x" } }, { title = "X", buttons = { "x" }, check = "app:none" }, { title = "X", buttons = { ("x"):rep(201) } } }) do
                test.eq((change(ann, id, { step })), 400)
            end
        end)

        test.it("an agent cannot change them, also when it works for the owner", function()
            local ann = person()
            local id = shop(ann)
            test.eq(helper.details(select(2, helper.browsers(ann, "update", { browser_id = id, steps = {} }))).code, "denied")
            test.eq(helper.details(select(2, helper.browsers(ann, "create", { title = "Mine", steps = {} }))).code, "denied")
            assert(helper.tool(ann, "manage", { action = "update_browser", browser_id = id, title = "Shop 2", steps = {} }))
            test.eq(#rules(ann, "Shop"), 1)
        end)
    end)

    test.describe("a check of another module", function()
        test.it("stands in the settings with its title", function()
            local ann = person()
            local checks = assert(helper.browsers(ann, "get", { browser_id = shop(ann) })).checks
            test.eq(checks[2].id, "app:card_check_binding")
            test.eq(checks[2].title, "Card of the company")
        end)

        test.it("asks with more to see, allows or refuses", function()
            local ann = person()
            shop(ann, "app:card_check_binding")
            local asked = decide(ann, "Order total $45.10")
            test.eq(asked.action, "ask")
            test.eq(asked.show[1].text, "Card of the company")
            test.eq(decide(ann, "$3.20").action, "allow")
            test.eq(decide(ann, "$2000").action, "refuse")
        end)

        test.it("the person decides without a check, and when it fails", function()
            local ann, bob = person(), person()
            shop(ann)
            shop(bob, "app:card_check_broken_binding")
            test.eq(decide(ann, "$3.20").action, "ask")
            test.eq(decide(bob, "$3.20").action, "ask")
        end)
    end)

    test.describe("the card of a step", function()
        test.it("says what waits, what it costs, and that nothing is done yet", function()
            local ann = person()
            shop(ann)
            assert(helper.notice(ann, "started", { page_id = "p9", handoff_id = "h9", reason = "approval", message = "Place an order or pay", expires_at = "2030-01-01T00:00:00Z", session = "Shop",
                step = { title = "Place an order or pay", control = "Place your order", url = ORDER.url, show = { { label = "Total", text = "$45.10" } } } }))
            local card = helper.inbox(ann)[1]
            test.eq(card.title, "Shop: Place an order or pay?")
            test.eq(card.content, "Total: $45.10\nNothing is pressed until you confirm.")
            local told = json.encode(helper.events(card.source_id))
            test.is_true(told:find("help.requested", 1, true) ~= nil)
            test.is_true(told:find("45.10", 1, true) == nil)
        end)
    end)
end)

return { run = function(o) return run(o) end }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local helper = require("helper")

local ALICE, BOB = "alice", "bob"

local function started(id: string): any
    return { page_id = "page-" .. id, handoff_id = id, reason = "challenge", message = "Please help", expires_at = "2030-01-01T00:00:00Z" }
end
local function ended(id: string): any return { page_id = "page-" .. id, handoff_id = id, outcome = "done" } end

-- same compares two lists of plain values.
local function same(got: { any }, want: { any })
    for i = 1, math.max(#got, #want) do test.eq(got[i], want[i]) end
end

local run = test.run_cases(function()
    test.describe("the card of a handoff", function()
        test.it("comes to the inbox of its person, and goes at the end", function()
            test.eq(helper.notice(ALICE, "started", started("h1")).told, true)
            local card = helper.inbox(ALICE)[1]
            same({ card.title, card.metadata.handoff_id, card.metadata.page_id }, { "A website asks for a person", "h1", "page-h1" })
            test.contains(card.content, "Please help")
            test.eq(#helper.inbox(BOB), 0)
            test.not_nil((helper.notice(ALICE, "ended", ended("h1"))))
            test.not_nil((helper.notice(ALICE, "ended", ended("h1"))))
            test.eq(#helper.inbox(ALICE), 0)
        end)

        test.it("goes when nobody answered, and the browser module says so", function()
            test.eq(helper.notice(ALICE, "started", started("h5")).told, true)
            test.eq(assert(helper.request_over("page-h5", "h5", ALICE, "expired")).told, true)
            test.eq(#helper.inbox(ALICE), 0)
        end)

        test.it("goes at the next start of the app, and its flow hears it", function()
            test.eq(helper.notice(ALICE, "started", started("h6")).told, true)
            helper.execute("UPDATE kickside_browser_requests SET flow_id = 'flow', signal_id = 'lost6' WHERE handoff_id = 'h6'")
            test.eq(helper.retention().success, true)
            test.eq(#helper.inbox(ALICE), 1)
            helper.forget_page("page-h6")
            test.eq(helper.retention().success, true)
            test.eq(#helper.inbox(ALICE), 0)
            local heard = helper.resumed()
            same({ heard[#heard].signal_id, heard[#heard].payload.outcome }, { "lost6", "page_ended" })
            test.eq(#helper.query("SELECT 1 FROM kickside_browser_requests WHERE handoff_id = 'h6'"), 0)
        end)

        test.it("an account that is deleted leaves no request", function()
            test.eq(helper.notice(BOB, "started", started("h7")).told, true)
            assert(helper.forget(BOB))
            test.eq(#helper.query("SELECT 1 FROM kickside_browser_requests WHERE handoff_id = 'h7'"), 0)
        end)

        test.it("is an error when the inbox takes no card, and leaves nothing", function()
            helper.inbox(ALICE, true)
            local told, err = helper.notice(ALICE, "started", started("h2"))
            helper.inbox(ALICE, false)
            test.is_nil(told)
            same({ helper.details(err).reason, #helper.inbox(ALICE) }, { "inbox", 0 })
        end)

        test.it("does not stay when the end comes before it", function()
            test.not_nil((helper.notice(ALICE, "ended", ended("h3"))))
            test.not_nil((helper.notice(ALICE, "started", started("h3"))))
            test.eq(#helper.inbox(ALICE), 0)
        end)

        test.it("stays when another person says that it has ended", function()
            test.not_nil((helper.notice(BOB, "ended", ended("h4"))))
            test.not_nil((helper.notice(ALICE, "started", started("h4"))))
            test.eq(#helper.inbox(ALICE), 1)
            test.not_nil((helper.notice(BOB, "ended", ended("h4"))))
            test.eq(#helper.inbox(ALICE), 1)
            test.not_nil((helper.notice(ALICE, "ended", ended("h4"))))
        end)
    end)
end)

return { run = function(o) return run(o) end }

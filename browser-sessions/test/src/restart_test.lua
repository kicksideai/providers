-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- What a new start of the app finds. Each function is a suite of its own, for one start (see the Makefile).
local test = require("test")
local helper = require("helper")

local ALICE, NAME, STATE = "alice", "restart", '{"cookies":[{"name":"sid","value":"MADE-UP-RESTART"}],"origins":[]}'

local write = test.run_cases(function()
    test.describe("before the restart", function()
        test.it("saves a session", function()
            helper.execute("DELETE FROM kickside_browser_sessions")
            test.is_nil(select(2, helper.save(ALICE, NAME, STATE)))
        end)
    end)
end)

local read = test.run_cases(function()
    test.describe("after the restart", function()
        test.it("the session is there for its user only, with the same content", function()
            helper.execute("DELETE FROM kickside_browser_sessions WHERE actor_id = 'none'")
            test.eq(helper.store(ALICE, "load", { name = NAME }).state, STATE)
            test.eq(helper.browser(ALICE, "list_sessions", {}).sessions[1].name, NAME)
            test.is_false(helper.store("bob", "load", { name = NAME }).found)
        end)
    end)
end)

local other_key = test.run_cases(function()
    test.describe("with another key", function()
        test.it("the session is an error, not a missing session", function()
            helper.execute("DELETE FROM kickside_browser_sessions WHERE actor_id = 'none'")
            local r, err = helper.store(ALICE, "load", { name = NAME })
            test.is_nil(r)
            test.eq(helper.details(err).reason, "damaged_session")
        end)
    end)
end)

local no_key = test.run_cases(function()
    test.describe("without a key", function()
        test.it("nothing is saved and nothing is stored as plain text", function()
            helper.execute("DELETE FROM kickside_browser_sessions WHERE actor_id = 'nokey'")
            local r, err = helper.save("nokey", "shop", STATE)
            test.is_nil(r)
            test.eq(helper.details(err).reason, "encryption_key")
            test.eq(#helper.query("SELECT name FROM kickside_browser_sessions WHERE actor_id = 'nokey'"), 0)
        end)
    end)
end)

return {
    write = function(o) return write(o) end, read = function(o) return read(o) end,
    other_key = function(o) return other_key(o) end, no_key = function(o) return no_key(o) end,
}

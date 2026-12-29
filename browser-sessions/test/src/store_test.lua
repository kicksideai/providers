-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The encrypted session store, and the way to it through the functions of wippy/browser.
local test = require("test")
local time = require("time")
local registry = require("registry")
local helper = require("helper")
local rows = require("rows")

local ALICE, BOB = "alice", "bob"
local SECRET = "MADE-UP-SESSION-TOKEN-5e10"
local STATE = '{"cookies":[{"name":"sid","value":"' .. SECRET .. '"}],"origins":[]}'

local function reason(err: any): string? return helper.details(err).reason end

local function define_tests()
    test.describe("encrypted browser sessions", function()
        test.before_each(function()
            helper.execute("DELETE FROM kickside_browser_sessions")
            helper.execute("DELETE FROM kickside_browsers")
        end)

        test.it("the browser module uses this store", function()
            test.eq(registry.get("wippy.browser.store:config").data.binding, "kickside.browser_sessions.store:binding")
        end)

        test.it("a session comes back, and the database has no plain text of it", function()
            local saved = assert(helper.save(ALICE, "shop", STATE))
            test.eq(saved.bytes, #STATE)
            test.is_nil(saved.state)
            local got = helper.store(ALICE, "load", { name = "shop" })
            test.eq(got.state, STATE)
            test.eq(got.version, saved.version)
            for _, row in ipairs(helper.query("SELECT * FROM kickside_browser_sessions")) do
                for _, value in pairs(row) do test.is_false(string.find(tostring(value), SECRET, 1, true) ~= nil) end
            end
        end)

        test.it("two users with the same name do not meet", function()
            assert(helper.save(ALICE, "shop", STATE))
            test.is_false(helper.store(BOB, "load", { name = "shop" }).found)
            test.eq(#helper.store(BOB, "list", {}).sessions, 0)
            test.is_false(helper.store(BOB, "delete", { name = "shop" }).deleted)
            assert(helper.save(BOB, "shop", "{}"))
            test.eq(helper.store(ALICE, "load", { name = "shop" }).state, STATE)
        end)

        test.it("a row that is moved to another user, renamed or changed does not open", function()
            local first = assert(helper.save(ALICE, "shop", STATE))
            helper.execute("UPDATE kickside_browser_sessions SET actor_id = $1", { BOB })
            test.eq(reason(select(2, helper.store(BOB, "load", { name = "shop" }))), "damaged_session")
            helper.execute("UPDATE kickside_browser_sessions SET actor_id = $1, name = 'other'", { ALICE })
            test.eq(reason(select(2, helper.store(ALICE, "load", { name = "other" }))), "damaged_session")
            helper.execute("UPDATE kickside_browser_sessions SET name = 'shop', version = 'older'")
            test.eq(reason(select(2, helper.store(ALICE, "load", { name = "shop" }))), "damaged_session")
            helper.execute("UPDATE kickside_browser_sessions SET version = $1, sealed = 'AAAA'", { first.version })
            local _, err = helper.browser(ALICE, "open", { url = "https://example.com/", session = "shop" })
            test.eq(helper.details(err).code, "internal")
            test.eq(reason(err), "damaged_session")
        end)

        test.it("a save replaces only the version that it expects", function()
            local first = assert(helper.save(ALICE, "shop", "{}"))
            test.eq(reason(select(2, helper.save(ALICE, "shop", STATE))), "stale_session")
            local second = assert(helper.save(ALICE, "shop", STATE, first.version))
            test.is_true(second.version ~= first.version)
            local _, err = helper.save(ALICE, "shop", "{}", first.version)
            test.eq(reason(err), "stale_session")
            test.is_false(err:retryable())
            test.eq(helper.store(ALICE, "load", { name = "shop" }).state, STATE)
        end)

        test.it("of many saves at one time, one wins", function()
            local first = assert(helper.save(ALICE, "shop", "{}"))
            local done = channel.new(8)
            for i = 1, 8 do
                coroutine.spawn(function()
                    done:send(helper.save(ALICE, "shop", '{"n":' .. tostring(i) .. "}", first.version) ~= nil)
                end)
            end
            local won = 0
            for _ = 1, 8 do
                if done:receive() then won = won + 1 end
            end
            test.eq(won, 1)
        end)

        test.it("a sign-in that was deleted does not come back from a page that is still open", function()
            local who = "ann-" .. tostring(time.now():unix_nano())
            local first = assert(helper.save(who, "shop", "{}"))
            test.eq(assert(helper.store(who, "delete", { name = "shop" })).deleted, true)
            test.eq(helper.details(select(2, helper.save(who, "shop", "{}", first.version))).reason, "stale_session")
            test.eq(assert(helper.store(who, "load", { name = "shop" })).found, false)
        end)

        test.it("a session that is over is gone, and its name is free", function()
            local first = assert(helper.save(ALICE, "shop", STATE))
            assert(helper.save(BOB, "shop", STATE))
            helper.execute("UPDATE kickside_browser_sessions SET expires_at = 1")
            test.is_false(helper.store(ALICE, "load", { name = "shop" }).found)
            test.eq(#helper.store(ALICE, "list", {}).sessions, 0)
            test.eq(helper.details(select(2, helper.save(ALICE, "shop", "{}", first.version))).reason, "stale_session")
            assert(helper.save(ALICE, "shop", "{}"))
            -- The sweep of KickSide runs in this app, too, and can be the one that deletes it.
            test.not_nil((rows.purge(time.now():unix())))
            local left = helper.query("SELECT actor_id FROM kickside_browser_sessions")
            test.eq(#left, 1)
            test.eq(left[1].actor_id, ALICE)
        end)

        test.it("a session of 1 MiB fits, a larger one does not, and a user has at most 50", function()
            local large = '"' .. string.rep('\\"', 524287) .. '"'
            test.eq(#large, 1048576)
            assert(helper.save(ALICE, "large", large))
            test.eq(helper.store(ALICE, "load", { name = "large" }).state, large)
            test.eq(helper.details(select(2, helper.save(ALICE, "more", large .. " "))).limit, "session_bytes")
            for i = 2, 50 do assert(helper.save(ALICE, "s" .. tostring(i), "{}")) end
            test.eq(helper.details(select(2, helper.save(ALICE, "s51", "{}"))).limit, "sessions_per_user")
            assert(helper.save(BOB, "s51", "{}"))
            -- The limit is for new browsers. One that is there can be signed in again, also when there are more than the app allows now.
            assert(helper.store(ALICE, "delete", { name = "s2" }))
            helper.execute("INSERT INTO kickside_browser_sessions (actor_id, name, version, sealed, bytes, cookies, origins, saved_at, expires_at) SELECT actor_id, 'from-before', version, sealed, bytes, cookies, origins, saved_at, expires_at FROM kickside_browser_sessions WHERE actor_id = 'alice' AND name = 's3'")
            assert(helper.save(ALICE, "s2", "{}"))
        end)

        test.it("a browser says whether its sign-in is kept up to date, or follows the app", function()
            local id = assert(helper.browsers(ALICE, "create", { title = "Shop" })).browser_id
            local function keep(): any return helper.store(ALICE, "check", { name = "Shop" }).keep end
            test.eq(assert(helper.browsers(ALICE, "get", { browser_id = id })).keep_sign_in, "")
            test.eq(keep(), true)
            test.eq(assert(helper.browsers(ALICE, "update", { browser_id = id, keep_sign_in = "off" })).keep_sign_in, "off")
            test.eq(keep(), false)
            assert(helper.save(ALICE, "Shop", STATE))
            test.eq(helper.store(ALICE, "load", { name = "Shop" }).keep, false)
            assert(helper.browsers(ALICE, "update", { browser_id = id, keep_sign_in = "" }))
            test.eq(keep(), true)
            test.eq(helper.details(select(2, helper.browsers(ALICE, "update", { browser_id = id, keep_sign_in = "maybe" }))).code, "invalid_input")
        end)

        test.it("a save that nobody asked for keeps the sign-in longer, and starts no automation", function()
            local id = assert(helper.browsers(ALICE, "create", { title = "Shop" })).browser_id
            local first = assert(helper.save(ALICE, "Shop", STATE))
            local before = #helper.events(id)
            helper.execute("UPDATE kickside_browser_sessions SET expires_at = expires_at - 86400")
            local again = assert(helper.store(ALICE, "save", { name = "Shop", state = STATE, cookies = 1, origins = 1, expected_version = first.version, automatic = true }))
            test.is_true(again.expires_at >= first.expires_at)
            test.eq(#helper.events(id), before)
        end)

        test.it("a member lists and deletes through the browser module", function()
            assert(helper.save(ALICE, "shop", STATE))
            local list = assert(helper.browser(ALICE, "list_sessions", {})).sessions
            test.eq(#list, 1)
            test.is_false(list[1].in_use)
            test.is_nil(list[1].version)
            test.eq(helper.details(select(2, helper.browser(BOB, "delete_session", { name = "shop" }))).code, "not_found")
            test.is_true(helper.browser(ALICE, "delete_session", { name = "shop" }).deleted)
            test.is_false(helper.store(ALICE, "load", { name = "shop" }).found)
        end)
    end)
end

local cases = test.run_cases(define_tests)
return { run = function(options) return cases(options) end }

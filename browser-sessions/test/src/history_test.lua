-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The encrypted history of browser runs, and the way to it from the functions of wippy/browser.
local test = require("test")
local funcs = require("funcs")
local time = require("time")
local fs = require("fs")
local registry = require("registry")
local helper = require("helper")
local run_rows = require("run_rows")
local browser_rows = require("browser_rows")
local upkeep = require("upkeep")
local pages = require("pages")

local ALICE, BOB = "alice", "bob"
local DAY = 24 * 3600
local SECRET = "MADE-UP-ORDER-7741"

local function volume(): any return assert(fs.get("app:uploads")) end
local function path_of(address: string): string return address:match("^fs://[^/]+/(.+)$") or "" end

-- file_of returns the bytes of a file, or nil when it is gone.
local function file_of(address: string): any return (volume():readfile(path_of(address))) end

-- files returns the addresses of the pictures of all steps.
local function files(): { string }
    local out: { string } = {}
    for i, row in ipairs(helper.query("SELECT DISTINCT picture_file FROM kickside_browser_run_steps WHERE picture_file IS NOT NULL")) do out[i] = row.picture_file end
    return out
end

local function record(actor: string, page_id: string, more: any?): any
    local input: any = { page_id = page_id, kind = "tool", name = "browser_click", detail = SECRET, ok = true, url = "https://shop.example/" .. SECRET, title = "Shop", picture = "JPEG" .. SECRET, mime = "image/jpeg" }
    for k, v in pairs(more or {}) do input[k] = v end
    return assert(helper.history(actor, "record", input))
end

local run = test.run_cases(function()
    test.describe("history of browser runs", function()
        test.before_each(function()
            helper.execute("DELETE FROM kickside_browser_run_steps")
            helper.execute("DELETE FROM kickside_browser_runs")
            helper.execute("DELETE FROM kickside_browser_loose_pictures")
        end)

        test.it("the browser module keeps its runs here", function()
            test.eq(registry.get("wippy.browser.history:config").data.binding, "kickside.browser_sessions.history:binding")
        end)

        test.it("each migration goes to the database of the app, so the sweep of KickSide works", function()
            local count = 0
            for _, entry in ipairs(assert(registry.find({ ["meta.type"] = "migration" }))) do
                if string.find(entry.id, "^kickside%.browser_sessions%.migrations:") ~= nil then
                    count = count + 1
                    test.eq(type(entry.meta.target_db), "string", entry.id)
                end
            end
            test.eq(count, 1)
        end)

        test.it("a page closes once, and a close brings no deleted run back", function()
            local close = { page_id = "p1", kind = "close", ok = true }
            record(ALICE, "p1", { kind = "open", name = nil })
            test.eq(assert(helper.history(ALICE, "record", close)).recorded, true)
            test.eq(assert(helper.history(ALICE, "record", close)).recorded, false)
            test.eq(assert(helper.history(ALICE, "runs", {})).runs[1].steps, 2)
            assert(helper.history(ALICE, "delete", { page_id = "p1" }))
            test.eq(assert(helper.history(ALICE, "record", close)).recorded, false)
            test.eq(#assert(helper.history(ALICE, "runs", {})).runs, 0)
        end)

        test.it("a run tells how it went: a problem that stays, and a request that nobody confirmed", function()
            local function result(page_id: string): any
                for _, one in ipairs(assert(helper.history(ALICE, "runs", {})).runs) do
                    if one.page_id == page_id then return one.result end
                end
                return "no run"
            end
            record(ALICE, "p1", { kind = "open" })
            test.is_nil(result("p1"))
            record(ALICE, "p1", { ok = false, error = "The button is not there." })
            test.eq(result("p1"), "failed")
            record(ALICE, "p1")
            test.is_nil(result("p1"))
            record(ALICE, "p1", { ok = false, error = "The button is not there." })
            record(ALICE, "p1", { kind = "close" })
            test.eq(result("p1"), "failed")
            for i, one in ipairs({ { "cancelled", "refused", "refused" }, { "cancelled", "", "cancelled" }, { "expired", "", "expired" } }) do
                local page_id = "p" .. tostring(i + 1)
                record(ALICE, page_id, { kind = "open" })
                record(ALICE, page_id, { kind = "handoff_ended", name = one[1], detail = one[2] })
                record(ALICE, page_id, { ok = false, error = "The person did not confirm." })
                record(ALICE, page_id)
                record(ALICE, page_id, { kind = "close" })
                test.eq(result(page_id), one[3])
            end
            record(ALICE, "p5", { kind = "open" })
            record(ALICE, "p5", { kind = "handoff_ended", name = "expired" })
            record(ALICE, "p5", { kind = "handoff_ended", name = "done" })
            test.is_nil(result("p5"))
        end)

        test.it("a run comes back in its order, and the database has no plain text of it", function()
            record(ALICE, "p1", { kind = "open", name = nil })
            record(ALICE, "p1", { ok = false, error = "no such element" })
            helper.history(ALICE, "record", { page_id = "p1", kind = "close", ok = true })
            local list = assert(helper.history(ALICE, "runs", {})).runs
            test.eq(#list, 1)
            test.eq(list[1].steps, 3)
            test.eq(list[1].ended, true)
            test.eq(list[1].title, "Shop")
            local steps = assert(helper.history(ALICE, "steps", { page_id = "p1" })).steps
            test.eq(steps[1].kind, "open")
            test.eq(steps[2].error, "no such element")
            test.eq(steps[2].has_picture, true)
            test.eq(steps[3].has_picture, false)
            test.eq(assert(helper.history(ALICE, "picture", { page_id = "p1", step = 2 })).picture, "JPEG" .. SECRET)
            for _, row in ipairs(helper.query("SELECT * FROM kickside_browser_run_steps")) do
                for _, value in pairs(row) do test.is_false(string.find(tostring(value), SECRET, 1, true) ~= nil) end
            end
        end)

        test.it("a browser shows its last page and the icon of its own site, and the database has neither as plain text", function()
            local ann = "ann-" .. tostring(time.now():unix_nano())
            local browser = assert(helper.browsers(ann, "create", { start_url = "https://shop.example" }))
            local icon = "data:image/png;base64,SU1BR0U="
            local mine = { session = browser.name }
            local function step(page_id: string, more: any)
                for k, v in pairs(mine) do more[k] = v end
                record(ann, page_id, more)
            end
            local function shown(): any return select(2, helper.http(ann, "GET", "/browsers")).browsers[1] end
            test.is_nil(shown().preview)
            step("a1", { kind = "open", icon = icon })
            step("a1", { url = "https://pay.example/x", icon = "data:image/png;base64,T1RIRVI=" })
            helper.history(ann, "record", { page_id = "a1", kind = "close", ok = true })
            local seen = shown()
            test.eq(seen.icon, icon)
            test.eq(seen.preview.run_id, "a1")
            test.eq(seen.preview.step, 2)
            test.eq(seen.preview.url, "https://pay.example/x")
            local answer = select(2, helper.http(ann, "GET", "/browser-runs"))
            test.eq(answer.icons["shop.example"], icon)
            test.eq(answer.runs[1].picture, 2)
            -- An agent has no use for a picture as text.
            test.is_nil(assert(helper.browsers(ann, "list", {})).browsers[1].icon)
            test.is_nil(assert(helper.history(ann, "runs", {})).icons)
            for _, name in ipairs({ "kickside_browsers", "kickside_browser_runs" }) do
                local row = helper.query("SELECT icon FROM " .. name .. " WHERE icon IS NOT NULL")[1]
                test.is_false(string.find(row.icon, "SU1BR0U", 1, true) ~= nil)
            end
        end)

        test.it("nobody else sees, opens or deletes a run", function()
            record(ALICE, "p1")
            test.eq(#assert(helper.history(BOB, "runs", {})).runs, 0)
            test.eq(#assert(helper.history(BOB, "steps", { page_id = "p1" })).steps, 0)
            test.eq(helper.details(select(2, helper.history(BOB, "picture", { page_id = "p1", step = 1 }))).code, "not_found")
            test.eq(assert(helper.history(BOB, "delete", { page_id = "p1" })).deleted, false)
            helper.execute("UPDATE kickside_browser_run_steps SET step = 2")
            test.eq(helper.details(select(2, helper.history(ALICE, "steps", { page_id = "p1" }))).reason, "damaged_run")
        end)

        test.it("a long run still ends, and its size is the size of what is stored", function()
            record(ALICE, "p1", { kind = "open", picture = string.rep("x", 9000) })
            local size = helper.query("SELECT r.bytes AS counted, r.picture_file AS file, (SELECT SUM(LENGTH(s.sealed)) FROM kickside_browser_run_steps s WHERE s.page_id = r.page_id) AS stored FROM kickside_browser_runs r")[1]
            test.eq(tonumber(size.counted), (tonumber(size.stored) or 0) + #file_of(size.file))
            helper.execute("UPDATE kickside_browser_runs SET steps = 500")
            test.eq(record(ALICE, "p1").recorded, false)
            test.eq(assert(helper.history(ALICE, "record", { page_id = "p1", kind = "close", ok = true })).recorded, true)
            test.eq(assert(helper.history(ALICE, "runs", {})).runs[1].ended, true)
        end)

        test.it("a run that has more steps than the app allows now still ends", function()
            record(ALICE, "p1")
            helper.execute("UPDATE kickside_browser_runs SET steps = 700")
            test.eq(record(ALICE, "p1").recorded, false)
            helper.history(ALICE, "record", { page_id = "p1", kind = "close", ok = true })
            local seen = assert(helper.history(ALICE, "runs", {})).runs[1]
            test.eq(seen.ended, true)
            test.eq((run_rows.has_open()), false)
        end)

        test.it("a run that is larger than the space of its person goes on without pictures, and older ones make room", function()
            record(ALICE, "old")
            record(ALICE, "open")
            record(ALICE, "big")
            helper.history(ALICE, "record", { page_id = "old", kind = "close", ok = true })
            helper.execute("UPDATE kickside_browser_runs SET started_at = started_at - 100 WHERE page_id <> 'big'")
            helper.execute("UPDATE kickside_browser_runs SET steps = 50, bytes = 300000000 WHERE page_id = 'big'")
            test.eq(record(ALICE, "big", { picture = "NEW" .. SECRET }).recorded, true)
            local left = assert(helper.history(ALICE, "runs", {})).runs
            -- The page of the third run is still open, so its next step still has a beginning.
            test.eq(#left, 2)
            test.eq(left[1].page_id, "big")
            test.eq(left[2].page_id, "open")
            test.eq(left[1].steps, 51)
            test.eq(helper.query("SELECT picture_file FROM kickside_browser_run_steps WHERE page_id = 'big' AND step = 51")[1].picture_file, nil)
        end)

        test.it("the list goes on with the older runs", function()
            for i = 1, 5 do record(ALICE, "p" .. tostring(i)) end
            -- The runs of one time come in the order of their ids.
            helper.execute("UPDATE kickside_browser_runs SET started_at = (SELECT MIN(started_at) FROM kickside_browser_runs)")
            helper.execute("UPDATE kickside_browser_runs SET started_at = started_at - 60 WHERE page_id IN ('p1', 'p2')")
            local seen: { string } = {}
            local before: string? = nil
            repeat
                local part = assert(helper.history(ALICE, "runs", { limit = 2, before = before }))
                for _, run in ipairs(part.runs) do seen[#seen + 1] = run.page_id end
                before = part.next
            until before == nil
            test.eq(table.concat(seen, " "), "p3 p4 p5 p1 p2")
            test.eq(helper.details(select(2, helper.history(ALICE, "runs", { before = "x" }))).reason, "before")
        end)

        test.it("a setting takes no number that would delete too much", function()
            local function valid(key: string, value: any): boolean return assert(funcs.call("kickside.browser_sessions.service:check_setting", { key = key, value = value })).valid end
            test.is_false(valid("history_pages", 0))
            test.is_false(valid("history_days", 91))
            test.is_false(valid("sign_in_days", 1.5))
            test.is_true(valid("history_days", 0))
            test.is_true(valid("history_pages", 300))
        end)

        test.it("a picture is an encrypted file, and the same picture is one file", function()
            for _ = 1, 3 do record(ALICE, "p1") end
            record(ALICE, "p1", { picture = "OTHER" .. SECRET })
            local all = files()
            test.eq(#all, 2)
            for _, address in ipairs(all) do
                test.contains(address, "fs://app:uploads/browser-pictures/")
                test.is_false(string.find(address, ALICE, 1, true) ~= nil)
                test.is_false(string.find(file_of(address), SECRET, 1, true) ~= nil)
            end
            for step, want in ipairs({ "JPEG", "JPEG", "JPEG", "OTHER" }) do
                test.eq(assert(helper.history(ALICE, "picture", { page_id = "p1", step = step })).picture, want .. SECRET)
            end
            test.eq(#helper.query("SELECT 1 FROM kickside_browser_loose_pictures"), 0)
            test.eq(assert(helper.history(ALICE, "delete", { page_id = "p1" })).deleted, true)
            for _, address in ipairs(all) do test.is_nil(file_of(address)) end
            test.eq(#helper.query("SELECT 1 FROM kickside_browser_loose_pictures"), 0)
        end)

        test.it("the sweep deletes the files of old runs and the ones that no step has, and tries again when the storage fails", function()
            record(ALICE, "p1")
            local address = files()[1]
            local loose = address:gsub("[^/]+$", "left-by-a-crash")
            volume():writefile(path_of(loose), "x")
            helper.execute("INSERT INTO kickside_browser_loose_pictures (file, due) VALUES ($1, 5), ($2, 1)", { loose, "fs://app:nowhere/browser-pictures/a" })
            helper.execute("UPDATE kickside_browser_runs SET started_at = 1")
            local swept = upkeep.retention()
            test.eq(swept.success, true)
            test.is_nil(file_of(address))
            test.is_nil(file_of(loose))
            local left = helper.query("SELECT file, due FROM kickside_browser_loose_pictures")
            test.eq(#left, 1)
            test.eq(left[1].file, "fs://app:nowhere/browser-pictures/a")
            local now = time.now():unix()
            test.ok(tonumber(left[1].due) > now + 3000)
            test.ok(swept.deadline_ms // 1000 <= now + 3605)
        end)

        test.it("the sweep ends the runs whose pages went with a killed app, once, and leaves the pages that are open", function()
            local id = assert(helper.browsers(ALICE, "create", { title = "Killed " .. tostring(time.now():unix_nano()) })).browser_id
            local name = assert(helper.browsers(ALICE, "get", { browser_id = id })).session
            for _, page in ipairs({ "lost", "alive", "fresh" }) do record(ALICE, page .. id, { kind = "open", session = name }) end
            -- A killed app forgets its pages. The page of the last run is too new to say.
            pages.forget("lost" .. id)
            pages.forget("fresh" .. id)
            local before = time.now():unix() - 3600
            helper.execute("UPDATE kickside_browser_runs SET last_at = $1 WHERE page_id <> $2", { before, "fresh" .. id })
            local function ended(): string
                local out: { string } = {}
                for _, one in ipairs(helper.query("SELECT page_id FROM kickside_browser_runs WHERE ended = 1 ORDER BY page_id")) do out[#out + 1] = one.page_id end
                return table.concat(out, ",")
            end
            local swept = upkeep.retention()
            test.eq(swept.success, true)
            test.eq(ended(), "lost" .. id)
            -- A run is open still, so the next look comes soon.
            test.ok(swept.deadline_ms // 1000 <= time.now():unix() + 605)
            local steps = assert(helper.history(ALICE, "steps", { page_id = "lost" .. id })).steps
            test.eq(steps[#steps].kind .. " " .. steps[#steps].name, "close lost")
            test.eq(tonumber(helper.query("SELECT last_at FROM kickside_browser_runs WHERE page_id = $1", { "lost" .. id })[1].last_at), before)
            upkeep.retention()
            test.eq(#assert(helper.history(ALICE, "steps", { page_id = "lost" .. id })).steps, #steps)
            local told = 0
            for _, event in ipairs(helper.events(id)) do
                if event.type:find("run.ended", 1, true) then told = told + 1 end
            end
            test.eq(told, 1)
            assert(helper.browsers(ALICE, "delete", { browser_id = id }))
        end)

        test.it("a run that its person deleted does not come back while its page is open", function()
            record(ALICE, "p1", { kind = "open" })
            test.eq(assert(helper.history(ALICE, "delete", { page_id = "p1" })).deleted, true)
            test.eq(record(ALICE, "p1").recorded, false)
            test.eq(assert(helper.history(ALICE, "record", { page_id = "p1", kind = "close", ok = true })).recorded, false)
            test.eq(#assert(helper.history(ALICE, "runs", {})).runs, 0)
        end)

        test.it("pages that open and change at the same time keep all that is known of them", function()
            local done = channel.new(40)
            for i = 1, 20 do
                coroutine.spawn(function()
                    pages.set(ALICE, "own-" .. tostring(i), { at = i })
                    done:send(true)
                end)
                coroutine.spawn(function()
                    pages.change(ALICE, "shared", true, function(page: any) page["f" .. tostring(i)] = true end)
                    done:send(true)
                end)
            end
            for _ = 1, 40 do done:receive() end
            local count = 0
            for i = 1, 20 do
                if pages.has(ALICE, "own-" .. tostring(i)) and (pages.recall(ALICE, "shared") :: any)["f" .. tostring(i)] then count = count + 1 end
            end
            test.eq(count, 20)
            local all, own = pages.all(ALICE), 0
            for id, one in pairs(all) do
                if id == "own-" .. tostring(one.at) then own = own + 1 end
                pages.set(ALICE, id, nil)
            end
            test.eq(own, 20)
            test.is_nil(next(pages.all(ALICE)))
            test.is_nil(pages.recall(BOB, "shared"))
            pages.forget("shared")
        end)

        test.it("a step that was on its way while its run was deleted brings no run back", function()
            record(ALICE, "p1")
            local seal_as = function(_: integer): string? return "x" end
            local step = { now = time.now():unix(), result = "worked", ended = false, most = 500, first = false }
            assert(helper.history(ALICE, "delete", { page_id = "p1" }))
            test.eq(assert(run_rows.write(ALICE, "p1", step, seal_as)), 0)
            test.eq(#helper.query("SELECT 1 AS x FROM kickside_browser_runs"), 0)
        end)

        test.it("a step that comes after the end leaves the run ended", function()
            record(ALICE, "p1")
            helper.history(ALICE, "record", { page_id = "p1", kind = "close", ok = true })
            record(ALICE, "p1", { kind = "handoff" })
            local seen = assert(helper.history(ALICE, "runs", {})).runs[1]
            test.eq(seen.steps, 3)
            test.eq(seen.ended, true)
        end)

        test.it("a step that is not stored does not count", function()
            record(ALICE, "p1")
            local now = time.now():unix()
            local step, err = run_rows.write(ALICE, "p1", { now = now, result = "worked", ended = false, most = 500, first = false }, function(): string? return nil end)
            test.is_nil(step)
            test.not_nil(err)
            step, err = run_rows.write(ALICE, "p2", { now = now, result = "worked", ended = false, most = 500, first = true }, function(): string? return nil end)
            test.not_nil(err)
            test.eq(#helper.query("SELECT 1 FROM kickside_browser_runs"), 1)
            test.eq(record(ALICE, "p1").recorded, true)
            local steps = assert(helper.history(ALICE, "steps", { page_id = "p1" })).steps
            test.eq(#steps, 2)
            test.eq(steps[2].step, 2)
        end)

        test.it("a list takes 1 to 200 runs, and a picture has a step from 1", function()
            for _, limit in ipairs({ 0, -1, 201, 1.5, "all" }) do
                test.eq(helper.details(select(2, helper.history(ALICE, "runs", { limit = limit }))).reason, "limit")
            end
            test.contains(tostring(select(2, helper.tool(ALICE, "read", { action = "get_picture", run_id = "p1", step = 0 }))), "step is needed")
        end)

        test.it("two people with the same page number do not mix in the preview", function()
            local ann = "ann-" .. tostring(time.now():unix_nano())
            local browser = assert(helper.browsers(ann, "create", { start_url = "https://shop.example" }))
            record(ann, "same", { kind = "open", session = browser.name })
            record(BOB, "same")
            helper.execute("UPDATE kickside_browser_runs SET browser_id = $1, started_at = started_at - 100 WHERE actor_id = $2", { browser.browser_id, BOB })
            local states = assert(browser_rows.states({ browser.browser_id }, time.now():unix()))
            test.is_nil(browser_rows.shown(states, { since = 0, now = time.now():unix() }))
            test.eq(states[browser.browser_id].shown.actor, ann)
        end)

        test.it("the sweep of KickSide deletes what is over, and says when to come again", function()
            record(ALICE, "p1")
            record(ALICE, "p2")
            local now = time.now():unix()
            helper.execute("UPDATE kickside_browser_runs SET started_at = $1 WHERE page_id = 'p1'", { now - 7 * DAY - 5 })
            helper.execute("UPDATE kickside_browser_runs SET started_at = $1 WHERE page_id = 'p2'", { now - 7 * DAY + 600 })
            test.eq(#assert(helper.history(ALICE, "runs", {})).runs, 1)
            local swept = upkeep.retention()
            test.eq(swept.success, true)
            test.eq(#helper.query("SELECT 1 FROM kickside_browser_runs WHERE page_id = 'p1'"), 0)
            test.eq(swept.needs_continue, false)
            test.ok(math.abs(swept.deadline_ms // 1000 - now - 600) <= 5)
            test.eq(#helper.query("SELECT step FROM kickside_browser_run_steps"), 1)
            helper.execute("UPDATE kickside_browser_runs SET started_at = 1")
            test.eq(run_rows.purge(2, 50), 1)
            test.ok(upkeep.retention().deadline_ms // 1000 - now <= DAY + 5)
        end)

        test.it("sweeps at one time do not meet, also while a run goes on", function()
            for i = 1, 6 do record(ALICE, "p" .. i) end
            local done = channel.new(12)
            for i = 1, 6 do
                coroutine.spawn(function()
                    local _, err = run_rows.purge(time.now():unix() + 5, 50)
                    done:send(err == nil)
                end)
                coroutine.spawn(function()
                    local _, err = helper.history(ALICE, "record", { page_id = "p" .. i, kind = "tool", ok = true })
                    done:send(err == nil)
                end)
            end
            for _ = 1, 12 do test.eq((done:receive()), true) end
        end)

        test.it("a deleted account leaves no run and no sign-in", function()
            helper.execute("DELETE FROM kickside_browser_sessions")
            for _, actor in ipairs({ ALICE, BOB }) do
                record(actor, "p1")
                assert(helper.save(actor, "shop", "{}"))
            end
            test.eq(upkeep.forget_person({ principal_id = ALICE }).deleted, 2)
            test.eq(#assert(helper.history(ALICE, "runs", {})).runs, 0)
            test.eq(#assert(helper.history(BOB, "runs", {})).runs, 1)
            test.eq(#helper.store(BOB, "list", {}).sessions, 1)
        end)

        test.it("a sign-in knows its last use, and an agent reads both lists with its tools", function()
            helper.execute("DELETE FROM kickside_browser_sessions")
            assert(helper.save(ALICE, "shop", "{}"))
            test.is_nil(helper.store(ALICE, "list", {}).sessions[1].last_used_at)
            assert(helper.store(ALICE, "load", { name = "shop" }))
            test.ok(helper.store(ALICE, "list", {}).sessions[1].last_used_at ~= nil)
            record(ALICE, "p1")
            test.eq(assert(helper.tool(ALICE, "read", { action = "list_sign_ins" })).sessions[1].name, "shop")
            test.eq(assert(helper.tool(ALICE, "read", { action = "list_runs" })).runs[1].page_id, "p1")
            test.eq(assert(helper.tool(ALICE, "read", { action = "get_run", run_id = "p1" })).steps[1].name, "browser_click")
            test.eq(assert(helper.tool(ALICE, "read", { action = "get_picture", run_id = "p1", step = 1 }))._images[1].type, "image")
            test.is_nil((helper.tool(ALICE, "read", { action = "get_run" })))
            test.eq(assert(helper.tool(BOB, "manage", { action = "delete_run", run_id = "p1" })).deleted, false)
            test.eq(assert(helper.tool(ALICE, "manage", { action = "delete_run", run_id = "p1" })).deleted, true)
            test.eq(assert(helper.tool(ALICE, "manage", { action = "delete_sign_in", name = "shop" })).deleted, true)
        end)

        test.it("the oldest runs make room, and a run has a last step", function()
            for i = 1, 3 do
                record(ALICE, "p" .. i)
                helper.execute("UPDATE kickside_browser_runs SET started_at = $1, bytes = 10, ended = 1 WHERE page_id = $2", { time.now():unix() - 10 + i, "p" .. i })
            end
            record(BOB, "p1")
            test.is_nil(run_rows.make_room(ALICE, "p3", 20, 200))
            test.eq(#assert(helper.history(ALICE, "steps", { page_id = "p1" })).steps, 0)
            test.is_nil(run_rows.make_room(ALICE, "p3", 1000, 1))
            local left = assert(helper.history(ALICE, "runs", {})).runs
            test.eq(#left, 1)
            test.eq(left[1].page_id, "p3")
            test.eq(#assert(helper.history(BOB, "runs", {})).runs, 1)
            helper.execute("UPDATE kickside_browser_runs SET steps = 500, ended = 0 WHERE page_id = 'p3'")
            test.eq(record(ALICE, "p3").recorded, false)
        end)
    end)
end)

return { run = function(o) return run(o) end }

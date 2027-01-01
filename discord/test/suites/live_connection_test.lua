-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local fixture = require("fixture")
local channel = require("channel")
local registry = require("registry")
local time = require("time")

local WORKER = "app.suites:live_connection_worker"
local FIXTURE = "app.suites:live_connection_fixture"

local function update_code(id: string)
    local entry = assert(registry.get(id))
    local data = {}
    for key, value in pairs(entry.data) do data[key] = value end
    local replaced
    data.source, replaced = data.source:gsub("local GENERATION = 1", "local GENERATION = 2", 1)
    test.eq(replaced, 1, "the running code changes")
    local changes = assert(registry.snapshot()):changes()
    changes:update({ id = entry.id, kind = entry.kind, meta = entry.meta, data = data })
    local _, err = changes:apply()
    test.is_nil(err)
end

local original, messages, worker

local function next_where(label: string, matches: any): any
    local deadline = time.after("10s")
    while true do
        local selected = channel.select({ messages:case_receive(), deadline:case_receive() })
        test.eq(selected.channel, messages, label .. " does not arrive")
        if matches(selected.value) then return selected.value end
    end
end

local function stop_worker(): any
    local pid = worker
    worker = nil
    process.cancel(pid)
    local events, deadline = process.events(), time.after("10s")
    while true do
        local selected = channel.select({ events:case_receive(), deadline:case_receive() })
        test.eq(selected.channel, events, "the worker does not stop")
        if selected.value.kind == process.event.EXIT and tostring(selected.value.from) == pid then
            return selected.value.result
        end
    end
end

local function define_tests()
    test.describe("Discord live connection", function()
        test.before_each(function()
            original = assert(registry.current_version())
            local registered, register_err = process.registry.register(fixture.PARENT_NAME, nil, process.registry.CONSISTENT)
            test.is_nil(register_err)
            test.is_true(registered)
            messages = process.listen("live-connection")
        end)
        test.after_each(function()
            if worker then stop_worker() end
            process.unlisten(messages)
            process.registry.unregister(fixture.PARENT_NAME, process.registry.CONSISTENT)
            local restored, restore_err = registry.apply_version(original)
            test.is_nil(restore_err)
            test.is_true(restored)
        end)

        test.it("runs updated code without ending the Discord session", function()
            local pid, spawn_err = process.spawn_monitored(WORKER, "app:processes", { component_id = "live", host = "app:processes" })
            test.is_nil(spawn_err)
            worker = tostring(pid)
            next_where("the first session", function(m) return m.health == "gateway_ready" and m.generation == 1 end)

            update_code(FIXTURE)
            test.eq(next_where("the old connection's close", function(m) return m.closed ~= nil end).closed, "reconnect")
            local resumed = next_where("the updated connection", function(m) return m.op ~= nil end)
            test.eq(resumed.generation, 2)
            test.eq(resumed.op, 6)
            test.eq(resumed.session_id, "live-session")
            test.eq(resumed.seq, 7)
            test.eq(resumed.url, "wss://resume.example")
            next_where("the resumed session", function(m) return m.health == "gateway_ready" and m.generation == 2 end)
            local mention = next_where("the mention after the update", function(m) return m.message ~= nil end)
            test.is_true(mention.addressed, "the resumed session recognizes its bot")

            test.is_nil(stop_worker().error)
            test.eq(next_where("the stop", function(m) return m.closed ~= nil end).closed, "stop")
        end)
    end)
end

return { run = test.run_cases(define_tests) }

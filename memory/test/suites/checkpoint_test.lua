-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local fixture = require("fixture")
local json = require("json")

local function define_tests()
    test.describe("checkpoint", function()

        test.it("uses checkpoint options independently of the agent model", function()
            local user = fixture.user()
            local id = fixture.memory(user)
            local session = "s-" .. user
            fixture.record_chat(user, session, { { id = "summary", role = "user", author = { kind = "user", id = user }, content = "A working task." } })
            fixture.script.respond(id, "generate", "Continue the working task.")
            local payload = fixture.payload("checkpoint", session, "agent-a", {
                agent = { id = "agent-a", model = "missing-agent-model" }, options = { model = "class:fast", max_tokens = 73 },
            })
            local result, err = fixture.op(user, "checkpoint", { payload = payload }, fixture.agent_context(id, session, "agent-a"))
            test.is_nil(err, tostring(err))
            test.eq(result.summary, "Continue the working task.")
            test.eq(fixture.script.requests(id, "generate")[1].options.max_tokens, 73)
        end)

        for _, window in ipairs({ 8192, 32768, 131072, 262144 }) do
            test.it("keeps the checkpoint request inside a " .. window .. "-token model window", function()
                local user = fixture.user()
                local id = fixture.memory(user)
                local session = "window-" .. user
                local events = {}
                for index = 1, 30 do
                    events[index] = { id = "w" .. index, role = "user", author = { kind = "user", id = user },
                        content = "Background evidence " .. index .. ": " .. string.rep("uncompressible input ", 200) }
                end
                events[31] = { id = "w31", role = "user", author = { kind = "user", id = user },
                    content = "[FACT:temporary-blue] [DECISION:temporary-approved] [OPEN:temporary-finish]" }
                fixture.record_chat(user, session, events)
                fixture.script.respond(id, "generate", "[FACT:temporary-blue] [DECISION:temporary-approved] [OPEN:temporary-finish]")
                local output = 512
                local payload = fixture.payload("checkpoint", session, "agent-a", {
                    options = { model = "window-" .. window, max_tokens = output },
                })
                local result, err = fixture.op(user, "checkpoint", { payload = payload }, fixture.agent_context(id, session, "agent-a"))
                test.is_nil(err, tostring(err))
                test.contains(result.summary, "[FACT:temporary-blue]")
                test.contains(result.summary, "[OPEN:temporary-finish]")
                test.is_true(#result.summary < 2048)
                local request = fixture.script.requests(id, "generate")[1]
                test.eq(request.options.max_tokens, output)
                local prompt = fixture.script.prompts(id, "generate")[1]
                -- three bytes per token is a conservative estimate for English text
                test.is_true(math.ceil((#(prompt.system or "") + #(prompt.user or "")) / 3) + output <= window,
                    "checkpoint prompt plus output must fit the model window")
            end)
        end

        test.it("rejects missing checkpoint model and invalid token options before reading history", function()
            local user = fixture.user()
            for _, options in ipairs({ {}, { model = "class:fast", max_tokens = 0 }, { model = "class:fast", max_tokens = 1.5 } }) do
                local payload = fixture.payload("checkpoint", "absent-history", "agent-a", { options = options })
                local result, err = fixture.op(user, "checkpoint", { payload = payload })
                test.is_nil(result)
                test.not_nil(err)
                test.eq(err:kind(), errors.INVALID)
                test.is_true(err:message():find("checkpoint options require", 1, true) ~= nil, tostring(err))
            end
            test.eq(#fixture.script.requests(user, "generate"), 0)
        end)

        test.it("checkpoints with a working summary and captures the compacted range", function()
            local user = fixture.user()
            local id = fixture.memory(user)
            local session = "s-" .. user
            local events = {
                { id = "c1", role = "user", author = { kind = "user", id = user }, content = "Book the Lisbon hotel for May 3 to May 7." },
                { id = "c2", role = "assistant", author = { kind = "agent", id = "agent-a" }, content = "Booked." },
            }
            fixture.record_chat(user, session, events)
            fixture.script.respond(id, "generate", "Goal: Lisbon trip. Hotel booked May 3-7.")
            fixture.extraction(id, { fixture.candidate("fact", "hotel", "Lisbon May 3-7", "The user booked a Lisbon hotel for May 3 to 7.", events[1].id) })
            local result, err = fixture.op(user, "checkpoint", { payload = fixture.payload("checkpoint", session, "agent-a") },
                fixture.agent_context(id, session, "agent-a"))
            test.is_nil(err, tostring(err))
            test.eq(result.summary, "Goal: Lisbon trip. Hotel booked May 3-7.")
            test.is_true(result.metadata.capture.captured)
            fixture.wait_runs(user, id, "derive", 1)
            fixture.settle(user, id)
            test.eq(#fixture.items(user, id), 1)
        end)

        test.it("retains the enrolled source after compaction moves the visible history", function()
            local user = fixture.user()
            local id = fixture.memory(user)
            local session = "checkpoint-" .. user
            local events = {{id = "source", role = "user", author = {kind = "user", id = user},
                content = "A reusable lesson: verify source claims before reporting them."}}
            fixture.record_chat(user, session, events)
            fixture.extraction(id, {fixture.candidate("lesson", "verification", "Verify source claims before reporting them.",
                "Verify source claims before reporting them.", events[1].id)})
            fixture.script.respond(id, "generate", "Working summary without the reusable lesson.")
            fixture.script.hold(id, "structured_output")
            local ok, failure = pcall(function()
                local result, err = fixture.op(user, "checkpoint", {payload = fixture.payload("checkpoint", session, "agent-a")},
                    fixture.agent_context(id, session, "agent-a"))
                test.is_nil(err, tostring(err))
                test.is_true(result.metadata.capture.captured)
                local enrolled = fixture.op(user, "runs", {component_id = id, run_type = "derive"})
                test.eq(#enrolled, 1)
                test.eq(enrolled[1].input.span[1].id, events[1].id)
                local _, compact_err = fixture.call_as(user, "app.suites:session_history_compact", {
                    session_id = session, checkpoint_id = events[1].id, summary = result.summary,
                })
                test.is_nil(compact_err, tostring(compact_err))
                local visible, visible_err = fixture.read_chat(user, {host = {kind = "session", session_id = session}})
                test.is_nil(visible_err, tostring(visible_err))
                test.eq(#visible.events, 0)
            end)
            fixture.script.release(id, "structured_output")
            if not ok then error(failure) end
            test.eq(fixture.wait_runs(user, id, "derive", 1)[1].status, "succeeded")
            fixture.settle(user, id)
            local items = fixture.items(user, id)
            test.eq(#items, 1)
            test.eq(fixture.op(user, "provenance", {component_id = id, item_id = items[1].id})[1].event_id, events[1].id)
            local later = "later-" .. user
            local _, activate_err = fixture.apply(user, "activate", id, later, "agent-a")
            test.is_nil(activate_err, tostring(activate_err))
            test.contains(fixture.op(user, "prompt", {}, fixture.agent_context(id, later, "agent-a")), "Verify source claims")
        end)

        test.it("clamps checkpoint source text through the run context selector", function()
            local user = fixture.user()
            local id = fixture.memory(user)
            local session = "s-" .. user
            local events = {
                { id = "first", role = "user", author = { kind = "user", id = user }, content = string.rep("first ", 1000) },
                { id = "second", role = "user", author = { kind = "user", id = user }, content = string.rep("second", 1000) },
                { id = "third", role = "user", author = { kind = "user", id = user }, content = "third must not reach the checkpoint summary" },
            }
            fixture.record_chat(user, session, events)
            local history, history_err = fixture.read_chat(user, { host = { kind = "session", session_id = session },
                selector = { mode = "all", max_chars = 12000 } })
            test.is_nil(history_err, tostring(history_err))
            test.is_true(history.truncated)
            test.eq(history.range.to_id, events[2].id)
            test.eq(#history.events, 2)

            fixture.script.respond(id, "generate", "A bounded summary.")
            local result, err = fixture.op(user, "checkpoint", { payload = fixture.payload("checkpoint", session, "agent-a") },
                fixture.agent_context(id, session, "agent-a"))
            test.is_nil(err, tostring(err))
            test.eq(result.summary, "A bounded summary.")
            local prompt = fixture.script.prompts(id, "generate")[1].user
            test.is_nil(prompt:find("third must not", 1, true))
        end)

        test.it("mirrors the run context selector contract for checkpoints windows and open ranges", function()
            local session = "history-" .. fixture.user()
            fixture.history.record(session, {
                { id = "a", role = "user", author = { kind = "user", id = "test-user" }, content = "first" },
                { id = "b", role = "assistant", author = { kind = "agent", id = "agent-a" }, content = "second" },
                { id = "c", role = "user", author = { kind = "user", id = "test-user" }, content = "third" },
            })
            fixture.history.set_checkpoint(session, "a")
            local after, after_err = fixture.history.get_history({ host = { session_id = session } })
            test.is_nil(after_err, tostring(after_err))
            test.eq(after.count, 2)
            test.eq(after.range.from_id, "b")
            local window, window_err = fixture.history.get_history({ host = { session_id = session }, selector = { mode = "window", last = 1 } })
            test.is_nil(window_err, tostring(window_err))
            test.eq(window.events[1].id, "c")
            local open, open_err = fixture.history.get_history({ host = { session_id = session }, selector = { mode = "range", from_id = "b" } })
            test.is_nil(open_err, tostring(open_err))
            test.eq(open.events[1].id, "c")
            local invalid, invalid_err = fixture.history.get_history({ host = { session_id = session }, selector = { mode = "window", last = 0 } })
            test.is_nil(invalid)
            test.is_true(tostring(invalid_err):find("selector.last must be positive", 1, true) ~= nil)
        end)

        test.it("classifies deterministic and transient model failures through checkpoint and derive surfaces", function()
            local user = fixture.user()
            local id = fixture.memory(user)
            local session = "s-" .. user
            fixture.record_chat(user, session, { { id = "model-1", role = "user", author = { kind = "user", id = user }, content = "I live in Oslo." } })

            fixture.script.fail(id, "generate", "model rejected the summary request", errors.INVALID, true)
            local _, invalid_err = fixture.op(user, "checkpoint", { payload = fixture.payload("checkpoint", session, "agent-a") },
                fixture.agent_context(id, session, "agent-a"))
            test.not_nil(invalid_err)
            test.eq(invalid_err:kind(), errors.INTERNAL)
            test.eq(invalid_err:retryable(), false)
            test.eq(invalid_err:details().cause.kind, errors.INVALID)

            fixture.script.fail(id, "generate", "model denied the summary request", errors.PERMISSION_DENIED)
            local _, denied_err = fixture.op(user, "checkpoint", { payload = fixture.payload("checkpoint", session, "agent-a") },
                fixture.agent_context(id, session, "agent-a"))
            test.not_nil(denied_err)
            test.eq(denied_err:kind(), errors.INTERNAL)
            test.eq(denied_err:retryable(), false)
            test.eq(denied_err:details().cause.kind, errors.PERMISSION_DENIED)

            fixture.script.fail(id, "generate", "model timed out", errors.TIMEOUT)
            local _, transient_err = fixture.op(user, "checkpoint", { payload = fixture.payload("checkpoint", session, "agent-a") },
                fixture.agent_context(id, session, "agent-a"))
            test.not_nil(transient_err)
            test.eq(transient_err:kind(), errors.TIMEOUT)
            test.eq(transient_err:retryable(), true)
            test.eq(transient_err:details().cause.kind, errors.TIMEOUT)

            fixture.script.fail(id, "structured_output", "model rejected extraction", errors.INVALID)
            local applied, apply_err = fixture.apply(user, "before_step", id, session, "agent-a")
            test.is_nil(apply_err, tostring(apply_err))
            test.is_true(applied.metadata.capture.captured)
            local runs = fixture.wait_runs(user, id, "derive", 1)
            test.eq(runs[1].status, "failed")
            local job = fixture.wait_job(runs[1].job_id, "dead")
            test.eq(job.attempts, 1)
            local failure = json.decode(runs[1].last_error)
            test.eq(failure.kind, errors.INTERNAL)
            test.eq(failure.code, errors.INVALID)
            test.eq(failure.explanation, "memory extraction failed")
            test.is_nil(runs[1].last_error:find("model rejected extraction", 1, true))
        end)

    end)
end
local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

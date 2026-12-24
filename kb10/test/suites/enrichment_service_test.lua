local test = require("test")
local errors = require("errors")
local enrichment_service = require("enrichment_service")

local function define_tests()
    test.describe("kb10 enrichment service", function()
        test.it("fails graph placement when execution identity is missing", function()
            local ok, err = enrichment_service._run_concept_placement(
                "store-1",
                "kb-1",
                "doc-1",
                { embedding_model = "class:embed", config = {} },
                { default_config = {} },
                "user-1",
                nil
            )
            test.is_false(ok)
            test.is_true(string.find(tostring(err), "execution_identity", 1, true) ~= nil)
        end)

        test.it("maps a deleted enrichment agent to a NOT_FOUND error", function()
            local ctx = {
                add_tools = function() end,
                load_agent = function(_, id)
                    return nil, "agent not found: " .. tostring(id)
                end,
            }
            local store = {
                get_node = function()
                    return { content = "some document body", metadata = { title = "Doc" } }, nil
                end,
                browse_nodes = function()
                    return {}
                end,
            }
            local ok, err = enrichment_service._run_agent_enrichment(
                store, "store-1", "kb-1", "doc-1",
                { enrichment_agent_id = "gone-agent", embedding_model = "class:embed" },
                "user-1", ctx
            )
            test.is_false(ok)
            test.is_true(errors.is(err, errors.NOT_FOUND))
        end)

        test.it("rejects an enrichment model without an input window before running the agent", function()
            local ctx = { load_agent = function() return {model = "enrichment-model-without-window"}, nil end }
            local store = { get_node = function() return {content = "Document body"}, nil end }
            local ok, err = enrichment_service._run_agent_enrichment(store, "store", "kb", "doc",
                {enrichment_agent_id = "test-agent"}, "user", ctx, function()
                    return {success = true}, nil
                end)
            test.is_false(ok)
            test.is_true(errors.is(err, errors.INVALID))
            test.contains(tostring(err), "model card declares no window")
        end)

        for _, reason in ipairs({ "length", "Maximum iterations reached" }) do
            test.it("reports a graph enrichment stop due to " .. reason, function()
                local ctx = { load_agent = function() return {model = "class:fast", max_tokens = 512}, nil end }
                local store = { get_node = function() return { content = "Document body" }, nil end }
                local function run_flow(args)
                    test.eq(args.enrichment_agent_id, "test-agent")
                    test.contains(args.message, "Document body")
                    if reason == "length" then return { finish_reason = "length" }, nil end
                    return { success = false, error = { message = reason } }, nil
                end
                local ok, err = enrichment_service._run_agent_enrichment(store, "store", "kb", "doc",
                    { enrichment_agent_id = "test-agent" }, "user", ctx, run_flow)
                test.is_false(ok)
                test.contains(tostring(err), reason)
            end)
        end

        test.it("reports exhaustion of the graph enrichment fallback chunks", function()
            local store = {
                get_node = function() return { content = "" }, nil end,
                browse_nodes = function(_, args)
                    test.is_true(args.opts.include_content)
                    local chunks = {}
                    for i = 1, args.opts.limit do chunks[i] = { content = "Chunk text" } end
                    return chunks, nil
                end,
            }
            local ok, err = enrichment_service._run_agent_enrichment(store, "store", "kb", "doc",
                { enrichment_agent_id = "test-agent" }, "user", {})
            test.is_false(ok)
            test.contains(tostring(err), "fallback chunk limit")
        end)

        test.it("falls back to default placement and flags the KB when the custom enrichment agent is deleted", function()
            local placement_ran = false
            local states: { any } = {}
            local deps = {
                store_for_component = function(_component_id)
                    return {}, { enrichment_agent_id = "gone-agent", embedding_model = "class:embed", config = {} }, { is_graph = true }, nil
                end,
                run_agent_enrichment = function()
                    return false, (errors.new({ message = "agent gone", kind = errors.NOT_FOUND }) :: any)
                end,
                run_concept_placement = function()
                    placement_ran = true
                    return true, nil
                end,
                set_enrichment_state = function(component_id, state, _identity)
                    table.insert(states, { component_id = component_id, state = state })
                end,
            }
            enrichment_service._run_enrichment(
                "store-1", "kb-1", "doc-1", "user-1",
                { actor_id = "owner-1", actor_context = {} }, deps
            )
            test.is_true(placement_ran)
            test.eq(#states, 2)
            test.eq((states[1] :: any).component_id, "kb-1")
            test.eq((states[1] :: any).state.enrichment_agent_id, "gone-agent")
            -- The fallback succeeded, but the dangling agent reference remains
            -- configured: only the failure flag clears, the agent flags persist.
            test.eq((states[2] :: any).state.clear, "error")
        end)

        test.it("flags the KB with the failure reason when placement fails", function()
            local states: { any } = {}
            local deps = {
                store_for_component = function(_component_id)
                    return {}, { embedding_model = "class:embed", config = {} }, { is_graph = true }, nil
                end,
                run_concept_placement = function()
                    return false, "placement failed: No models found for class: nano"
                end,
                set_enrichment_state = function(component_id, state, _identity)
                    table.insert(states, { component_id = component_id, state = state })
                end,
            }
            enrichment_service._run_enrichment(
                "store-1", "kb-1", "doc-1", "user-1",
                { actor_id = "owner-1", actor_context = {} }, deps
            )
            test.eq(#states, 1)
            test.eq((states[1] :: any).component_id, "kb-1")
            test.is_true(string.find(tostring((states[1] :: any).state.error), "No models found for class: nano", 1, true) ~= nil)
        end)

        test.it("clears the attention flags after a successful pass", function()
            local states: { any } = {}
            local deps = {
                store_for_component = function(_component_id)
                    return {}, { embedding_model = "class:embed", config = {} }, { is_graph = true }, nil
                end,
                run_concept_placement = function()
                    return true, nil
                end,
                set_enrichment_state = function(component_id, state, _identity)
                    table.insert(states, { component_id = component_id, state = state })
                end,
            }
            enrichment_service._run_enrichment(
                "store-1", "kb-1", "doc-1", "user-1",
                { actor_id = "owner-1", actor_context = {} }, deps
            )
            test.eq(#states, 1)
            test.eq((states[1] :: any).component_id, "kb-1")
            test.eq((states[1] :: any).state.clear, "all")
        end)

        test.it("retries transient raft registration errors with exponential backoff until claim succeeds", function()
            local attempts = 0
            local delays: { string } = {}
            local pending_timer: any = nil
            local events_ch = { case_receive = function(self) return self end }
            local claimed, cancelled, err = enrichment_service._claim_singleton("kb10:enrichment", events_ch, {
                process = {
                    pid = function() return "self" end,
                    event = { CANCEL = "CANCEL", OUTDATED = "OUTDATED", EXIT = "EXIT", LINK_DOWN = "LINK_DOWN", MONITOR_DOWN = "MONITOR_DOWN" },
                    registry = {
                        CONSISTENT = "consistent",
                        register = function()
                            attempts = attempts + 1
                            if attempts == 1 then
                                return false, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "no raft leader" })
                            elseif attempts == 2 then
                                return false, errors.new({ kind = errors.TIMEOUT, message = "raft commit timed out" })
                            end
                            return true, nil
                        end,
                    },
                },
                time = {
                    after = function(delay: string)
                        delays[#delays + 1] = delay
                        pending_timer = { case_receive = function(self) return self end }
                        return pending_timer
                    end,
                },
                channel = {
                    select = function(cases: { any })
                        if #cases == 2 and pending_timer then
                            local t = pending_timer
                            pending_timer = nil
                            return { ok = true, channel = t, value = true }
                        end
                        error("unexpected select")
                    end,
                },
            })
            test.is_true(claimed)
            test.is_false(cancelled)
            test.is_nil(err)
            test.eq(attempts, 3)
            test.eq(#delays, 2)
            test.eq(delays[1], "250ms")
            test.eq(delays[2], "500ms")
        end)

        test.it("fails fast on non-transient singleton registration error", function()
            local attempts = 0
            local events_ch = { case_receive = function(self) return self end }
            local claimed, cancelled, err = enrichment_service._claim_singleton("kb10:enrichment", events_ch, {
                process = {
                    pid = function() return "self" end,
                    event = { CANCEL = "CANCEL", OUTDATED = "OUTDATED" },
                    registry = {
                        CONSISTENT = "consistent",
                        register = function()
                            attempts = attempts + 1
                            return false, errors.new({ kind = errors.PERMISSION_DENIED, message = "policy denied" })
                        end,
                    },
                },
            })
            test.is_false(claimed)
            test.is_false(cancelled)
            test.not_nil(err)
            test.eq(attempts, 1)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
        end)

        test.it("honors CANCEL during transient singleton claim backoff", function()
            local events_ch = { case_receive = function(self) return self end }
            local claimed, cancelled, err = enrichment_service._claim_singleton("kb10:enrichment", events_ch, {
                process = {
                    pid = function() return "self" end,
                    event = { CANCEL = "CANCEL", OUTDATED = "OUTDATED" },
                    registry = {
                        CONSISTENT = "consistent",
                        register = function()
                            return false, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "no raft leader" })
                        end,
                    },
                },
                time = { after = function() return { case_receive = function(self) return self end } end },
                channel = { select = function() return { ok = true, channel = events_ch, value = { kind = "CANCEL" } } end },
            })
            test.is_false(claimed)
            test.is_true(cancelled)
            test.is_nil(err)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)

local function run(options: any): any
    return run_cases(options)
end

return { run = run }

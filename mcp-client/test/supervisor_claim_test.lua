-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local supervisor = require("supervisor")

local function define_tests()
    test.describe("MCP supervisor singleton claim", function()
        test.it("retries transient raft registration errors with exponential backoff until claim succeeds", function()
            local attempts = 0
            local delays: { string } = {}
            local pending_timer: any = nil
            local events_ch = { case_receive = function(self) return self end }
            local claimed, cancelled, err = supervisor._claim_singleton("kickside.mcp_client:supervisor.service", events_ch, {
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
            local claimed, cancelled, err = supervisor._claim_singleton("kickside.mcp_client:supervisor.service", events_ch, {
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
            local claimed, cancelled, err = supervisor._claim_singleton("kickside.mcp_client:supervisor.service", events_ch, {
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

        test.it("resolves worker process host from linked process_host requirement instead of hardcoded app:processes", function()
            local custom = supervisor._worker_host({
                get = function(id: string)
                    test.eq(id, "kickside.mcp_client:supervisor.service")
                    return { data = { host = "custom:workers" } }, nil
                end,
            })
            test.eq(custom, "custom:workers")

            local ok, unlinked_err = pcall(supervisor._worker_host, {
                get = function() return { data = { host = "" } }, nil end,
            })
            test.is_false(ok)
            test.contains(tostring(unlinked_err), "process_host")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options: any): any return run_cases(options) end }

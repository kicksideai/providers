-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local channel = require("channel")
local worker = require("worker")

local function define_tests()
    test.describe("Telegram polling worker reliability", function()
        test.it("retries deleteWebhook failures before calling getUpdates", function()
            local events_ch = channel.new(4)
            local delete_calls = 0
            local poll_calls = 0
            local waits = 0
            local fake_api = {
                delete_webhook = function()
                    delete_calls = delete_calls + 1
                    if delete_calls == 1 then
                        return { success = false, error = "temporary webhook error", status_code = 500 }, nil
                    end
                    return { success = true, data = true }, nil
                end,
                get_updates = function()
                    poll_calls = poll_calls + 1
                    events_ch:send({ kind = process.event.CANCEL })
                    return { success = true, data = {} }, nil
                end,
            }
            worker._run_loop({ component_id = "c1", bot_token = "tok" }, { component_id = "c1", host = "h" }, events_ch, {
                api = fake_api,
                dispatch = function() return true end,
                wait_or_stop = function()
                    waits = waits + 1
                    return false
                end,
            })
            test.eq(delete_calls, 2)
            test.eq(waits, 1)
            test.eq(poll_calls, 1)
        end)

        test.it("does not spawn a concurrent getUpdates call on non-CANCEL events", function()
            local events_ch = channel.new(4)
            local release_poll = channel.new(1)
            local in_flight = 0
            local max_in_flight = 0
            local poll_calls = 0

            local fake_api = {
                delete_webhook = function()
                    return { success = true, data = true }, nil
                end,
                get_updates = function(_conn: any, opts: any)
                    poll_calls = poll_calls + 1
                    in_flight = in_flight + 1
                    if in_flight > max_in_flight then max_in_flight = in_flight end
                    if poll_calls == 1 then
                        -- Inject a non-CANCEL event while getUpdates is still blocked.
                        events_ch:send({ kind = "OTHER_EVENT" })
                        release_poll:receive()
                        in_flight = in_flight - 1
                        return { success = true, data = { { update_id = 10, message = { chat = { type = "private" } } } } }, nil
                    end
                    test.eq(opts.offset, 11)
                    in_flight = in_flight - 1
                    events_ch:send({ kind = process.event.CANCEL })
                    return { success = true, data = {} }, nil
                end,
            }

            coroutine.spawn(function()
                -- Release the blocked poll shortly after the non-CANCEL event is sent.
                release_poll:send(true)
            end)

            local final_offset = worker._run_loop({ component_id = "c1", bot_token = "tok" }, { component_id = "c1", host = "h" }, events_ch, {
                api = fake_api,
                dispatch = function() return true end,
                wait_or_stop = function() return false end,
            })
            test.eq(max_in_flight, 1, "must never have >1 concurrent getUpdates in flight")
            test.eq(poll_calls, 2)
            test.eq(final_offset, 11)
        end)

        test.it("finishes the running poll before updated code takes over", function()
            local events_ch = channel.new(4)
            local polls = 0
            local offset, updated = worker._run_loop({ component_id = "c1", bot_token = "tok" }, { component_id = "c1", host = "h", offset = 4 }, events_ch, {
                api = {
                    delete_webhook = function() return { success = true, data = true }, nil end,
                    get_updates = function(_conn: any, opts: any)
                        polls = polls + 1
                        test.eq(opts.offset, 4)
                        events_ch:send({ kind = process.event.OUTDATED })
                        return { success = true, data = { { update_id = 10, message = { chat = { type = "private" } } } } }, nil
                    end,
                },
                dispatch = function() return true end,
            })
            test.eq(polls, 1)
            test.eq(offset, 11)
            test.is_true(updated)
        end)

        test.it("lets updated code take over after a failed poll", function()
            local events_ch = channel.new(4)
            local deletes = 0
            local _, updated = worker._run_loop({ component_id = "c1", bot_token = "tok" }, { component_id = "c1", host = "h" }, events_ch, {
                api = {
                    delete_webhook = function()
                        deletes = deletes + 1
                        return { success = true, data = true }, nil
                    end,
                    get_updates = function()
                        events_ch:send({ kind = process.event.OUTDATED })
                        return { success = false, error = "conflict", status_code = 409 }, nil
                    end,
                },
            })
            test.is_true(updated)
            test.eq(deletes, 1)
        end)

        test.it("stops when a cancellation follows a code update", function()
            local events_ch = channel.new(4)
            local release_poll = channel.new(1)
            local _, updated = worker._run_loop({ component_id = "c1", bot_token = "tok" }, { component_id = "c1", host = "h" }, events_ch, {
                api = {
                    delete_webhook = function() return { success = true, data = true }, nil end,
                    get_updates = function()
                        events_ch:send({ kind = process.event.OUTDATED })
                        events_ch:send({ kind = process.event.CANCEL })
                        release_poll:receive()
                        return { success = true, data = {} }, nil
                    end,
                },
                dispatch = function() return true end,
            })
            test.is_false(updated)
        end)

        test.it("receives again after a restart when update ids start at a lower number", function()
            local function run_worker(update_id: number): number?
                local events_ch = channel.new(4)
                local polls = 0
                local first_offset: number? = nil
                worker._run_loop({ component_id = "restart", bot_token = "tok" }, { component_id = "restart", host = "h" }, events_ch, {
                    api = {
                        delete_webhook = function() return { success = true, data = true }, nil end,
                        get_updates = function(_conn: any, opts: any)
                            polls = polls + 1
                            if polls == 1 then
                                first_offset = opts.offset
                                return { success = true, data = { { update_id = update_id, message = { chat = { type = "private" } } } } }, nil
                            end
                            events_ch:send({ kind = process.event.CANCEL })
                            return { success = true, data = {} }, nil
                        end,
                    },
                    dispatch = function() return true end,
                    wait_or_stop = function() return false end,
                })
                return first_offset
            end
            test.is_nil(run_worker(1000))
            test.is_nil(run_worker(5))
        end)
    end)
end

return {
    run = test.run_cases(define_tests),
}

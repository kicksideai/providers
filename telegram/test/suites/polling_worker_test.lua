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
                load_offset = function() return nil end,
                save_offset = function() return true, nil end,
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
                load_offset = function() return nil end,
                save_offset = function() return true, nil end,
                wait_or_stop = function() return false end,
            })
            test.eq(max_in_flight, 1, "must never have >1 concurrent getUpdates in flight")
            test.eq(poll_calls, 2)
            test.eq(final_offset, 11)
        end)

        test.it("persists offset after each committed batch and resumes from persisted offset across restarts", function()
            local stored_offset: number? = nil
            local save_calls = 0

            local function make_store()
                return {
                    load_offset = function() return stored_offset end,
                    save_offset = function(_id: string, val: number)
                        save_calls = save_calls + 1
                        stored_offset = val
                        return true, nil
                    end,
                }
            end

            -- Run 1: processes update 41, persists offset 42, then stops on CANCEL before next poll ack.
            local ev1 = channel.new(4)
            local store1 = make_store()
            local run1_polls = 0
            worker._run_loop({ component_id = "c1", bot_token = "tok" }, { component_id = "c1", host = "h" }, ev1, {
                api = {
                    delete_webhook = function() return { success = true, data = true }, nil end,
                    get_updates = function(_conn: any, opts: any)
                        run1_polls = run1_polls + 1
                        if run1_polls == 1 then
                            test.is_nil(opts.offset)
                            return { success = true, data = { { update_id = 41, message = { chat = { type = "private" } } } } }, nil
                        end
                        ev1:send({ kind = process.event.CANCEL })
                        return { success = true, data = {} }, nil
                    end,
                },
                dispatch = function() return true end,
                load_offset = store1.load_offset,
                save_offset = store1.save_offset,
                wait_or_stop = function() return false end,
            })
            test.eq(stored_offset, 42)
            test.eq(save_calls, 1)

            -- Run 2 (restarted worker): must load persisted offset 42 on its very first getUpdates call!
            local ev2 = channel.new(4)
            local store2 = make_store()
            local first_offset_seen: number? = nil
            worker._run_loop({ component_id = "c1", bot_token = "tok" }, { component_id = "c1", host = "h" }, ev2, {
                api = {
                    delete_webhook = function() return { success = true, data = true }, nil end,
                    get_updates = function(_conn: any, opts: any)
                        first_offset_seen = opts.offset
                        ev2:send({ kind = process.event.CANCEL })
                        return { success = true, data = {} }, nil
                    end,
                },
                dispatch = function() return true end,
                load_offset = store2.load_offset,
                save_offset = store2.save_offset,
                wait_or_stop = function() return false end,
            })
            test.eq(first_offset_seen, 42, "restarted worker must resume from persisted polling_offset")
        end)
    end)
end

return { run = test.run_cases(define_tests) }

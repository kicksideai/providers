local test = require("test")
local channel = require("channel")
local worker = require("worker")
local uuid = require("uuid")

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

        test.it("persists and reloads polling_offset against the real DB without an actor or component lifecycle events", function()
            local funcs = require("funcs")
            local security = require("security")
            local sql = require("sql")

            local comp_id = "tg-offset-it-" .. uuid.v4()
            local function lifecycle_count(): number
                local db = sql.get("app:db")
                test.not_nil(db)
                if not db then return -1 end
                local rows, qerr = db:query("SELECT COUNT(*) AS c FROM kickside_component_events WHERE component_id = $1", { comp_id })
                db:release()
                if qerr or type(rows) ~= "table" or type(rows[1]) ~= "table" then return 0 end
                return tonumber((rows[1] :: any).c) or 0
            end

            local before_events = lifecycle_count()
            -- Invoke with NO actor and a scope that ONLY permits calling the probe,
            -- proving the probe works strictly via polling_offset_storage + polling_offset_registry.
            local call_pol = security.policy("app.suites:polling_probe_call_only")
            local res, call_err = funcs.new()
                :with_scope(assert(security.new_scope({ call_pol })))
                :call("app.suites:polling_worker_real_probe", { component_id = comp_id })
            test.is_nil(call_err, tostring(call_err))
            test.not_nil(res)
            test.is_nil(res.run1_first_offset)
            test.eq(res.run1_final, 102)
            test.is_true(res.mono_ok, tostring(res.mono_err))
            test.is_nil(res.load_err)
            test.eq(res.after_mono, 102, "offset must be monotonic and never regress")
            test.eq(res.run2_first_offset, 102, "restarted worker must load persisted offset from real DB without an actor")
            test.is_true(res.del_ok, tostring(res.del_err))
            test.eq(lifecycle_count(), before_events, "offset persistence must NOT emit component lifecycle events")
        end)
    end)
end

return {
    run = test.run_cases(define_tests),
}

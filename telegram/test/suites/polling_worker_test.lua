-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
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

        test.it("persists and reloads polling_offset against the real DB without an actor or component lifecycle events, and deletes on connection delete", function()
            local funcs = require("funcs")
            local security = require("security")
            local sql = require("sql")

            local comp_id = "tg-offset-it-" .. uuid.v4()
            local function event_count(): number
                local db, open_err = sql.get("app:db")
                test.is_nil(open_err, tostring(open_err))
                test.not_nil(db)
                if not db then return -1 end
                local rows, qerr = db:query("SELECT COUNT(*) AS c FROM kickside_event")
                db:release()
                test.is_nil(qerr, tostring(qerr))
                test.eq(type(rows), "table")
                test.eq(type(rows[1]), "table")
                return tonumber((rows[1] :: any).c) or -1
            end

            local function offset_row(): any
                local db, open_err = sql.get("app:db")
                test.is_nil(open_err, tostring(open_err))
                test.not_nil(db)
                if not db then return nil end
                local rows, qerr = db:query(
                    "SELECT polling_offset, updated_at FROM kickside_telegram_polling_offsets WHERE component_id = $1",
                    { comp_id }
                )
                db:release()
                test.is_nil(qerr, tostring(qerr))
                return type(rows) == "table" and rows[1] or nil
            end

            local before_events = event_count()
            test.is_true(before_events >= 0)

            -- Invoke with NO actor and a scope that ONLY permits calling the probe and connection:delete,
            -- proving both work strictly via polling_offset_storage + polling_offset_registry.
            local call_pol = security.policy("app.suites:polling_probe_call_only")
            local scope = assert(security.new_scope({ call_pol }))
            local res, call_err = funcs.new()
                :with_scope(scope)
                :call("app.suites:polling_worker_real_probe", { component_id = comp_id })
            test.is_nil(call_err, tostring(call_err))
            test.not_nil(res)
            test.is_nil(res.run1_first_offset)
            test.eq(res.run1_final, 102)
            test.is_true(res.mono_ok, tostring(res.mono_err))
            test.is_nil(res.load_err)
            test.eq(res.after_mono, 102, "offset must be monotonic and never regress")
            test.eq(res.run2_first_offset, 102, "restarted worker must load persisted offset from real DB without an actor")

            -- Row must exist in the migration-created table with offset 102.
            local row = offset_row()
            test.not_nil(row, "kickside_telegram_polling_offsets row must exist after worker run")
            test.eq(tonumber(row.polling_offset), 102)
            local saved_updated_at = tostring(row.updated_at)

            -- Stamp an older updated_at and run a non-monotonic save via probe to verify updated_at is preserved
            -- when EXCLUDED.polling_offset <= existing polling_offset.
            do
                local db = assert(sql.get("app:db"))
                local _, uerr = db:execute(
                    "UPDATE kickside_telegram_polling_offsets SET updated_at = $1 WHERE component_id = $2",
                    { "2020-01-01T00:00:00Z", comp_id }
                )
                db:release()
                test.is_nil(uerr, tostring(uerr))
            end
            local lower_res, lower_err = funcs.new()
                :with_scope(scope)
                :call("app.suites:polling_worker_real_probe", { component_id = comp_id, save_only = 50 })
            test.is_nil(lower_err, tostring(lower_err))
            test.is_true(lower_res.ok, tostring(lower_res.err))
            local after_lower = offset_row()
            test.not_nil(after_lower)
            test.eq(tonumber(after_lower.polling_offset), 102)
            test.eq(tostring(after_lower.updated_at), "2020-01-01T00:00:00Z", "non-monotonic save must not overwrite updated_at")
            test.not_nil(saved_updated_at)

            -- Calling connection:delete must clean up the offset row cleanly.
            local del_res, del_err = funcs.new()
                :with_scope(scope)
                :with_context({ component_id = comp_id })
                :call("kickside.telegram.connection:delete", {})
            test.is_nil(del_err, tostring(del_err))
            test.not_nil(del_res)
            test.is_true(del_res.success)
            test.is_nil(offset_row(), "deleting a Telegram connection must remove its polling offset row")

            -- Confirm zero rows were appended to the real kickside_event table.
            test.eq(event_count(), before_events, "offset persistence must NOT emit component lifecycle events")
        end)
    end)
end

return {
    run = test.run_cases(define_tests),
}

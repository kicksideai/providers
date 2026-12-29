local channel = require("channel")
local worker = require("worker")
local offset_store = require("offset_store")

-- Runs inside polling_worker_real_probe with ZERO authenticated actor and ONLY
-- the worker's own polling_offset_storage + polling_offset_registry policies.
-- Exercises the REAL offset_store against app:db (SQLite & Postgres) with NO
-- mocked load_offset/save_offset callbacks.
local function probe_real_persistence(args: any): any
    local comp_id = tostring((args :: any).component_id)
    offset_store._reset_cache()

    -- Run 1: no initial_offset -> loads nil from real DB, dispatches updates 100 & 101,
    -- persists offset 102 via real offset_store.save without any user actor.
    local ev1 = channel.new(4)
    local run1_polls = 0
    local run1_first_offset: any = "unset"
    local out1 = worker._run_loop({ component_id = comp_id, bot_token = "tok" }, { component_id = comp_id, host = "h" }, ev1, {
        api = {
            delete_webhook = function() return { success = true, data = true }, nil end,
            get_updates = function(_conn: any, opts: any)
                run1_polls = run1_polls + 1
                if run1_polls == 1 then
                    run1_first_offset = opts.offset
                    return {
                        success = true,
                        data = {
                            { update_id = 100, message = { chat = { type = "private" } } },
                            { update_id = 101, message = { chat = { type = "private" } } },
                        },
                    }, nil
                end
                ev1:send({ kind = process.event.CANCEL })
                return { success = true, data = {} }, nil
            end,
        },
        dispatch = function() return true end,
        wait_or_stop = function() return false end,
    })

    -- Verify monotonic guard in real DB (saving 50 must not regress 102).
    local mono_ok, mono_err = offset_store.save(comp_id, 50)
    local after_mono, load_err = offset_store.load(comp_id)

    -- Run 2 (simulated restart, fresh cache, NO initial_offset): must resume from 102!
    offset_store._reset_cache()
    local ev2 = channel.new(4)
    local run2_first_offset: number? = nil
    worker._run_loop({ component_id = comp_id, bot_token = "tok" }, { component_id = comp_id, host = "h" }, ev2, {
        api = {
            delete_webhook = function() return { success = true, data = true }, nil end,
            get_updates = function(_conn: any, opts: any)
                run2_first_offset = opts.offset
                ev2:send({ kind = process.event.CANCEL })
                return { success = true, data = {} }, nil
            end,
        },
        dispatch = function() return true end,
        wait_or_stop = function() return false end,
    })

    local del_ok, del_err = offset_store.delete(comp_id)
    return {
        run1_first_offset = run1_first_offset,
        run1_final = out1,
        mono_ok = mono_ok,
        mono_err = mono_err and tostring(mono_err) or nil,
        after_mono = after_mono,
        load_err = load_err and tostring(load_err) or nil,
        run2_first_offset = run2_first_offset,
        del_ok = del_ok,
        del_err = del_err and tostring(del_err) or nil,
    }
end

return {
    probe_real_persistence = probe_real_persistence,
}

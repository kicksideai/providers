-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Low-pressure cluster-singleton dirty-document reconciliation sweeper.
--
-- Design goals:
--   - Zero boot pressure: waits 60s after boot (non-blocking) before a single
--     gentle post-crash reconciliation pass.
--   - Zero ongoing pressure: runs once every 24h (configurable), querying ONLY
--     the partial index `idx_kb10_doc_live_dirty (WHERE head_seq > settled_seq)`
--     which has 0 entries at rest and returns in <1ms.
--   - Small bounded batch (max 10 docs/pass) with gentle pacing between docs so
--     DB, CPU, and embedding workers never see a spike.
--   - Active-editor safe: checks `room_client.peek_editors` first (without
--     spawning actors) and skips any document currently being edited.
--   - Single-writer safe: routes orphaned dirty documents through `doc_room`
--     (`reconcile` op), which compacts, serializes Markdown via yrs-wasm,
--     creates an immutable version, emits `content.upserted` for selective
--     chunk re-embedding, and auto-exits shortly after.

local process = require("process")
local channel = require("channel")
local time = require("time")
local logger = require("logger"):named("kickside.kb10.engine.live.doc_reconciler")
local document_live = require("document_live")
local room_client = require("room_client")

local M = {}

local SERVICE_REG_NAME = "kickside.kb10.engine.live:doc_reconciler"
local DEFAULT_STARTUP_DELAY_MS = 60 * 1000
local DEFAULT_INTERVAL_MS = 24 * 60 * 60 * 1000
local DEFAULT_COOLDOWN_SEC = 600
local DEFAULT_BATCH_LIMIT = 10
local DEFAULT_PACE_MS = 1500
local DEFAULT_IDLE_EXIT_MS = 2000

local function sleep_or_cancel(events_ch: any?, duration_ms: integer): boolean
    if duration_ms <= 0 then return false end
    local timer = time.after(tostring(duration_ms) .. "ms")
    if not events_ch then
        timer:receive()
        return false
    end
    local selected = channel.select({
        events_ch:case_receive(),
        timer:case_receive(),
    })
    if selected.channel == events_ch then
        local ev = selected.value
        if ev and ev.kind == process.event.CANCEL then
            return true
        end
    end
    return false
end

-- Execute a single bounded, low-pressure reconciliation pass.
function M.reconcile_once(opts: any?, events_ch: any?): (any?, error?)
    local o = type(opts) == "table" and opts or {}
    local cooldown_sec = tonumber(o.cooldown_sec)
    if cooldown_sec == nil then cooldown_sec = DEFAULT_COOLDOWN_SEC end
    local batch_limit = math.floor(tonumber(o.batch_limit) or DEFAULT_BATCH_LIMIT)
    local pace_ms = math.floor(tonumber(o.pace_ms) or DEFAULT_PACE_MS)
    local idle_exit_ms = math.floor(tonumber(o.idle_exit_ms) or DEFAULT_IDLE_EXIT_MS)

    local dirty, list_err = document_live.list_dirty_for_reconcile(math.floor(cooldown_sec), batch_limit)
    if list_err then
        return nil, list_err
    end

    local stats = {
        scanned = #(dirty or {}),
        reconciled = 0,
        skipped_active = 0,
        skipped_clean = 0,
        failed = 0,
        cancelled = false,
    }
    if not dirty or #dirty == 0 then
        return stats, nil
    end

    for idx, row in ipairs(dirty) do
        local store_id = row.store_id
        local node_id = row.node_id

        -- Non-spawning active-editor check: never disturb live editing sessions.
        local active = room_client.peek_editors(store_id, { node_id })
        if active and (active[node_id] or 0) > 0 then
            stats.skipped_active = stats.skipped_active + 1
        else
            local res, call_err = room_client.call(store_id, node_id, "reconcile", {
                actor_id = "system:reconciler",
                author_kind = "system",
            }, {
                idle_exit_ms = idle_exit_ms,
                presence_ttl_ms = 5000,
                host = o.host,
            })
            if call_err or type(res) ~= "table" or res.ok ~= true then
                stats.failed = stats.failed + 1
                logger:warn("dirty document reconcile failed", {
                    store_id = store_id,
                    node_id = node_id,
                    error = tostring(call_err or (type(res) == "table" and res.error) or "unknown error"),
                })
            elseif res.reconciled == true then
                stats.reconciled = stats.reconciled + 1
            elseif res.reason == "active_editors" then
                stats.skipped_active = stats.skipped_active + 1
            else
                stats.skipped_clean = stats.skipped_clean + 1
            end
        end

        if pace_ms > 0 and idx < #dirty then
            if sleep_or_cancel(events_ch, pace_ms) then
                stats.cancelled = true
                return stats, nil
            end
        end
    end

    if stats.reconciled > 0 or stats.failed > 0 then
        logger:info("dirty document reconciliation pass completed", stats)
    end
    return stats, nil
end

-- Long-lived cluster-singleton service: one delayed post-boot check (60s),
-- then one gentle sweep every 24h.
function M.run(config: any?)
    local cfg = type(config) == "table" and config or {}
    local reg_name = type(cfg.registry_name) == "string" and cfg.registry_name ~= ""
        and cfg.registry_name or SERVICE_REG_NAME

    local registered, _ = process.registry.register(reg_name, nil, process.registry.CONSISTENT)
    if not registered then
        -- Another cluster node already owns the singleton reconciler.
        return { ok = true, skipped = true, reason = "already_registered" }
    end

    local events_ch = process.events()
    local startup_delay_ms = math.floor(tonumber(cfg.startup_delay_ms) or DEFAULT_STARTUP_DELAY_MS)
    local interval_ms = math.floor(tonumber(cfg.interval_ms) or DEFAULT_INTERVAL_MS)
    if interval_ms < 1000 then interval_ms = 1000 end

    if sleep_or_cancel(events_ch, startup_delay_ms) then
        process.registry.unregister(reg_name, process.registry.CONSISTENT)
        return { ok = true, stopped = true }
    end

    while true do
        local stats, err = M.reconcile_once(cfg, events_ch)
        if err then
            logger:warn("dirty document reconciliation sweep error", { error = tostring(err) })
        elseif stats and stats.cancelled then
            break
        end
        if sleep_or_cancel(events_ch, interval_ms) then
            break
        end
    end

    process.registry.unregister(reg_name, process.registry.CONSISTENT)
    return { ok = true, stopped = true }
end

return M

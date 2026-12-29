-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Test helper executed under ONLY kickside.s3.security:projection_writer's exact
-- least-privilege policies (ZERO wildcard app:user!) to verify volatile overlay
-- projection, env.set on KICKSIDE_S3_*, LOCAL hub registration, event subscriptions,
-- and reconciler pagination.

local events = require("events")
local process = require("process")
local reconciler = require("reconciler")
local projection = require("projection")

local function run(args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    -- Verify node-local process.registry.LOCAL authorization under projection_writer_hub
    -- (ZERO CONSISTENT singleton usage so multi-node clusters run one reconciler per node!).
    local hub_authorized = false
    local reg_ok, reg_err = process.registry.register(reconciler.HUB_NAME, nil, process.registry.LOCAL)
    if reg_ok and not reg_err then
        hub_authorized = true
        local _, unreg_err = process.registry.unregister(reconciler.HUB_NAME, process.registry.LOCAL)
        if unreg_err then return nil, unreg_err end
    else
        -- If live reconciler.service already registered LOCAL on this node, verify lookup works.
        local owner, lookup_err = process.registry.lookup(reconciler.HUB_NAME, process.registry.LOCAL)
        if lookup_err or not owner then
            return nil, reg_err or lookup_err or errors.new({ kind = errors.INTERNAL, message = "local hub registration/lookup failed" })
        end
        hub_authorized = true
    end

    -- Verify events.subscribe on both "registry" and "kickside.s3.projection" under projection_writer_events!
    local reg_sub, rs_err = events.subscribe("registry", "registry.commit")
    if rs_err or not reg_sub then return nil, rs_err end
    reg_sub:close()

    local wake_sub, ws_err = events.subscribe(reconciler.EVENT_SYSTEM, reconciler.EVENT_KIND)
    if ws_err or not wake_sub then return nil, ws_err end
    wake_sub:close()

    -- Run full reconciler pass directly under least-privilege projection_writer scope!
    local stats, rec_err = reconciler._reconcile_once_locked()
    if rec_err then return nil, rec_err end

    local remove_res = nil
    if type(a.remove_cid) == "string" and a.remove_cid ~= "" then
        local rem, rem_err = projection._remove_connection_locked(a.remove_cid, a.remove_cfg)
        if rem_err then return nil, rem_err end
        remove_res = rem
    end

    local result = {
        registered = hub_authorized,
        subscribed = true,
        stats = stats,
        removed = remove_res,
    }

    -- Exercise projection_writer_reply (process.send) under least-privilege projection_writer scope!
    if type(a.reply_pid) == "string" and a.reply_pid ~= ""
        and type(a.reply_topic) == "string" and a.reply_topic ~= "" then
        local sent, send_err = process.send(a.reply_pid, a.reply_topic, { ok = true, replied = true })
        if send_err or not sent then
            return nil, send_err or errors.new({ kind = errors.INTERNAL, message = "projection_writer_reply send failed" })
        end
        result.replied = true
    end

    return result, nil
end

return { run = run }

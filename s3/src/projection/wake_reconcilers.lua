-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Lifecycle projection wake function for kickside/s3 projected storage reconcilers.
-- Because Wippy's eventbus.Bus is node-local, publishing the kickside.s3.projection
-- reconcile event and signaling the local hub triggers immediate reconciliation on the
-- node where the lifecycle event ran; other nodes in a multi-node cluster converge via
-- their independent process.registry.LOCAL reconciler's 60s RECONCILE_INTERVAL ticker.

local events = require("events")
local logger = require("logger")

local M = {}
M._events = events
M.HUB_NAME = "kickside.s3.projection.reconciler"
M.EVENT_SYSTEM = "kickside.s3.projection"
M.EVENT_KIND = "reconcile"
M.EVENT_PATH = "/reconcile"

local log = logger:named("kickside.s3.projection.wake")

function M.wake_reconcilers(input: any): (any?, error?)
    local hub_name = M.HUB_NAME
    if type(input) == "table"
        and type(input.projection) == "table"
        and type(input.projection.body) == "table"
        and type(input.projection.body.worker_config) == "table"
        and type(input.projection.body.worker_config.hub_name) == "string"
        and input.projection.body.worker_config.hub_name ~= "" then
        hub_name = input.projection.body.worker_config.hub_name
    end

    local _, ev_err = M._events.send(M.EVENT_SYSTEM, M.EVENT_KIND, M.EVENT_PATH, {
        hub_name = hub_name,
    })

    if type(process) == "table" and type(process.registry) == "table" and type(process.registry.lookup) == "function" then
        local pid, lookup_err = process.registry.lookup(hub_name, process.registry.LOCAL)
        if not lookup_err and pid then
            local _, send_err = process.send(pid, "reconcile", {})
            if send_err then
                log:warn("local S3 projection reconciler direct signal failed", {
                    hub = hub_name,
                    error = tostring(send_err),
                })
            end
        end
    end

    if ev_err then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "S3 projection reconcile event dispatch failed: " .. tostring(ev_err),
        })
    end

    local body = (type(input) == "table" and type(input.projection) == "table") and input.projection.body or {}
    local last_seq = (type(input) == "table" and type(input.range) == "table") and input.range.to_seq or 0
    return { body = body, last_seq = last_seq }, nil
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Internal RPC transport delivering DB-authoritative projection requests to the
-- node-local single-writer S3 projection reconciler actor (kickside.s3.projection.reconciler).
-- Enforces a strict allowlist of non-secret IPC fields (op, component_id, request_id,
-- reply_pid, reply_topic) so plaintext credentials or cfg tables NEVER cross IPC.

local time = require("time")

local M = {}
M.HUB_NAME = "kickside.s3.projection.reconciler"
M.REQUEST_TOPIC = "projection.request"

local LOOKUP_ATTEMPTS = 40
local LOOKUP_SLEEP = "50ms"

local ALLOWED_OPS: { [string]: boolean } = {
    sync = true,
    remove = true,
    reconcile = true,
}

local ALLOWED_KEYS: { [string]: boolean } = {
    op = true,
    component_id = true,
    request_id = true,
    reply_pid = true,
    reply_topic = true,
}

local function lookup_local_hub(): (any?, error?)
    local last_err: error? = nil
    for attempt = 1, LOOKUP_ATTEMPTS do
        local pid, err = process.registry.lookup(M.HUB_NAME, process.registry.LOCAL)
        if not err and pid then
            return pid, nil
        end
        last_err = err
        if attempt < LOOKUP_ATTEMPTS then
            time.sleep(LOOKUP_SLEEP)
        end
    end
    return nil, errors.new({
        kind = errors.UNAVAILABLE,
        retryable = true,
        message = "S3 projection reconciler actor unavailable under " .. M.HUB_NAME .. ": " .. tostring(last_err),
    })
end

function M.deliver(payload: any): ({ sent: boolean, hub_pid: string }?, error?)
    if type(payload) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "projection dispatch payload must be a table" })
    end
    local req = payload :: { [string]: any }

    -- Reject any unexpected or secret-bearing fields (e.g. cfg, access_key_id, secret_access_key).
    for k in pairs(req) do
        if type(k) ~= "string" or not ALLOWED_KEYS[k] then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "Disallowed field in S3 projection IPC payload: " .. tostring(k),
            })
        end
    end

    if type(req.op) ~= "string" or not ALLOWED_OPS[req.op] then
        return nil, errors.new({ kind = errors.INVALID, message = "Invalid S3 projection actor op: " .. tostring(req.op) })
    end
    if req.op == "sync" or req.op == "remove" then
        if type(req.component_id) ~= "string" or req.component_id == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "component_id is required for op " .. req.op })
        end
    elseif req.component_id ~= nil then
        return nil, errors.new({ kind = errors.INVALID, message = "component_id must not be set for op reconcile" })
    end
    if type(req.request_id) ~= "string" or req.request_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "request_id is required" })
    end
    if type(req.reply_pid) ~= "string" or req.reply_pid == ""
        or type(req.reply_topic) ~= "string" or req.reply_topic == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "reply_pid and reply_topic are required" })
    end

    local clean_payload: { [string]: any } = {
        op = req.op,
        request_id = req.request_id,
        reply_pid = req.reply_pid,
        reply_topic = req.reply_topic,
    }
    if req.component_id ~= nil then
        clean_payload.component_id = req.component_id
    end

    local pid, lookup_err = lookup_local_hub()
    if not pid then return nil, lookup_err end

    local sent, send_err = process.send(pid, M.REQUEST_TOPIC, clean_payload)
    if send_err or not sent then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Failed to send request to S3 projection reconciler: " .. tostring(send_err),
        })
    end
    return { sent = true, hub_pid = tostring(pid) }, nil
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local api = require("api")
local canonical = require("canonical")
local ctx = require("ctx")
local output = require("output")
local receipts = require("receipts")
local transport = require("transport")
local result = require("result")

local M = {}

function M.open(args: any): (any?, any?, any?)
    local id = ctx.get("connection_id")
    if id ~= nil and args.connection_id ~= nil and args.connection_id ~= id then
        return nil, nil, "WordPress connection does not match its bound context"
    end
    local conn, err = transport.connect(id or args.connection_id, true)
    if not conn then return nil, nil, err end
    local viewer, viewer_err = account.get(conn)
    if not viewer then return nil, nil, viewer_err end
    return conn, viewer
end

function M.allowed(viewer: any, capability: string): any
    local err = account.require_capability(viewer, capability)
    if err then return result.domain_error(err) end
    return nil
end

function M.perform(conn: any, args: any, operation: string, target: string, fingerprint: any, send: any, project: any, delivery: any?): any
    local actor = receipts.actor()
    local key = args.idempotency_key
    if not actor or type(key) ~= "string" or #key < 1 or #key > 2048 or key:find("%c") then
        return result.domain_error("A live actor and a WordPress idempotency_key are required")
    end
    local encoded = canonical.encode({fingerprint, key, target})
    if not encoded or output.contains_secret(conn, encoded) then return result.domain_error("Invalid WordPress mutation input") end
    local origin = delivery and delivery.origin or "tool:" .. actor
    local reservation, err = receipts.reserve(conn, {
        origin = origin, operation = operation, identity_key = delivery and delivery.identity_key or target, idempotency_key = key,
    }, {target, fingerprint})
    if not reservation then return result.domain_error(err) end
    if reservation.result then
        reservation.result.replayed = true
        return reservation.result
    end
    local response = send()
    if not response or not response.success then
        if response and (response.status_code == 400 or response.status_code == 401
            or response.status_code == 403 or response.status_code == 404) then
            local failure = result.domain_error(response.error)
            if receipts.settle(reservation.key, failure) then return failure end
        end
        return result.domain_error("WordPress delivery is uncertain and will not be sent again")
    end
    local data = project(response.data)
    if not data then return result.domain_error("WordPress answered but the delivery result is uncertain") end
    local success = result.ok({success = true, data = data})
    if not receipts.settle(reservation.key, success) then
        return result.domain_error("WordPress delivered the write but the receipt is uncertain")
    end
    return success
end

function M.post(conn: any, args: any, op: string, path: string, body: any, fields: string, project: any): any
    return M.perform(conn, args, op, path, body, function()
        return api.request_json(conn, "POST", path, {_fields = fields}, body)
    end, project)
end

return M

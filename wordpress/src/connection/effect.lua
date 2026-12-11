-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local account = require("account")
local approval = require("approval")
local api = require("api")
local canonical = require("canonical")
local ctx = require("ctx")
local json = require("json")
local output = require("output")
local receipts = require("receipts")
local transport = require("transport")
local result = require("result")
local shapes = require("shapes")
local types = require("types")

local M = {}

function M.open(args: shapes.BoundRequest): (types.Conn?, types.Account?, error?)
    local id = ctx.get("connection_id")
    if id ~= nil and args.connection_id ~= nil and args.connection_id ~= id then
        return nil, nil, errors.new({kind = errors.INVALID, message = "WordPress connection does not match its bound context"})
    end
    local conn, err = transport.connect(id or args.connection_id, true)
    if not conn then return nil, nil, err end
    local viewer, viewer_err = account.get(conn, args.deadline)
    if not viewer then return nil, nil, viewer_err end
    return conn, viewer
end

function M.allowed(viewer: types.Account, capability: string): shapes.MutationResult?
    local err = account.require_capability(viewer, capability)
    if err then return result.domain_error(err) end
    return nil
end

function M.perform(conn: types.Conn, args: shapes.BoundRequest, operation: string, target: string, fingerprint: unknown, send: shapes.Send, project: shapes.Project, delivery: shapes.MutationDelivery?): shapes.MutationResult
    local actor = receipts.actor()
    local key = args.idempotency_key
    if not actor or type(key) ~= "string" or #key < 1 or #key > 2048 or key:find("%c") then
        return result.domain_error("A live actor and a WordPress idempotency_key are required")
    end
    local encoded = canonical.encode({fingerprint, key, target})
    if not encoded or output.contains_secret(conn, encoded) then return result.domain_error("Invalid WordPress mutation input") end
    local origin = delivery and delivery.origin or "tool:" .. actor
    local review_err = approval.check(conn, args.review_id, operation, {origin = origin, target = target,
        idempotency_key = key, input = fingerprint})
    if review_err then return result.domain_error(review_err:message(), {error_kind = review_err:kind()}) end
    local reservation, err = receipts.reserve(conn, {
        origin = origin, operation = operation, identity_key = delivery and delivery.identity_key or target, idempotency_key = key,
        stable = delivery and delivery.stable == true,
    }, {target, fingerprint})
    if not reservation then return result.domain_error(err) end
    if reservation.stored then
        local stored = json.decode(reservation.stored)
        if type(stored) ~= "table" then return result.domain_error("Could not read the WordPress receipt") end
        stored.replayed = true
        return stored :: shapes.MutationResult
    end
    local response, before_status, blocked = send()
    if blocked then
        local failure = result.domain_error(blocked:message(), {error_kind = blocked:kind()})
        if receipts.settle(reservation.key, failure) then return failure end
    end
    if not response or not response.success then
        if response and (response.status_code == 400 or response.status_code == 401
            or response.status_code == 403 or response.status_code == 404) then
            local failure = result.domain_error(response.error)
            if receipts.settle(reservation.key, failure) then return failure end
        end
        return result.domain_error("WordPress delivery is uncertain and will not be sent again")
    end
    local data = type(response.data) == "table" and project(response.data) or nil
    if not data then return result.domain_error("WordPress answered but the delivery result is uncertain") end
    local success = result.ok({success = true, data = data})
    if not receipts.settle(reservation.key, success, {
        target = target .. (data.id and "#" .. tostring(data.id) or ""),
        before_status = before_status,
        after_status = type(data.status) == "string" and data.status or (data.deleted == true and "deleted" or nil),
    }) then
        return result.domain_error("WordPress delivered the write but the receipt is uncertain")
    end
    return success
end

function M.post(conn: types.Conn, args: shapes.BoundRequest, op: string, path: string, body: unknown, fields: string, project: shapes.Project): shapes.MutationResult
    return M.perform(conn, args, op, path, body, function()
        local response = api.request_json(conn, "POST", path, {_fields = fields}, body, args.deadline)
        return response, nil, nil
    end, project)
end

function M.change(conn: types.Conn, args: shapes.BoundRequest, mutation: shapes.Mutation, project: shapes.Project): shapes.MutationResult
    if type(args.version) ~= "string" or args.version == "" then
        return result.domain_error("Provide the WordPress version from a fresh read")
    end
    return M.perform(conn, args, mutation.operation, mutation.path, {args.version, mutation.body or {}, mutation.query or {}}, function()
        local current, err = api.request_json(conn, "GET", mutation.path,
            {context = "edit", _fields = mutation.check_fields}, nil, args.deadline)
        if not current then return nil, nil, err end
        if not current.success then return nil, nil, api.response_error(current) end
        local row = current.data
        if type(row) ~= "table" then
            return nil, nil, errors.new({kind = errors.UNAVAILABLE, message = "WordPress returned an invalid current record"})
        end
        if mutation.version(row) ~= args.version then
            return nil, nil, errors.new({kind = errors.CONFLICT, message = "WordPress record changed since it was read"})
        end
        local denied = mutation.authorize and mutation.authorize(row)
        if denied then return nil, nil, denied end
        local query = mutation.query or {}
        query._fields = mutation.fields
        local response = api.request_json(conn, mutation.method, mutation.path, query, mutation.body, args.deadline)
        return response, type(row.status) == "string" and row.status or nil, nil
    end, project, mutation.delivery)
end

return M

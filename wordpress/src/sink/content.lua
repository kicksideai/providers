-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local ctx = require("ctx")
local data_error = require("data_error")
local delivery = require("delivery")
local json = require("json")
local mutations = require("mutations")
local receipts = require("receipts")
local transport = require("transport")
local writable = require("writable")

local M = {}

function M.write(req)
    if not req.dest_ref then return delivery.content(req) end
    local origin, failed = writable.origin(req)
    if not origin then return failed end
    if req.sink_op ~= "upsert" or type(req.identity_key) ~= "string" or req.identity_key == ""
        or type(req.input) ~= "table" or type(req.dest_version) ~= "string" then
        return writable.fail("This WordPress upsert needs an identity, input and destination version")
    end
    local config = req.config or {}
    local id = ctx.get("component_id") or config.connection_id
    if config.connection_id and config.connection_id ~= id then
        return writable.fail("WordPress connection does not match its binding context", "invalid_config")
    end
    local conn, conn_err = transport.connect(id, true)
    if not conn then return data_error.from_error(conn_err) end
    local prior, read_err = receipts.destination(conn, {origin = origin, operation = "upsert", identity_key = req.identity_key})
    if not prior then return data_error.response(nil, read_err) end
    local stored = json.decode(prior)
    local ref = type(stored) == "table" and stored.dest_ref or nil
    if type(ref) ~= "table" or type(req.dest_ref) ~= "table"
        or ref.id ~= req.dest_ref.id or ref.post_type ~= req.dest_ref.post_type
        or ref.site ~= conn.site_url or ref.component_id ~= id or ref.origin ~= origin then
        return writable.fail("WordPress destination belongs to another identity or connection", "conflict")
    end
    if req.input.post_type ~= nil and ref.post_type ~= req.input.post_type then
        return writable.fail("The WordPress content type for this destination cannot change", "conflict")
    end
    local value, err = mutations.upsert({connection_id = id, id = ref.id, post_type = ref.post_type, action = "update",
        payload = req.input, version = req.dest_version, idempotency_key = req.idempotency_key,
        deadline = req.deadline, review_id = config.review_id}, {origin = origin, identity_key = req.identity_key})
    if err then return data_error.from_error(err) end
    if not value.success then
        return writable.fail(value.error or "WordPress rejected the mutation", value.error_kind == errors.CONFLICT and "conflict" or "invalid_request")
    end
    ref.status = value.data.status
    return {success = true, result = value.replayed and "noop" or "updated", dest_ref = ref, dest_version = value.data.version}
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local assignment = require("assignment")
local ctx = require("ctx")
local data_error = require("data_error")
local writable = require("writable")

local M = {}

function M.write(req)
    local origin, failed = writable.origin(req)
    if not origin then return failed end
    if req.sink_op ~= "upsert" or type(req.identity_key) ~= "string" or req.identity_key == "" or type(req.input) ~= "table" then
        return writable.fail("Term assignment needs an identity and input")
    end
    local config = req.config or {}
    local connection_id = ctx.get("component_id") or config.connection_id
    if config.connection_id and connection_id ~= config.connection_id then
        return writable.fail("WordPress connection does not match its binding context", "invalid_config")
    end
    local input = req.input
    local value, err = assignment.deliver({connection_id = connection_id, id = input.id, post_type = input.post_type,
        taxonomy = input.taxonomy, terms = input.terms, version = input.version, review_id = config.review_id,
        deadline = req.deadline, idempotency_key = req.idempotency_key}, {origin = origin, identity_key = req.identity_key})
    if err then return data_error.from_error(err) end
    if not value.success then
        return writable.fail(value.error or "WordPress rejected the mutation", value.error_kind == errors.CONFLICT and "conflict" or "invalid_request")
    end
    return {success = true, result = value.replayed and "noop" or "updated",
        dest_version = value.data.version, dest_ref = {id = value.data.id, origin = origin, component_id = connection_id}}
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- kickside.data:writable sink that appends private internal triage notes
-- (public = false) to Zendesk tickets. Enforces writable_sink.origin(req),
-- explicit sink_op ("upsert" only), ambient component_id precedence & mismatch
-- check, req.deadline fallback, ACCESS.WRITE, access_mode == "read_write",
-- allowed_group_ids, item-scoped 404 handling, and unconditionally refuses
-- public customer replies.

local ctx = require("ctx")
local service = require("service")
local url_guard = require("url_guard")
local data_error = require("data_error")
local writable = require("writable")

local M = {}

type Deps = {
    service: any?,
    component_id: string?,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function resolve_deadline(req: any): string?
    local from_ctx = ctx.get("deadline")
    if type(from_ctx) == "string" and from_ctx ~= "" then
        return from_ctx
    end
    if type(req) == "table" and type((req :: { [string]: any }).deadline) == "string" and (req :: { [string]: any }).deadline ~= "" then
        return (req :: { [string]: any }).deadline
    end
    return nil
end

local function resolve_dest_ref(req: any): any
    if type(req.dest_ref) == "table" then return req.dest_ref end
    local refs = type(req.dest_refs) == "table" and (req.dest_refs :: { [string]: any }) or nil
    local slot = trim(req.map_slot)
    if slot == "" then slot = "default" end
    local selected = refs and type(refs[slot]) == "table" and (refs[slot] :: { [string]: any }) or nil
    if selected and type(selected.dest_ref) == "table" then return selected.dest_ref end
    return nil
end

local function resolve_connection_id(req: any, config: { [string]: any }, deps: Deps): (string?, any?)
    local ambient = trim(deps.component_id)
    if ambient == "" then ambient = trim(ctx.get("component_id")) end
    if ambient == "" then ambient = trim((req :: { [string]: any }).component_id) end
    if ambient == "" then ambient = trim(ctx.get("connection_id")) end
    local from_cfg = trim(config.connection_id)

    if ambient ~= "" and from_cfg ~= "" and ambient ~= from_cfg then
        return nil, data_error.invalid_config("sink config.connection_id does not match ambient component_id")
    end
    local cid = ambient ~= "" and ambient or from_cfg
    if cid == "" then
        return nil, data_error.invalid_config("sink config.connection_id is required")
    end
    return cid, nil
end

function M.write(req: any, deps: Deps?): (any?, error?)
    req = type(req) == "table" and req or {}
    local _origin, orig_fail = writable.origin(req)
    if orig_fail then
        return orig_fail, nil
    end
    if trim(req.idempotency_key) == "" then
        return data_error.invalid_request("idempotency_key is required"), nil
    end
    if type(req.input) ~= "table" then
        return data_error.invalid_request("write input must be a record"), nil
    end

    local sink_op = trim(req.sink_op)
    if sink_op == "" then
        return data_error.invalid_request("sink_op is required (expected 'upsert')"), nil
    end
    if sink_op ~= "upsert" then
        return data_error.invalid_request("ticket_note_sink only supports upsert (append private internal note); got: " .. sink_op), nil
    end

    local d = type(deps) == "table" and (deps :: Deps) or {}
    local svc = d.service or service
    local config = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local input = req.input :: { [string]: any }

    -- Hard safety invariant: ticket_note_sink NEVER sends public customer replies.
    if input.public == true then
        return data_error.invalid_request("ticket_note_sink only appends private internal notes; public customer replies are forbidden"), nil
    end

    local ref = resolve_dest_ref(req)
    local raw_tid = (type(ref) == "table" and (ref :: { [string]: any }).ticket_id) or input.ticket_id or config.ticket_id
    local ticket_id, tid_err = url_guard.validate_numeric_id(raw_tid, "ticket_id")
    if not ticket_id then
        return data_error.invalid_request(tostring(tid_err)), nil
    end

    local raw_body = input.body ~= nil and input.body or input.content
    if type(raw_body) ~= "string" then
        return data_error.invalid_request("write input.body (or input.content) must be a non-empty string"), nil
    end
    local body = trim(raw_body)
    if body == "" then
        return data_error.invalid_request("write input.body (or input.content) is required"), nil
    end

    local connection_id, cid_fail = resolve_connection_id(req, config, d)
    if not connection_id then
        return cid_fail, nil
    end

    local res, err = svc.add_internal_note(connection_id, {
        ticket_id = ticket_id,
        body = body,
    }, resolve_deadline(req))
    if err then
        if errors.is(err, errors.PERMISSION_DENIED) then
            return nil, err
        end
        if errors.is(err, errors.NOT_FOUND) then
            return data_error.failure("not_found", tostring(err), false, "connection"), nil
        end
        if errors.is(err, errors.INVALID) then
            return data_error.invalid_request(tostring(err)), nil
        end
        return data_error.failure("provider_unavailable", tostring(err), true, "provider"), nil
    end
    if type(res) ~= "table" or not res.success then
        -- Single-ticket 404 is item-scoped so one deleted ticket never halts the flow.
        return data_error.from_result(res, "append Zendesk internal note", "item"), nil
    end

    local ticket = type(res.ticket) == "table" and (res.ticket :: { [string]: any }) or {}
    local updated = trim(ticket.updated_at)
    local out: { [string]: any } = {
        success = true,
        result = "updated",
        dest_ref = { ticket_id = ticket_id :: string },
    }
    if updated ~= "" then
        out.dest_version = updated
    end
    return out, nil
end

return M

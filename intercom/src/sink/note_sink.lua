-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Intercom conversation-note kickside.data:writable sink:
-- - Validates origin via writable_sink.origin(req) and required identity/idempotency keys.
-- - Defaults strictly to internal notes ("note"); public replies ("comment")
--   require explicit config.message_type="comment" AND config.allow_public_reply=true.
-- - Idempotent dest_ref noop with strict dest_ref schema + conversation_id,
--   region, and message_type parity so resyncs NEVER post duplicate notes/replies.
-- - Transient errors return code="provider_unavailable", scope="provider", retriable=true.
-- - Capacity-scoped errors.RATE_LIMITED passes through as a typed RPC error.

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")
local data_error = require("data_error")
local writable = require("writable")

local M = {}

local MAX_BODY_CHARS = 65536
local FIXED_RFC3339NANO = "2006-01-02T15:04:05.000000000Z"

local ALLOWED_DEST_REF_KEYS: { [string]: boolean } = {
    conversation_id = true,
    part_id = true,
    region = true,
    message_type = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function resolve_deadline(req: { [string]: any }): string?
    local d = ctx.get("deadline")
    if type(d) ~= "string" or d == "" then
        d = req.deadline
    end
    return (type(d) == "string" and d ~= "") and d or nil
end

-- Resolves req.dest_ref or req.dest_refs[slot].dest_ref.
-- Returns (present, ref_or_invalid_value).
local function extract_dest_ref(req: { [string]: any }): (boolean, any)
    if req.dest_ref ~= nil then
        return true, req.dest_ref
    end
    local refs = type(req.dest_refs) == "table" and (req.dest_refs :: { [string]: any }) or nil
    if not refs then return false, nil end
    local slot = trim(req.map_slot)
    if slot == "" then slot = "default" end
    local selected = refs[slot]
    if type(selected) == "table" and (selected :: { [string]: any }).dest_ref ~= nil then
        return true, (selected :: { [string]: any }).dest_ref
    end
    return false, nil
end

local function validate_dest_ref_parity(
    raw_ref: any,
    expected_conversation_id: string,
    expected_region: string,
    expected_message_type: string
): ({ [string]: string }?, any)
    if type(raw_ref) ~= "table" then
        return nil, data_error.invalid_request("dest_ref must be an object")
    end
    local rt = raw_ref :: { [any]: any }
    for k, _ in pairs(rt) do
        if type(k) ~= "string" or not ALLOWED_DEST_REF_KEYS[k] then
            return nil, data_error.invalid_request("dest_ref contains undeclared field: " .. tostring(k))
        end
    end

    local ref_conv_id, c_err = url_guard.validate_id(rt.conversation_id, "dest_ref.conversation_id")
    if not ref_conv_id then
        return nil, data_error.invalid_request(tostring(c_err))
    end
    if ref_conv_id ~= expected_conversation_id then
        return nil, data_error.invalid_request(
            "dest_ref.conversation_id (" .. (ref_conv_id :: string) .. ") does not match target conversation_id (" .. expected_conversation_id .. ")"
        )
    end

    local ref_part_id, p_err = url_guard.validate_id(rt.part_id, "dest_ref.part_id")
    if not ref_part_id then
        return nil, data_error.invalid_request(tostring(p_err))
    end

    if type(rt.region) ~= "string" or trim(rt.region) == "" then
        return nil, data_error.invalid_request("dest_ref.region is required")
    end
    local ref_region, r_err = url_guard.validate_region(rt.region)
    if not ref_region then
        return nil, data_error.invalid_request(tostring(r_err))
    end
    if ref_region ~= expected_region then
        return nil, data_error.invalid_request(
            "dest_ref.region (" .. (ref_region :: string) .. ") does not match connection region (" .. expected_region .. ")"
        )
    end

    if rt.message_type ~= "note" and rt.message_type ~= "comment" then
        return nil, data_error.invalid_request("dest_ref.message_type must be note or comment")
    end
    if rt.message_type ~= expected_message_type then
        return nil, data_error.invalid_request(
            "dest_ref.message_type (" .. tostring(rt.message_type) .. ") does not match configured message_type (" .. expected_message_type .. ")"
        )
    end

    return {
        conversation_id = ref_conv_id :: string,
        part_id = ref_part_id :: string,
        region = ref_region :: string,
        message_type = rt.message_type :: string,
    }, nil
end

function M.write(req: any, deps: { [string]: any }?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local _, origin_err = writable.origin(r)
    if origin_err then return origin_err, nil end

    if trim(r.identity_key) == "" or trim(r.idempotency_key) == "" then
        return data_error.invalid_request("identity_key and idempotency_key are required"), nil
    end

    local sink_op = trim(r.sink_op)
    if sink_op == "" then sink_op = "upsert" end
    if sink_op ~= "upsert" then
        return data_error.invalid_request("unsupported sink operation: " .. sink_op), nil
    end

    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local input = type(r.input) == "table" and (r.input :: { [string]: any }) or {}

    local connection_id = trim(config.connection_id)
    if connection_id == "" then connection_id = trim(ctx.get("component_id")) end
    if connection_id == "" then
        return data_error.invalid_config("sink config.connection_id is required"), nil
    end

    -- Internal notes by default; public replies require explicit opt-in.
    local cfg_msg_type, mt_err = url_guard.opt_string(config.message_type, "config.message_type", 16)
    if mt_err then return data_error.invalid_config(tostring(mt_err)), nil end
    local message_type = cfg_msg_type and (cfg_msg_type :: string):lower() or "note"
    if message_type ~= "note" and message_type ~= "comment" then
        return data_error.invalid_config("config.message_type must be note or comment"), nil
    end
    if message_type == "comment" and config.allow_public_reply ~= true then
        return data_error.invalid_config("public customer replies require config.allow_public_reply = true"), nil
    end

    local input_msg_type, imt_err = url_guard.opt_string(input.message_type, "input.message_type", 16)
    if imt_err then return data_error.invalid_request(tostring(imt_err)), nil end
    if input_msg_type and (input_msg_type :: string):lower() ~= message_type then
        return data_error.invalid_request("input.message_type cannot override sink config.message_type"), nil
    end

    -- Resolve target conversation_id (config pin enforces parity if set).
    local cfg_conv_id, cc_err = url_guard.opt_id(config.conversation_id, "config.conversation_id")
    if cc_err then return data_error.invalid_config(tostring(cc_err)), nil end
    local in_conv_id, ic_err = url_guard.opt_id(input.conversation_id, "input.conversation_id")
    if ic_err then return data_error.invalid_request(tostring(ic_err)), nil end
    if cfg_conv_id and in_conv_id and cfg_conv_id ~= in_conv_id then
        return data_error.invalid_request("input.conversation_id does not match configured config.conversation_id"), nil
    end
    local conversation_id = cfg_conv_id or in_conv_id
    if not conversation_id then
        return data_error.invalid_request("conversation_id is required in sink config or write input"), nil
    end

    -- Resolve optional admin_id (config pin takes precedence).
    local cfg_admin_id, ca_err = url_guard.opt_id(config.admin_id, "config.admin_id")
    if ca_err then return data_error.invalid_config(tostring(ca_err)), nil end
    local in_admin_id, ia_err = url_guard.opt_id(input.admin_id, "input.admin_id")
    if ia_err then return data_error.invalid_request(tostring(ia_err)), nil end
    if cfg_admin_id and in_admin_id and cfg_admin_id ~= in_admin_id then
        return data_error.invalid_request("input.admin_id does not match configured config.admin_id"), nil
    end
    local admin_id = cfg_admin_id or in_admin_id

    local body, b_err = url_guard.req_string(input.body, "input.body", MAX_BODY_CHARS)
    if not body then
        return data_error.invalid_request(tostring(b_err)), nil
    end

    -- Load admin-protected connection config (enforces actor, ACCESS.WRITE, read_write,
    -- and resolves authoritative region for dest_ref parity).
    local conn, conn_err = svc.load_connection(connection_id, true)
    if conn_err then
        if data_error.is_capacity_rate_limit(conn_err) then
            return nil, conn_err
        end
        if errors.is(conn_err, errors.PERMISSION_DENIED) then
            return data_error.failure("permission_denied", tostring(conn_err), false, "connection"), nil
        end
        if errors.is(conn_err, errors.NOT_FOUND) then
            return data_error.failure("not_found", tostring(conn_err), false, "connection"), nil
        end
        if errors.is(conn_err, errors.INVALID) then
            return data_error.invalid_config(tostring(conn_err)), nil
        end
        return data_error.failure("provider_unavailable", tostring(conn_err), true, "provider"), nil
    end

    local resolved_region = tostring((conn :: { [string]: any }).region or "us")

    -- Idempotent resync protection: if dest_ref is present, strictly validate its
    -- schema + conversation_id/region/message_type parity and return noop with
    -- ZERO outbound HTTP calls.
    local has_ref, raw_ref = extract_dest_ref(r)
    if has_ref then
        local valid_ref, ref_err = validate_dest_ref_parity(raw_ref, conversation_id :: string, resolved_region, message_type)
        if ref_err then return ref_err, nil end
        return {
            success = true,
            result = "noop",
            dest_ref = valid_ref,
        }, nil
    end

    if not admin_id and (type((conn :: { [string]: any }).default_admin_id) ~= "string" or (conn :: { [string]: any }).default_admin_id == "") then
        return data_error.invalid_config("admin_id is required (set sink config.admin_id, input.admin_id, or connection default_admin_id)"), nil
    end

    local deadline = resolve_deadline(r)
    local res, w_err = svc.write_conversation_note_for_sink(
        connection_id,
        conversation_id :: string,
        body :: string,
        message_type,
        admin_id,
        deadline
    )
    if w_err then
        if data_error.is_capacity_rate_limit(w_err) then
            return nil, w_err
        end
        if errors.is(w_err, errors.INVALID) then
            return data_error.invalid_request(tostring(w_err)), nil
        end
        if errors.is(w_err, errors.PERMISSION_DENIED) then
            return data_error.failure("permission_denied", tostring(w_err), false, "connection"), nil
        end
        if errors.is(w_err, errors.NOT_FOUND) then
            return data_error.failure("not_found", tostring(w_err), false, "connection"), nil
        end
        return data_error.failure("provider_unavailable", tostring(w_err), true, "provider"), nil
    end

    if type(res) ~= "table" or res.success ~= true then
        return data_error.from_result(res, "post Intercom conversation " .. message_type, "item"), nil
    end

    local part_id = trim(res.part_id)
    if part_id == "" then
        -- Per round/write.lua at_most_once semantics, a retriable provider_unavailable
        -- DataError after an upstream write transitions the item to ledger.STATE.UNCERTAIN
        -- (zero automatic retry) while staying strictly within kickside.data:writable's
        -- DataError.code enum.
        return data_error.failure(
            "provider_unavailable",
            "post Intercom conversation " .. message_type .. ": response carried no conversation part id",
            true,
            "provider"
        ), nil
    end

    local updated_sec = type(res.conversation) == "table" and tonumber((res.conversation :: { [string]: any }).updated_at) or nil
    local dest_version = updated_sec
        and time.unix(math.floor(updated_sec), 0):utc():format(FIXED_RFC3339NANO)
        or time.now():utc():format(FIXED_RFC3339NANO)

    return {
        success = true,
        result = "created",
        dest_ref = {
            conversation_id = conversation_id :: string,
            part_id = part_id,
            region = resolved_region,
            message_type = message_type,
        },
        dest_version = dest_version,
    }, nil
end

return M

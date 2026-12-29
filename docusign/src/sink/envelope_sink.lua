-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Writable DocuSign envelope sink (kickside.data:writable, delivery=at_most_once,
-- input_shape=record, operations={ upsert: {} }). Enforces writable_sink.origin,
-- strict dest_ref schema + account_id parity for idempotent noop (never sending
-- duplicate signature requests), item-scoped invalid_request for
-- allowed_recipient_domains rejection, and provider_unavailable (scope=provider)
-- for transient connection validation errors.

local ctx = require("ctx")
local writable = require("writable")
local service = require("service")
local url_guard = require("url_guard")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function is_capacity_error(err: any): boolean
    if type(err) ~= "userdata" or not errors.is(err, errors.RATE_LIMITED) then return false end
    local details = err.details and err:details() or nil
    return type(details) == "table" and details.scope == "capacity"
end

local function error_details(err: any): { [string]: any }?
    if type(err) ~= "userdata" then return nil end
    local ok, details = pcall(function()
        return (err :: any):details()
    end)
    if ok and type(details) == "table" then
        return details :: { [string]: any }
    end
    return nil
end

local function map_error(err: error): (any?, error?)
    if is_capacity_error(err) then
        return nil, err
    end
    local details = error_details(err)
    -- Item-scoped rejection for allowed_recipient_domains so one disallowed
    -- recipient email does not park the entire automation in BLOCKED_ACCESS.
    if details and details.reason == "recipient_domain_not_allowed" then
        return writable.fail(tostring(err), "invalid_request", false, "item", {
            reason = "recipient_domain_not_allowed",
            domain = details.domain,
        }), nil
    end
    if errors.is(err, errors.UNAVAILABLE) or errors.is(err, errors.TIMEOUT) then
        return writable.fail(tostring(err), "provider_unavailable", true, "provider"), nil
    end
    if errors.is(err, errors.RATE_LIMITED) then
        local out = writable.fail(tostring(err), "rate_limited", true, "provider")
        local delay = details and tonumber(details.retry_after_ms) or nil
        if delay ~= nil then
            out.retry_after_ms = math.max(0, math.floor(delay))
            out.error.retry_after_ms = out.retry_after_ms
        end
        return out, nil
    end
    if errors.is(err, errors.PERMISSION_DENIED) then
        local is_reauth = details ~= nil and details.code == "needs_reauth"
        local code = is_reauth and "auth_expired" or "permission_denied"
        local out = writable.fail(tostring(err), code, false, "connection")
        if is_reauth then out.error.auth_expired = true end
        return out, nil
    end
    if errors.is(err, errors.INVALID) then
        return writable.fail(tostring(err), "invalid_request", false, "item"), nil
    end
    if errors.is(err, errors.NOT_FOUND) then
        return writable.fail(tostring(err), "not_found", false, "connection"), nil
    end
    return writable.fail(tostring(err), "provider_unavailable", true, "provider"), nil
end

local function map_result(res: any, fallback: string): (any?, error?)
    if type(res) ~= "table" then
        return writable.fail(fallback, "provider_unavailable", true, "provider"), nil
    end
    local r = res :: { [string]: any }
    local status = tonumber(r.status_code) or 0
    local msg = tostring(r.error or fallback)
    if r.error_kind == "rate_limited" or status == 429 then
        local out = writable.fail(msg, "rate_limited", true, "provider")
        local delay = tonumber(r.retry_after_ms)
        if delay ~= nil then
            out.retry_after_ms = math.max(0, math.floor(delay))
            out.error.retry_after_ms = out.retry_after_ms
        end
        return out, nil
    elseif r.error_kind == "invalid_response" or status >= 500 or status == 0 then
        return writable.fail(msg, "provider_unavailable", true, "provider"), nil
    elseif status == 401 then
        local out = writable.fail(msg, "auth_expired", false, "connection")
        out.error.auth_expired = true
        return out, nil
    elseif status == 403 then
        return writable.fail(msg, "permission_denied", false, "connection"), nil
    elseif status == 404 then
        return writable.fail(msg, "not_found", false, "item"), nil
    end
    return writable.fail(msg, "invalid_request", false, "item"), nil
end

local function extract_dest_ref(req: { [string]: any }): (any?, boolean)
    if req.dest_ref ~= nil then
        return req.dest_ref, true
    end
    if type(req.dest_refs) == "table" then
        local slot = trim(req.map_slot)
        if slot == "" then slot = "default" end
        local receipt = (req.dest_refs :: { [string]: any })[slot]
        if type(receipt) == "table" and (receipt :: { [string]: any }).dest_ref ~= nil then
            return (receipt :: { [string]: any }).dest_ref, true
        end
    end
    return nil, false
end

local function validate_dest_ref(raw: any): ({ envelope_id: string, account_id: string, status: string? }?, any?)
    if type(raw) ~= "table" then
        return nil, writable.fail("dest_ref must be an object with envelope_id and account_id", "invalid_request", false, "item")
    end
    local dr = raw :: { [string]: any }
    local eid, eid_err = url_guard.validate_id(dr.envelope_id, "dest_ref.envelope_id")
    if not eid then
        return nil, writable.fail(tostring(eid_err), "invalid_request", false, "item")
    end
    local aid, aid_err = url_guard.validate_id(dr.account_id, "dest_ref.account_id")
    if not aid then
        return nil, writable.fail(tostring(aid_err), "invalid_request", false, "item")
    end
    local st: string? = nil
    if dr.status ~= nil then
        if type(dr.status) ~= "string" or trim(dr.status) == "" then
            return nil, writable.fail("dest_ref.status must be a non-empty string when provided", "invalid_request", false, "item")
        end
        st = trim(dr.status)
    end
    return {
        envelope_id = eid :: string,
        account_id = aid :: string,
        status = st,
    }, nil
end

function M.write(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service

    local _, origin_err = writable.origin(r)
    if origin_err then return origin_err, nil end

    if trim(r.identity_key) == "" or trim(r.idempotency_key) == "" then
        return writable.fail("identity_key and idempotency_key are required", "invalid_request", false, "item"), nil
    end
    if type(r.input) ~= "table" then
        return writable.fail("write input must be a record", "invalid_request", false, "item"), nil
    end

    local op = trim(r.sink_op)
    if op == "" then op = "upsert" end
    if op ~= "upsert" then
        return writable.fail("docusign_envelope sink supports upsert only", "invalid_request", false, "item"), nil
    end

    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}
    local input = r.input :: { [string]: any }
    local connection_id = trim(config.connection_id)
    if connection_id == "" then connection_id = trim(ctx.get("component_id")) end
    if connection_id == "" then
        return writable.fail("config.connection_id is required", "invalid_config", false, "flow"), nil
    end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    -- Idempotent dest_ref noop with strict schema + account_id parity check
    -- so re-syncing an already-created/sent envelope NEVER sends a duplicate
    -- signature request, while rejecting forged or cross-account dest_ref values.
    local raw_ref, has_ref = extract_dest_ref(r)
    if has_ref then
        local valid_ref, ref_fail = validate_dest_ref(raw_ref)
        if not valid_ref then
            return ref_fail, nil
        end
        local conn, fail_res, val_err = svc.validate_connection(connection_id, true, deadline)
        if val_err then
            return map_error(val_err)
        end
        if not conn then
            return map_result(fail_res, "DocuSign connection validation failed")
        end
        if valid_ref.account_id ~= conn.account_id then
            return writable.fail(
                "dest_ref.account_id (" .. valid_ref.account_id .. ") does not match connection account_id (" .. tostring(conn.account_id) .. ")",
                "invalid_request",
                false,
                "item"
            ), nil
        end
        return {
            success = true,
            status = "noop",
            dest_ref = {
                envelope_id = valid_ref.envelope_id,
                account_id = valid_ref.account_id,
                status = valid_ref.status or "created",
            },
        }, nil
    end

    -- Fresh upsert: create a draft ("created") or sent ("sent") envelope from template.
    local template_id = input.template_id
    if template_id == nil or trim(tostring(template_id)) == "" then
        template_id = config.template_id
    end
    local target_status = input.status
    if target_status == nil then
        target_status = config.default_status or "created"
    end

    local create_res, create_err = svc.create_envelope_from_template(connection_id, {
        template_id = template_id,
        template_roles = input.template_roles,
        email_subject = input.email_subject,
        email_blurb = input.email_blurb,
        status = target_status,
        confirm = true,
    }, deadline)

    if create_err then
        return map_error(create_err)
    end
    if type(create_res) ~= "table" or create_res.success ~= true then
        return map_result(create_res, "DocuSign envelope creation failed")
    end

    return {
        success = true,
        status = "created",
        dest_ref = {
            envelope_id = create_res.envelope_id,
            account_id = create_res.account_id,
            status = create_res.status,
        },
    }, nil
end

return M

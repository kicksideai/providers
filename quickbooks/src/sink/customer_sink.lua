-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Idempotent QuickBooks Online Customer writable sink (kickside.data:writable).
-- Enforces writable_sink.origin(req), required idempotency_key, sink_op="upsert",
-- ambient component_id precedence & mismatch checks, ACCESS.WRITE, read_write
-- access_mode, SyncToken optimistic concurrency on updates (failing closed if
-- an existing customer lacks a valid SyncToken — NEVER creating duplicates),
-- Active IN (true, false) DisplayName lookup so inactive customers never collide
-- with QBO Fault 6240, strict output schema conformance, and typed RPC
-- pass-through for capacity-scoped errors.RATE_LIMITED.

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")
local writable = require("writable")

local M = {}

local FIXED_RFC3339NANO_UTC = "2006-01-02T15:04:05.000000000Z"

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function pad_sync_token(sync_token: any): string
    if type(sync_token) == "string" then
        local s = trim(sync_token)
        if s:match("^[0-9]+$") and #s <= 16 then
            return string.rep("0", 16 - #s) .. s
        elseif s ~= "" then
            return s
        end
    end
    return "0000000000000000"
end

local function normalize_version(updated_at: any, sync_token: any): string?
    local st = type(sync_token) == "string" and trim(sync_token) or ""
    if type(updated_at) == "string" and trim(updated_at) ~= "" then
        local s = trim(updated_at)
        local parsed, err = time.parse(time.RFC3339NANO, s)
        if err or not parsed then
            parsed, err = time.parse(time.RFC3339, s)
        end
        local ts = (not err and parsed) and parsed:utc():format(FIXED_RFC3339NANO_UTC) or s
        return ts .. "|" .. pad_sync_token(st)
    end
    if st ~= "" then
        return "st:" .. pad_sync_token(st)
    end
    return nil
end

local function failure(
    code: string,
    message: string,
    retriable: boolean,
    scope: string,
    retry_after_ms: number?,
    provider_code: string?
): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then err_obj.auth_expired = true end
    if type(provider_code) == "string" and provider_code ~= "" then
        err_obj.provider_code = provider_code
    end
    local out: { [string]: any } = {
        success = false,
        error = err_obj,
    }
    if type(retry_after_ms) == "number" and retry_after_ms >= 0 then
        local ms = math.floor(retry_after_ms)
        err_obj.retry_after_ms = ms
        out.retry_after_ms = ms
    end
    return out
end

local function from_api_failure(res: any, action: string): { [string]: any }
    local rt = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(rt.status_code) or 0
    local msg = action .. ": " .. tostring(rt.error or "QuickBooks request failed")
    local retry_ms = tonumber(rt.retry_after_ms)
    local pcode = type(rt.provider_code) == "string" and rt.provider_code or nil
    if rt.error_kind == "needs_reauth" or status == 401 then
        return failure("auth_expired", msg, false, "connection", nil, pcode)
    end
    if rt.error_kind == "invalid_response" then
        return failure("provider_unavailable", msg, true, "provider", retry_ms, pcode)
    end
    if rt.error_kind == "rate_limited" or status == 429 then
        return failure("rate_limited", msg, true, "provider", retry_ms or 1000, pcode)
    end
    if status == 403 then return failure("permission_denied", msg, false, "flow", nil, pcode) end
    if status == 404 then return failure("not_found", msg, false, "item", nil, pcode) end
    if status == 409 or pcode == "5010" then
        return failure("conflict", msg, true, "item", nil, pcode)
    end
    if status == 400 or status == 422 then return failure("invalid_request", msg, false, "item", nil, pcode) end
    if status >= 500 or status == 0 then return failure("provider_unavailable", msg, true, "provider", retry_ms, pcode) end
    return failure("provider_error", msg, false, "item", nil, pcode)
end

local function resolve_dest_ref(req: { [string]: any }): { [string]: any }?
    if type(req.dest_ref) == "table" then
        return req.dest_ref :: { [string]: any }
    end
    if type(req.dest_refs) == "table" then
        local slot = trim(req.map_slot)
        if slot == "" then slot = "default" end
        local receipt = (req.dest_refs :: { [string]: any })[slot]
        if type(receipt) == "table" and type((receipt :: { [string]: any }).dest_ref) == "table" then
            return (receipt :: { [string]: any }).dest_ref :: { [string]: any }
        end
    end
    return nil
end

local function resolve_deadline(req: { [string]: any }): string?
    local d = trim(ctx.get("deadline"))
    if d == "" then d = trim(req.deadline) end
    return d ~= "" and d or nil
end

function M.write(value: unknown, deps: any?): (any?, error?)
    local req: { [string]: any } = type(value) == "table" and (value :: { [string]: any }) or {}
    local d: { [string]: any } = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service

    local _origin, orig_fail = writable.origin(req)
    if orig_fail then
        return orig_fail, nil
    end

    if trim(req.idempotency_key) == "" then
        return failure("invalid_request", "idempotency_key is required", false, "item"), nil
    end

    if req.identity_key ~= nil then
        if type(req.identity_key) ~= "string" or trim(req.identity_key) == "" then
            return failure("invalid_request", "identity_key must be a non-empty string when provided", false, "item"), nil
        end
    end

    if type(req.input) ~= "table" then
        return failure("invalid_request", "write input must be a customer record object", false, "item"), nil
    end

    local op = trim(req.sink_op)
    if op == "" then
        return failure("invalid_request", "sink_op is required (upsert)", false, "item"), nil
    end
    if op ~= "upsert" then
        return failure("invalid_request", "unsupported sink operation: " .. op, false, "item"), nil
    end

    local config: { [string]: any } = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local input: { [string]: any } = req.input :: { [string]: any }

    local deps_cid = trim(d.component_id)
    local ctx_cid = trim(ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(req.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return failure("permission_denied", "connection_id does not match the bound component_id", false, "flow"), nil
        end
    end

    local connection_id = ambient_cid
    if connection_id == "" then connection_id = req_cid end
    if connection_id == "" then connection_id = cfg_cid end
    if connection_id == "" then connection_id = trim(ctx.get("connection_id")) end
    if connection_id == "" then
        return failure("invalid_config", "config.connection_id is required for QuickBooks customer sink", false, "flow"), nil
    end

    -- Validate connection credentials, read_write mode, and resolved origin
    -- BEFORE item-level validation so broken connection config fails with
    -- invalid_config (scope="connection") instead of poisoning items.
    local conn, conn_err = svc.validate_connection(connection_id, true)
    if not conn then
        if conn_err and errors.is(conn_err, errors.INVALID) then
            return failure("invalid_config", tostring(conn_err), false, "connection"), nil
        end
        if conn_err and errors.is(conn_err, errors.NOT_FOUND) then
            return failure("not_found", tostring(conn_err), false, "connection"), nil
        end
        if conn_err and errors.is(conn_err, errors.PERMISSION_DENIED) then
            local det = conn_err:details()
            if type(det) == "table" and (det :: { [string]: any }).code == "needs_reauth" then
                return failure("auth_expired", tostring(conn_err), false, "connection"), nil
            end
        end
        if conn_err and (
            errors.is(conn_err, errors.UNAVAILABLE)
            or errors.is(conn_err, errors.TIMEOUT)
        ) then
            return failure("provider_unavailable", tostring(conn_err), true, "provider"), nil
        end
        return nil, conn_err
    end

    local conn_realm_id = type(conn) == "table" and tostring((conn :: { [string]: any }).realm_id or "") or ""

    local src_rec: { [string]: any } = type(input.record) == "table" and (input.record :: { [string]: any }) or input
    local display_name = trim(src_rec.display_name)
    if display_name == "" then
        return failure("invalid_request", "customer display_name is required for upsert", false, "item"), nil
    end

    local fields: { [string]: any } = {
        display_name = display_name,
        company_name = src_rec.company_name,
        given_name = src_rec.given_name,
        family_name = src_rec.family_name,
        email = src_rec.email,
        phone = src_rec.phone,
        notes = src_rec.notes,
        active = src_rec.active,
        confirm = true,
    }

    local dl = resolve_deadline(req)
    local dest_ref = resolve_dest_ref(req)
    local validated_ref_id: string? = nil
    if dest_ref ~= nil then
        local ref_entity = trim(dest_ref.entity)
        if ref_entity ~= "Customer" then
            return failure("invalid_request", "dest_ref.entity must be 'Customer'", false, "item"), nil
        end
        local ref_realm = trim(dest_ref.realm_id)
        if ref_realm == "" or (conn_realm_id ~= "" and ref_realm ~= conn_realm_id) then
            return failure("invalid_request", "dest_ref.realm_id does not match the target QuickBooks company", false, "item"), nil
        end
        local valid_id, ref_id_err = url_guard.validate_qbo_id(dest_ref.id, "dest_ref.id")
        if not valid_id then
            return failure("invalid_request", tostring(ref_id_err or "dest_ref.id must be a valid QuickBooks numeric ID"), false, "item"), nil
        end
        validated_ref_id = valid_id
    end

    local function map_service_error(err: error): (any?, error?)
        if errors.is(err, errors.PERMISSION_DENIED) then
            local det = err:details()
            if type(det) == "table" and (det :: { [string]: any }).code == "needs_reauth" then
                return failure("auth_expired", tostring(err), false, "connection"), nil
            end
            return nil, err
        end
        if errors.is(err, errors.RATE_LIMITED) then return nil, err end
        if errors.is(err, errors.NOT_FOUND) then return failure("not_found", tostring(err), false, "connection"), nil end
        if errors.is(err, errors.INVALID) then
            return failure("invalid_request", tostring(err), false, "item"), nil
        end
        return failure("provider_unavailable", tostring(err), true, "provider"), nil
    end

    -- Step 1: Locate existing customer by validated dest_ref.id or exact DisplayName
    -- (with include_inactive=true so deactivated customers are found instead of
    -- colliding with QBO Fault 6240).
    local existing: { [string]: any }? = nil
    if validated_ref_id ~= nil then
        local g_res, g_err = svc.get_customer(connection_id, { customer_id = validated_ref_id }, dl)
        if g_err then return map_service_error(g_err) end
        if type(g_res) == "table" and (g_res :: { [string]: any }).success == true then
            existing = (g_res :: { [string]: any }).customer
        elseif type(g_res) == "table" and tonumber((g_res :: { [string]: any }).status_code) ~= 404 then
            return from_api_failure(g_res, "lookup QuickBooks customer by dest_ref.id"), nil
        end
    end

    if not existing then
        local l_res, l_err = svc.list_customers(connection_id, {
            display_name = display_name,
            include_inactive = true,
            limit = 1,
        }, dl)
        if l_err then return map_service_error(l_err) end
        if type(l_res) ~= "table" or (l_res :: { [string]: any }).success ~= true then
            return from_api_failure(l_res, "lookup QuickBooks customer by display_name"), nil
        end
        local custs = (l_res :: { [string]: any }).customers
        if type(custs) == "table" and type((custs :: { any })[1]) == "table" then
            existing = (custs :: { any })[1]
        end
    end

    -- Step 2: Update existing customer with SyncToken OR create a new customer.
    -- Fail closed if an existing customer is missing id or sync_token so we
    -- NEVER fall through to create_customer and create duplicates.
    local write_res: any = nil
    local write_err: error? = nil
    local result_kind = "created"

    if existing ~= nil then
        local ex_id = type(existing.id) == "string" and trim(existing.id) or ""
        local ex_st = type(existing.sync_token) == "string" and trim(existing.sync_token) or ""
        if ex_id == "" or ex_st == "" then
            return failure(
                "provider_unavailable",
                "Existing QuickBooks customer is missing id or SyncToken; refusing to create duplicate",
                true,
                "provider"
            ), nil
        end
        result_kind = "updated"
        fields.customer_id = ex_id
        fields.sync_token = ex_st
        write_res, write_err = svc.update_customer(connection_id, fields, dl)
    else
        write_res, write_err = svc.create_customer(connection_id, fields, dl)
    end

    if write_err then return map_service_error(write_err) end
    if type(write_res) ~= "table" or (write_res :: { [string]: any }).success ~= true then
        return from_api_failure(write_res, result_kind == "updated" and "update QuickBooks customer" or "create QuickBooks customer"), nil
    end

    local wrt = write_res :: { [string]: any }
    local cust = type(wrt.customer) == "table" and (wrt.customer :: { [string]: any }) or nil
    local final_id = cust and trim(cust.id) or ""
    if final_id == "" then
        return failure("provider_unavailable", "QuickBooks customer upsert response missing customer ID", true, "provider"), nil
    end

    local realm_id = tostring(wrt.realm_id or (conn :: { [string]: any }).realm_id or "")
    local out: { [string]: any } = {
        success = true,
        result = result_kind,
        dest_ref = {
            realm_id = realm_id,
            entity = "Customer",
            id = final_id,
        },
    }
    local ver = normalize_version(cust and cust.updated_at or nil, cust and cust.sync_token or nil)
    if ver then
        out.dest_version = ver
    end
    return out, nil
end

return M

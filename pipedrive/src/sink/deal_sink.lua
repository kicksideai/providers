-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- kickside.data:writable sink for Pipedrive Deals (pipedrive_deal_sink, delivery: at_most_once).
--
-- Invariants:
--   * Validates origin via writable_sink.origin(req), identity_key, idempotency_key, sink_op == "upsert"
--   * Pre-send read_only / allowed_pipeline_ids / max_deal_value / PERMISSION_DENIED ->
--     structured DataError (code = "permission_denied", retriable = false, scope = "connection")
--   * Strict dest_ref validation (entity == "Deal", domain == conn.domain_key, positive integer id) ->
--     mismatch fails closed as invalid_request (retriable = false, scope = "item")
--   * Post-2xx ambiguous/malformed mutation responses ->
--     provider_unavailable (retriable = true, scope = "provider") so the at_most_once
--     runtime transitions cleanly to UNCERTAIN with ZERO automatic retry
--   * Capacity-scoped errors.RATE_LIMITED passes through as a typed RPC error

local ctx = require("ctx")
local writable = require("writable")
local service = require("service")
local url_guard = require("url_guard")
local timestamp = require("timestamp")

local M = {}

local ALLOWED_DEST_REF_KEYS: { [string]: boolean } = {
    entity = true,
    domain = true,
    id = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function fail(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then
        err_obj.auth_expired = true
    end
    if retry_after_ms ~= nil then
        err_obj.retry_after_ms = math.floor(retry_after_ms)
    end
    local out: { [string]: any } = {
        success = false,
        error = err_obj,
    }
    if retry_after_ms ~= nil then
        out.retry_after_ms = math.floor(retry_after_ms)
    end
    return out
end

local function failure_from_result(result: any, action: string): { [string]: any }
    local r = type(result) == "table" and (result :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    -- Post-2xx ambiguous/malformed mutation response -> provider_unavailable (retriable=true, scope="provider")
    -- so at_most_once marks the item UNCERTAIN with zero automatic retry.
    if r.ambiguous_mutation == true or r.error_code == "invalid_response" or r.error_kind == "invalid_response" then
        return fail("provider_unavailable", msg, true, "provider")
    end
    if r.error_kind == "rate_limited" or status == 429 then
        return fail("rate_limited", msg, true, "capacity", tonumber(r.retry_after_ms) or 1000)
    end
    if status == 401 then
        return fail("auth_expired", msg, false, "connection")
    end
    if status == 403 then
        return fail("permission_denied", msg, false, "connection")
    end
    if status == 404 then
        return fail("not_found", msg, false, "item")
    end
    if status == 409 then
        return fail("conflict", msg, false, "item")
    end
    if status == 400 or status == 422 then
        return fail("invalid_request", msg, false, "item")
    end
    if status >= 500 or status == 0 then
        return fail("provider_unavailable", msg, true, "provider")
    end
    return fail("provider_error", msg, false, "provider")
end

local function extract_raw_dest_ref(req: { [string]: any }): (boolean, any)
    if req.dest_ref ~= nil then
        return true, req.dest_ref
    end
    if type(req.dest_refs) == "table" then
        local slot = trim(req.map_slot)
        if slot == "" then slot = "default" end
        local entry = (req.dest_refs :: { [string]: any })[slot]
        if type(entry) == "table" and (entry :: { [string]: any }).dest_ref ~= nil then
            return true, (entry :: { [string]: any }).dest_ref
        end
    end
    return false, nil
end

local function validate_dest_ref(raw_ref: any, expected_domain: string): (integer?, { [string]: any }?)
    if type(raw_ref) ~= "table" then
        return nil, fail("invalid_request", "dest_ref must be an object with entity, domain, and id", false, "item")
    end
    local ref = raw_ref :: { [string]: any }
    for k, _ in pairs(ref) do
        if type(k) ~= "string" or not ALLOWED_DEST_REF_KEYS[k] then
            return nil, fail("invalid_request", "dest_ref contains undeclared field: " .. tostring(k), false, "item")
        end
    end
    if ref.entity ~= "Deal" then
        return nil, fail("invalid_request", "dest_ref.entity must be 'Deal'", false, "item")
    end
    if type(ref.domain) ~= "string" or trim(ref.domain):lower() ~= expected_domain:lower() then
        return nil, fail(
            "invalid_request",
            "dest_ref.domain does not match the connection's Pipedrive domain (" .. expected_domain .. ")",
            false,
            "item"
        )
    end
    local deal_id, id_err = url_guard.validate_positive_int(ref.id, "dest_ref.id")
    if id_err or not deal_id then
        return nil, fail("invalid_request", "dest_ref.id must be a positive integer deal ID", false, "item")
    end
    return deal_id, nil
end

function M.write(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service

    local _, origin_err = writable.origin(r)
    if origin_err then return origin_err, nil end

    if trim(r.idempotency_key) == "" or trim(r.identity_key) == "" then
        return fail("invalid_request", "identity_key and idempotency_key are required", false, "item"), nil
    end

    local sink_op = trim(r.sink_op)
    if sink_op ~= "upsert" then
        return fail("invalid_request", "unsupported sink_op: expected 'upsert'", false, "item"), nil
    end

    if type(r.input) ~= "table" then
        return fail("invalid_request", "write input must be a deal record object", false, "item"), nil
    end
    local input = r.input :: { [string]: any }
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local deps_cid = trim(d.component_id)
    local ctx_cid = trim(ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(r.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return fail("permission_denied", "connection_id does not match the bound component_id", false, "flow"), nil
        end
    end

    local component_id = ambient_cid
    if component_id == "" then component_id = req_cid end
    if component_id == "" then component_id = cfg_cid end
    if component_id == "" then
        return fail("invalid_config", "Pipedrive connection_id is required", false, "flow"), nil
    end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    -- Enforce ACCESS.WRITE, read_write mode, workspace settings, and tighten-only guardrails.
    local conn, conn_err = svc.load_connection(component_id, true)
    if conn_err then
        if errors.is(conn_err, errors.RATE_LIMITED) then
            return nil, conn_err
        end
        if errors.is(conn_err, errors.PERMISSION_DENIED) then
            return fail("permission_denied", tostring(conn_err), false, "connection"), nil
        end
        if errors.is(conn_err, errors.NOT_FOUND) then
            return fail("not_found", tostring(conn_err), false, "connection"), nil
        end
        if errors.is(conn_err, errors.INVALID) then
            return fail("invalid_config", tostring(conn_err), false, "flow"), nil
        end
        return fail("provider_unavailable", tostring(conn_err), true, "provider"), nil
    end

    local domain = tostring((conn :: { [string]: any }).domain_key or "api.pipedrive.com")
    local has_ref, raw_ref = extract_raw_dest_ref(r)
    local target_deal_id: integer? = nil
    if has_ref then
        local valid_id, ref_fail = validate_dest_ref(raw_ref, domain)
        if ref_fail then return ref_fail, nil end
        target_deal_id = valid_id
    end

    local is_create = (target_deal_id == nil)
    local res: any?, w_err: error?
    if is_create then
        res, w_err = svc.create_deal_with_conn(conn, input, deadline)
    else
        res, w_err = svc.update_deal_with_conn(conn, target_deal_id :: integer, input, deadline)
    end

    if w_err then
        if errors.is(w_err, errors.RATE_LIMITED) then
            return nil, w_err
        end
        if errors.is(w_err, errors.PERMISSION_DENIED) then
            return fail("permission_denied", tostring(w_err), false, "connection"), nil
        end
        if errors.is(w_err, errors.INVALID) then
            return fail("invalid_request", tostring(w_err), false, "item"), nil
        end
        if errors.is(w_err, errors.NOT_FOUND) then
            return fail("not_found", tostring(w_err), false, "item"), nil
        end
        return fail("provider_unavailable", tostring(w_err), true, "provider"), nil
    end

    local action = is_create and "create Pipedrive deal" or "update Pipedrive deal"
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_result(res, action), nil
    end

    local deal = type((res :: { [string]: any }).deal) == "table" and ((res :: { [string]: any }).deal :: { [string]: any }) or nil
    local out_id, id_err = url_guard.validate_positive_int(deal and deal.id or target_deal_id, "deal.id")
    if id_err or not out_id then
        -- Post-2xx ambiguous response missing valid deal id -> UNCERTAIN (zero automatic retry).
        return fail("provider_unavailable", action .. ": 2xx response missing valid deal id", true, "provider"), nil
    end

    local parsed_ts = deal and timestamp.parse(deal.update_time or deal.add_time) or nil
    local out: { [string]: any } = {
        success = true,
        result = is_create and "created" or "updated",
        dest_ref = {
            entity = "Deal",
            domain = domain,
            id = out_id,
        },
    }
    if parsed_ts then
        out.dest_version = parsed_ts.rfc3339nano
    end
    return out, nil
end

return M

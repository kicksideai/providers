-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Idempotent Supabase PostgREST writable table sink (kickside.data:writable).
-- Enforces writable_sink.origin(req), required idempotency_key, required sink_op
-- (upsert or delete), optional identity_key, ambient component_id precedence and
-- mismatch checks, ACCESS.WRITE, read_write access_mode, and allowed_tables.
-- Strictly distinguishes connection/config invalid_config (scope=connection/flow)
-- from per-item invalid_request (scope=item).

local ctx = require("ctx")
local service = require("service")
local url_guard = require("url_guard")
local api = require("api")
local writable = require("writable")

local M = {}

local KNOWN_ENVELOPE_KEYS: { [string]: boolean } = {
    id = true,
    provider = true,
    schema = true,
    table = true,
    id_column = true,
    updated_at_column = true,
    updated_at = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?, provider_code: string?): { [string]: any }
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
    local msg = action .. ": " .. tostring(rt.error or "Supabase request failed")
    local retry_ms = tonumber(rt.retry_after_ms)
    local pcode = type(rt.provider_code) == "string" and rt.provider_code or nil
    if rt.error_kind == "invalid_response" then
        return failure("provider_unavailable", msg, true, "provider", retry_ms, pcode)
    end
    if rt.error_kind == "rate_limited" or status == 429 then
        return failure("rate_limited", msg, true, "provider", retry_ms or 1000, pcode)
    end
    if status == 401 then return failure("auth_expired", msg, false, "connection", nil, pcode) end
    if status == 403 then return failure("permission_denied", msg, false, "flow", nil, pcode) end
    if status == 404 then return failure("not_found", msg, false, "flow", nil, pcode) end
    if status == 409 then return failure("conflict", msg, false, "item", nil, pcode) end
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

    local identity_key = ""
    if req.identity_key ~= nil then
        if type(req.identity_key) ~= "string" or trim(req.identity_key) == "" then
            return failure("invalid_request", "identity_key must be a non-empty string when provided", false, "item"), nil
        end
        identity_key = trim(req.identity_key)
    end

    if type(req.input) ~= "table" then
        return failure("invalid_request", "write input must be a record", false, "item"), nil
    end

    local op = trim(req.sink_op)
    if op == "" then
        return failure("invalid_request", "sink_op is required (upsert or delete)", false, "item"), nil
    end
    if op ~= "upsert" and op ~= "delete" then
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
        return failure("invalid_config", "config.connection_id is required for Supabase table sink", false, "flow"), nil
    end

    local table_name, tbl_err = url_guard.validate_identifier(config.table, "config.table")
    if not table_name then
        return failure("invalid_config", tostring(tbl_err), false, "flow"), nil
    end

    local schema: string? = nil
    if config.schema ~= nil and trim(config.schema) ~= "" then
        local valid_schema, sch_err = url_guard.validate_identifier(config.schema, "config.schema")
        if not valid_schema then
            return failure("invalid_config", tostring(sch_err), false, "flow"), nil
        end
        schema = valid_schema
    elseif config.schema ~= nil and type(config.schema) ~= "string" then
        return failure("invalid_config", "config.schema must be a string", false, "flow"), nil
    end

    local id_column = "id"
    if config.id_column ~= nil and trim(config.id_column) ~= "" then
        local valid_id_col, idc_err = url_guard.validate_identifier(config.id_column, "config.id_column")
        if not valid_id_col then
            return failure("invalid_config", tostring(idc_err), false, "flow"), nil
        end
        id_column = valid_id_col :: string
    elseif config.id_column ~= nil and type(config.id_column) ~= "string" then
        return failure("invalid_config", "config.id_column must be a string", false, "flow"), nil
    end

    -- Validate connection & resolved origin BEFORE item-level validation so a
    -- broken connection or endpoint_api override fails with invalid_config
    -- (scope = "connection") instead of poisoning individual items.
    local ok_conn, conn_err = svc.validate_connection(connection_id, true)
    if not ok_conn then
        if conn_err and errors.is(conn_err, errors.INVALID) then
            return failure("invalid_config", tostring(conn_err), false, "connection"), nil
        end
        if conn_err and errors.is(conn_err, errors.NOT_FOUND) then
            return failure("not_found", tostring(conn_err), false, "connection"), nil
        end
        return nil, conn_err
    end

    local dl = resolve_deadline(req)
    local dest_ref = resolve_dest_ref(req)
    local ref_id = dest_ref and api.id_to_string(dest_ref.id) or ""

    local function map_service_error(err: error): (any?, error?)
        if errors.is(err, errors.PERMISSION_DENIED) then
            return nil, err
        end
        if errors.is(err, errors.RATE_LIMITED) then
            local det = err:details()
            local retry_ms = type(det) == "table" and tonumber((det :: { [string]: any }).retry_after_ms) or nil
            return failure("rate_limited", tostring(err), true, "capacity", retry_ms), nil
        end
        if errors.is(err, errors.NOT_FOUND) then
            return failure("not_found", tostring(err), false, "connection"), nil
        end
        if errors.is(err, errors.INVALID) then
            local _, recheck_err = svc.validate_connection(connection_id, true)
            if recheck_err and errors.is(recheck_err, errors.INVALID) then
                return failure("invalid_config", tostring(recheck_err), false, "connection"), nil
            end
            return failure("invalid_request", tostring(err), false, "item"), nil
        end
        return failure("provider_unavailable", tostring(err), true, "provider"), nil
    end

    if op == "upsert" then
        local src_record: { [string]: any } = input
        local unwrapped_envelope = false
        if type(input.record) == "table" then
            local all_known_envelope = true
            for k, _ in pairs(input) do
                if k ~= "record" and not KNOWN_ENVELOPE_KEYS[k] then
                    all_known_envelope = false
                    break
                end
            end
            if all_known_envelope then
                src_record = input.record :: { [string]: any }
                unwrapped_envelope = true
            end
        end
        local record: { [string]: any } = {}
        local field_count = 0
        for k, v in pairs(src_record) do
            if type(k) ~= "string" then
                return failure("invalid_request", "record keys must be strings", false, "item"), nil
            end
            record[k] = v
            field_count = field_count + 1
        end
        if field_count == 0 then
            return failure("invalid_request", "upsert record must not be empty", false, "item"), nil
        end

        local row_id = api.id_to_string(record[id_column])
        if row_id == "" then
            local env_id = unwrapped_envelope and api.id_to_string(input.id) or ""
            if env_id ~= "" then
                record[id_column] = input.id
                row_id = env_id
            elseif ref_id ~= "" then
                record[id_column] = ref_id
                row_id = ref_id
            elseif identity_key ~= "" then
                record[id_column] = identity_key
                row_id = identity_key
            end
        end

        local res, err = svc.insert_rows(connection_id, {
            table = table_name,
            schema = schema,
            rows = { record },
            upsert = true,
            on_conflict = id_column,
        }, dl)
        if err then return map_service_error(err) end
        if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
            return from_api_failure(res, "upsert Supabase table row"), nil
        end

        local rt = res :: { [string]: any }
        local eff_schema = type(rt.schema) == "string" and rt.schema or (schema or "public")
        local returned_rows = type(rt.rows) == "table" and (rt.rows :: { any }) or {}
        local first_row = type(returned_rows[1]) == "table" and (returned_rows[1] :: { [string]: any }) or nil
        local final_id = first_row and api.id_to_string(first_row[id_column]) or row_id
        if final_id == "" then
            return failure("provider_unavailable", "Supabase upsert did not return a row identifier for " .. id_column, true, "provider"), nil
        end

        local out: { [string]: any } = {
            success = true,
            result = ref_id ~= "" and "updated" or "created",
            dest_ref = {
                schema = eff_schema,
                table = table_name :: string,
                id_column = id_column,
                id = final_id,
            },
        }
        if first_row and type(first_row.updated_at) == "string" and trim(first_row.updated_at) ~= "" then
            out.dest_version = trim(first_row.updated_at)
        end
        return out, nil
    end

    -- op == "delete"
    local del_id = ref_id
    if del_id == "" then del_id = api.id_to_string(input[id_column]) end
    if del_id == "" and type(input.record) == "table" then
        del_id = api.id_to_string((input.record :: { [string]: any })[id_column])
    end
    if del_id == "" and id_column ~= "id" then del_id = api.id_to_string(input.id) end
    if del_id == "" then del_id = identity_key end
    if del_id == "" then
        return failure("invalid_request", "delete requires dest_ref.id, input." .. id_column .. ", or identity_key", false, "item"), nil
    end
    if del_id:find("[%c]") then
        return failure("invalid_request", "delete row identifier contains control characters", false, "item"), nil
    end

    local res, err = svc.delete_rows(connection_id, {
        table = table_name,
        schema = schema,
        filters = { [id_column] = "eq." .. del_id },
        confirm = true,
    }, dl)
    if err then return map_service_error(err) end
    if type(res) == "table" and (res :: { [string]: any }).success == true then
        local eff_schema = type((res :: { [string]: any }).schema) == "string" and (res :: { [string]: any }).schema or (schema or "public")
        return {
            success = true,
            result = "deleted",
            dest_ref = {
                schema = eff_schema,
                table = table_name :: string,
                id_column = id_column,
                id = del_id,
            },
        }, nil
    end
    return from_api_failure(res, "delete Supabase table row"), nil
end

return M

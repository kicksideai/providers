-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- PIM -> Shopify product catalog sink (kickside.data:writable).
-- Conforms to kickside.data:writable (requires config, sink_op, input,
-- idempotency_key, and origin; identity_key is optional), enforces ambient
-- component_id precedence, read_write access_mode, and ACCESS.WRITE, and maps
-- malformed upstream 2xx responses to closed DataError.code = provider_unavailable.

local ctx = require("ctx")
local service = require("service")
local url_guard = require("url_guard")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = message,
        retriable = retriable,
        scope = scope,
    }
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
    local msg = action .. ": " .. tostring(rt.error or "Shopify request failed")
    local retry_ms = tonumber(rt.retry_after_ms)
    if rt.error_code == "invalid_response" then return failure("provider_unavailable", msg, true, "provider", retry_ms) end
    if status == 429 then return failure("rate_limited", msg, true, "provider", retry_ms or 1000) end
    if status == 401 then return failure("auth_expired", msg, false, "connection") end
    if status == 403 then return failure("permission_denied", msg, false, "flow") end
    if status == 404 then return failure("not_found", msg, false, "flow") end
    if status >= 500 or status == 0 then return failure("provider_unavailable", msg, true, "provider", retry_ms) end
    return failure("provider_error", msg, false, "item")
end

local function resolve_product_id(req: { [string]: any }, input: { [string]: any }): (string?, error?)
    local ref = req.dest_ref
    if type(ref) ~= "table" and type(req.dest_refs) == "table" then
        local slot = trim(req.map_slot)
        if slot == "" then slot = "default" end
        local receipt = (req.dest_refs :: { [string]: any })[slot]
        if type(receipt) == "table" then ref = (receipt :: { [string]: any }).dest_ref end
    end
    if type(ref) == "table" then
        local rt = ref :: { [string]: any }
        local raw_ref = rt.object_id ~= nil and rt.object_id or rt.id
        if raw_ref ~= nil and (type(raw_ref) ~= "string" or trim(raw_ref) ~= "") then
            local pid, id_err = url_guard.validate_numeric_id(raw_ref, "dest_ref.object_id")
            if not pid then return nil, id_err end
            return pid, nil
        end
    end
    local raw_in = input.product_id ~= nil and input.product_id or input.id
    if raw_in ~= nil and (type(raw_in) ~= "string" or trim(raw_in) ~= "") then
        local pid, id_err = url_guard.validate_numeric_id(raw_in, "product_id")
        if not pid then return nil, id_err end
        return pid, nil
    end
    return nil, nil
end

local function resolve_deadline(req: { [string]: any }): string?
    local d = trim(ctx.get("deadline"))
    if d == "" then d = trim(req.deadline) end
    return d ~= "" and d or nil
end

function M.write(value: unknown, deps: any?): (any?, error?)
    local req: { [string]: any } = type(value) == "table" and (value :: { [string]: any }) or {}
    local d: { [string]: any } = type(deps) == "table" and (deps :: { [string]: any }) or {}

    if trim(req.idempotency_key) == "" then
        return failure("invalid_request", "idempotency_key is required", false, "item"), nil
    end
    if req.identity_key ~= nil and type(req.identity_key) ~= "string" then
        return failure("invalid_request", "identity_key must be a string when provided", false, "item"), nil
    end
    local origin = trim(req.origin)
    if origin == "" then
        return failure("invalid_request", "origin is required: the writing automation's id", false, "item"), nil
    end
    local auto_ref = type(req.automation_ref) == "table" and (req.automation_ref :: { [string]: any }) or nil
    if auto_ref ~= nil and trim(auto_ref.id) ~= origin then
        return failure("invalid_request", "origin " .. origin .. " is not the automation_ref automation " .. trim(auto_ref.id), false, "item"), nil
    end
    if type(req.input) ~= "table" then
        return failure("invalid_request", "write input must be a record", false, "item"), nil
    end
    local op = trim(req.sink_op)
    if op == "" then
        return failure("invalid_request", "sink_op is required (upsert or delete)", false, "item"), nil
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
        return failure("invalid_config", "config.connection_id is required for Shopify product_catalog_sink", false, "flow"), nil
    end

    -- Validate connection & endpoint configuration before item validation so a broken
    -- connection or host endpoint_api fails with invalid_config (scope=connection)
    -- rather than poisoning individual items as invalid_request (scope=item).
    local ok_conn, conn_err = service.validate_connection(connection_id, true)
    if not ok_conn then
        if conn_err and errors.is(conn_err, errors.INVALID) then
            return failure("invalid_config", tostring(conn_err), false, "connection"), nil
        end
        return nil, conn_err
    end

    local dl = resolve_deadline(req)
    local pid, pid_err = resolve_product_id(req, input)
    if pid_err then
        return failure("invalid_request", tostring(pid_err), false, "item"), nil
    end

    local function map_service_error(err: error): (any?, error?)
        if errors.is(err, errors.INVALID) then
            local _, recheck_err = service.validate_connection(connection_id, true)
            if recheck_err and errors.is(recheck_err, errors.INVALID) then
                return failure("invalid_config", tostring(recheck_err), false, "connection"), nil
            end
            return failure("invalid_request", tostring(err), false, "item"), nil
        end
        -- An unanswered write: provider_unavailable keeps an at-most-once delivery
        -- as possibly sent, so the engine never sends it again.
        if errors.is(err, errors.UNAVAILABLE) then
            return failure("provider_unavailable", tostring(err), true, "provider"), nil
        end
        return nil, err
    end

    if op == "upsert" then
        if pid ~= nil then
            local res, err = service.update_product(connection_id, {
                product_id = pid,
                title = input.title,
                body_html = input.body_html,
                vendor = input.vendor,
                product_type = input.product_type,
                status = input.status,
                tags = input.tags,
                variants = input.variants,
            }, dl)
            if err then return map_service_error(err) end
            if type(res) ~= "table" or not (res :: { [string]: any }).success then
                return from_api_failure(res, "update Shopify product"), nil
            end
            local prod = (res :: { [string]: any }).product or {}
            local out: { [string]: any } = {
                success = true,
                result = "updated",
                dest_ref = { object_type = "product", object_id = tostring(prod.id or pid) },
            }
            if type(prod.updated_at) == "string" and prod.updated_at ~= "" then
                out.dest_version = prod.updated_at
            end
            return out, nil
        end

        local res, err = service.create_product(connection_id, {
            title = input.title,
            body_html = input.body_html,
            vendor = input.vendor,
            product_type = input.product_type,
            status = input.status,
            tags = input.tags,
            variants = input.variants,
        }, dl)
        if err then return map_service_error(err) end
        if type(res) ~= "table" or not (res :: { [string]: any }).success then
            return from_api_failure(res, "create Shopify product"), nil
        end
        local prod = (res :: { [string]: any }).product or {}
        local out: { [string]: any } = {
            success = true,
            result = "created",
            dest_ref = { object_type = "product", object_id = tostring(prod.id or "") },
        }
        if type(prod.updated_at) == "string" and prod.updated_at ~= "" then
            out.dest_version = prod.updated_at
        end
        return out, nil
    end

    if op == "delete" then
        if pid == nil then
            return failure("invalid_request", "delete requires dest_ref.object_id or input.product_id", false, "item"), nil
        end
        local res, err = service.update_product(connection_id, {
            product_id = pid,
            status = "archived",
        }, dl)
        if err then return map_service_error(err) end
        if type(res) == "table" and ((res :: { [string]: any }).success or tonumber((res :: { [string]: any }).status_code) == 404) then
            return {
                success = true,
                result = "deleted",
                dest_ref = { object_type = "product", object_id = pid :: string },
            }, nil
        end
        return from_api_failure(res, "archive Shopify product"), nil
    end

    return failure("invalid_request", "unsupported sink operation: " .. op, false, "item"), nil
end

return M

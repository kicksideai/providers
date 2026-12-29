-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- At-most-once WhatsApp Business Cloud API writable message sink (kickside.data:writable).
-- Enforces writable_sink.origin(req), required idempotency_key, sink_op == "upsert",
-- ambient component_id precedence & mismatch checks, ACCESS.WRITE, read_write mode,
-- allowed_recipient_prefixes, and passes capacity-scoped errors.RATE_LIMITED through
-- as typed RPC errors.

local ctx = require("ctx")
local service = require("service")
local url_guard = require("url_guard")
local writable = require("writable")

local M = {}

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
    local msg = action .. ": " .. tostring(rt.error or "WhatsApp request failed")
    local retry_ms = tonumber(rt.retry_after_ms)
    local pcode = type(rt.provider_code) == "string" and rt.provider_code or nil
    if rt.error_kind == "invalid_response" then
        return failure("provider_unavailable", msg, true, "provider", retry_ms, pcode)
    end
    if rt.error_kind == "rate_limited" or status == 429 then
        return failure("rate_limited", msg, true, "provider", retry_ms or 1000, pcode)
    end
    if rt.auth_expired == true or status == 401 then
        return failure("auth_expired", msg, false, "connection", nil, pcode)
    end
    if status == 403 then return failure("permission_denied", msg, false, "flow", nil, pcode) end
    if status == 404 then return failure("not_found", msg, false, "flow", nil, pcode) end
    if status == 409 then return failure("conflict", msg, false, "item", nil, pcode) end
    if status == 400 or status == 422 then return failure("invalid_request", msg, false, "item", nil, pcode) end
    if status >= 500 or status == 0 then return failure("provider_unavailable", msg, true, "provider", retry_ms, pcode) end
    return failure("provider_error", msg, false, "item", nil, pcode)
end

local function is_capacity_rate_limit(err: error): boolean
    if not errors.is(err, errors.RATE_LIMITED) then return false end
    local det = err:details()
    return type(det) == "table" and (det :: { [string]: any }).scope == "capacity"
end

local function resolve_deadline(req: { [string]: any }): string?
    local d = trim(ctx.get("deadline"))
    if d == "" then d = trim(req.deadline) end
    return d ~= "" and d or nil
end

local function resolve_existing_dest_ref(req: { [string]: any }): { [string]: any }?
    if type(req.dest_ref) == "table" and next(req.dest_ref :: { [any]: any }) ~= nil then
        return req.dest_ref :: { [string]: any }
    end
    if type(req.dest_refs) == "table" then
        local slot = trim(req.map_slot)
        if slot == "" then slot = "default" end
        local receipt = (req.dest_refs :: { [string]: any })[slot]
        if type(receipt) == "table" and type((receipt :: { [string]: any }).dest_ref) == "table"
            and next((receipt :: { [string]: any }).dest_ref :: { [any]: any }) ~= nil then
            return (receipt :: { [string]: any }).dest_ref :: { [string]: any }
        end
    end
    return nil
end

local ALLOWED_DEST_REF_KEYS: { [string]: boolean } = {
    phone_number_id = true,
    wamid = true,
    to = true,
    message_type = true,
}

local function validate_existing_dest_ref(ref: { [string]: any }, expected_phone_id: string?): ({ [string]: any }?, string?)
    for k, _ in pairs(ref) do
        if type(k) ~= "string" or not ALLOWED_DEST_REF_KEYS[k] then
            return nil, "dest_ref contains undeclared property '" .. tostring(k) .. "'"
        end
    end
    local pid, pid_err = url_guard.validate_numeric_id(ref.phone_number_id, "dest_ref.phone_number_id")
    if not pid then return nil, tostring(pid_err) end
    if type(expected_phone_id) == "string" and expected_phone_id ~= "" and pid ~= expected_phone_id then
        return nil, "dest_ref.phone_number_id does not match connection phone_number_id"
    end
    local wamid, w_err = url_guard.validate_wamid(ref.wamid, "dest_ref.wamid")
    if not wamid then return nil, tostring(w_err) end
    local to, to_err = url_guard.validate_e164(ref.to, "dest_ref.to")
    if not to then return nil, tostring(to_err) end
    if ref.message_type ~= "text" and ref.message_type ~= "template" then
        return nil, "dest_ref.message_type must be 'text' or 'template'"
    end
    return {
        phone_number_id = pid :: string,
        wamid = wamid :: string,
        to = to :: string,
        message_type = ref.message_type :: string,
    }, nil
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

    if type(req.input) ~= "table" then
        return failure("invalid_request", "write input must be a record", false, "item"), nil
    end

    local op = trim(req.sink_op)
    if op == "" then
        return failure("invalid_request", "sink_op is required (upsert)", false, "item"), nil
    end
    if op ~= "upsert" then
        return failure("invalid_request", "unsupported sink operation: " .. op .. " (expected upsert)", false, "item"), nil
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
        return failure("invalid_config", "config.connection_id is required for WhatsApp message sink", false, "flow"), nil
    end

    local default_recipient: string? = nil
    if config.default_recipient ~= nil and trim(config.default_recipient) ~= "" then
        local valid_to, to_err = url_guard.validate_e164(config.default_recipient, "config.default_recipient")
        if not valid_to then
            return failure("invalid_config", tostring(to_err), false, "flow"), nil
        end
        default_recipient = valid_to
    elseif config.default_recipient ~= nil and type(config.default_recipient) ~= "string" then
        return failure("invalid_config", "config.default_recipient must be a string", false, "flow"), nil
    end

    local default_lang = "en_US"
    if config.default_language_code ~= nil and trim(config.default_language_code) ~= "" then
        local valid_lang, l_err = url_guard.validate_language_code(config.default_language_code, "config.default_language_code")
        if not valid_lang then
            return failure("invalid_config", tostring(l_err), false, "flow"), nil
        end
        default_lang = valid_lang :: string
    elseif config.default_language_code ~= nil and type(config.default_language_code) ~= "string" then
        return failure("invalid_config", "config.default_language_code must be a string", false, "flow"), nil
    end

    -- Validate connection, access_mode, and resolved origin BEFORE item validation
    -- so broken connection config returns invalid_config (scope = "connection")
    -- rather than poisoning individual items.
    local conn_info, conn_err = svc.validate_connection(connection_id, true)
    if not conn_info then
        if conn_err and errors.is(conn_err, errors.INVALID) then
            return failure("invalid_config", tostring(conn_err), false, "connection"), nil
        end
        if conn_err and errors.is(conn_err, errors.NOT_FOUND) then
            return failure("not_found", tostring(conn_err), false, "connection"), nil
        end
        return nil, conn_err
    end

    -- WhatsApp Cloud API cannot edit sent messages. When an already-delivered
    -- automation record is re-synced with a non-empty dest_ref, validate its
    -- strict schema and phone_number_id parity, then return noop with the
    -- validated dest_ref instead of sending a duplicate customer message.
    local existing_ref = resolve_existing_dest_ref(req)
    if existing_ref ~= nil then
        local expected_pid = type(conn_info) == "table" and (conn_info :: { [string]: any }).phone_number_id or nil
        local valid_ref, ref_err = validate_existing_dest_ref(existing_ref, expected_pid)
        if not valid_ref then
            return failure("invalid_request", ref_err :: string, false, "item"), nil
        end
        return {
            success = true,
            result = "noop",
            dest_ref = valid_ref,
        }, nil
    end

    if input.to ~= nil and type(input.to) ~= "string" then
        return failure("invalid_request", "input.to must be a string", false, "item"), nil
    end
    if input.message_type ~= nil and type(input.message_type) ~= "string" then
        return failure("invalid_request", "input.message_type must be a string ('text' or 'template')", false, "item"), nil
    end
    if input.language_code ~= nil and type(input.language_code) ~= "string" then
        return failure("invalid_request", "input.language_code must be a string", false, "item"), nil
    end
    if input.preview_url ~= nil and type(input.preview_url) ~= "boolean" then
        return failure("invalid_request", "input.preview_url must be a boolean", false, "item"), nil
    end

    local raw_to = (input.to ~= nil and trim(input.to) ~= "") and input.to or default_recipient
    if raw_to == nil then
        return failure("invalid_request", "input.to (or config.default_recipient) is required", false, "item"), nil
    end

    local msg_type = trim(input.message_type)
    if msg_type == "" then
        msg_type = (type(input.template_name) == "string" and trim(input.template_name) ~= "") and "template" or "text"
    end
    if msg_type ~= "text" and msg_type ~= "template" then
        return failure("invalid_request", "input.message_type must be 'text' or 'template'", false, "item"), nil
    end

    local function map_service_error(err: error): (any?, error?)
        if errors.is(err, errors.PERMISSION_DENIED) then
            return nil, err
        end
        if is_capacity_rate_limit(err) then
            return nil, err
        end
        if errors.is(err, errors.RATE_LIMITED) then
            local det = err:details()
            local retry_ms = type(det) == "table" and tonumber((det :: { [string]: any }).retry_after_ms) or nil
            return failure("rate_limited", tostring(err), true, "provider", retry_ms), nil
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

    local dl = resolve_deadline(req)
    local res: any? = nil
    local err: error? = nil

    if msg_type == "text" then
        res, err = svc.send_text(connection_id, {
            to = raw_to,
            body = input.body,
            preview_url = input.preview_url == true,
            reply_to_wamid = input.reply_to_wamid,
            confirm = true,
        }, dl)
    else
        local lang = (type(input.language_code) == "string" and trim(input.language_code) ~= "")
            and trim(input.language_code)
            or default_lang
        res, err = svc.send_template(connection_id, {
            to = raw_to,
            template_name = input.template_name,
            language_code = lang,
            components = input.components,
            confirm = true,
        }, dl)
    end

    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return from_api_failure(res, "send WhatsApp " .. msg_type .. " message"), nil
    end

    local rt = res :: { [string]: any }
    local wamid = trim(rt.wamid)
    local phone_id = trim(rt.phone_number_id)
    local sent_to = trim(rt.to)
    if wamid == "" or phone_id == "" or sent_to == "" then
        return failure("provider_unavailable", "WhatsApp Cloud API did not return a complete message receipt", true, "provider"), nil
    end

    return {
        success = true,
        result = "created",
        dest_ref = {
            phone_number_id = phone_id,
            wamid = wamid,
            to = sent_to,
            message_type = msg_type,
        },
    }, nil
end

return M

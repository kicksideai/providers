-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- At-most-once Twilio writable SMS sink (kickside.data:writable).
-- Enforces writable_sink.origin(req), required idempotency_key, sink_op == "upsert"
-- (per platform binding_validation WRITABLE_OPS, returning result = "created"
-- per kickside.data:writable), ambient component_id precedence & mismatch checks,
-- ACCESS.WRITE, read_write access_mode, E.164 recipient allowlists, fail-closed
-- non-string config/input validation, connection invalid_config (including missing
-- sender config) vs per-item invalid_request distinction, and typed RPC
-- pass-through for capacity-scoped errors.RATE_LIMITED.

local ctx = require("ctx")
local service = require("service")
local url_guard = require("url_guard")
local writable = require("writable")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function opt_string(raw: any, label: string): (string?, string?)
    if raw == nil then return "", nil end
    if type(raw) ~= "string" then
        return nil, label .. " must be a string"
    end
    return trim(raw), nil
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
    local msg = action .. ": " .. tostring(rt.error or "Twilio request failed")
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

    if type(req.input) ~= "table" then
        return failure("invalid_request", "write input must be a record", false, "item"), nil
    end

    local op = trim(req.sink_op)
    if op == "" then
        return failure("invalid_request", "sink_op is required (upsert)", false, "item"), nil
    end
    if op ~= "upsert" then
        return failure("invalid_request", "unsupported sink operation: " .. op .. " (twilio_sms supports upsert only)", false, "item"), nil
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
        return failure("invalid_config", "config.connection_id is required for Twilio SMS sink", false, "flow"), nil
    end

    -- Fail closed on non-string or invalid optional sink config fields before item work.
    local cfg_from_raw, cfg_fr_err = opt_string(config.from, "config.from")
    if not cfg_from_raw then return failure("invalid_config", cfg_fr_err :: string, false, "flow"), nil end
    local cfg_from = ""
    if (cfg_from_raw :: string) ~= "" then
        local vf, f_err = url_guard.validate_e164(cfg_from_raw, "config.from")
        if not vf then return failure("invalid_config", tostring(f_err), false, "flow"), nil end
        cfg_from = vf :: string
    end

    local cfg_mg_raw, cfg_mg_err = opt_string(config.messaging_service_sid, "config.messaging_service_sid")
    if not cfg_mg_raw then return failure("invalid_config", cfg_mg_err :: string, false, "flow"), nil end
    local cfg_mg = ""
    if (cfg_mg_raw :: string) ~= "" then
        local vmg, mg_err = url_guard.validate_messaging_service_sid(cfg_mg_raw)
        if not vmg then return failure("invalid_config", tostring(mg_err), false, "flow"), nil end
        cfg_mg = vmg :: string
    end
    if cfg_from ~= "" and cfg_mg ~= "" then
        return failure("invalid_config", "config must specify either from or messaging_service_sid, not both", false, "flow"), nil
    end

    local cfg_cb_raw, cfg_cb_err = opt_string(config.status_callback, "config.status_callback")
    if not cfg_cb_raw then return failure("invalid_config", cfg_cb_err :: string, false, "flow"), nil end
    local cfg_cb: string? = nil
    if (cfg_cb_raw :: string) ~= "" then
        local vcb, cb_err = url_guard.validate_public_https_url(cfg_cb_raw, "config.status_callback")
        if not vcb then return failure("invalid_config", tostring(cb_err), false, "flow"), nil end
        cfg_cb = vcb
    end

    -- Validate connection & resolved origins BEFORE item validation so broken
    -- credentials/config fail with invalid_config (scope="connection") instead
    -- of poisoning individual items.
    local conn_meta, conn_err = svc.validate_connection(connection_id, true)
    if not conn_meta then
        if conn_err and errors.is(conn_err, errors.INVALID) then
            return failure("invalid_config", tostring(conn_err), false, "connection"), nil
        end
        if conn_err and errors.is(conn_err, errors.NOT_FOUND) then
            return failure("not_found", tostring(conn_err), false, "connection"), nil
        end
        return nil, conn_err
    end

    -- Fail closed on non-string per-item overrides.
    local in_from, in_fr_err = opt_string(input.from, "input.from")
    if not in_from then return failure("invalid_request", in_fr_err :: string, false, "item"), nil end
    local in_mg, in_mg_err = opt_string(input.messaging_service_sid, "input.messaging_service_sid")
    if not in_mg then return failure("invalid_request", in_mg_err :: string, false, "item"), nil end
    local in_cb, in_cb_err = opt_string(input.status_callback, "input.status_callback")
    if not in_cb then return failure("invalid_request", in_cb_err :: string, false, "item"), nil end

    if (in_from :: string) ~= "" and (in_mg :: string) ~= "" then
        return failure("invalid_request", "input must specify either from or messaging_service_sid, not both", false, "item"), nil
    end

    local eff_from = (in_from :: string) ~= "" and (in_from :: string) or ((in_mg :: string) == "" and cfg_from or "")
    local eff_mg = (in_mg :: string) ~= "" and (in_mg :: string) or ((in_from :: string) == "" and cfg_mg or "")
    local eff_cb = (in_cb :: string) ~= "" and (in_cb :: string) or cfg_cb

    -- Missing sender across connection, sink config, and item is a connection/flow
    -- configuration defect (invalid_config), NOT a poison item error.
    local has_default_sender = type(conn_meta) == "table" and (conn_meta :: { [string]: any }).has_default_sender == true
    if eff_from == "" and eff_mg == "" and not has_default_sender then
        return failure(
            "invalid_config",
            "Twilio SMS sink requires a default from_number/messaging_service_sid on the connection or from/messaging_service_sid in sink config",
            false,
            "connection"
        ), nil
    end

    local res, err = svc.send_sms(connection_id, {
        to = input.to,
        body = input.body,
        from = eff_from ~= "" and eff_from or nil,
        messaging_service_sid = eff_mg ~= "" and eff_mg or nil,
        status_callback = eff_cb,
        confirm = true,
    }, resolve_deadline(req))
    if err then
        if errors.is(err, errors.PERMISSION_DENIED) then
            local det = err:details()
            if type(det) == "table" and (det :: { [string]: any }).reason == "recipient_not_allowed" then
                -- Per-item recipient allowlist mismatch must fail only this item
                -- (invalid_request, scope="item") rather than parking the entire
                -- automation drive in BLOCKED_ACCESS.
                return failure("invalid_request", tostring(err), false, "item"), nil
            end
            return nil, err
        end
        if errors.is(err, errors.RATE_LIMITED) then
            local det = err:details()
            if type(det) == "table" and (det :: { [string]: any }).scope == "capacity" then
                return nil, err
            end
            local retry_ms = type(det) == "table" and tonumber((det :: { [string]: any }).retry_after_ms) or nil
            return failure("rate_limited", tostring(err), true, "provider", retry_ms), nil
        end
        if errors.is(err, errors.NOT_FOUND) then
            return failure("not_found", tostring(err), false, "connection"), nil
        end
        if errors.is(err, errors.INVALID) then
            return failure("invalid_request", tostring(err), false, "item"), nil
        end
        return failure("provider_unavailable", tostring(err), true, "provider"), nil
    end

    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return from_api_failure(res, "send Twilio SMS"), nil
    end

    local rt = res :: { [string]: any }
    local msg = type(rt.message) == "table" and (rt.message :: { [string]: any }) or nil
    local msid = msg and trim(msg.sid) or ""
    local acct = trim(rt.account_sid or (msg and msg.account_sid or ""))
    local dest_to = msg and trim(msg.to) or trim(input.to)
    if msid == "" or acct == "" then
        return failure("provider_unavailable", "Twilio send_sms did not return account_sid and message_sid", true, "provider"), nil
    end

    local dest_ref: { [string]: any } = {
        account_sid = acct,
        message_sid = msid,
        to = dest_to,
    }
    if msg and type(msg.from) == "string" and msg.from ~= "" then
        dest_ref.from = msg.from
    end

    local out: { [string]: any } = {
        success = true,
        result = "created",
        dest_ref = dest_ref,
    }
    if msg and type(msg.status) == "string" and msg.status ~= "" then
        out.dest_version = msg.status
    end
    return out, nil
end

return M

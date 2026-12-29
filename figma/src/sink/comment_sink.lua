-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- At-most-once Figma Comment writable sink (kickside.data:writable).
-- Enforces:
--   - writable_sink.origin(req), required idempotency_key, sink_op="upsert"
--   - Ambient component_id precedence & mismatch rejection
--   - ACCESS.WRITE & read_write access_mode BEFORE item-level validation
--   - allowed_file_keys -> item-scoped invalid_request (retriable=false)
--   - dest_ref { file_key, comment_id } parity -> noop without reposting duplicates
--   - Missing comment_id after 2xx POST -> provider_unavailable (retriable=true,
--     scope="provider") so at_most_once routes cleanly to UNCERTAIN with zero retry
--   - Typed RPC pass-through for capacity-scoped errors.RATE_LIMITED.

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

local function normalize_version(created_at: any, comment_id: string): string
    if type(created_at) == "string" and trim(created_at) ~= "" then
        local s = trim(created_at)
        local parsed, err = time.parse(time.RFC3339NANO, s)
        if err or not parsed then
            parsed, err = time.parse(time.RFC3339, s)
        end
        if not err and parsed then
            return parsed:utc():format(FIXED_RFC3339NANO_UTC) .. "|" .. comment_id
        end
        return s .. "|" .. comment_id
    end
    return comment_id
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
    local msg = action .. ": " .. tostring(rt.error or "Figma request failed")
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

    if req.identity_key ~= nil then
        if type(req.identity_key) ~= "string" or trim(req.identity_key) == "" then
            return failure("invalid_request", "identity_key must be a non-empty string when provided", false, "item"), nil
        end
    end

    if type(req.input) ~= "table" then
        return failure("invalid_request", "write input must be a comment record object", false, "item"), nil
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
        return failure("invalid_config", "config.connection_id is required for Figma comment sink", false, "flow"), nil
    end

    -- Validate connection credentials and read_write mode BEFORE item validation.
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
            -- Return structured non-retriable DataError on pre-send read_only / ACCESS.WRITE
            -- denial so at_most_once never strands items in UNCERTAIN before any HTTP request.
            return failure("permission_denied", tostring(conn_err), false, "connection"), nil
        end
        if conn_err and (errors.is(conn_err, errors.UNAVAILABLE) or errors.is(conn_err, errors.TIMEOUT)) then
            return failure("provider_unavailable", tostring(conn_err), true, "provider"), nil
        end
        return nil, conn_err
    end

    local src_rec: { [string]: any } = type(input.record) == "table" and (input.record :: { [string]: any }) or input
    local raw_fk = src_rec.file_key
    if raw_fk == nil or (type(raw_fk) == "string" and trim(raw_fk) == "") then
        raw_fk = config.file_key
    end
    local file_key, fk_err = url_guard.validate_file_key(raw_fk, "file_key")
    if not file_key then
        return failure("invalid_request", tostring(fk_err or "file_key is required"), false, "item"), nil
    end

    -- Enforce connection allowed_file_keys as item-scoped invalid_request.
    local allow_set = type(conn) == "table" and (conn :: { [string]: any }).allowed_file_keys_set or nil
    if type(allow_set) == "table" and (allow_set :: { [string]: boolean })[file_key :: string] ~= true then
        return failure(
            "invalid_request",
            "Figma file_key '" .. (file_key :: string) .. "' is not permitted by connection allowed_file_keys",
            false,
            "item"
        ), nil
    end

    -- Enforce dest_ref { file_key, comment_id } parity: Figma comments are immutable
    -- once posted, so an existing matching dest_ref returns noop instead of reposting.
    local dest_ref = resolve_dest_ref(req)
    if dest_ref ~= nil then
        local ref_fk, ref_fk_err = url_guard.validate_file_key(dest_ref.file_key, "dest_ref.file_key")
        if not ref_fk then
            return failure("invalid_request", tostring(ref_fk_err), false, "item"), nil
        end
        if ref_fk ~= file_key then
            return failure("invalid_request", "dest_ref.file_key does not match target file_key", false, "item"), nil
        end
        local ref_cid, ref_cid_err = url_guard.validate_comment_id(dest_ref.comment_id, "dest_ref.comment_id")
        if not ref_cid then
            return failure("invalid_request", tostring(ref_cid_err), false, "item"), nil
        end
        local out: { [string]: any } = {
            success = true,
            result = "noop",
            dest_ref = {
                file_key = ref_fk :: string,
                comment_id = ref_cid :: string,
            },
        }
        if type(req.dest_version) == "string" and trim(req.dest_version) ~= "" then
            out.dest_version = trim(req.dest_version)
        end
        return out, nil
    end

    local msg_raw = src_rec.message
    if type(msg_raw) ~= "string" or trim(msg_raw) == "" then
        return failure("invalid_request", "comment message is required", false, "item"), nil
    end

    local post_args: { [string]: any } = {
        file_key = file_key :: string,
        message = msg_raw,
        comment_id = src_rec.comment_id,
        client_meta = src_rec.client_meta,
        confirm = true,
    }

    local write_res, write_err = svc.post_comment(connection_id, post_args, resolve_deadline(req))
    if write_err then
        if errors.is(write_err, errors.PERMISSION_DENIED) then
            local det = write_err:details()
            if type(det) == "table" then
                local code = (det :: { [string]: any }).code
                if code == "needs_reauth" then
                    return failure("auth_expired", tostring(write_err), false, "connection"), nil
                end
                if code == "file_key_not_allowed" then
                    return failure("invalid_request", tostring(write_err), false, "item"), nil
                end
            end
            return failure("permission_denied", tostring(write_err), false, "connection"), nil
        end
        if errors.is(write_err, errors.RATE_LIMITED) then return nil, write_err end
        if errors.is(write_err, errors.NOT_FOUND) then return failure("not_found", tostring(write_err), false, "connection"), nil end
        if errors.is(write_err, errors.INVALID) then return failure("invalid_request", tostring(write_err), false, "item"), nil end
        return failure("provider_unavailable", tostring(write_err), true, "provider"), nil
    end

    if type(write_res) ~= "table" or (write_res :: { [string]: any }).success ~= true then
        return from_api_failure(write_res, "post Figma comment"), nil
    end

    local wrt = write_res :: { [string]: any }
    local comment = type(wrt.comment) == "table" and (wrt.comment :: { [string]: any }) or nil
    local final_id = comment and trim(comment.id) or ""
    -- Missing comment_id after 2xx POST: return contract-valid provider_unavailable
    -- with retriable=true so at_most_once routes to UNCERTAIN with zero retry.
    if final_id == "" then
        return failure(
            "provider_unavailable",
            "Figma comment POST succeeded (2xx) but response omitted comment id; delivery outcome uncertain",
            true,
            "provider"
        ), nil
    end

    return {
        success = true,
        result = "created",
        dest_ref = {
            file_key = file_key :: string,
            comment_id = final_id,
        },
        dest_version = normalize_version(comment and comment.created_at or nil, final_id),
    }, nil
end

return M

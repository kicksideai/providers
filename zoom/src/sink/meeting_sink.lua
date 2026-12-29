-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- At-most-once Zoom Meeting writable sink (kickside.data:writable).
-- Enforces writable_sink.origin(req), required idempotency_key, sink_op="upsert",
-- ambient component_id precedence & mismatch checks, ACCESS.WRITE, read_write
-- access_mode, allowed_host_domains compliance, dest_ref { meeting_id, user_id }
-- parity noop or PATCH /v2/meetings/{id} update, contract-valid
-- provider_unavailable (retriable=true) on missing meeting_id after 2xx POST so
-- at_most_once routes to UNCERTAIN with zero retry, item-scoped invalid_request
-- for deterministic 4xx / domain allowlist mismatches, and typed RPC pass-through
-- for capacity-scoped errors.RATE_LIMITED.

local ctx = require("ctx")
local time = require("time")
local crypto = require("crypto")
local service = require("service")
local url_guard = require("url_guard")
local writable = require("writable")

local M = {}

local FIXED_RFC3339NANO_UTC = "2006-01-02T15:04:05.000000000Z"
local VERSION_NS = "kickside.zoom.sink.version"

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function normalize_ts(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return nil end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed:utc():format(FIXED_RFC3339NANO_UTC)
    end
    return nil
end

local function compute_dest_version(meeting_id: string, fields: { [string]: any }, ts_hint: any?): string
    local fp = string.lower(tostring(crypto.hmac.sha256(VERSION_NS, table.concat({
        meeting_id,
        tostring(fields.topic or ""),
        tostring(fields.type or ""),
        tostring(fields.start_time or ""),
        tostring(fields.duration or ""),
        tostring(fields.timezone or ""),
        tostring(fields.agenda or ""),
    }, "\0")) or "")):sub(1, 16)
    local norm = normalize_ts(ts_hint) or normalize_ts(fields.start_time)
    if norm then return norm .. "|" .. fp end
    return "fp:" .. fp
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
    local msg = action .. ": " .. tostring(rt.error or "Zoom request failed")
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
    if status == 409 then return failure("conflict", msg, true, "item", nil, pcode) end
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

local function timestamps_equal(a: any, b: any): boolean
    if a == nil and b == nil then return true end
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    local na = normalize_ts(a)
    local nb = normalize_ts(b)
    if na and nb then return na == nb end
    return trim(a) == trim(b)
end

local function meeting_matches_desired(existing: { [string]: any }, desired: { [string]: any }): boolean
    if desired.topic ~= nil and tostring(existing.topic or "") ~= tostring(desired.topic) then
        return false
    end
    if desired.type ~= nil and tonumber(existing.type) ~= tonumber(desired.type) then
        return false
    end
    if desired.start_time ~= nil and not timestamps_equal(existing.start_time, desired.start_time) then
        return false
    end
    if desired.duration ~= nil and tonumber(existing.duration) ~= tonumber(desired.duration) then
        return false
    end
    if desired.timezone ~= nil and tostring(existing.timezone or "") ~= tostring(desired.timezone) then
        return false
    end
    if desired.agenda ~= nil and tostring(existing.agenda or "") ~= tostring(desired.agenda) then
        return false
    end
    if desired.settings ~= nil then
        -- Any explicit settings object is applied via PATCH to guarantee parity.
        return false
    end
    return true
end

function M.write(value: unknown, deps: any?): (any?, error?)
    local req: { [string]: any } = type(value) == "table" and (value :: { [string]: any }) or {}
    local d: { [string]: any } = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service

    local _origin, orig_fail = writable.origin(req)
    if orig_fail then return orig_fail, nil end

    if trim(req.idempotency_key) == "" then
        return failure("invalid_request", "idempotency_key is required", false, "item"), nil
    end

    if req.identity_key ~= nil then
        if type(req.identity_key) ~= "string" or trim(req.identity_key) == "" then
            return failure("invalid_request", "identity_key must be a non-empty string when provided", false, "item"), nil
        end
    end

    if type(req.input) ~= "table" then
        return failure("invalid_request", "write input must be a meeting record object", false, "item"), nil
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
        return failure("invalid_config", "config.connection_id is required for Zoom meeting sink", false, "flow"), nil
    end

    -- Validate connection credentials & read_write mode BEFORE item validation
    -- so broken connection config fails with invalid_config (scope="connection").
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
            if type(det) == "table" and (det :: { [string]: any }).code == "read_only" then
                return failure("permission_denied", tostring(conn_err), false, "connection"), nil
            end
            return nil, conn_err
        end
        if conn_err and errors.is(conn_err, errors.RATE_LIMITED) then
            return nil, conn_err
        end
        return failure("provider_unavailable", tostring(conn_err or "Zoom connection validation failed"), true, "provider"), nil
    end

    local src_rec: { [string]: any } = type(input.record) == "table" and (input.record :: { [string]: any }) or input
    local topic = trim(src_rec.topic)
    if topic == "" then
        return failure("invalid_request", "meeting topic is required for upsert", false, "item"), nil
    end

    local raw_uid = src_rec.user_id ~= nil and src_rec.user_id
        or (config.user_id ~= nil and config.user_id or (conn :: { [string]: any }).default_user_id)
    local target_user_id, uid_err = url_guard.validate_user_id(raw_uid, "user_id")
    if not target_user_id then
        return failure("invalid_request", tostring(uid_err or "invalid user_id"), false, "item"), nil
    end

    local dl = resolve_deadline(req)
    local dest_ref = resolve_dest_ref(req)
    local ref_meeting_id: string? = nil

    if dest_ref ~= nil then
        local valid_mid, mid_err = url_guard.validate_numeric_meeting_id(dest_ref.meeting_id, "dest_ref.meeting_id")
        if not valid_mid then
            return failure("invalid_request", tostring(mid_err or "dest_ref.meeting_id must be a numeric Zoom meeting ID"), false, "item"), nil
        end
        local ref_uid, ruid_err = url_guard.validate_user_id(dest_ref.user_id, "dest_ref.user_id")
        if not ref_uid then
            return failure("invalid_request", tostring(ruid_err or "dest_ref.user_id is required"), false, "item"), nil
        end
        if ref_uid ~= target_user_id then
            return failure("invalid_request", "dest_ref.user_id does not match the target Zoom host user_id", false, "item"), nil
        end
        ref_meeting_id = valid_mid
    end

    local function map_service_error(err: error): (any?, error?)
        if errors.is(err, errors.PERMISSION_DENIED) then
            local det = err:details()
            if type(det) == "table" and (det :: { [string]: any }).code == "needs_reauth" then
                return failure("auth_expired", tostring(err), false, "connection"), nil
            end
            if type(det) == "table" and (det :: { [string]: any }).code == "host_domain_not_allowed" then
                return failure("invalid_request", tostring(err), false, "item"), nil
            end
            if type(det) == "table" and (det :: { [string]: any }).code == "read_only" then
                return failure("permission_denied", tostring(err), false, "connection"), nil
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

    local desired: { [string]: any } = {
        user_id = target_user_id,
        topic = topic,
        type = src_rec.type,
        start_time = src_rec.start_time,
        duration = src_rec.duration,
        timezone = src_rec.timezone,
        agenda = src_rec.agenda,
        settings = src_rec.settings,
        confirm = true,
    }

    -- Path A: Existing dest_ref -> verify parity (noop) or PATCH /v2/meetings/{id}.
    if ref_meeting_id ~= nil then
        local g_res, g_err = svc.get_meeting(connection_id, { meeting_id = ref_meeting_id }, dl)
        if g_err then return map_service_error(g_err) end
        if type(g_res) ~= "table" or (g_res :: { [string]: any }).success ~= true then
            return from_api_failure(g_res, "lookup Zoom meeting by dest_ref.meeting_id"), nil
        end
        local existing = (g_res :: { [string]: any }).meeting
        if type(existing) ~= "table" then
            return failure("provider_unavailable", "Zoom get_meeting returned missing meeting object", true, "provider"), nil
        end
        local ex = existing :: { [string]: any }
        if meeting_matches_desired(ex, desired) then
            return {
                success = true,
                result = "noop",
                dest_ref = {
                    meeting_id = ref_meeting_id,
                    user_id = target_user_id,
                },
                dest_version = compute_dest_version(ref_meeting_id, ex, ex.created_at),
            }, nil
        end

        local u_args: { [string]: any } = {
            meeting_id = ref_meeting_id,
            topic = desired.topic,
            type = desired.type,
            start_time = desired.start_time,
            duration = desired.duration,
            timezone = desired.timezone,
            agenda = desired.agenda,
            settings = desired.settings,
            confirm = true,
        }
        local u_res, u_err = svc.update_meeting(connection_id, u_args, dl)
        if u_err then return map_service_error(u_err) end
        if type(u_res) ~= "table" or (u_res :: { [string]: any }).success ~= true then
            return from_api_failure(u_res, "update Zoom meeting"), nil
        end
        -- Merge patched fields onto existing meeting state so dest_version matches
        -- a subsequent noop call identically even when optional fields were omitted.
        local merged: { [string]: any } = {
            topic = desired.topic ~= nil and desired.topic or ex.topic,
            type = desired.type ~= nil and desired.type or ex.type,
            start_time = desired.start_time ~= nil and desired.start_time or ex.start_time,
            duration = desired.duration ~= nil and desired.duration or ex.duration,
            timezone = desired.timezone ~= nil and desired.timezone or ex.timezone,
            agenda = desired.agenda ~= nil and desired.agenda or ex.agenda,
        }
        return {
            success = true,
            result = "updated",
            dest_ref = {
                meeting_id = ref_meeting_id,
                user_id = target_user_id,
            },
            dest_version = compute_dest_version(ref_meeting_id, merged, ex.created_at),
        }, nil
    end

    -- Path B: New meeting creation via POST /v2/users/{user_id}/meetings.
    local c_res, c_err = svc.create_meeting(connection_id, desired, dl)
    if c_err then return map_service_error(c_err) end
    if type(c_res) ~= "table" or (c_res :: { [string]: any }).success ~= true then
        return from_api_failure(c_res, "create Zoom meeting"), nil
    end

    local crt = c_res :: { [string]: any }
    local created = type(crt.meeting) == "table" and (crt.meeting :: { [string]: any }) or nil
    local final_id = created and trim(tostring(created.id or "")) or ""
    if final_id == "" then
        -- Contract-valid provider_unavailable (retriable=true) on missing meeting_id
        -- after 2xx POST so delivery: at_most_once routes to UNCERTAIN with zero retry.
        return failure(
            "provider_unavailable",
            "Zoom create_meeting 2xx response missing meeting_id; side-effect outcome uncertain",
            true,
            "provider"
        ), nil
    end

    return {
        success = true,
        result = "created",
        dest_ref = {
            meeting_id = final_id,
            user_id = target_user_id,
        },
        dest_version = compute_dest_version(final_id, created :: { [string]: any }, created and created.created_at or nil),
    }, nil
end

return M

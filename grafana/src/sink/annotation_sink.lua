-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Grafana annotation kickside.data:writable sink:
-- - Validates origin via writable_sink.origin(req) and required identity/idempotency keys.
-- - Enforces strict dest_ref noop parity (annotation_id, base_origin, dashboard_uid)
--   so resyncs NEVER post duplicate annotations.
-- - Maps pre-send read_only / allowlist / PERMISSION_DENIED to structured DataError
--   (code="permission_denied", retriable=false, scope="connection").
-- - Maps post-2xx ambiguous/malformed mutation responses to structured DataError
--   (code="provider_unavailable", retriable=true, scope="provider") so
--   kickside/platform/automation/src/round/write.lua at_most_once transitions the
--   item to UNCERTAIN with zero automatic retry.

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")
local data_error = require("data_error")
local writable = require("writable")

local M = {}

local MAX_TEXT_CHARS = 4096
local MAX_TAGS = 20
local FIXED_RFC3339NANO = "2006-01-02T15:04:05.000000000Z"

local ALLOWED_DEST_REF_KEYS: { [string]: boolean } = {
    annotation_id = true,
    base_origin = true,
    dashboard_uid = true,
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

local function parse_tags_list(raw: any, label: string): ({ string }?, string?)
    if raw == nil then return nil, nil end
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    if type(raw) == "string" then
        local cleaned = trim(raw)
        if cleaned == "" then return nil, nil end
        for part in (cleaned .. ","):gmatch("([^,]*),") do
            local tag = trim(part)
            if tag == "" then
                return nil, label .. " must not contain empty tags"
            end
            if #tag > 128 then
                return nil, label .. " entry exceeds 128 characters"
            end
            if not seen[tag] then
                seen[tag] = true
                out[#out + 1] = tag
                if #out > MAX_TAGS then
                    return nil, label .. " may contain at most " .. tostring(MAX_TAGS) .. " tags"
                end
            end
        end
        return out, nil
    end
    if type(raw) == "table" then
        for _, item in ipairs(raw :: { any }) do
            local t, t_err = url_guard.req_string(item, label .. " entry", 128)
            if not t then return nil, tostring(t_err) end
            if not seen[t :: string] then
                seen[t :: string] = true
                out[#out + 1] = t :: string
                if #out > MAX_TAGS then
                    return nil, label .. " may contain at most " .. tostring(MAX_TAGS) .. " tags"
                end
            end
        end
        return #out > 0 and out or nil, nil
    end
    return nil, label .. " must be a string or array of strings"
end

local function merge_tags(a: { string }?, b: { string }?): ({ string }?, string?)
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    for _, list in ipairs({ a or {}, b or {} }) do
        for _, t in ipairs(list) do
            if not seen[t] then
                seen[t] = true
                out[#out + 1] = t
                if #out > MAX_TAGS then
                    return nil, "Combined annotation tags exceed maximum of " .. tostring(MAX_TAGS)
                end
            end
        end
    end
    return #out > 0 and out or nil, nil
end

local function validate_dest_ref_parity(
    raw_ref: any,
    expected_origin: string,
    expected_dashboard_uid: string?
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

    local ann_id, id_err = url_guard.validate_id(rt.annotation_id, "dest_ref.annotation_id")
    if not ann_id then
        return nil, data_error.invalid_request(tostring(id_err))
    end

    if type(rt.base_origin) ~= "string" or trim(rt.base_origin) == "" then
        return nil, data_error.invalid_request("dest_ref.base_origin is required")
    end
    local ref_origin = url_guard.origin_of(rt.base_origin)
    if not ref_origin or ref_origin ~= expected_origin then
        return nil, data_error.invalid_request(
            "dest_ref.base_origin (" .. tostring(rt.base_origin) .. ") does not match connection base_origin (" .. expected_origin .. ")"
        )
    end

    local ref_dash: string? = nil
    if rt.dashboard_uid ~= nil then
        local du, du_err = url_guard.validate_uid(rt.dashboard_uid, "dest_ref.dashboard_uid")
        if not du then
            return nil, data_error.invalid_request(tostring(du_err))
        end
        ref_dash = du
    end
    if expected_dashboard_uid ~= ref_dash then
        return nil, data_error.invalid_request(
            "dest_ref.dashboard_uid (" .. tostring(ref_dash) .. ") does not match target dashboard_uid (" .. tostring(expected_dashboard_uid) .. ")"
        )
    end

    local out: { [string]: string } = {
        annotation_id = ann_id :: string,
        base_origin = ref_origin :: string,
    }
    if ref_dash then
        out.dashboard_uid = ref_dash
    end
    return out, nil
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

    local cfg_dash, cd_err = url_guard.opt_uid(config.dashboard_uid, "config.dashboard_uid")
    if cd_err then return data_error.invalid_config(tostring(cd_err)), nil end
    local in_dash, id_err = url_guard.opt_uid(input.dashboard_uid, "input.dashboard_uid")
    if id_err then return data_error.invalid_request(tostring(id_err)), nil end
    if cfg_dash and in_dash and cfg_dash ~= in_dash then
        return data_error.invalid_request("input.dashboard_uid does not match pinned config.dashboard_uid"), nil
    end
    local dashboard_uid = cfg_dash or in_dash

    local cfg_tags, ct_err = parse_tags_list(config.default_tags, "config.default_tags")
    if ct_err then return data_error.invalid_config(ct_err), nil end
    local in_tags, it_err = parse_tags_list(input.tags, "input.tags")
    if it_err then return data_error.invalid_request(it_err), nil end
    local merged_tags, mt_err = merge_tags(cfg_tags, in_tags)
    if mt_err then return data_error.invalid_request(mt_err), nil end

    local text, txt_err = url_guard.req_string(input.text, "input.text", MAX_TEXT_CHARS)
    if not text then
        return data_error.invalid_request(tostring(txt_err)), nil
    end

    -- Load admin-protected connection config (enforces actor, ACCESS.WRITE,
    -- read_only kill-switch, and resolves authoritative base_origin for dest_ref parity).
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

    local resolved_origin = tostring((conn :: { [string]: any }).base_origin or "")

    -- Idempotent resync protection: if dest_ref is present, strictly validate its
    -- schema + base_origin/dashboard_uid parity and return noop with ZERO HTTP calls.
    local has_ref, raw_ref = extract_dest_ref(r)
    if has_ref then
        local valid_ref, ref_err = validate_dest_ref_parity(raw_ref, resolved_origin, dashboard_uid)
        if ref_err then return ref_err, nil end
        return {
            success = true,
            result = "noop",
            dest_ref = valid_ref,
        }, nil
    end

    local deadline = resolve_deadline(r)
    local res, w_err = svc.write_annotation_for_sink(conn, {
        text = text,
        dashboard_uid = dashboard_uid,
        panel_id = input.panel_id,
        time_ms = input.time_ms,
        time_end_ms = input.time_end_ms,
        tags = merged_tags,
    }, deadline)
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
        return data_error.from_result(res, "post Grafana annotation", "item"), nil
    end

    local ann_id = trim(res.id)
    if ann_id == "" then
        -- Per round/write.lua at_most_once semantics, a retriable provider_unavailable
        -- DataError after an upstream write transitions the item to UNCERTAIN
        -- (zero automatic retry).
        return data_error.failure(
            "provider_unavailable",
            "post Grafana annotation: response carried no annotation id",
            true,
            "provider"
        ), nil
    end

    local dest_ref: { [string]: string } = {
        annotation_id = ann_id,
        base_origin = resolved_origin,
    }
    if dashboard_uid then
        dest_ref.dashboard_uid = dashboard_uid
    end

    local ts_ms = tonumber(res.time_ms)
    local dest_version = ts_ms
        and time.unix(math.floor(ts_ms / 1000), (math.floor(ts_ms) % 1000) * 1000000):utc():format(FIXED_RFC3339NANO)
        or time.now():utc():format(FIXED_RFC3339NANO)

    return {
        success = true,
        result = "created",
        dest_ref = dest_ref,
        dest_version = dest_version,
    }, nil
end

return M

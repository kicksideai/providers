-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- kickside.data:writable sink for Asana Tasks (asana_task, delivery=at_most_once,
-- operations={ upsert: {} }).
--
-- Strictly conforms to kickside/platform/automation/src/round/write.lua at_most_once
-- semantics:
--   * Enforces writable_sink.origin(req), identity_key, and idempotency_key
--   * Strict dest_ref schema + workspace_gid parity (rejects forged/cross-workspace
--     dest_ref as invalid_request scope="item" with zero outbound HTTP calls)
--   * Maps pre-send read_only / allowlist / PERMISSION_DENIED to structured DataError
--     (code="permission_denied", retriable=false, scope="connection")
--   * Maps post-2xx ambiguous/malformed mutation responses to provider_unavailable
--     (retriable=true, scope="provider") so at_most_once transitions to UNCERTAIN
--     with zero automatic retry
--   * Passes capacity-scoped errors.RATE_LIMITED through as typed RPC errors

local ctx = require("ctx")
local writable = require("writable")
local service = require("service")
local url_guard = require("url_guard")
local timestamp = require("timestamp")

local M = {}

local ALLOWED_DEST_REF_KEYS: { [string]: boolean } = {
    entity = true,
    workspace_gid = true,
    gid = true,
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

local function map_service_error(err: error): (any?, error?)
    if errors.is(err, errors.RATE_LIMITED) then
        local details = error_details(err)
        if details and details.scope == "capacity" then
            return nil, err
        end
        local delay = details and tonumber(details.retry_after_ms) or 1000
        return fail("rate_limited", tostring(err), true, "provider", delay), nil
    end
    if errors.is(err, errors.PERMISSION_DENIED) then
        local details = error_details(err)
        if details and details.code == "needs_reauth" then
            return fail("auth_expired", tostring(err), false, "connection"), nil
        end
        return fail("permission_denied", tostring(err), false, "connection"), nil
    end
    if errors.is(err, errors.NOT_FOUND) then
        return fail("not_found", tostring(err), false, "connection"), nil
    end
    if errors.is(err, errors.INVALID) then
        return fail("invalid_request", tostring(err), false, "item"), nil
    end
    if errors.is(err, errors.UNAVAILABLE) or errors.is(err, errors.TIMEOUT) then
        return fail("provider_unavailable", tostring(err), true, "provider"), nil
    end
    return fail("provider_unavailable", tostring(err), true, "provider"), nil
end

local function map_result_failure(result: any, action: string): { [string]: any }
    local r = type(result) == "table" and (result :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    -- Post-2xx ambiguous/malformed mutation responses MUST map to retriable
    -- provider_unavailable (scope="provider") so round/write.lua at_most_once
    -- transitions the ledger item to UNCERTAIN with zero automatic retry.
    if r.post_2xx_ambiguous == true or r.error_kind == "invalid_response" or r.error_code == "invalid_response" then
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

local function validate_dest_ref(raw_ref: any, expected_workspace_gid: string): (string?, { [string]: any }?)
    if type(raw_ref) ~= "table" then
        return nil, fail("invalid_request", "dest_ref must be an object with entity, workspace_gid, and gid", false, "item")
    end
    local ref = raw_ref :: { [any]: any }
    for k, _ in pairs(ref) do
        if type(k) ~= "string" or not ALLOWED_DEST_REF_KEYS[k] then
            return nil, fail("invalid_request", "dest_ref contains undeclared field: " .. tostring(k), false, "item")
        end
    end
    if ref.entity ~= "task" then
        return nil, fail("invalid_request", "dest_ref.entity must be 'task'", false, "item")
    end
    local ref_ws, ws_err = url_guard.validate_gid(ref.workspace_gid, "dest_ref.workspace_gid")
    if ws_err or not ref_ws then
        return nil, fail("invalid_request", "dest_ref.workspace_gid must be a numeric Asana GID", false, "item")
    end
    if ref_ws ~= expected_workspace_gid then
        return nil, fail(
            "invalid_request",
            "dest_ref.workspace_gid (" .. ref_ws .. ") does not match target workspace_gid (" .. expected_workspace_gid .. ")",
            false,
            "item"
        )
    end
    local ref_gid, gid_err = url_guard.validate_gid(ref.gid, "dest_ref.gid")
    if gid_err or not ref_gid then
        return nil, fail("invalid_request", "dest_ref.gid must be a numeric Asana task GID", false, "item")
    end
    return ref_gid, nil
end

function M.write(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service

    -- Enforce writing origin per kickside.data:writable contract.
    local _, origin_err = writable.origin(r)
    if origin_err then return origin_err, nil end

    if trim(r.identity_key) == "" or trim(r.idempotency_key) == "" then
        return fail("invalid_request", "identity_key and idempotency_key are required", false, "item"), nil
    end

    local sink_op = trim(r.sink_op)
    if sink_op == "" then sink_op = "upsert" end
    if sink_op ~= "upsert" then
        return fail("invalid_request", "unsupported sink_op: expected 'upsert'", false, "item"), nil
    end

    if type(r.input) ~= "table" then
        return fail("invalid_request", "write input must be a task record object", false, "item"), nil
    end
    local input = r.input :: { [string]: any }
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = trim(d.component_id)
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
    if component_id == "" then component_id = trim(r.component_id) end
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then
        return fail("invalid_config", "Asana connection_id is required", false, "flow"), nil
    end

    -- Resolve pinned config vs input workspace/project/section GIDs (input cannot override config pins).
    local cfg_ws, cws_err = url_guard.opt_gid(config.workspace_gid ~= "" and config.workspace_gid or nil, "config.workspace_gid")
    if cws_err then return fail("invalid_config", tostring(cws_err), false, "flow"), nil end
    local in_ws, iws_err = url_guard.opt_gid(input.workspace_gid, "input.workspace_gid")
    if iws_err then return fail("invalid_request", tostring(iws_err), false, "item"), nil end
    if cfg_ws and in_ws and cfg_ws ~= in_ws then
        return fail("invalid_request", "input.workspace_gid does not match pinned config.workspace_gid", false, "item"), nil
    end
    local target_ws_arg = cfg_ws or in_ws

    local cfg_proj, cpg_err = url_guard.opt_gid(config.project_gid ~= "" and config.project_gid or nil, "config.project_gid")
    if cpg_err then return fail("invalid_config", tostring(cpg_err), false, "flow"), nil end
    local in_proj, ipg_err = url_guard.opt_gid(input.project_gid, "input.project_gid")
    if ipg_err then return fail("invalid_request", tostring(ipg_err), false, "item"), nil end
    if cfg_proj and in_proj and cfg_proj ~= in_proj then
        return fail("invalid_request", "input.project_gid does not match pinned config.project_gid", false, "item"), nil
    end
    local target_proj = cfg_proj or in_proj

    local cfg_sec, csg_err = url_guard.opt_gid(config.section_gid ~= "" and config.section_gid or nil, "config.section_gid")
    if csg_err then return fail("invalid_config", tostring(csg_err), false, "flow"), nil end
    local in_sec, isg_err = url_guard.opt_gid(input.section_gid, "input.section_gid")
    if isg_err then return fail("invalid_request", tostring(isg_err), false, "item"), nil end
    if cfg_sec and in_sec and cfg_sec ~= in_sec then
        return fail("invalid_request", "input.section_gid does not match pinned config.section_gid", false, "item"), nil
    end
    local target_sec = cfg_sec or in_sec

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    -- Load connection with write=true (enforces actor, ACCESS.WRITE, read_write mode, settings).
    local conn, conn_err = svc.load_connection(component_id, true)
    if conn_err then
        return map_service_error(conn_err)
    end

    local resolved_ws, ws_fail, ws_err = svc.resolve_workspace_gid(conn, target_ws_arg, deadline)
    if ws_err then
        return map_service_error(ws_err)
    end
    if ws_fail or not resolved_ws then
        return map_result_failure(ws_fail, "resolve Asana workspace"), nil
    end

    local has_ref, raw_ref = extract_raw_dest_ref(r)
    local target_task_gid: string? = nil
    if has_ref then
        local valid_gid, ref_fail = validate_dest_ref(raw_ref, resolved_ws)
        if ref_fail then return ref_fail, nil end
        target_task_gid = valid_gid
    end

    local is_create = (target_task_gid == nil)
    local res: any
    local op_err: error?
    if is_create then
        res, op_err = svc.create_task(component_id, {
            workspace_gid = resolved_ws,
            project_gid = target_proj,
            section_gid = target_sec,
            name = input.name,
            notes = input.notes,
            assignee = input.assignee,
            due_on = input.due_on,
            start_on = input.start_on,
            completed = input.completed,
            confirm = true,
        }, deadline)
    else
        res, op_err = svc.update_task(component_id, {
            task_gid = target_task_gid,
            name = input.name,
            notes = input.notes,
            assignee = input.assignee,
            due_on = input.due_on,
            start_on = input.start_on,
            completed = input.completed,
            confirm = true,
        }, deadline)
    end

    if op_err then
        return map_service_error(op_err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return map_result_failure(res, is_create and "create Asana task" or "update Asana task"), nil
    end

    local task = type(res.task) == "table" and (res.task :: { [string]: any }) or nil
    local out_gid = task and trim(task.gid) or ""
    if not out_gid:match("^[0-9]+$") then
        -- Post-2xx response missing task gid -> retriable provider_unavailable
        -- so round/write.lua at_most_once marks UNCERTAIN with zero automatic retry.
        return fail(
            "provider_unavailable",
            (is_create and "create" or "update") .. " Asana task: 2xx response missing valid task gid",
            true,
            "provider"
        ), nil
    end

    local parsed_ts = task and timestamp.parse(task.modified_at or task.created_at) or nil
    local out: { [string]: any } = {
        success = true,
        result = is_create and "created" or "updated",
        dest_ref = {
            entity = "task",
            workspace_gid = resolved_ws,
            gid = out_gid,
        },
    }
    if parsed_ts then
        out.dest_version = parsed_ts.rfc3339nano
    end
    return out, nil
end

return M

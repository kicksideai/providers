-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection & workspace guardrail loader for kickside/grafana.
--
-- CRITICAL TRUST BOUNDARY:
-- Never reads base_url, service_account_token, webhook_secret, org_id,
-- access_mode, allowed_datasource_uids, allowed_folder_uids,
-- max_query_range_seconds, max_silence_duration_seconds, or timeout_seconds
-- from user-writable public_meta. Reads EXCLUSIVELY from encrypted
-- private_context and admin-writable kickside.settings:settings, failing
-- CLOSED on all non-transient errors (and retryable UNAVAILABLE on transient
-- settings or runtime-context errors).
-- Secret webhook_secret is NEVER copied onto regular GrafanaConnection objects;
-- it is loaded exclusively inside load_webhook_config for zero-egress
-- verify_webhook_request.

local security = require("security")
local component = require("component")
local contract = require("contract")
local url_guard = require("url_guard")

local M = {}

M.SETTINGS_CONTRACT = "kickside.settings:settings"
M.SETTINGS_NAMESPACE = "kickside.grafana.settings"

M._component = component
M._contract = contract
M._security = security

type WorkspaceSettings = {
    access_mode: string,
    allowed_datasource_uids: { string }?,
    allowed_folder_uids: { string }?,
    max_query_range_seconds: number,
    max_silence_duration_seconds: number,
    timeout_seconds: number,
}

type GrafanaConnection = {
    component_id: string,
    connection_id: string,
    base_url: string,
    base_origin: string,
    service_account_token: string,
    org_id: string?,
    access_mode: string,
    allowed_datasource_uids: { string }?,
    allowed_datasource_set: { [string]: boolean }?,
    allowed_folder_uids: { string }?,
    allowed_folder_set: { [string]: boolean }?,
    max_query_range_seconds: number,
    max_silence_duration_seconds: number,
    timeout_seconds: number,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function unavailable(msg: string): error
    return errors.new({
        kind = errors.UNAVAILABLE,
        retryable = true,
        message = msg,
    })
end

local function is_transient_error(err: any): boolean
    if not err then return false end
    return errors.is(err, errors.UNAVAILABLE)
        or errors.is(err, errors.TIMEOUT)
        or errors.is(err, errors.INTERNAL)
end

local function to_set(list: { string }?): { [string]: boolean }?
    if type(list) ~= "table" then return nil end
    local out: { [string]: boolean } = {}
    for _, v in ipairs(list :: { string }) do
        out[v] = true
    end
    return out
end

-- Tighten-only intersection of optional UID allowlists.
-- Returns (nil, nil) if neither side constrains; returns ({}, {}) (empty active
-- set -> deny all) if both sides constrain with zero overlap.
local function intersect_allowlists(ws_list: { string }?, conn_list: { string }?): ({ string }?, { [string]: boolean }?)
    if ws_list == nil and conn_list == nil then
        return nil, nil
    end
    if ws_list == nil then
        return conn_list, to_set(conn_list)
    end
    if conn_list == nil then
        return ws_list, to_set(ws_list)
    end
    local ws_set = to_set(ws_list) or {}
    local out: { string } = {}
    local out_set: { [string]: boolean } = {}
    for _, uid in ipairs(conn_list :: { string }) do
        if ws_set[uid] and not out_set[uid] then
            out_set[uid] = true
            out[#out + 1] = uid
        end
    end
    table.sort(out)
    return out, out_set
end

local function read_settings_namespace_raw(): ({ [string]: any }?, error?)
    local sec = M._security
    local actor = sec.actor()
    local scope = sec.scope()
    if not actor or not scope then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Grafana requires an authenticated caller" })
    end

    local def, get_err = M._contract.get(M.SETTINGS_CONTRACT)
    if get_err or not def then
        return nil, unavailable("Grafana workspace settings contract unavailable: " .. tostring(get_err or "not found"))
    end
    local inst, open_err = (def :: any):open()
    if open_err or not inst then
        return nil, unavailable("Grafana workspace settings service unavailable: " .. tostring(open_err or "open failed"))
    end
    local res, call_err = (inst :: any):get_namespace({ namespace = M.SETTINGS_NAMESPACE })
    if call_err then
        return nil, unavailable("Failed to read Grafana workspace settings: " .. tostring(call_err))
    end
    if type(res) ~= "table" or (res :: any).success ~= true or type((res :: any).values) ~= "table" then
        local reason = type(res) == "table" and tostring((res :: any).error or "invalid settings response") or "invalid settings response"
        return nil, unavailable("Failed to read Grafana workspace settings: " .. reason)
    end

    return (res :: any).values :: { [string]: any }, nil
end

-- Reads non-secret kickside.grafana.settings workspace guardrails through
-- kickside.settings:settings (never requests or returns secret webhook_secret).
-- Fails CLOSED with retryable errors.UNAVAILABLE on any contract/service error.
function M.read_workspace_settings(): (WorkspaceSettings?, error?)
    local vals, ns_err = read_settings_namespace_raw()
    if ns_err or not vals then
        return nil, ns_err or unavailable("Grafana workspace settings unavailable")
    end

    local access_mode, am_err = url_guard.validate_access_mode(vals.access_mode, "read_only")
    if am_err then return nil, am_err end

    local ds_uids, ds_err = url_guard.parse_uid_list(vals.allowed_datasource_uids, "workspace allowed_datasource_uids")
    if ds_err then return nil, ds_err end

    local folder_uids, fl_err = url_guard.parse_uid_list(vals.allowed_folder_uids, "workspace allowed_folder_uids")
    if fl_err then return nil, fl_err end

    local max_q_range, qr_err = url_guard.validate_max_query_range_seconds(
        vals.max_query_range_seconds,
        url_guard.DEFAULT_MAX_QUERY_RANGE_SECONDS
    )
    if qr_err then return nil, qr_err end

    local max_silence, sil_err = url_guard.validate_max_silence_duration_seconds(
        vals.max_silence_duration_seconds,
        url_guard.DEFAULT_MAX_SILENCE_DURATION_SECONDS
    )
    if sil_err then return nil, sil_err end

    local timeout_seconds, to_err = url_guard.validate_timeout_seconds(
        vals.timeout_seconds,
        url_guard.DEFAULT_TIMEOUT_SECONDS
    )
    if to_err then return nil, to_err end

    return {
        access_mode = access_mode :: string,
        allowed_datasource_uids = ds_uids,
        allowed_folder_uids = folder_uids,
        max_query_range_seconds = max_q_range :: number,
        max_silence_duration_seconds = max_silence :: number,
        timeout_seconds = timeout_seconds :: number,
    }, nil
end

-- Fail-closed wrapper around component.get_runtime_context:
-- * Transient errors (UNAVAILABLE / TIMEOUT / INTERNAL) -> retryable UNAVAILABLE.
-- * ALL other errors (NOT_FOUND / PERMISSION_DENIED / unknown) or non-table
--   responses -> NOT_FOUND (never falls through or leaks existence).
local function fetch_runtime_context(cid: string, required_mask: integer): ({ [string]: any }?, error?)
    local cmp = M._component
    local rctx, ctx_err = cmp.get_runtime_context(cid, required_mask)
    if ctx_err then
        if is_transient_error(ctx_err) then
            return nil, unavailable("Grafana connection context temporarily unavailable")
        end
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Grafana connection not found or inaccessible" })
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Grafana connection not found or inaccessible" })
    end
    return rctx :: { [string]: any }, nil
end

-- Loads a Grafana manual Service Account Token connection and merges encrypted
-- private_context with admin-configured workspace guardrails using tighten-only
-- precedence.
function M.load_connection(connection_id: any, write: boolean): (GrafanaConnection?, error?)
    local sec = M._security
    if not sec.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Grafana requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or trim(connection_id) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Grafana connection_id is required" })
    end
    local cid = trim(connection_id)

    -- Always read workspace guardrails first (fail closed if unavailable).
    local ws, ws_err = M.read_workspace_settings()
    if ws_err or not ws then
        return nil, ws_err or unavailable("Grafana workspace settings unavailable")
    end

    local cmp = M._component
    local required_mask = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local cfg, ctx_err = fetch_runtime_context(cid, required_mask)
    if ctx_err or not cfg then
        return nil, ctx_err
    end

    local base_url, bu_err = url_guard.validate_base_url(cfg.base_url)
    if bu_err or not base_url then
        return nil, bu_err or errors.new({ kind = errors.INVALID, message = "Grafana connection is missing a valid https:// base_url" })
    end
    local base_origin = url_guard.origin_of(base_url)
    if not base_origin then
        return nil, errors.new({ kind = errors.INVALID, message = "Grafana connection base_url origin is invalid" })
    end

    local token = type(cfg.service_account_token) == "string" and trim(cfg.service_account_token) or ""
    if token == "" or token:find("[%c%s]") then
        return nil, errors.new({ kind = errors.INVALID, message = "Grafana connection is missing a valid service_account_token" })
    end

    local org_id, org_err = url_guard.validate_org_id(cfg.org_id)
    if org_err then return nil, org_err end

    -- Tighten-only access_mode: workspace read_only is a global kill-switch;
    -- connection may tighten workspace read_write down to read_only.
    local access_mode: string
    if cfg.access_mode ~= nil and cfg.access_mode ~= "" then
        local pm, pm_err = url_guard.validate_access_mode(cfg.access_mode, nil)
        if pm_err then return nil, pm_err end
        if ws.access_mode == "read_only" then
            access_mode = "read_only"
        else
            access_mode = pm :: string
        end
    else
        access_mode = ws.access_mode
    end
    if write and access_mode ~= "read_write" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Grafana connection is configured in read_only mode",
        })
    end

    local conn_ds, cds_err = url_guard.parse_uid_list(cfg.allowed_datasource_uids, "connection allowed_datasource_uids")
    if cds_err then return nil, cds_err end
    local eff_ds, eff_ds_set = intersect_allowlists(ws.allowed_datasource_uids, conn_ds)

    local conn_folders, cfl_err = url_guard.parse_uid_list(cfg.allowed_folder_uids, "connection allowed_folder_uids")
    if cfl_err then return nil, cfl_err end
    local eff_folders, eff_folder_set = intersect_allowlists(ws.allowed_folder_uids, conn_folders)

    local conn_q_range, cqr_err = url_guard.validate_max_query_range_seconds(cfg.max_query_range_seconds, nil)
    if cqr_err then return nil, cqr_err end
    local eff_q_range = conn_q_range ~= nil
        and math.min(ws.max_query_range_seconds, conn_q_range :: number)
        or ws.max_query_range_seconds

    local conn_silence, csil_err = url_guard.validate_max_silence_duration_seconds(cfg.max_silence_duration_seconds, nil)
    if csil_err then return nil, csil_err end
    local eff_silence = conn_silence ~= nil
        and math.min(ws.max_silence_duration_seconds, conn_silence :: number)
        or ws.max_silence_duration_seconds

    local timeout_seconds: number
    if cfg.timeout_seconds ~= nil and cfg.timeout_seconds ~= "" then
        local pt, pt_err = url_guard.validate_timeout_seconds(cfg.timeout_seconds, nil)
        if pt_err then return nil, pt_err end
        timeout_seconds = pt :: number
    else
        timeout_seconds = ws.timeout_seconds
    end

    return {
        component_id = cid,
        connection_id = cid,
        base_url = base_url :: string,
        base_origin = base_origin :: string,
        service_account_token = token,
        org_id = org_id,
        access_mode = access_mode,
        allowed_datasource_uids = eff_ds,
        allowed_datasource_set = eff_ds_set,
        allowed_folder_uids = eff_folders,
        allowed_folder_set = eff_folder_set,
        max_query_range_seconds = eff_q_range,
        max_silence_duration_seconds = eff_silence,
        timeout_seconds = timeout_seconds,
    }, nil
end

-- Secret-isolated webhook configuration loader (never touches HTTP).
-- Reads webhook_secret from encrypted private_context, falling back to admin-only
-- kickside.grafana.settings:webhook_secret (verify_webhook_request attaches
-- settings_admin_read exclusively).
function M.load_webhook_config(connection_id: any): (string?, error?)
    local sec = M._security
    if not sec.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Grafana requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or trim(connection_id) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Grafana connection_id is required" })
    end
    local cid = trim(connection_id)

    -- Verify component access and read connection private_context BEFORE
    -- touching admin-only workspace settings.
    local cmp = M._component
    local cfg, ctx_err = fetch_runtime_context(cid, cmp.ACCESS.READ)
    if ctx_err or not cfg then
        return nil, ctx_err
    end

    local conn_secret = type(cfg.webhook_secret) == "string" and trim(cfg.webhook_secret) or ""
    if conn_secret ~= "" then
        return conn_secret, nil
    end

    local vals, ns_err = read_settings_namespace_raw()
    if ns_err or not vals then
        return nil, ns_err or unavailable("Grafana workspace settings unavailable")
    end
    local ws_secret = type(vals.webhook_secret) == "string" and trim(vals.webhook_secret) or ""
    if ws_secret == "" then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Grafana webhook_secret is not configured on this connection or workspace",
        })
    end
    return ws_secret, nil
end

return M

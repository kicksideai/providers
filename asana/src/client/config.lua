-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection & workspace settings loader for kickside/asana.
--
-- CRITICAL TRUST BOUNDARY:
-- Never reads access_mode, default_workspace_gid, allowed_workspace_gids,
-- allowed_project_gids, timeout_seconds, or webhook_secret from user-writable
-- public_meta. Reads EXCLUSIVELY from encrypted private_context and
-- admin-validated kickside.settings:settings, failing CLOSED on all
-- non-transient errors and returning retryable errors.UNAVAILABLE if
-- kickside.settings:settings or transient storage backends are unavailable.
-- Secret webhook_secret is NEVER loaded into regular connection objects — it
-- is read exclusively inside load_webhook_config for zero-egress verification.

local security = require("security")
local component = require("component")
local contract = require("contract")
local url_guard = require("url_guard")

local M = {}

M.SETTINGS_CONTRACT = "kickside.settings:settings"
M.SETTINGS_NAMESPACE = "kickside.asana.oauth"
M.OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
M.DEFAULT_TIMEOUT_SECONDS = 30

M._component = component
M._contract = contract
M._security = security

type WorkspaceSettings = {
    access_mode: string,
    default_workspace_gid: string?,
    allowed_workspace_gids: { [string]: boolean }?,
    allowed_project_gids: { [string]: boolean }?,
    timeout_seconds: number,
}

type AsanaConnection = {
    component_id: string,
    auth_mode: string,
    access_token: string?,
    oauth_conn: any?,
    default_workspace_gid: string?,
    allowed_workspace_gids: { [string]: boolean }?,
    allowed_project_gids: { [string]: boolean }?,
    access_mode: string,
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

local function parse_access_mode(raw: any, default_val: string?): (string?, error?)
    if raw == nil or raw == "" then
        return default_val or "read_only", nil
    end
    if raw ~= "read_only" and raw ~= "read_write" then
        return nil, errors.new({ kind = errors.INVALID, message = "Asana access_mode must be 'read_only' or 'read_write'" })
    end
    return raw :: string, nil
end

-- Tighten-only intersection of two optional GID allowlist sets.
-- When both sets are configured, only GIDs present in BOTH remain allowed
-- (an empty intersection returns {} so zero GIDs pass, failing closed).
local function merge_allowlists(
    ws_set: { [string]: boolean }?,
    conn_set: { [string]: boolean }?
): { [string]: boolean }?
    if ws_set == nil then return conn_set end
    if conn_set == nil then return ws_set end
    local out: { [string]: boolean } = {}
    for gid, _ in pairs(ws_set) do
        if conn_set[gid] then
            out[gid] = true
        end
    end
    return out
end

local function read_settings_namespace_raw(): ({ [string]: any }?, error?)
    local sec = M._security
    local actor = sec.actor()
    local scope = sec.scope()
    if not actor or not scope then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Asana requires an authenticated caller" })
    end

    local def, get_err = M._contract.get(M.SETTINGS_CONTRACT)
    if get_err or not def then
        return nil, unavailable("Asana workspace settings contract unavailable: " .. tostring(get_err or "not found"))
    end
    local opener = (def :: any):with_actor(actor):with_scope(scope)
    local inst, open_err = opener:open()
    if open_err or not inst then
        return nil, unavailable("Asana workspace settings service unavailable: " .. tostring(open_err or "open failed"))
    end
    local res, call_err = (inst :: any):get_namespace({ namespace = M.SETTINGS_NAMESPACE })
    if call_err then
        return nil, unavailable("Failed to read Asana workspace settings: " .. tostring(call_err))
    end
    if type(res) ~= "table" or (res :: any).success ~= true or type((res :: any).values) ~= "table" then
        local reason = type(res) == "table" and tostring((res :: any).error or "invalid settings response") or "invalid settings response"
        return nil, unavailable("Failed to read Asana workspace settings: " .. reason)
    end

    return (res :: any).values :: { [string]: any }, nil
end

-- Reads non-secret kickside.asana.oauth workspace guardrail settings through
-- kickside.settings:settings (never requests or returns secret webhook_secret).
-- Fails CLOSED with retryable errors.UNAVAILABLE on any contract/service error.
function M.read_workspace_settings(): (WorkspaceSettings?, error?)
    local vals, ns_err = read_settings_namespace_raw()
    if ns_err or not vals then
        return nil, ns_err or unavailable("Asana workspace settings unavailable")
    end

    local access_mode, am_err = parse_access_mode(vals.access_mode, "read_only")
    if am_err then return nil, am_err end

    local default_ws: string? = nil
    if vals.default_workspace_gid ~= nil and trim(vals.default_workspace_gid) ~= "" then
        local gid, g_err = url_guard.validate_gid(vals.default_workspace_gid, "workspace default_workspace_gid")
        if g_err then return nil, g_err end
        default_ws = gid
    end

    local allowed_ws, aw_err = url_guard.parse_gid_allowlist(vals.allowed_workspace_gids, "workspace allowed_workspace_gids")
    if aw_err then return nil, aw_err end

    local allowed_proj, ap_err = url_guard.parse_gid_allowlist(vals.allowed_project_gids, "workspace allowed_project_gids")
    if ap_err then return nil, ap_err end

    local timeout_seconds, to_err = url_guard.validate_timeout_seconds(vals.timeout_seconds, M.DEFAULT_TIMEOUT_SECONDS)
    if to_err then return nil, to_err end

    return {
        access_mode = access_mode :: string,
        default_workspace_gid = default_ws,
        allowed_workspace_gids = allowed_ws,
        allowed_project_gids = allowed_proj,
        timeout_seconds = timeout_seconds :: number,
    }, nil
end

-- Loads an Asana connection (manual PAT OR OAuth 2.0) and merges encrypted
-- private_context with admin-configured workspace guardrails.
function M.load_connection(connection_id: any, write: boolean): (AsanaConnection?, error?)
    local sec = M._security
    if not sec.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Asana requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or trim(connection_id) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Asana connection_id is required" })
    end
    local cid = trim(connection_id)

    -- Always read workspace guardrail settings first (fail closed if unavailable).
    local ws, ws_err = M.read_workspace_settings()
    if ws_err or not ws then
        return nil, ws_err or unavailable("Asana workspace settings unavailable")
    end

    local cmp = M._component
    local required_mask = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, ctx_err = cmp.get_runtime_context(cid, required_mask)
    if ctx_err then
        -- Fail closed on ALL non-transient errors (NOT_FOUND, PERMISSION_DENIED, etc.).
        if is_transient_error(ctx_err) then
            return nil, unavailable("Asana connection context temporarily unavailable: " .. tostring(ctx_err))
        end
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Asana connection not found or inaccessible" })
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Asana connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    -- Tighten-only access_mode: workspace read_only is a global kill-switch even
    -- if a connection specifies read_write; a connection may tighten read_write -> read_only.
    local access_mode: string
    if cfg.access_mode ~= nil and cfg.access_mode ~= "" then
        local pm, pm_err = parse_access_mode(cfg.access_mode, nil)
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
            message = "Asana connection is configured in read-only mode",
            details = { reason = "read_only" },
        })
    end

    local timeout_seconds: number
    if cfg.timeout_seconds ~= nil and cfg.timeout_seconds ~= "" then
        local pt, pt_err = url_guard.validate_timeout_seconds(cfg.timeout_seconds, nil)
        if pt_err then return nil, pt_err end
        timeout_seconds = pt :: number
    else
        timeout_seconds = ws.timeout_seconds
    end

    local default_ws: string? = nil
    if cfg.default_workspace_gid ~= nil and trim(cfg.default_workspace_gid) ~= "" then
        local gid, g_err = url_guard.validate_gid(cfg.default_workspace_gid, "connection default_workspace_gid")
        if g_err then return nil, g_err end
        default_ws = gid
    elseif ws.default_workspace_gid ~= nil then
        default_ws = ws.default_workspace_gid
    end

    local conn_ws_allow, cwa_err = url_guard.parse_gid_allowlist(cfg.allowed_workspace_gids, "connection allowed_workspace_gids")
    if cwa_err then return nil, cwa_err end
    local allowed_ws = merge_allowlists(ws.allowed_workspace_gids, conn_ws_allow)

    local conn_proj_allow, cpa_err = url_guard.parse_gid_allowlist(cfg.allowed_project_gids, "connection allowed_project_gids")
    if cpa_err then return nil, cpa_err end
    local allowed_proj = merge_allowlists(ws.allowed_project_gids, conn_proj_allow)

    -- Manual PAT connection: fail closed on corrupted/non-string/whitespace-only
    -- access_token instead of falling through into OAuth.
    if cfg.access_token ~= nil then
        if type(cfg.access_token) ~= "string" or trim(cfg.access_token) == "" then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "Asana connection has an invalid or empty access_token",
            })
        end
        return {
            component_id = cid,
            auth_mode = "pat",
            access_token = trim(cfg.access_token),
            oauth_conn = nil,
            default_workspace_gid = default_ws,
            allowed_workspace_gids = allowed_ws,
            allowed_project_gids = allowed_proj,
            access_mode = access_mode,
            timeout_seconds = timeout_seconds,
        }, nil
    end

    -- Canonical kickside/oauth connection path: open oauth_connection_contract and
    -- verify authoritative provider & connection_state via oauth_conn:get_info({})
    -- (backed by kickside_oauth_connections — NEVER trust user-writable public_meta!).
    if type(cmp.open) ~= "function" then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Asana connection is missing an access_token",
        })
    end
    local oauth_conn, open_err = cmp.open(cid, required_mask, M.OAUTH_CONTRACT)
    if open_err then
        if is_transient_error(open_err) then
            return nil, unavailable("Asana OAuth service temporarily unavailable: " .. tostring(open_err))
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Asana OAuth connection unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if not oauth_conn or type((oauth_conn :: any).get_info) ~= "function" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Asana OAuth connection unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end

    local info, info_err = (oauth_conn :: any):get_info({})
    if info_err then
        if is_transient_error(info_err) then
            return nil, unavailable("Asana OAuth connection info temporarily unavailable: " .. tostring(info_err))
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Asana OAuth connection unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
        local reason = type(info) == "table" and tostring((info :: { [string]: any }).error or "invalid response") or "invalid response"
        return nil, unavailable("Asana OAuth connection info unavailable: " .. reason)
    end
    local it = info :: { [string]: any }
    if it.provider ~= "asana" then
        return nil, errors.new({
            kind = errors.NOT_FOUND,
            message = "Asana connection not found or inaccessible",
        })
    end
    if it.connection_state == "needs_reauth" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Asana OAuth connection requires re-authorization",
            details = { code = "needs_reauth" },
        })
    end
    if it.connection_state == "disabled" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Asana OAuth connection is disabled",
            details = { code = "disabled" },
        })
    end
    if it.connection_state ~= "connected" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Asana OAuth connection is not in connected state: " .. tostring(it.connection_state or "unknown"),
            details = { code = "needs_reauth" },
        })
    end

    return {
        component_id = cid,
        auth_mode = "oauth",
        access_token = nil,
        oauth_conn = oauth_conn,
        default_workspace_gid = default_ws,
        allowed_workspace_gids = allowed_ws,
        allowed_project_gids = allowed_proj,
        access_mode = access_mode,
        timeout_seconds = timeout_seconds,
    }, nil
end

-- Secret-isolated webhook configuration loader (never touches OAuth or HTTP).
-- Reads webhook_secret exclusively from encrypted private_context or admin-only
-- kickside.settings:settings (verify_webhook_signature attaches settings_admin_read).
function M.load_webhook_config(connection_id: any): (string?, error?)
    local sec = M._security
    if not sec.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Asana requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or trim(connection_id) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Asana connection_id is required" })
    end
    local cid = trim(connection_id)

    local vals, ns_err = read_settings_namespace_raw()
    if ns_err or not vals then
        return nil, ns_err or unavailable("Asana workspace settings unavailable")
    end
    local ws_webhook_secret = type(vals.webhook_secret) == "string" and trim(vals.webhook_secret) or ""

    local cmp = M._component
    local rctx, ctx_err = cmp.get_runtime_context(cid, cmp.ACCESS.READ)
    if ctx_err then
        if is_transient_error(ctx_err) then
            return nil, unavailable("Asana connection context temporarily unavailable: " .. tostring(ctx_err))
        end
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Asana connection not found or inaccessible" })
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Asana connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local secret = (type(cfg.webhook_secret) == "string" and trim(cfg.webhook_secret) ~= "")
        and trim(cfg.webhook_secret)
        or ws_webhook_secret
    if secret == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Asana webhook_secret is not configured on this connection or workspace" })
    end
    return secret, nil
end

return M

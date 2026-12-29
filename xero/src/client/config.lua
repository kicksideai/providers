-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection & workspace settings loader for kickside/xero.
--
-- CRITICAL TRUST BOUNDARY:
-- Never reads access_mode, max_invoice_amount, timeout_seconds, tenant_id, or
-- webhook_key from user-writable public_meta. Reads EXCLUSIVELY from encrypted
-- private_context and admin-writable kickside.settings:settings, failing CLOSED
-- with retryable errors.UNAVAILABLE if kickside.settings:settings cannot be read.
-- Secret webhook_key is NEVER loaded into regular connection objects — it is
-- read exclusively inside load_webhook_config for secret-isolated verification.

local security = require("security")
local component = require("component")
local contract = require("contract")
local url_guard = require("url_guard")

local M = {}

M.SETTINGS_CONTRACT = "kickside.settings:settings"
M.SETTINGS_NAMESPACE = "kickside.xero.oauth"
M.OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
M.DEFAULT_TIMEOUT_SECONDS = 30

M._component = component
M._contract = contract
M._security = security

type WorkspaceSettings = {
    access_mode: string,
    max_invoice_amount: number?,
    timeout_seconds: number,
    default_tenant_id: string?,
}

type XeroConnection = {
    component_id: string,
    auth_mode: string,
    access_token: string?,
    oauth_conn: any?,
    tenant_id: string?,
    access_mode: string,
    max_invoice_amount: number?,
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
        return nil, errors.new({ kind = errors.INVALID, message = "Xero access_mode must be 'read_only' or 'read_write'" })
    end
    return raw :: string, nil
end

local function parse_opt_cap(raw: any, label: string): (number?, error?)
    if raw == nil or raw == "" then return nil, nil end
    return url_guard.validate_positive_amount(raw, label)
end

local function read_settings_namespace_raw(): ({ [string]: any }?, error?)
    local sec = M._security
    local actor = sec.actor()
    local scope = sec.scope()
    if not actor or not scope then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Xero requires an authenticated caller" })
    end

    local def, get_err = M._contract.get(M.SETTINGS_CONTRACT)
    if get_err or not def then
        return nil, unavailable("Xero workspace settings contract unavailable: " .. tostring(get_err or "not found"))
    end
    local opener = (def :: any):with_actor(actor):with_scope(scope)
    local inst, open_err = opener:open()
    if open_err or not inst then
        return nil, unavailable("Xero workspace settings service unavailable: " .. tostring(open_err or "open failed"))
    end
    local res, call_err = (inst :: any):get_namespace({ namespace = M.SETTINGS_NAMESPACE })
    if call_err then
        return nil, unavailable("Failed to read Xero workspace settings: " .. tostring(call_err))
    end
    if type(res) ~= "table" or (res :: any).success ~= true or type((res :: any).values) ~= "table" then
        local reason = type(res) == "table" and tostring((res :: any).error or "invalid settings response") or "invalid settings response"
        return nil, unavailable("Failed to read Xero workspace settings: " .. reason)
    end

    return (res :: any).values :: { [string]: any }, nil
end

-- Reads non-secret kickside.xero.oauth workspace guardrail settings through
-- kickside.settings:settings (never requests or returns secret webhook_key).
-- Fails CLOSED with retryable errors.UNAVAILABLE on any contract/service error.
function M.read_workspace_settings(): (WorkspaceSettings?, error?)
    local vals, ns_err = read_settings_namespace_raw()
    if ns_err or not vals then
        return nil, ns_err or unavailable("Xero workspace settings unavailable")
    end

    local access_mode, am_err = parse_access_mode(vals.access_mode, "read_only")
    if am_err then return nil, am_err end

    local max_amount, ma_err = parse_opt_cap(vals.max_invoice_amount, "workspace max_invoice_amount")
    if ma_err then return nil, ma_err end

    local timeout_seconds, to_err = url_guard.validate_timeout_seconds(vals.timeout_seconds, M.DEFAULT_TIMEOUT_SECONDS)
    if to_err then return nil, to_err end

    local default_tenant_id: string? = nil
    if vals.default_tenant_id ~= nil and vals.default_tenant_id ~= "" then
        local tid, tid_err = url_guard.validate_uuid(vals.default_tenant_id, "workspace default_tenant_id")
        if tid_err then return nil, tid_err end
        default_tenant_id = tid
    end

    return {
        access_mode = access_mode :: string,
        max_invoice_amount = max_amount,
        timeout_seconds = timeout_seconds :: number,
        default_tenant_id = default_tenant_id,
    }, nil
end

local function resolve_stricter_cap(a: number?, b: number?): number?
    if a == nil then return b end
    if b == nil then return a end
    return math.min(a, b)
end

-- Loads a Xero connection (manual access token OR OAuth 2.0) and merges
-- encrypted private_context with admin-configured workspace guardrails.
function M.load_connection(connection_id: any, write: boolean): (XeroConnection?, error?)
    local sec = M._security
    if not sec.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Xero requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or trim(connection_id) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Xero connection_id is required" })
    end
    local cid = trim(connection_id)

    -- Always read workspace guardrail settings first (fail closed if unavailable).
    local ws, ws_err = M.read_workspace_settings()
    if ws_err or not ws then
        return nil, ws_err or unavailable("Xero workspace settings unavailable")
    end

    local cmp = M._component
    local required_mask = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, ctx_err = cmp.get_runtime_context(cid, required_mask)
    if ctx_err then
        if errors.is(ctx_err, errors.NOT_FOUND) or errors.is(ctx_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Xero connection not found or inaccessible" })
        end
        return nil, ctx_err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Xero connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    -- Policy fields are read EXCLUSIVELY from private_context and workspace settings.
    -- Tighten-only semantics (matching max_invoice_amount): workspace read_only acts as a
    -- global kill-switch even if a connection specifies read_write; a connection may tighten
    -- workspace read_write down to read_only.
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
            message = "Xero connection is configured in read-only mode",
        })
    end

    local conn_cap, cc_err = parse_opt_cap(cfg.max_invoice_amount, "connection max_invoice_amount")
    if cc_err then return nil, cc_err end
    local effective_cap = resolve_stricter_cap(conn_cap, ws.max_invoice_amount)

    local timeout_seconds: number
    if cfg.timeout_seconds ~= nil and cfg.timeout_seconds ~= "" then
        local pt, pt_err = url_guard.validate_timeout_seconds(cfg.timeout_seconds, nil)
        if pt_err then return nil, pt_err end
        timeout_seconds = pt :: number
    else
        timeout_seconds = ws.timeout_seconds
    end

    local tenant_id: string? = nil
    if cfg.tenant_id ~= nil and cfg.tenant_id ~= "" then
        local tid, tid_err = url_guard.validate_uuid(cfg.tenant_id, "connection tenant_id")
        if tid_err then return nil, tid_err end
        tenant_id = tid
    elseif ws.default_tenant_id ~= nil then
        tenant_id = ws.default_tenant_id
    end

    -- Manual access-token connection: fail closed on corrupted/non-string/whitespace-only
    -- access_token instead of falling through into OAuth.
    if cfg.access_token ~= nil then
        if type(cfg.access_token) ~= "string" or trim(cfg.access_token) == "" then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "Xero connection has an invalid or empty access_token",
            })
        end
        return {
            component_id = cid,
            auth_mode = "access_token",
            access_token = trim(cfg.access_token),
            oauth_conn = nil,
            tenant_id = tenant_id,
            access_mode = access_mode,
            max_invoice_amount = effective_cap,
            timeout_seconds = timeout_seconds,
        }, nil
    end

    -- Canonical kickside/oauth connection path: open oauth_connection_contract and
    -- verify authoritative provider & connection_state via oauth_conn:get_info({})
    -- (backed by kickside_oauth_connections — NEVER trust user-writable public_meta!).
    if type(cmp.open) ~= "function" then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Xero connection is missing an access_token",
        })
    end
    local oauth_conn, open_err = cmp.open(cid, required_mask, M.OAUTH_CONTRACT)
    if open_err then
        if is_transient_error(open_err) then
            return nil, unavailable("Xero OAuth service temporarily unavailable: " .. tostring(open_err))
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Xero OAuth connection unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if not oauth_conn or type((oauth_conn :: any).get_info) ~= "function" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Xero OAuth connection unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end

    local info, info_err = (oauth_conn :: any):get_info({})
    if info_err then
        if is_transient_error(info_err) then
            return nil, unavailable("Xero OAuth connection info temporarily unavailable: " .. tostring(info_err))
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Xero OAuth connection unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
        local reason = type(info) == "table" and tostring((info :: { [string]: any }).error or "invalid response") or "invalid response"
        return nil, unavailable("Xero OAuth connection info unavailable: " .. reason)
    end
    local it = info :: { [string]: any }
    if it.provider ~= "xero" then
        return nil, errors.new({
            kind = errors.NOT_FOUND,
            message = "Xero connection not found or inaccessible",
        })
    end
    if it.connection_state == "needs_reauth" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Xero OAuth connection requires re-authorization",
            details = { code = "needs_reauth" },
        })
    end
    if it.connection_state == "disabled" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Xero OAuth connection is disabled",
            details = { code = "disabled" },
        })
    end

    return {
        component_id = cid,
        auth_mode = "oauth",
        access_token = nil,
        oauth_conn = oauth_conn,
        tenant_id = tenant_id,
        access_mode = access_mode,
        max_invoice_amount = effective_cap,
        timeout_seconds = timeout_seconds,
    }, nil
end

-- Secret-isolated webhook configuration loader (never touches OAuth or HTTP).
-- Reads webhook_key exclusively from encrypted private_context or admin-only
-- kickside.settings:settings (verify_webhook_signature attaches settings_admin_read).
function M.load_webhook_config(connection_id: any): (string?, error?)
    local sec = M._security
    if not sec.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Xero requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or trim(connection_id) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Xero connection_id is required" })
    end
    local cid = trim(connection_id)

    local vals, ns_err = read_settings_namespace_raw()
    if ns_err or not vals then
        return nil, ns_err or unavailable("Xero workspace settings unavailable")
    end
    local ws_webhook_key = type(vals.webhook_key) == "string" and trim(vals.webhook_key) or ""

    local cmp = M._component
    local rctx, ctx_err = cmp.get_runtime_context(cid, cmp.ACCESS.READ)
    if ctx_err then
        if errors.is(ctx_err, errors.NOT_FOUND) or errors.is(ctx_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Xero connection not found or inaccessible" })
        end
        return nil, ctx_err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Xero connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local key = (type(cfg.webhook_key) == "string" and trim(cfg.webhook_key) ~= "")
        and trim(cfg.webhook_key)
        or ws_webhook_key
    if key == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Xero webhook_key is not configured on this connection or workspace" })
    end
    return key, nil
end

return M

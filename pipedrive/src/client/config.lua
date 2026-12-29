-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection & workspace settings loader for kickside/pipedrive.
--
-- CRITICAL TRUST BOUNDARY:
-- Never reads access_mode, allowed_pipeline_ids, max_deal_value, timeout_seconds,
-- company_domain, api_token, or webhook_secret from user-writable public_meta.
-- Reads EXCLUSIVELY from encrypted private_context and admin-managed
-- kickside.settings:settings, failing CLOSED with retryable errors.UNAVAILABLE
-- if kickside.settings:settings cannot be read.
--
-- Tighten-only semantics:
--   * access_mode: workspace read_only ALWAYS wins over connection read_write;
--     connection read_only can tighten workspace read_write.
--   * allowed_pipeline_ids: when both workspace and connection specify allowlists,
--     computes their intersection and fails CLOSED on empty intersection.
--   * max_deal_value: takes min(workspace, connection) when both are configured.
--   * OAuth verification: strictly allowlists provider == "pipedrive" AND
--     connection_state == "connected" via authoritative oauth_conn:get_info({});
--     fails CLOSED on missing/empty/unknown/non-connected states and ALL
--     non-transient errors.

local security = require("security")
local component = require("component")
local contract = require("contract")
local url_guard = require("url_guard")

local M = {}

M.SETTINGS_CONTRACT = "kickside.settings:settings"
M.SETTINGS_NAMESPACE = "kickside.pipedrive.oauth"
M.OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
M.OAUTH_RUNTIME_CONTRACT = "kickside.oauth.runtime:connection"
M.DEFAULT_TIMEOUT_SECONDS = 30

M._component = component
M._contract = contract
M._security = security

type WorkspaceSettings = {
    access_mode: string,
    allowed_pipeline_ids: { [integer]: boolean }?,
    max_deal_value: number?,
    timeout_seconds: number,
}

type PipedriveConnection = {
    component_id: string,
    auth_mode: string,
    api_token: string?,
    oauth_conn: any?,
    api_origin: string,
    domain_key: string,
    access_mode: string,
    allowed_pipeline_ids: { [integer]: boolean }?,
    pipeline_allowlist_empty: boolean,
    max_deal_value: number?,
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
        return nil, errors.new({ kind = errors.INVALID, message = "Pipedrive access_mode must be 'read_only' or 'read_write'" })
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
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive requires an authenticated caller" })
    end

    local def, get_err = M._contract.get(M.SETTINGS_CONTRACT)
    if get_err or not def then
        return nil, unavailable("Pipedrive workspace settings contract unavailable: " .. tostring(get_err or "not found"))
    end
    local opener = (def :: any):with_actor(actor):with_scope(scope)
    local inst, open_err = opener:open()
    if open_err or not inst then
        return nil, unavailable("Pipedrive workspace settings service unavailable: " .. tostring(open_err or "open failed"))
    end
    local res, call_err = (inst :: any):get_namespace({ namespace = M.SETTINGS_NAMESPACE })
    if call_err then
        return nil, unavailable("Failed to read Pipedrive workspace settings: " .. tostring(call_err))
    end
    if type(res) ~= "table" or (res :: any).success ~= true or type((res :: any).values) ~= "table" then
        local reason = type(res) == "table" and tostring((res :: any).error or "invalid settings response") or "invalid settings response"
        return nil, unavailable("Failed to read Pipedrive workspace settings: " .. reason)
    end

    return (res :: any).values :: { [string]: any }, nil
end

function M.read_workspace_settings(): (WorkspaceSettings?, error?)
    local vals, ns_err = read_settings_namespace_raw()
    if ns_err or not vals then
        return nil, ns_err or unavailable("Pipedrive workspace settings unavailable")
    end

    local access_mode, am_err = parse_access_mode(vals.access_mode, "read_only")
    if am_err then return nil, am_err end

    local allowed_pipelines, ap_err = url_guard.parse_pipeline_id_list(vals.allowed_pipeline_ids, "workspace allowed_pipeline_ids")
    if ap_err then return nil, ap_err end

    local max_deal_value, mv_err = parse_opt_cap(vals.max_deal_value, "workspace max_deal_value")
    if mv_err then return nil, mv_err end

    local timeout_seconds, to_err = url_guard.validate_timeout_seconds(vals.timeout_seconds, M.DEFAULT_TIMEOUT_SECONDS)
    if to_err then return nil, to_err end

    return {
        access_mode = access_mode :: string,
        allowed_pipeline_ids = allowed_pipelines,
        max_deal_value = max_deal_value,
        timeout_seconds = timeout_seconds :: number,
    }, nil
end

local function resolve_stricter_cap(a: number?, b: number?): number?
    if a == nil then return b end
    if b == nil then return a end
    return math.min(a, b)
end

-- Intersects workspace and connection pipeline allowlists (tighten-only).
-- Returns (effective_set, is_empty_intersection).
local function intersect_pipeline_sets(
    ws_set: { [integer]: boolean }?,
    conn_set: { [integer]: boolean }?
): ({ [integer]: boolean }?, boolean)
    if ws_set == nil then
        return conn_set, false
    end
    if conn_set == nil then
        return ws_set, false
    end
    local merged: { [integer]: boolean } = {}
    local count = 0
    for pid, allowed in pairs(ws_set) do
        if allowed and conn_set[pid] == true then
            merged[pid] = true
            count = count + 1
        end
    end
    if count == 0 then
        return merged, true
    end
    return merged, false
end

-- Reads OAuth provider-owned runtime configuration (oauth_token_fields such as
-- api_domain) exclusively through canonical kickside.oauth.runtime:connection.
function M.read_oauth_runtime_config(connection_id: string): ({ provider: string?, connection_state: string?, config: { [string]: any }? }?, error?)
    local sec = M._security
    local actor = sec.actor()
    local scope = sec.scope()
    if not actor or not scope then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive requires an authenticated caller" })
    end

    local def, get_err = M._contract.get(M.OAUTH_RUNTIME_CONTRACT)
    if get_err or not def then
        return nil, unavailable("Pipedrive OAuth runtime contract unavailable: " .. tostring(get_err or "not found"))
    end
    local inst, open_err = (def :: any):with_actor(actor):with_scope(scope):open()
    if open_err or not inst then
        return nil, unavailable("Pipedrive OAuth runtime service unavailable: " .. tostring(open_err or "open failed"))
    end
    local cfg, call_err = (inst :: any):get_config({ component_id = connection_id })
    if call_err then
        if is_transient_error(call_err) then
            return nil, unavailable("Pipedrive OAuth runtime config temporarily unavailable: " .. tostring(call_err))
        end
        if errors.is(call_err, errors.NOT_FOUND) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Pipedrive OAuth connection not found or inaccessible" })
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Pipedrive OAuth runtime config unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if type(cfg) ~= "table" then
        return nil, unavailable("Pipedrive OAuth runtime config returned invalid response")
    end
    return cfg :: { provider: string?, connection_state: string?, config: { [string]: any }? }, nil
end

function M.load_connection(connection_id: any, write: boolean): (PipedriveConnection?, error?)
    local sec = M._security
    if not sec.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or trim(connection_id) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Pipedrive connection_id is required" })
    end
    local cid = trim(connection_id)

    -- Always read workspace guardrail settings first (fail closed if unavailable).
    local ws, ws_err = M.read_workspace_settings()
    if ws_err or not ws then
        return nil, ws_err or unavailable("Pipedrive workspace settings unavailable")
    end

    local cmp = M._component
    local required_mask = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, ctx_err = cmp.get_runtime_context(cid, required_mask)
    if ctx_err then
        if is_transient_error(ctx_err) then
            return nil, unavailable("Pipedrive connection store temporarily unavailable: " .. tostring(ctx_err))
        end
        if errors.is(ctx_err, errors.NOT_FOUND) or errors.is(ctx_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Pipedrive connection not found or inaccessible" })
        end
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive connection could not be authorized" })
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Pipedrive connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    -- Tighten-only access_mode: workspace read_only ALWAYS wins.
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
            message = "Pipedrive connection is configured in read-only mode",
        })
    end

    -- Tighten-only allowed_pipeline_ids: intersection failing closed on empty.
    local conn_pipelines, cp_err = url_guard.parse_pipeline_id_list(cfg.allowed_pipeline_ids, "connection allowed_pipeline_ids")
    if cp_err then return nil, cp_err end
    local effective_pipelines, empty_intersection = intersect_pipeline_sets(ws.allowed_pipeline_ids, conn_pipelines)

    -- Tighten-only max_deal_value: min(workspace, connection).
    local conn_cap, cc_err = parse_opt_cap(cfg.max_deal_value, "connection max_deal_value")
    if cc_err then return nil, cc_err end
    local effective_cap = resolve_stricter_cap(conn_cap, ws.max_deal_value)

    -- Tighten-only timeout_seconds: workspace timeout acts as an upper ceiling.
    local timeout_seconds: number
    if cfg.timeout_seconds ~= nil and cfg.timeout_seconds ~= "" then
        local pt, pt_err = url_guard.validate_timeout_seconds(cfg.timeout_seconds, nil)
        if pt_err then return nil, pt_err end
        timeout_seconds = math.min(ws.timeout_seconds, pt :: number)
    else
        timeout_seconds = ws.timeout_seconds
    end

    -- Resolve optional company_domain from private_context.
    local api_origin = url_guard.api_origin()
    local domain_key = "api.pipedrive.com"
    if cfg.company_domain ~= nil and cfg.company_domain ~= "" then
        local validated_origin, validated_host, dom_err = url_guard.validate_company_domain(cfg.company_domain, "connection company_domain")
        if dom_err or not validated_origin or not validated_host then
            return nil, dom_err
        end
        api_origin = validated_origin
        domain_key = validated_host
    end

    -- Manual API token connection: fail closed on corrupted/non-string/whitespace-only
    -- api_token instead of falling through into OAuth.
    if cfg.api_token ~= nil then
        if type(cfg.api_token) ~= "string" or trim(cfg.api_token) == "" then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "Pipedrive connection has an invalid or empty api_token",
            })
        end
        return {
            component_id = cid,
            auth_mode = "api_token",
            api_token = trim(cfg.api_token),
            oauth_conn = nil,
            api_origin = api_origin,
            domain_key = domain_key,
            access_mode = access_mode,
            allowed_pipeline_ids = effective_pipelines,
            pipeline_allowlist_empty = empty_intersection,
            max_deal_value = effective_cap,
            timeout_seconds = timeout_seconds,
        }, nil
    end

    -- Canonical kickside/oauth connection path: open oauth_connection_contract and
    -- verify authoritative provider & connection_state == "connected" via get_info({}).
    if type(cmp.open) ~= "function" then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Pipedrive connection is missing an api_token",
        })
    end
    local oauth_conn, open_err = cmp.open(cid, required_mask, M.OAUTH_CONTRACT)
    if open_err then
        if is_transient_error(open_err) then
            return nil, unavailable("Pipedrive OAuth service temporarily unavailable: " .. tostring(open_err))
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Pipedrive OAuth connection unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if not oauth_conn or type((oauth_conn :: any).get_info) ~= "function" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Pipedrive OAuth connection unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end

    local info, info_err = (oauth_conn :: any):get_info({})
    if info_err then
        if is_transient_error(info_err) then
            return nil, unavailable("Pipedrive OAuth connection info temporarily unavailable: " .. tostring(info_err))
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Pipedrive OAuth connection unavailable; reconnect the account",
            details = { code = "needs_reauth" },
        })
    end
    if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
        local reason = type(info) == "table" and tostring((info :: { [string]: any }).error or "invalid response") or "invalid response"
        return nil, unavailable("Pipedrive OAuth connection info unavailable: " .. reason)
    end
    local it = info :: { [string]: any }
    if it.provider ~= "pipedrive" then
        return nil, errors.new({
            kind = errors.NOT_FOUND,
            message = "Pipedrive connection not found or inaccessible",
        })
    end
    -- Strict connection_state allowlist: ONLY "connected" is permitted.
    local state = type(it.connection_state) == "string" and trim(it.connection_state) or ""
    if state ~= "connected" then
        local code = state ~= "" and state or "disconnected"
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Pipedrive OAuth connection is not connected (state: " .. code .. ")",
            details = { code = code },
        })
    end

    -- Read oauth_token_fields (api_domain) via canonical kickside.oauth.runtime:connection.
    local rt_cfg, rt_err = M.read_oauth_runtime_config(cid)
    if rt_err or not rt_cfg then
        return nil, rt_err or unavailable("Pipedrive OAuth runtime config unavailable")
    end
    if rt_cfg.provider ~= "pipedrive" then
        return nil, errors.new({
            kind = errors.NOT_FOUND,
            message = "Pipedrive connection not found or inaccessible",
        })
    end
    local rt_state = type(rt_cfg.connection_state) == "string" and trim(rt_cfg.connection_state) or ""
    if rt_state ~= "connected" then
        local code = rt_state ~= "" and rt_state or "disconnected"
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Pipedrive OAuth connection is not connected (state: " .. code .. ")",
            details = { code = code },
        })
    end
    local provider_cfg = type(rt_cfg.config) == "table" and (rt_cfg.config :: { [string]: any }) or {}
    local oauth_domain = type(provider_cfg.api_domain) == "string" and trim(provider_cfg.api_domain) or ""
    if oauth_domain ~= "" then
        local validated_origin, validated_host, dom_err = url_guard.validate_company_domain(oauth_domain, "oauth api_domain")
        if dom_err or not validated_origin or not validated_host then
            return nil, dom_err
        end
        api_origin = validated_origin
        domain_key = validated_host
    end

    return {
        component_id = cid,
        auth_mode = "oauth",
        api_token = nil,
        oauth_conn = oauth_conn,
        api_origin = api_origin,
        domain_key = domain_key,
        access_mode = access_mode,
        allowed_pipeline_ids = effective_pipelines,
        pipeline_allowlist_empty = empty_intersection,
        max_deal_value = effective_cap,
        timeout_seconds = timeout_seconds,
    }, nil
end

-- Secret-isolated webhook configuration loader (zero HTTP imports, zero OAuth network calls).
-- Reads webhook_secret exclusively from encrypted private_context or admin-only
-- kickside.settings:settings (verify_webhook_request attaches settings_admin_read).
function M.load_webhook_config(connection_id: any): (string?, error?)
    local sec = M._security
    if not sec.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or trim(connection_id) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Pipedrive connection_id is required" })
    end
    local cid = trim(connection_id)

    local vals, ns_err = read_settings_namespace_raw()
    if ns_err or not vals then
        return nil, ns_err or unavailable("Pipedrive workspace settings unavailable")
    end
    local ws_webhook_secret = type(vals.webhook_secret) == "string" and trim(vals.webhook_secret) or ""

    local cmp = M._component
    local rctx, ctx_err = cmp.get_runtime_context(cid, cmp.ACCESS.READ)
    if ctx_err then
        if is_transient_error(ctx_err) then
            return nil, unavailable("Pipedrive connection store temporarily unavailable: " .. tostring(ctx_err))
        end
        if errors.is(ctx_err, errors.NOT_FOUND) or errors.is(ctx_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Pipedrive connection not found or inaccessible" })
        end
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive connection could not be authorized" })
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Pipedrive connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    -- If this is not a manual Pipedrive API-token connection, verify via zero-token
    -- kickside.oauth.runtime:connection:get_config that the OAuth connection belongs
    -- to provider == "pipedrive" (rejecting foreign OAuth providers like hubspot/zoom).
    if cfg.api_token == nil then
        local rt_cfg, rt_err = M.read_oauth_runtime_config(cid)
        if rt_err or not rt_cfg then
            return nil, rt_err or unavailable("Pipedrive OAuth runtime config unavailable")
        end
        if rt_cfg.provider ~= "pipedrive" then
            return nil, errors.new({
                kind = errors.NOT_FOUND,
                message = "Pipedrive connection not found or inaccessible",
            })
        end
    end
    local secret = (type(cfg.webhook_secret) == "string" and trim(cfg.webhook_secret) ~= "")
        and trim(cfg.webhook_secret)
        or ws_webhook_secret
    if secret == "" then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Pipedrive webhook_secret is not configured on this connection or workspace",
        })
    end
    return secret, nil
end

return M

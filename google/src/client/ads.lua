-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Google Ads API v26 domain service consolidated directly on kickside.google:
-- * Reuses kickside.google.client:transport (OAuth 2.0 token acquisition, 401
--   single-retry refresh, capacity_http.wrap, Retry-After, deadline, redaction)
-- * Reuses kickside.connection:endpoints ("ads" -> https://googleads.googleapis.com/v26)
-- * Resolves developer-token strictly from private host env GOOGLE_ADS_DEVELOPER_TOKEN
--   (NEVER from private_context on kickside.oauth:oauth_connection)
-- * Enforces fail-closed OAuth connection_state == "connected", adwords scope,
--   fail-closed get_runtime_context, and tighten-only admin workspace guardrails
--   (ads_access_mode, ads_allowed_customer_ids, ads_max_daily_budget_micros)

local contract = require("contract")
local env = require("env")
local security = require("security")
local component = require("component")
local endpoints = require("endpoints")
local transport = require("transport")
local google_types = require("types")
local ads_gaql = require("ads_gaql")

local M = {}
M._transport = transport
M._endpoints = endpoints
M._component = component
M._contract = contract
M._security = security
M._env = env

local ADS_SCOPE = "https://www.googleapis.com/auth/adwords"
local CONNECTED_OAUTH_STATE = "connected"
local SETTINGS_CONTRACT = "kickside.settings:settings"
local SETTINGS_NAMESPACE = "kickside.google"
local DEVELOPER_TOKEN_ENV_ENTRY = "kickside.google:ads_developer_token"
local DEVELOPER_TOKEN_ENV_VAR = "GOOGLE_ADS_DEVELOPER_TOKEN"
local DEFAULT_TIMEOUT_SECONDS = 30

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function is_transient_error(err: any): boolean
    if type(err) ~= "userdata" then return false end
    return errors.is(err, errors.UNAVAILABLE)
        or errors.is(err, errors.TIMEOUT)
        or errors.is(err, errors.INTERNAL)
end

local function is_json_array(t: any): boolean
    if type(t) ~= "table" then return false end
    local count = 0
    local max_idx = 0
    for k, _ in pairs(t :: { [any]: any }) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            return false
        end
        count = count + 1
        if k > max_idx then max_idx = k end
    end
    return max_idx == count
end

local function invalid_shape(status: any, expected: string): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "Google Ads API returned unexpected response shape (expected " .. expected .. ")",
        retryable = true,
    }
end

local function ambiguous_mutation_shape(status: any, resource_label: string): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "ambiguous_mutation",
        error = "Google Ads mutation returned HTTP " .. tostring(tonumber(status) or 200) .. " without " .. resource_label .. " resourceName",
        retryable = false,
    }
end

local function customer_not_allowed_error(customer_id: string): error
    return errors.new({
        kind = errors.PERMISSION_DENIED,
        details = {
            reason = "customer_id_not_allowed",
            customer_id = customer_id,
        },
        message = "Google Ads customer_id " .. customer_id .. " is not permitted by ads_allowed_customer_ids",
    })
end

local function budget_cap_exceeded_error(amount_micros: string, max_micros: string): error
    return errors.new({
        kind = errors.PERMISSION_DENIED,
        details = {
            reason = "budget_cap_exceeded",
            amount_micros = amount_micros,
            max_daily_budget_micros = max_micros,
        },
        message = "Requested daily budget " .. amount_micros .. " micros exceeds ads_max_daily_budget_micros cap of " .. max_micros .. " micros",
    })
end

local function has_ads_scope(scopes_granted: any): boolean
    if type(scopes_granted) == "string" then
        for scope in scopes_granted:gmatch("%S+") do
            if scope == ADS_SCOPE then return true end
        end
    elseif type(scopes_granted) == "table" then
        for _, scope in ipairs(scopes_granted :: { any }) do
            if scope == ADS_SCOPE then return true end
        end
    end
    return false
end

local function require_actor_and_scope(): (any?, any?, error?)
    local sec = M._security
    local actor = sec.actor()
    if not actor then
        return nil, nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Google Ads requires an authenticated caller" })
    end
    local scope = sec.scope()
    if not scope then
        return nil, nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Google Ads requires an active security scope" })
    end
    return actor, scope, nil
end

-- Fail-closed workspace settings reader via kickside.settings:settings:get_namespace.
local function read_workspace_settings(actor: any, scope: any): ({ [string]: any }?, error?)
    local ctr = M._contract
    local def, def_err = ctr.get(SETTINGS_CONTRACT)
    if def_err or not def then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Google Ads workspace settings unavailable: " .. tostring(def_err or "settings contract not found"),
        })
    end
    local inst, open_err = (def :: any):with_actor(actor):with_scope(scope):open()
    if open_err or not inst then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Google Ads workspace settings unavailable: " .. tostring(open_err or "failed to open settings contract"),
        })
    end
    local res, call_err = (inst :: any):get_namespace({ namespace = SETTINGS_NAMESPACE })
    if call_err then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Google Ads workspace settings unavailable: " .. tostring(call_err),
        })
    end
    if type(res) ~= "table" or res.success ~= true or type(res.values) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Google Ads workspace settings returned an error: " .. tostring(type(res) == "table" and res.error or "invalid response"),
        })
    end
    return res.values :: { [string]: any }, nil
end

-- Resolves developer-token strictly from private host env storage
-- (GOOGLE_ADS_DEVELOPER_TOKEN, meta.private: true). NEVER reads private_context.
-- Preserves non-NOT_FOUND env.get errors (PERMISSION_DENIED / UNAVAILABLE) fail-closed.
local function is_env_missing_error(err: any): boolean
    if err == nil then return true end
    if type(err) == "userdata" and errors.is(err, errors.NOT_FOUND) then return true end
    return false
end

local function map_env_error(err: any): error
    if type(err) == "userdata" and errors.is(err, errors.PERMISSION_DENIED) then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Google Ads developer token access denied by security policy",
        })
    end
    return errors.new({
        kind = errors.UNAVAILABLE,
        retryable = true,
        message = "Google Ads developer token env storage unavailable",
    })
end

local function resolve_developer_token(): (string?, error?)
    local env_mod = M._env
    if env_mod and type(env_mod.get) == "function" then
        local v1, err1 = env_mod.get(DEVELOPER_TOKEN_ENV_ENTRY)
        if type(v1) == "string" and v1 ~= "" then
            return ads_gaql.validate_secret_token(v1, "developer_token")
        end
        if err1 ~= nil and not is_env_missing_error(err1) then
            return nil, map_env_error(err1)
        end
        local v2, err2 = env_mod.get(DEVELOPER_TOKEN_ENV_VAR)
        if type(v2) == "string" and v2 ~= "" then
            return ads_gaql.validate_secret_token(v2, "developer_token")
        end
        if err2 ~= nil and not is_env_missing_error(err2) then
            return nil, map_env_error(err2)
        end
    end
    return nil, invalid("Google Ads requires GOOGLE_ADS_DEVELOPER_TOKEN in host env storage")
end

local function pick_private_value(cfg: { [string]: any }, key: string): any
    local v = cfg[key]
    if v == nil then return nil end
    if type(v) == "string" then
        local t = trim(v)
        if t == "" then return nil end
        return t
    end
    return v
end

local function pick_setting_value(per_conn: any, workspace: { [string]: any }?, key: string, default_val: any): any
    if per_conn ~= nil then return per_conn end
    if type(workspace) == "table" then
        local wv = (workspace :: { [string]: any })[key]
        if type(wv) == "string" then
            local t = trim(wv)
            if t ~= "" then return t end
        elseif wv ~= nil then
            return wv
        end
    end
    return default_val
end

-- Strict TIGHTEN-ONLY combination of admin workspace guardrails and optional
-- per-connection private_context overrides (PATCH_CONTEXT requires ACCESS.WRITE,
-- not workspace admin):
--   * ads_access_mode: workspace read_only is a hard ceiling; connection can only
--     tighten read_write -> read_only.
--   * ads_max_daily_budget_micros: min(workspace, connection) via uint comparison.
--   * ads_allowed_customer_ids: intersection(workspace, connection) when both set
--     (preserving empty map to fail closed); never widens beyond workspace allowlist.
local function resolve_policy(cfg: { [string]: any }, workspace: { [string]: any }, write: boolean): ({ [string]: any }?, error?)
    local ws_raw_mode = pick_setting_value(nil, workspace, "ads_access_mode", "read_only")
    local ws_mode, ws_mode_err = ads_gaql.validate_access_mode(ws_raw_mode)
    if not ws_mode then return nil, ws_mode_err end

    local conn_raw_mode = pick_private_value(cfg, "ads_access_mode")
    local access_mode: string = ws_mode :: string
    if conn_raw_mode ~= nil then
        local conn_mode, cm_err = ads_gaql.validate_access_mode(conn_raw_mode)
        if not conn_mode then return nil, cm_err end
        if ws_mode == "read_only" then
            access_mode = "read_only"
        else
            access_mode = conn_mode :: string
        end
    end
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Google Ads is configured in read-only mode" })
    end

    local raw_default_cid = pick_setting_value(pick_private_value(cfg, "ads_default_customer_id"), workspace, "ads_default_customer_id", nil)
    local default_customer_id: string? = nil
    if raw_default_cid ~= nil then
        local cid, cid_err = ads_gaql.validate_customer_id(raw_default_cid, "ads_default_customer_id")
        if not cid then return nil, cid_err end
        default_customer_id = cid
    end

    local raw_login_cid = pick_setting_value(pick_private_value(cfg, "ads_login_customer_id"), workspace, "ads_login_customer_id", nil)
    local login_customer_id: string? = nil
    if raw_login_cid ~= nil then
        local lcid, lcid_err = ads_gaql.validate_customer_id(raw_login_cid, "ads_login_customer_id")
        if not lcid then return nil, lcid_err end
        login_customer_id = lcid
    end

    local ws_raw_allowed = pick_setting_value(nil, workspace, "ads_allowed_customer_ids", nil)
    local ws_list, ws_map, ws_al_err = ads_gaql.validate_allowed_customer_ids(ws_raw_allowed)
    if ws_al_err then return nil, ws_al_err end

    local conn_raw_allowed = pick_private_value(cfg, "ads_allowed_customer_ids")
    local conn_list, conn_map, conn_al_err = ads_gaql.validate_allowed_customer_ids(conn_raw_allowed)
    if conn_al_err then return nil, conn_al_err end

    local allowed_list: { string }? = nil
    local allowed_map: { [string]: boolean }? = nil
    if ws_map ~= nil and conn_map ~= nil then
        local inter_list: { string } = {}
        local inter_map: { [string]: boolean } = {}
        for _, cid in ipairs(ws_list :: { string }) do
            if (conn_map :: { [string]: boolean })[cid] then
                inter_map[cid] = true
                inter_list[#inter_list + 1] = cid
            end
        end
        allowed_list = inter_list
        allowed_map = inter_map
    elseif ws_map ~= nil then
        allowed_list = ws_list
        allowed_map = ws_map
    elseif conn_map ~= nil then
        allowed_list = conn_list
        allowed_map = conn_map
    end

    local ws_raw_cap = pick_setting_value(nil, workspace, "ads_max_daily_budget_micros", nil)
    local ws_cap, ws_cap_err = ads_gaql.validate_max_daily_budget_micros(ws_raw_cap)
    if ws_cap_err then return nil, ws_cap_err end

    local conn_raw_cap = pick_private_value(cfg, "ads_max_daily_budget_micros")
    local conn_cap, conn_cap_err = ads_gaql.validate_max_daily_budget_micros(conn_raw_cap)
    if conn_cap_err then return nil, conn_cap_err end

    local max_daily_budget_micros: string? = nil
    if ws_cap ~= nil and conn_cap ~= nil then
        if ads_gaql.compare_uint_strings(conn_cap :: string, ws_cap :: string) <= 0 then
            max_daily_budget_micros = conn_cap
        else
            max_daily_budget_micros = ws_cap
        end
    else
        max_daily_budget_micros = conn_cap or ws_cap
    end

    local raw_timeout = pick_setting_value(pick_private_value(cfg, "ads_timeout_seconds"), workspace, "ads_timeout_seconds", DEFAULT_TIMEOUT_SECONDS)
    local timeout_seconds, to_err = ads_gaql.validate_timeout_seconds(raw_timeout)
    if not timeout_seconds then return nil, to_err end

    return {
        access_mode = access_mode,
        default_customer_id = default_customer_id,
        login_customer_id = login_customer_id,
        allowed_customer_ids = allowed_list,
        allowed_customer_ids_map = allowed_map,
        max_daily_budget_micros = max_daily_budget_micros,
        timeout_seconds = timeout_seconds,
    }, nil
end

-- Opens and validates the unified Google OAuth connection + Google Ads guardrails.
function M.open_context(connection_id: string?, write: boolean): (any?, error?)
    local actor, scope, auth_err = require_actor_and_scope()
    if auth_err then return nil, auth_err end

    local selected = type(connection_id) == "string" and trim(connection_id) or ""
    local conn, conn_err = M._transport.connect(selected ~= "" and selected or nil, write)
    if conn_err then
        if is_transient_error(conn_err) then
            return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "Google OAuth connection temporarily unavailable" })
        end
        return nil, conn_err
    end
    if not conn or type((conn :: any).get_info) ~= "function" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Google OAuth connection unavailable; reconnect your Google account",
            details = { code = "needs_reauth" },
        })
    end

    local info, info_err = (conn :: google_types.ConnectionWithInfo):get_info({})
    if info_err then
        if is_transient_error(info_err) then
            return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "Google OAuth connection info temporarily unavailable" })
        end
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Google OAuth connection unavailable; reconnect your Google account",
            details = { code = "needs_reauth" },
        })
    end
    if type(info) ~= "table" or info.error ~= nil then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Google OAuth connection info unavailable: " .. tostring(type(info) == "table" and info.error or "invalid response"),
        })
    end
    if info.provider ~= google_types.PROVIDER then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Google connection not found or inaccessible" })
    end

    -- Fail closed on empty, missing, or non-"connected" OAuth state.
    local state = type(info.connection_state) == "string" and trim(info.connection_state) or ""
    if state ~= CONNECTED_OAUTH_STATE then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Google OAuth connection requires re-authorization (state: " .. (state ~= "" and state or "unknown") .. ")",
            details = { code = "needs_reauth", connection_state = state },
        })
    end

    if not has_ads_scope(info.scopes_granted) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Reconnect to grant Google Ads access. Select Manage Google Ads (" .. ADS_SCOPE .. ") on your Google connection.",
            details = { code = "google_ads_scope_required" },
        })
    end

    local resolved_cid = trim(info.component_id or (conn :: any).component_id or selected)
    if resolved_cid == "" then
        return nil, errors.new({
            kind = errors.INTERNAL,
            retryable = false,
            message = "Google connection metadata requires a component identity",
        })
    end

    -- Read optional per-connection private_context; fail CLOSED on ALL errors
    -- (never substitute {} so per-connection tightening guardrails cannot be bypassed).
    local cmp = M._component
    local required_access = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, ctx_err = cmp.get_runtime_context(resolved_cid, required_access)
    if ctx_err then
        if is_transient_error(ctx_err) then
            return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "Google connection runtime context temporarily unavailable" })
        end
        if errors.is(ctx_err, errors.NOT_FOUND) or errors.is(ctx_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Google connection not found or inaccessible" })
        end
        return nil, ctx_err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Google connection not found or inaccessible" })
    end

    local developer_token, dt_err = resolve_developer_token()
    if not developer_token then return nil, dt_err end

    local workspace, ws_err = read_workspace_settings(actor, scope)
    if ws_err or not workspace then return nil, ws_err end

    local policy, p_err = resolve_policy(rctx :: { [string]: any }, workspace :: { [string]: any }, write)
    if not policy then return nil, p_err end

    return {
        _validated = true,
        _write = write == true,
        conn = conn,
        component_id = resolved_cid,
        developer_token = developer_token,
        access_mode = policy.access_mode,
        default_customer_id = policy.default_customer_id,
        login_customer_id = policy.login_customer_id,
        allowed_customer_ids = policy.allowed_customer_ids,
        allowed_customer_ids_map = policy.allowed_customer_ids_map,
        max_daily_budget_micros = policy.max_daily_budget_micros,
        timeout_seconds = policy.timeout_seconds,
    }, nil
end

local function ensure_context(connection_or_ctx: any, write: boolean): (any?, error?)
    if type(connection_or_ctx) == "table" and (connection_or_ctx :: { [string]: any })._validated == true then
        local existing = connection_or_ctx :: { [string]: any }
        if write and existing._write ~= true then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Google Ads write operation requires a write-validated connection context" })
        end
        return existing, nil
    end
    return M.open_context(connection_or_ctx, write)
end

local function ads_endpoint_base(): (string?, error?)
    local raw = M._endpoints.get("kickside.google:endpoints", "ads")
    return ads_gaql.validate_ads_base_url(raw)
end

local function enrich_ads_error(res: google_types.Result): { [string]: any }
    local status = tonumber(res.status_code) or 0
    local msg = tostring(res.error or ("Google Ads API error (HTTP " .. tostring(status) .. ")"))
    local provider_code: string? = nil
    if type(res.data) == "table" and type((res.data :: { [string]: any }).error) == "table" then
        local err_obj = (res.data :: { [string]: any }).error :: { [string]: any }
        if type(err_obj.status) == "string" then provider_code = err_obj.status end
        local detail_parts: { string } = {}
        if type(err_obj.details) == "table" then
            for _, det in ipairs(err_obj.details :: { any }) do
                if type(det) == "table" and type((det :: { [string]: any }).errors) == "table" then
                    for _, gerr in ipairs((det :: { [string]: any }).errors :: { any }) do
                        if type(gerr) == "table" then
                            local gt = gerr :: { [string]: any }
                            if type(gt.errorCode) == "table" then
                                for ek, ev in pairs(gt.errorCode :: { [string]: any }) do
                                    if type(ev) == "string" and ev ~= "" then
                                        provider_code = ek .. "." .. ev
                                        break
                                    end
                                end
                            end
                            if type(gt.message) == "string" and gt.message ~= "" then
                                detail_parts[#detail_parts + 1] = gt.message
                            end
                        end
                    end
                end
            end
        end
        if #detail_parts > 0 then
            local joined = table.concat(detail_parts, "; ")
            if not msg:find(joined, 1, true) then
                msg = msg .. " (" .. joined .. ")"
            end
        end
    end
    local out: { [string]: any } = {
        success = false,
        status_code = status,
        error = msg,
        error_kind = res.error_kind,
        retry_after_ms = res.retry_after_ms,
        provider_code = provider_code,
        retryable = status == 429 or status >= 500 or res.error_kind == "rate_limited",
    }
    if status == 401 then
        out.error_kind = "needs_reauth"
        out.retryable = false
    end
    return out
end

local function ads_request(
    ads_ctx: any,
    method: string,
    path: string,
    include_login_customer: boolean,
    is_mutation: boolean,
    body: any?,
    deadline: string?
): (any?, error?)
    local base, b_err = ads_endpoint_base()
    if not base then return nil, b_err end
    local headers: { [string]: string } = {
        ["developer-token"] = ads_ctx.developer_token,
        ["Accept"] = "application/json",
    }
    if include_login_customer and type(ads_ctx.login_customer_id) == "string" and ads_ctx.login_customer_id ~= "" then
        headers["login-customer-id"] = ads_ctx.login_customer_id
    end
    local opts: google_types.RequestOptions = {
        deadline = type(deadline) == "string" and deadline ~= "" and deadline or nil,
        timeout = tostring(ads_ctx.timeout_seconds or DEFAULT_TIMEOUT_SECONDS) .. "s",
        headers = headers,
        redact_secrets = { ads_ctx.developer_token },
    }
    local res, err = M._transport.request_json(ads_ctx.conn, method, (base :: string) .. path, body, nil, opts)
    if err then return nil, err end
    if not res then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Google Ads returned no response", retryable = not is_mutation })
    end
    if not res.success then
        if res.error_kind == "invalid_response" and is_mutation then
            return {
                success = false,
                status_code = res.status_code,
                error_kind = "ambiguous_mutation",
                error = res.error or "Google Ads mutation returned malformed JSON response",
                retryable = false,
            }, nil
        end
        return enrich_ads_error(res), nil
    end
    if type(res.data) ~= "table" then
        if is_mutation then
            return {
                success = false,
                status_code = res.status_code or 200,
                error_kind = "ambiguous_mutation",
                error = "Google Ads mutation returned empty or non-object JSON body",
                retryable = false,
            }, nil
        end
        return invalid_shape(res.status_code, "JSON object"), nil
    end
    return { success = true, status_code = res.status_code or 200, data = res.data }, nil
end

local function resolve_customer_id(ads_ctx: any, raw_cid: any): (string?, error?)
    local candidate = raw_cid
    if candidate == nil or (type(candidate) == "string" and trim(candidate) == "") then
        candidate = ads_ctx.default_customer_id
    end
    local cid, cid_err = ads_gaql.validate_customer_id(candidate, "customer_id")
    if not cid then return nil, cid_err end
    local allowed_map = ads_ctx.allowed_customer_ids_map
    if type(allowed_map) == "table" and not (allowed_map :: { [string]: boolean })[cid :: string] then
        return nil, customer_not_allowed_error(cid :: string)
    end
    return cid, nil
end

local function extract_search_results(data: any): ({ any }?, string?)
    if type(data) ~= "table" then return nil, nil end
    local dt = data :: { [string]: any }
    local raw = dt.results
    local next_tok = type(dt.nextPageToken) == "string" and dt.nextPageToken ~= "" and dt.nextPageToken or nil
    if raw == nil then return {}, next_tok end
    if not is_json_array(raw) then return nil, nil end
    return raw :: { any }, next_tok
end

local function extract_mutate_resource_name(data: any): string?
    if type(data) ~= "table" then return nil end
    local results = (data :: { [string]: any }).results
    if not is_json_array(results) then return nil end
    local first = (results :: { any })[1]
    if type(first) ~= "table" then return nil end
    local rn = (first :: { [string]: any }).resourceName
    if type(rn) == "string" and trim(rn) ~= "" then return trim(rn) end
    return nil
end

local function num_or_nil(v: any): number?
    if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then return v end
    if type(v) == "string" then
        local n = tonumber(v)
        if n and n == n and n ~= math.huge and n ~= -math.huge then return n end
    end
    return nil
end

local function normalize_customer(row: any): { [string]: any }?
    if type(row) ~= "table" then return nil end
    local c = (row :: { [string]: any }).customer
    if type(c) ~= "table" then return nil end
    local ct = c :: { [string]: any }
    local id = ads_gaql.format_int64(ct.id)
    if not id or id == "" then return nil end
    return {
        customer_id = id,
        resource_name = type(ct.resourceName) == "string" and ct.resourceName or ("customers/" .. id),
        descriptive_name = type(ct.descriptiveName) == "string" and ct.descriptiveName or nil,
        currency_code = type(ct.currencyCode) == "string" and ct.currencyCode or nil,
        time_zone = type(ct.timeZone) == "string" and ct.timeZone or nil,
        manager = ct.manager == true,
        test_account = ct.testAccount == true,
        status = type(ct.status) == "string" and ct.status or nil,
        auto_tagging_enabled = type(ct.autoTaggingEnabled) == "boolean" and ct.autoTaggingEnabled or nil,
    }
end

local function normalize_campaign(row: any): { [string]: any }?
    if type(row) ~= "table" then return nil end
    local rt = row :: { [string]: any }
    local c = rt.campaign
    if type(c) ~= "table" then return nil end
    local ct = c :: { [string]: any }
    local id = ads_gaql.format_int64(ct.id)
    if not id or id == "" then return nil end
    local b = type(rt.campaignBudget) == "table" and (rt.campaignBudget :: { [string]: any }) or {}
    local budget_id = ads_gaql.format_int64(b.id)
    local budget_rn = type(b.resourceName) == "string" and b.resourceName
        or (type(ct.campaignBudget) == "string" and ct.campaignBudget or nil)
    if not budget_id and type(budget_rn) == "string" then
        budget_id = budget_rn:match("/campaignBudgets/([0-9]+)$")
    end
    return {
        campaign_id = id,
        resource_name = type(ct.resourceName) == "string" and ct.resourceName or nil,
        name = type(ct.name) == "string" and ct.name or nil,
        status = type(ct.status) == "string" and ct.status or nil,
        advertising_channel_type = type(ct.advertisingChannelType) == "string" and ct.advertisingChannelType or nil,
        bidding_strategy_type = type(ct.biddingStrategyType) == "string" and ct.biddingStrategyType or nil,
        start_date_time = type(ct.startDateTime) == "string" and ct.startDateTime or nil,
        end_date_time = type(ct.endDateTime) == "string" and ct.endDateTime or nil,
        campaign_budget_resource_name = budget_rn,
        campaign_budget_id = budget_id,
        campaign_budget_name = type(b.name) == "string" and b.name or nil,
        daily_budget_micros = ads_gaql.format_int64(b.amountMicros),
        budget_delivery_method = type(b.deliveryMethod) == "string" and b.deliveryMethod or nil,
    }
end

local function normalize_campaign_metric(row: any): { [string]: any }?
    if type(row) ~= "table" then return nil end
    local rt = row :: { [string]: any }
    local c = type(rt.campaign) == "table" and (rt.campaign :: { [string]: any }) or nil
    local s = type(rt.segments) == "table" and (rt.segments :: { [string]: any }) or {}
    local m = type(rt.metrics) == "table" and (rt.metrics :: { [string]: any }) or {}
    if not c then return nil end
    local id = ads_gaql.format_int64(c.id)
    if not id or id == "" then return nil end
    local date = type(s.date) == "string" and trim(s.date) or ""
    if date == "" then return nil end
    return {
        campaign_id = id,
        campaign_resource_name = type(c.resourceName) == "string" and c.resourceName or nil,
        campaign_name = type(c.name) == "string" and c.name or nil,
        campaign_status = type(c.status) == "string" and c.status or nil,
        advertising_channel_type = type(c.advertisingChannelType) == "string" and c.advertisingChannelType or nil,
        date = date,
        impressions = ads_gaql.format_int64(m.impressions) or "0",
        clicks = ads_gaql.format_int64(m.clicks) or "0",
        cost_micros = ads_gaql.format_int64(m.costMicros) or "0",
        interactions = ads_gaql.format_int64(m.interactions) or "0",
        conversions = num_or_nil(m.conversions) or 0,
        conversions_value = num_or_nil(m.conversionsValue) or 0,
        ctr = num_or_nil(m.ctr) or 0,
        average_cpc_micros = ads_gaql.format_int64(m.averageCpc)
            or (num_or_nil(m.averageCpc) and string.format("%.0f", num_or_nil(m.averageCpc) :: number) or "0"),
    }
end

local function normalize_ad_group(row: any): { [string]: any }?
    if type(row) ~= "table" then return nil end
    local rt = row :: { [string]: any }
    local ag = type(rt.adGroup) == "table" and (rt.adGroup :: { [string]: any }) or nil
    if not ag then return nil end
    local id = ads_gaql.format_int64(ag.id)
    if not id or id == "" then return nil end
    local c = type(rt.campaign) == "table" and (rt.campaign :: { [string]: any }) or {}
    return {
        ad_group_id = id,
        resource_name = type(ag.resourceName) == "string" and ag.resourceName or nil,
        name = type(ag.name) == "string" and ag.name or nil,
        status = type(ag.status) == "string" and ag.status or nil,
        type = type(ag.type) == "string" and ag.type or nil,
        cpc_bid_micros = ads_gaql.format_int64(ag.cpcBidMicros),
        cpm_bid_micros = ads_gaql.format_int64(ag.cpmBidMicros),
        target_cpa_micros = ads_gaql.format_int64(ag.targetCpaMicros),
        campaign_id = ads_gaql.format_int64(c.id),
        campaign_name = type(c.name) == "string" and c.name or nil,
        campaign_status = type(c.status) == "string" and c.status or nil,
    }
end

local function normalize_keyword(row: any): { [string]: any }?
    if type(row) ~= "table" then return nil end
    local rt = row :: { [string]: any }
    local crit = type(rt.adGroupCriterion) == "table" and (rt.adGroupCriterion :: { [string]: any }) or nil
    if not crit then return nil end
    local id = ads_gaql.format_int64(crit.criterionId)
    if not id or id == "" then return nil end
    local kw = type(crit.keyword) == "table" and (crit.keyword :: { [string]: any }) or {}
    local qi = type(crit.qualityInfo) == "table" and (crit.qualityInfo :: { [string]: any }) or {}
    local ag = type(rt.adGroup) == "table" and (rt.adGroup :: { [string]: any }) or {}
    local c = type(rt.campaign) == "table" and (rt.campaign :: { [string]: any }) or {}
    return {
        criterion_id = id,
        resource_name = type(crit.resourceName) == "string" and crit.resourceName or nil,
        status = type(crit.status) == "string" and crit.status or nil,
        text = type(kw.text) == "string" and kw.text or nil,
        match_type = type(kw.matchType) == "string" and kw.matchType or nil,
        negative = crit.negative == true,
        cpc_bid_micros = ads_gaql.format_int64(crit.cpcBidMicros),
        quality_score = num_or_nil(qi.qualityScore),
        ad_group_id = ads_gaql.format_int64(ag.id),
        ad_group_name = type(ag.name) == "string" and ag.name or nil,
        campaign_id = ads_gaql.format_int64(c.id),
        campaign_name = type(c.name) == "string" and c.name or nil,
    }
end

local function search_customer(ads_ctx: any, customer_id: string, query: string, page_token: string?, deadline: string?): (any?, error?)
    local body: { [string]: any } = { query = query }
    if type(page_token) == "string" and page_token ~= "" then
        body.pageToken = page_token
    end
    return ads_request(ads_ctx, "POST", "/customers/" .. customer_id .. "/googleAds:search", true, false, body, deadline)
end

-- ─── Internal search helper for pullable sources ────────────────────────

function M.search_raw(connection_id: string?, customer_id: any, query: string, page_token: string?, deadline: string?): (any?, error?)
    local ads_ctx, err = M.open_context(connection_id, false)
    if not ads_ctx then return nil, err end
    local cid, cid_err = resolve_customer_id(ads_ctx, customer_id)
    if not cid then return nil, cid_err end

    local res, r_err = search_customer(ads_ctx, cid :: string, query, page_token, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, next_tok = extract_search_results(res.data)
    if not rows then
        return invalid_shape(res.status_code, "googleAds:search results array"), nil
    end
    return {
        success = true,
        customer_id = cid,
        results = rows,
        next_page_token = next_tok,
    }, nil
end

-- ─── Read operations ────────────────────────────────────────────────────

function M.list_accessible_customers(connection_id: string?, _args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = M.open_context(connection_id, false)
    if not ads_ctx then return nil, err end

    local res, r_err = ads_request(ads_ctx, "GET", "/customers:listAccessibleCustomers", false, false, nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local rns = (res.data :: { [string]: any }).resourceNames
    if rns ~= nil and not is_json_array(rns) then
        return invalid_shape(res.status_code, "resourceNames array"), nil
    end
    local allowed_map = ads_ctx.allowed_customer_ids_map
    local cids: { string } = {}
    local filtered_rns: { string } = {}
    for _, rn in ipairs((rns or {}) :: { any }) do
        if type(rn) == "string" then
            local cid = rn:match("^customers/(%d%d%d%d%d%d%d%d%d%d)$")
            if cid and (allowed_map == nil or (allowed_map :: { [string]: boolean })[cid]) then
                cids[#cids + 1] = cid
                filtered_rns[#filtered_rns + 1] = "customers/" .. cid
            end
        end
    end
    return {
        success = true,
        customer_ids = cids,
        resource_names = filtered_rns,
        count = #cids,
    }, nil
end

function M.get_customer(connection_id: string?, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = M.open_context(connection_id, false)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local res, r_err = search_customer(ads_ctx, cid :: string, ads_gaql.build_get_customer_query(), nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows = extract_search_results(res.data)
    if not rows then return invalid_shape(res.status_code, "customer search results"), nil end
    local first = (rows :: { any })[1]
    if not first then
        return { success = false, status_code = 404, error = "Google Ads customer " .. (cid :: string) .. " not found", retryable = false }, nil
    end
    local cust = normalize_customer(first)
    if not cust then return invalid_shape(res.status_code, "customer object"), nil end
    return { success = true, customer_id = cid, customer = cust }, nil
end

function M.list_campaigns(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = ensure_context(connection_id, false)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local query, q_err = ads_gaql.build_list_campaigns_query(a)
    if not query then return nil, q_err end

    local page_token = type(a.page_token) == "string" and trim(a.page_token) ~= "" and trim(a.page_token) or nil
    local res, r_err = search_customer(ads_ctx, cid :: string, query :: string, page_token, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, next_tok = extract_search_results(res.data)
    if not rows then return invalid_shape(res.status_code, "campaign results array"), nil end
    local campaigns: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local norm = normalize_campaign(raw)
        if norm then campaigns[#campaigns + 1] = norm end
    end
    return {
        success = true,
        customer_id = cid,
        campaigns = campaigns,
        count = #campaigns,
        next_page_token = next_tok,
    }, nil
end

function M.get_campaign_metrics(connection_id: string?, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = M.open_context(connection_id, false)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local query, q_err = ads_gaql.build_campaign_metrics_query(a)
    if not query then return nil, q_err end

    local page_token = type(a.page_token) == "string" and trim(a.page_token) ~= "" and trim(a.page_token) or nil
    local res, r_err = search_customer(ads_ctx, cid :: string, query :: string, page_token, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, next_tok = extract_search_results(res.data)
    if not rows then return invalid_shape(res.status_code, "campaign metrics results array"), nil end
    local metrics_rows: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local norm = normalize_campaign_metric(raw)
        if norm then metrics_rows[#metrics_rows + 1] = norm end
    end
    return {
        success = true,
        customer_id = cid,
        start_date = trim(a.start_date),
        end_date = trim(a.end_date),
        metrics = metrics_rows,
        count = #metrics_rows,
        next_page_token = next_tok,
    }, nil
end

function M.list_ad_groups(connection_id: string?, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = M.open_context(connection_id, false)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local query, q_err = ads_gaql.build_list_ad_groups_query(a)
    if not query then return nil, q_err end

    local page_token = type(a.page_token) == "string" and trim(a.page_token) ~= "" and trim(a.page_token) or nil
    local res, r_err = search_customer(ads_ctx, cid :: string, query :: string, page_token, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, next_tok = extract_search_results(res.data)
    if not rows then return invalid_shape(res.status_code, "ad_group results array"), nil end
    local ad_groups: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local norm = normalize_ad_group(raw)
        if norm then ad_groups[#ad_groups + 1] = norm end
    end
    return {
        success = true,
        customer_id = cid,
        ad_groups = ad_groups,
        count = #ad_groups,
        next_page_token = next_tok,
    }, nil
end

function M.list_keywords(connection_id: string?, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = M.open_context(connection_id, false)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local query, q_err = ads_gaql.build_list_keywords_query(a)
    if not query then return nil, q_err end

    local page_token = type(a.page_token) == "string" and trim(a.page_token) ~= "" and trim(a.page_token) or nil
    local res, r_err = search_customer(ads_ctx, cid :: string, query :: string, page_token, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, next_tok = extract_search_results(res.data)
    if not rows then return invalid_shape(res.status_code, "keyword results array"), nil end
    local keywords: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local norm = normalize_keyword(raw)
        if norm then keywords[#keywords + 1] = norm end
    end
    return {
        success = true,
        customer_id = cid,
        keywords = keywords,
        count = #keywords,
        next_page_token = next_tok,
    }, nil
end

function M.run_gaql_query(connection_id: string?, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = M.open_context(connection_id, false)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local valid_query, limit_cap, q_err = ads_gaql.validate_readonly_gaql(a.query, a.page_size)
    if not valid_query then return nil, q_err end

    local page_token = type(a.page_token) == "string" and trim(a.page_token) ~= "" and trim(a.page_token) or nil
    local res, r_err = search_customer(ads_ctx, cid :: string, valid_query :: string, page_token, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, next_tok = extract_search_results(res.data)
    if not rows then return invalid_shape(res.status_code, "googleAds:search results array"), nil end
    local cap = limit_cap or 100
    local out_rows: { any } = rows :: { any }
    local truncated = false
    if #out_rows > cap then
        local sliced: { any } = {}
        for i = 1, cap do sliced[i] = out_rows[i] end
        out_rows = sliced
        truncated = true
    end
    return {
        success = true,
        customer_id = cid,
        query = valid_query,
        results = out_rows,
        count = #out_rows,
        truncated = truncated,
        next_page_token = next_tok,
    }, nil
end

-- ─── Write operations (ACCESS.WRITE + read_write + confirm=true) ────────

local function validate_target_status(raw_status: any, allow_remove: boolean): (string?, error?)
    if type(raw_status) ~= "string" then
        return nil, invalid("status must be 'ENABLED' or 'PAUSED'")
    end
    local st = string.upper(trim(raw_status))
    if st == "ENABLED" or st == "PAUSED" then return st, nil end
    if st == "REMOVED" then
        if allow_remove == true then return "REMOVED", nil end
        return nil, invalid("Setting status to REMOVED is irreversible and requires allow_remove=true in addition to confirm=true")
    end
    return nil, invalid("status must be 'ENABLED' or 'PAUSED' (or 'REMOVED' with allow_remove=true)")
end

local function enforce_budget_cap(ads_ctx: any, amount_micros: string): error?
    if type(ads_ctx.max_daily_budget_micros) == "string" and ads_ctx.max_daily_budget_micros ~= "" then
        if ads_gaql.compare_uint_strings(amount_micros, ads_ctx.max_daily_budget_micros) > 0 then
            return budget_cap_exceeded_error(amount_micros, ads_ctx.max_daily_budget_micros)
        end
    end
    return nil
end

function M.update_campaign_status(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = ensure_context(connection_id, true)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm=true) is required to update a Google Ads campaign status")
    end

    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local camp_id, id_err = ads_gaql.validate_entity_id(a.campaign_id, "campaign_id")
    if not camp_id then return nil, id_err end

    local status, st_err = validate_target_status(a.status, a.allow_remove == true)
    if not status then return nil, st_err end

    local resource_name = "customers/" .. (cid :: string) .. "/campaigns/" .. (camp_id :: string)
    local res, r_err = ads_request(ads_ctx, "POST", "/customers/" .. (cid :: string) .. "/campaigns:mutate", true, true, {
        operations = {
            {
                update = { resourceName = resource_name, status = status },
                updateMask = "status",
            },
        },
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local returned_rn = extract_mutate_resource_name(res.data)
    if not returned_rn then return ambiguous_mutation_shape(res.status_code, "campaign"), nil end
    return {
        success = true,
        customer_id = cid,
        campaign_id = camp_id,
        resource_name = returned_rn,
        status = status,
    }, nil
end

function M.update_campaign_budget(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = ensure_context(connection_id, true)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm=true) is required to update a Google Ads campaign budget")
    end

    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local amount_micros, amt_err = ads_gaql.validate_positive_micros(a.amount_micros, "amount_micros")
    if not amount_micros then return nil, amt_err end

    local cap_err = enforce_budget_cap(ads_ctx, amount_micros :: string)
    if cap_err then return nil, cap_err end

    local budget_rn: string? = nil
    local budget_id: string? = nil
    local resolved_campaign_id: string? = nil

    if a.campaign_budget_id ~= nil and trim(tostring(a.campaign_budget_id)) ~= "" then
        local bid, bid_err = ads_gaql.validate_entity_id(a.campaign_budget_id, "campaign_budget_id")
        if not bid then return nil, bid_err end
        budget_id = bid
        budget_rn = "customers/" .. (cid :: string) .. "/campaignBudgets/" .. (bid :: string)
    elseif a.campaign_id ~= nil and trim(tostring(a.campaign_id)) ~= "" then
        local camp_id, camp_err = ads_gaql.validate_entity_id(a.campaign_id, "campaign_id")
        if not camp_id then return nil, camp_err end
        resolved_campaign_id = camp_id
        local lookup_q, lq_err = ads_gaql.build_list_campaigns_query({ campaign_id = camp_id, include_removed = true, limit = 1 })
        if not lookup_q then return nil, lq_err end
        local l_res, l_err = search_customer(ads_ctx, cid :: string, lookup_q :: string, nil, deadline)
        if not l_res then return nil, l_err end
        if not l_res.success then return l_res, nil end
        local rows = extract_search_results(l_res.data)
        if not rows then return invalid_shape(l_res.status_code, "campaign budget lookup results"), nil end
        local camp = (rows :: { any })[1] and normalize_campaign((rows :: { any })[1]) or nil
        if not camp or type(camp.campaign_budget_resource_name) ~= "string" then
            return {
                success = false,
                status_code = 404,
                error = "Google Ads campaign " .. (camp_id :: string) .. " or its linked campaignBudget was not found",
                retryable = false,
            }, nil
        end
        local valid_rn, parsed_bid, rn_err = ads_gaql.validate_resource_name(
            camp.campaign_budget_resource_name,
            cid :: string,
            "campaignBudgets",
            "campaign_budget"
        )
        if not valid_rn then return nil, rn_err end
        budget_rn = valid_rn
        budget_id = parsed_bid
    else
        return nil, invalid("Either campaign_budget_id or campaign_id is required to update a campaign budget")
    end

    local res, r_err = ads_request(ads_ctx, "POST", "/customers/" .. (cid :: string) .. "/campaignBudgets:mutate", true, true, {
        operations = {
            {
                update = { resourceName = budget_rn, amountMicros = amount_micros },
                updateMask = "amount_micros",
            },
        },
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local returned_rn = extract_mutate_resource_name(res.data)
    if not returned_rn then return ambiguous_mutation_shape(res.status_code, "campaignBudget"), nil end
    return {
        success = true,
        customer_id = cid,
        campaign_id = resolved_campaign_id,
        campaign_budget_id = budget_id,
        resource_name = returned_rn,
        amount_micros = amount_micros,
    }, nil
end

function M.create_campaign_budget(connection_id: string?, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = M.open_context(connection_id, true)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm=true) is required to create a Google Ads campaign budget")
    end

    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local name, name_err = ads_gaql.validate_budget_name(a.name)
    if not name then return nil, name_err end

    local amount_micros, amt_err = ads_gaql.validate_positive_micros(a.amount_micros, "amount_micros")
    if not amount_micros then return nil, amt_err end

    local cap_err = enforce_budget_cap(ads_ctx, amount_micros :: string)
    if cap_err then return nil, cap_err end

    local delivery_method = "STANDARD"
    if a.delivery_method ~= nil then
        if type(a.delivery_method) ~= "string" then
            return nil, invalid("delivery_method must be 'STANDARD'")
        end
        local dm = string.upper(trim(a.delivery_method))
        if dm ~= "STANDARD" then
            return nil, invalid("delivery_method must be 'STANDARD' in Google Ads API v26")
        end
        delivery_method = dm
    end

    local explicitly_shared = a.explicitly_shared == true

    local res, r_err = ads_request(ads_ctx, "POST", "/customers/" .. (cid :: string) .. "/campaignBudgets:mutate", true, true, {
        operations = {
            {
                create = {
                    name = name,
                    amountMicros = amount_micros,
                    deliveryMethod = delivery_method,
                    explicitlyShared = explicitly_shared,
                },
            },
        },
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local returned_rn = extract_mutate_resource_name(res.data)
    if not returned_rn then return ambiguous_mutation_shape(res.status_code, "campaignBudget"), nil end
    local created_id = (returned_rn :: string):match("/campaignBudgets/([0-9]+)$")
    return {
        success = true,
        customer_id = cid,
        campaign_budget_id = created_id,
        resource_name = returned_rn,
        name = name,
        amount_micros = amount_micros,
        delivery_method = delivery_method,
        explicitly_shared = explicitly_shared,
    }, nil
end

function M.update_ad_group_status(connection_id: string?, args: any?, deadline: string?): (any?, error?)
    local ads_ctx, err = M.open_context(connection_id, true)
    if not ads_ctx then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm=true) is required to update a Google Ads ad group status")
    end

    local cid, cid_err = resolve_customer_id(ads_ctx, a.customer_id)
    if not cid then return nil, cid_err end

    local ag_id, id_err = ads_gaql.validate_entity_id(a.ad_group_id, "ad_group_id")
    if not ag_id then return nil, id_err end

    local status, st_err = validate_target_status(a.status, a.allow_remove == true)
    if not status then return nil, st_err end

    local resource_name = "customers/" .. (cid :: string) .. "/adGroups/" .. (ag_id :: string)
    local res, r_err = ads_request(ads_ctx, "POST", "/customers/" .. (cid :: string) .. "/adGroups:mutate", true, true, {
        operations = {
            {
                update = { resourceName = resource_name, status = status },
                updateMask = "status",
            },
        },
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local returned_rn = extract_mutate_resource_name(res.data)
    if not returned_rn then return ambiguous_mutation_shape(res.status_code, "adGroup"), nil end
    return {
        success = true,
        customer_id = cid,
        ad_group_id = ag_id,
        resource_name = returned_rn,
        status = status,
    }, nil
end

return M

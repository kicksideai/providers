-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped DocuSign eSignature REST API v2.1 service enforcing:
-- * authenticated caller actor & component READ/WRITE ACLs
-- * zero trust in user-writable public_meta (verifies impl_id via component
--   service and OAuth provider/state strictly via opened:get_info({}))
-- * fail-closed workspace settings reads from kickside.settings:settings
-- * regional base_uri & account_id resolution via /oauth/userinfo
-- * server-side read_only refusal, confirm=true write guardrails, and
--   allowed_recipient_domains enforcement before HTTP dispatch
-- * secret-isolated Connect HMAC-SHA256 webhook verification

local security = require("security")
local contract = require("contract")
local time = require("time")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")
local webhook_lib = require("webhook_lib")

local M = {}
M._component = component
M._api = api
M._contract = contract
M._security = security

local MANUAL_IMPL_ID = "kickside.docusign.connection:connection"
local OAUTH_IMPL_ID = "kickside.oauth:oauth_connection"
local OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
local COMPONENT_SERVICE_CONTRACT = "kickside.component:component_service"
local SETTINGS_CONTRACT = "kickside.settings:settings"
local SETTINGS_NAMESPACE = "kickside.docusign.oauth"

local MAX_PAGE_COUNT = 100
local DEFAULT_PAGE_COUNT = 25
local DEFAULT_LOOKBACK_SECONDS = 30 * 24 * 60 * 60

local OAUTH_PROVIDER_ENVS: { [string]: string } = {
    docusign = "production",
    ["docusign-demo"] = "demo",
}

-- All 11 DocuSign eSignature REST API v2.1 recipient groups.
local RECIPIENT_GROUPS: { { string } } = {
    { "signers", "signer" },
    { "carbonCopies", "carbon_copy" },
    { "certifiedDeliveries", "certified_delivery" },
    { "inPersonSigners", "in_person_signer" },
    { "agents", "agent" },
    { "editors", "editor" },
    { "intermediaries", "intermediary" },
    { "witnesses", "witness" },
    { "notaries", "notary" },
    { "seals", "seal" },
    { "notaryWitnesses", "notary_witness" },
}

local VALID_ENVELOPE_STATUSES: { [string]: boolean } = {
    created = true,
    sent = true,
    delivered = true,
    signed = true,
    completed = true,
    declined = true,
    voided = true,
    deleted = true,
}

local VALID_CREATE_STATUSES: { [string]: boolean } = {
    created = true,
    sent = true,
}

local REJECTED_OAUTH_STATES: { [string]: boolean } = {
    needs_reauth = true,
    disabled = true,
    revoked = true,
    error = true,
    expired = true,
}

-- Webhook HMAC verification does not use the OAuth access token, so
-- needs_reauth/expired connections may still verify incoming DocuSign Connect
-- webhooks while disabled/revoked/error connections are still rejected.
local REJECTED_WEBHOOK_OAUTH_STATES: { [string]: boolean } = {
    disabled = true,
    revoked = true,
    error = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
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

local function invalid_response(status_code: any, msg: string): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status_code) or 200,
        error_code = "invalid_response",
        error_kind = "invalid_response",
        error = msg,
        message = msg,
        retryable = true,
    }
end

local function domain_not_allowed_error(domain: string): error
    return errors.new({
        kind = errors.PERMISSION_DENIED,
        details = {
            reason = "recipient_domain_not_allowed",
            domain = domain,
        },
        message = "Recipient email domain is not permitted by allowed_recipient_domains: " .. domain,
    })
end

local function require_actor_and_scope(): (any?, any?, error?)
    local sec = M._security
    local actor = sec.actor()
    if not actor then
        return nil, nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "DocuSign requires an authenticated caller" })
    end
    local scope = sec.scope()
    if not scope then
        return nil, nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "DocuSign requires an active security scope" })
    end
    return actor, scope, nil
end

-- Reads workspace defaults strictly from kickside.settings:settings:get_namespace.
-- Fails CLOSED with retryable errors.UNAVAILABLE on any error (never silent fail-open).
local function read_workspace_settings(actor: any, scope: any): ({ [string]: any }?, error?)
    local ctr = M._contract
    local def, def_err = ctr.get(SETTINGS_CONTRACT)
    if def_err or not def then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "DocuSign workspace settings contract unavailable: " .. tostring(def_err),
        })
    end
    local inst, open_err = (def :: any):with_actor(actor):with_scope(scope):open()
    if open_err or not inst then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Failed to open DocuSign workspace settings: " .. tostring(open_err),
        })
    end
    local res, call_err = (inst :: any):get_namespace({ namespace = SETTINGS_NAMESPACE })
    if call_err then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Failed to read DocuSign workspace settings: " .. tostring(call_err),
        })
    end
    if type(res) ~= "table" or res.success ~= true or type(res.values) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "DocuSign workspace settings returned an error: " .. tostring(type(res) == "table" and res.error or "invalid response"),
        })
    end
    return res.values :: { [string]: any }, nil
end

-- Resolves the authoritative component impl_id and access via component_service
-- (never trusting user-writable public_meta).
local function resolve_component_impl(connection_id: string, required_access: number, actor: any, scope: any): (string?, error?)
    if M._resolve_impl_id then
        return M._resolve_impl_id(connection_id, required_access)
    end
    local ctr = M._contract
    local def, def_err = ctr.get(COMPONENT_SERVICE_CONTRACT)
    if def_err or not def then
        if is_transient_error(def_err) then
            return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "Component service unavailable" })
        end
        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "Component service unavailable: " .. tostring(def_err) })
    end
    local svc, open_err = (def :: any):with_actor(actor):with_scope(scope):open()
    if open_err or not svc then
        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "Failed to open component service: " .. tostring(open_err) })
    end
    local res, call_err = (svc :: any):get_access_context({
        component_id = connection_id,
        access_mask = required_access,
        include_context = false,
    })
    if call_err then
        if is_transient_error(call_err) then
            return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "Component access check temporarily unavailable" })
        end
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "DocuSign connection not found or inaccessible" })
    end
    if type(res) ~= "table" or res.success ~= true then
        local rk = type(res) == "table" and res.kind or nil
        if rk == errors.UNAVAILABLE or rk == errors.TIMEOUT or rk == errors.INTERNAL then
            return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "Component access check temporarily unavailable" })
        end
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "DocuSign connection not found or inaccessible" })
    end
    if res.deleting_at ~= nil then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "DocuSign connection is being deleted" })
    end
    if type(res.impl_id) ~= "string" or res.impl_id == "" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "DocuSign connection not found or inaccessible" })
    end
    return res.impl_id, nil
end

local function parse_environment(raw: any): (string?, error?)
    if raw == nil or raw == "" then return "production", nil end
    if raw == "production" or raw == "demo" then return raw, nil end
    return nil, errors.new({ kind = errors.INVALID, message = "DocuSign environment must be 'production' or 'demo'" })
end

local function parse_access_mode(raw: any): (string?, error?)
    if raw == nil or raw == "" then return "read_only", nil end
    if raw == "read_only" or raw == "read_write" then return raw, nil end
    return nil, errors.new({ kind = errors.INVALID, message = "DocuSign access_mode must be 'read_only' or 'read_write'" })
end

-- Loads and authenticates a DocuSign connection (manual OR OAuth) without ever
-- reading user-writable public_meta.
local function load_connection(connection_id: any, write: boolean, webhook_only: boolean?): (any?, error?)
    local actor, scope, auth_err = require_actor_and_scope()
    if auth_err then return nil, auth_err end
    if type(connection_id) ~= "string" or trim(connection_id) == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "DocuSign connection_id is required" })
    end
    local cid = trim(connection_id)
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ

    local impl_id, impl_err = resolve_component_impl(cid, required, actor, scope)
    if impl_err then return nil, impl_err end

    if impl_id == MANUAL_IMPL_ID then
        local rctx, ctx_err = cmp.get_runtime_context(cid, required)
        if ctx_err then
            if is_transient_error(ctx_err) then
                return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "DocuSign connection context temporarily unavailable" })
            end
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "DocuSign connection not found or inaccessible" })
        end
        if type(rctx) ~= "table" then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "DocuSign connection not found or inaccessible" })
        end
        local cfg = rctx :: { [string]: any }
        local token = type(cfg.access_token) == "string" and trim(cfg.access_token) or ""
        if not webhook_only and token == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "DocuSign connection is missing access_token" })
        end
        local env_name, env_err = parse_environment(cfg.environment)
        if env_err then return nil, env_err end
        local access_mode, am_err = parse_access_mode(cfg.access_mode)
        if am_err then return nil, am_err end
        if write and access_mode ~= "read_write" then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "DocuSign connection is configured in read-only mode" })
        end
        local timeout_sec, to_err = url_guard.validate_timeout_seconds(cfg.timeout_seconds)
        if to_err then return nil, to_err end
        local allowed_domains, dom_err = url_guard.parse_allowed_recipient_domains(cfg.allowed_recipient_domains)
        if dom_err then return nil, dom_err end

        local account_id: string? = nil
        if type(cfg.account_id) == "string" and trim(cfg.account_id) ~= "" then
            local aid, aid_err = url_guard.validate_id(cfg.account_id, "account_id")
            if aid_err then return nil, aid_err end
            account_id = aid
        end
        local base_uri: string? = nil
        if type(cfg.base_uri) == "string" and trim(cfg.base_uri) ~= "" then
            local bu, bu_err = url_guard.validate_base_uri(cfg.base_uri)
            if bu_err then return nil, bu_err end
            base_uri = bu
        end
        local connect_hmac_key = type(cfg.connect_hmac_key) == "string" and cfg.connect_hmac_key or ""

        return {
            component_id = cid,
            connection_id = cid,
            auth_kind = "manual",
            access_token = token,
            environment = env_name,
            account_id = account_id,
            base_uri = base_uri,
            access_mode = access_mode,
            allowed_recipient_domains = allowed_domains,
            timeout_seconds = timeout_sec,
            connect_hmac_key = connect_hmac_key,
        }, nil
    end

    if impl_id == OAUTH_IMPL_ID then
        local opened, open_err = cmp.open(cid, required, OAUTH_CONTRACT)
        if open_err or not opened then
            if is_transient_error(open_err) then
                return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "DocuSign OAuth connection temporarily unavailable" })
            end
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "DocuSign connection not found or inaccessible" })
        end

        -- Authoritatively verify provider and connection_state via get_info({})
        -- (NEVER trusting user-writable public_meta).
        local info, info_err = (opened :: any):get_info({})
        if info_err then
            if is_transient_error(info_err) then
                return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "DocuSign OAuth info temporarily unavailable" })
            end
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Failed to verify DocuSign OAuth connection" })
        end
        if type(info) ~= "table" or (type(info.error) == "string" and info.error ~= "") then
            return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "DocuSign OAuth connection info unavailable" })
        end
        local oauth_env = type(info.provider) == "string" and OAUTH_PROVIDER_ENVS[info.provider] or nil
        if not oauth_env then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "DocuSign connection not found or inaccessible" })
        end
        local state = type(info.connection_state) == "string" and info.connection_state or ""
        local rejected_states = webhook_only and REJECTED_WEBHOOK_OAUTH_STATES or REJECTED_OAUTH_STATES
        if state == "" or rejected_states[state] then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "DocuSign OAuth connection requires re-authorization (state: " .. (state ~= "" and state or "unknown") .. ")",
                details = { code = "needs_reauth", connection_state = state },
            })
        end

        -- Read workspace defaults strictly from kickside.settings:settings (fail closed!).
        local ws, ws_err = read_workspace_settings(actor, scope)
        if ws_err or not ws then return nil, ws_err end

        -- Environment is derived authoritatively from the connected OAuth provider
        -- ("docusign" -> production, "docusign-demo" -> demo) so /oauth/userinfo can
        -- never contradict the OAuth authorization/token endpoints.
        local env_name = oauth_env
        local access_mode, am_err = parse_access_mode(ws.access_mode)
        if am_err then return nil, am_err end
        if write and access_mode ~= "read_write" then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "DocuSign workspace is configured in read-only mode" })
        end
        local timeout_sec, to_err = url_guard.validate_timeout_seconds(ws.timeout_seconds)
        if to_err then return nil, to_err end
        local allowed_domains, dom_err = url_guard.parse_allowed_recipient_domains(ws.allowed_recipient_domains)
        if dom_err then return nil, dom_err end

        local account_setting_key = env_name == "demo" and "demo_default_account_id" or "default_account_id"
        local raw_default_account = ws[account_setting_key]
        local account_id: string? = nil
        if type(raw_default_account) == "string" and trim(raw_default_account) ~= "" then
            local aid, aid_err = url_guard.validate_id(raw_default_account, account_setting_key)
            if aid_err then return nil, aid_err end
            account_id = aid
        end
        local hmac_setting_key = env_name == "demo" and "demo_connect_hmac_key" or "connect_hmac_key"
        local connect_hmac_key = type(ws[hmac_setting_key]) == "string" and ws[hmac_setting_key] or ""

        local token = ""
        if not webhook_only then
            local tok_res, tok_err = (opened :: any):get_access_token({})
            if tok_err then
                if is_transient_error(tok_err) then
                    return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "DocuSign OAuth token temporarily unavailable" })
                end
                return nil, errors.new({
                    kind = errors.PERMISSION_DENIED,
                    message = "DocuSign OAuth token retrieval failed; reconnect the account",
                    details = { code = "needs_reauth" },
                })
            end
            if type(tok_res) ~= "table" or tok_res.success ~= true or tok_res.is_expired == true
                or type(tok_res.access_token) ~= "string" or trim(tok_res.access_token) == "" then
                return nil, errors.new({
                    kind = errors.PERMISSION_DENIED,
                    message = "DocuSign OAuth connection requires re-authorization",
                    details = { code = "needs_reauth" },
                })
            end
            token = tok_res.access_token
        end

        return {
            component_id = cid,
            connection_id = cid,
            auth_kind = "oauth",
            oauth = opened,
            access_token = token,
            environment = env_name,
            account_id = account_id,
            base_uri = nil,
            access_mode = access_mode,
            allowed_recipient_domains = allowed_domains,
            timeout_seconds = timeout_sec,
            connect_hmac_key = connect_hmac_key,
        }, nil
    end

    -- Fail closed for any foreign or unexpected component impl_id.
    return nil, errors.new({ kind = errors.NOT_FOUND, message = "DocuSign connection not found or inaccessible" })
end

-- Resolves DocuSign account_id and regional base_uri from /oauth/userinfo when
-- not both explicitly provided on a manual connection.
local function resolve_account_context(conn: any, deadline: string?): (any?, any?, error?)
    if type(conn.account_id) == "string" and conn.account_id ~= ""
        and type(conn.base_uri) == "string" and conn.base_uri ~= "" then
        return conn, nil, nil
    end

    local res, err = M._api.get_userinfo(conn, deadline)
    if err then return nil, nil, err end
    if type(res) ~= "table" or res.success ~= true then
        return nil, res, nil
    end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    local accounts = data.accounts
    if not is_json_array(accounts) or #(accounts :: { any }) == 0 then
        return nil, invalid_response(res.status_code, "DocuSign /oauth/userinfo returned no accounts"), nil
    end

    local wanted_id = type(conn.account_id) == "string" and conn.account_id ~= "" and conn.account_id or nil
    local matched: { [string]: any }? = nil
    local all_accounts: { { account_id: string, account_name: string?, base_uri: string, is_default: boolean } } = {}

    for _, raw in ipairs(accounts :: { any }) do
        if type(raw) == "table" then
            local a = raw :: { [string]: any }
            local raw_id = type(a.account_id) == "string" and trim(a.account_id) or ""
            local raw_uri = type(a.base_uri) == "string" and trim(a.base_uri) or ""
            if raw_id ~= "" and raw_uri ~= "" then
                local clean_id, id_err = url_guard.validate_id(raw_id, "account_id")
                local clean_uri, uri_err = url_guard.validate_base_uri(raw_uri)
                if clean_id and clean_uri then
                    all_accounts[#all_accounts + 1] = {
                        account_id = clean_id :: string,
                        account_name = type(a.account_name) == "string" and a.account_name or nil,
                        base_uri = clean_uri :: string,
                        is_default = a.is_default == true,
                    }
                    if wanted_id then
                        if clean_id == wanted_id then
                            matched = a
                        end
                    elseif a.is_default == true and not matched then
                        matched = a
                    end
                elseif wanted_id and raw_id == wanted_id then
                    -- Fail closed if the explicitly requested account has an invalid base_uri or id.
                    return nil, nil, uri_err or id_err
                elseif not wanted_id and a.is_default == true then
                    -- Fail closed if the default account has an invalid base_uri (e.g. SSRF).
                    return nil, nil, uri_err or id_err
                end
            end
        end
    end

    if not matched then
        if wanted_id then
            return nil, nil, errors.new({
                kind = errors.NOT_FOUND,
                message = "Configured DocuSign account_id was not found in /oauth/userinfo: " .. wanted_id,
            })
        end
        return nil, nil, errors.new({
            kind = errors.INVALID,
            message = "DocuSign /oauth/userinfo has no default account; configure account_id explicitly",
        })
    end

    local resolved_id, id_err = url_guard.validate_id(matched.account_id, "account_id")
    if not resolved_id then return nil, nil, id_err end
    local resolved_uri, uri_err = url_guard.validate_base_uri(matched.base_uri)
    if not resolved_uri then return nil, nil, uri_err end

    -- If caller explicitly configured base_uri on a manual connection, keep it;
    -- otherwise adopt the strictly validated base_uri from /oauth/userinfo.
    conn.account_id = resolved_id
    if type(conn.base_uri) ~= "string" or conn.base_uri == "" then
        conn.base_uri = resolved_uri
    end
    conn.userinfo_accounts = all_accounts
    conn.userinfo_user = {
        sub = type(data.sub) == "string" and data.sub or nil,
        name = type(data.name) == "string" and data.name or nil,
        email = type(data.email) == "string" and data.email or nil,
    }
    return conn, nil, nil
end

-- Validates connection access and resolves account_id + base_uri (used by sink
-- and connection validation paths).
function M.validate_connection(connection_id: any, write: boolean, deadline: string?): (any?, any?, error?)
    local conn, err = load_connection(connection_id, write, false)
    if not conn then return nil, nil, err end
    return resolve_account_context(conn, deadline)
end

local function parse_count(raw: any, default_val: number): (number?, error?)
    if raw == nil then return default_val, nil end
    local n = tonumber(raw)
    if type(n) ~= "number" or n ~= n or n ~= math.floor(n) or n < 1 or n > MAX_PAGE_COUNT then
        return nil, errors.new({ kind = errors.INVALID, message = "count must be an integer between 1 and " .. tostring(MAX_PAGE_COUNT) })
    end
    return math.floor(n), nil
end

local function parse_start_position(raw: any): (number?, error?)
    if raw == nil then return nil, nil end
    local n = tonumber(raw)
    if type(n) ~= "number" or n ~= n or n ~= math.floor(n) or n < 0 then
        return nil, errors.new({ kind = errors.INVALID, message = "start_position must be a non-negative integer" })
    end
    return math.floor(n), nil
end

local function normalize_account(data: any, conn: any): { [string]: any }
    local d = type(data) == "table" and (data :: { [string]: any }) or {}
    return {
        account_id = type(d.accountIdGuid) == "string" and d.accountIdGuid or conn.account_id,
        account_name = type(d.accountName) == "string" and d.accountName or nil,
        base_uri = conn.base_uri,
        plan_name = type(d.planName) == "string" and d.planName or nil,
        billing_period_end_date = type(d.billingPeriodEndDate) == "string" and d.billingPeriodEndDate or nil,
        distributor_code = type(d.distributorCode) == "string" and d.distributorCode or nil,
        created_date = type(d.createdDate) == "string" and d.createdDate or nil,
    }
end

local function normalize_template(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local owner = type(r.owner) == "table" and (r.owner :: { [string]: any }) or {}
    return {
        template_id = type(r.templateId) == "string" and r.templateId or "",
        name = type(r.name) == "string" and r.name or "",
        description = type(r.description) == "string" and r.description or nil,
        shared = type(r.shared) == "string" and r.shared or nil,
        folder_name = type(r.folderName) == "string" and r.folderName or nil,
        folder_id = type(r.folderId) == "string" and r.folderId or nil,
        created = type(r.created) == "string" and r.created or nil,
        last_modified = type(r.lastModified) == "string" and r.lastModified or nil,
        page_count = tonumber(r.pageCount),
        owner_name = type(owner.userName) == "string" and owner.userName or nil,
        owner_email = type(owner.email) == "string" and owner.email or nil,
        email_subject = type(r.emailSubject) == "string" and r.emailSubject or nil,
    }
end

local function normalize_envelope(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local sender = type(r.sender) == "table" and (r.sender :: { [string]: any }) or {}
    return {
        envelope_id = type(r.envelopeId) == "string" and r.envelopeId or "",
        status = type(r.status) == "string" and r.status or nil,
        email_subject = type(r.emailSubject) == "string" and r.emailSubject or nil,
        email_blurb = type(r.emailBlurb) == "string" and r.emailBlurb or nil,
        created_date_time = type(r.createdDateTime) == "string" and r.createdDateTime or nil,
        sent_date_time = type(r.sentDateTime) == "string" and r.sentDateTime or nil,
        delivered_date_time = type(r.deliveredDateTime) == "string" and r.deliveredDateTime or nil,
        completed_date_time = type(r.completedDateTime) == "string" and r.completedDateTime or nil,
        voided_date_time = type(r.voidedDateTime) == "string" and r.voidedDateTime or nil,
        voided_reason = type(r.voidedReason) == "string" and r.voidedReason or nil,
        status_changed_date_time = type(r.statusChangedDateTime) == "string" and r.statusChangedDateTime or nil,
        last_modified_date_time = type(r.lastModifiedDateTime) == "string" and r.lastModifiedDateTime or nil,
        sender_name = type(sender.userName) == "string" and sender.userName or nil,
        sender_email = type(sender.email) == "string" and sender.email or nil,
        envelope_uri = type(r.envelopeUri) == "string" and r.envelopeUri or nil,
    }
end

local function normalize_recipient(row: any, role_type: string): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local email = type(r.email) == "string" and trim(r.email) ~= "" and r.email or nil
    local host_email = type(r.hostEmail) == "string" and trim(r.hostEmail) ~= "" and r.hostEmail or nil
    local signer_email = type(r.signerEmail) == "string" and trim(r.signerEmail) ~= "" and r.signerEmail or nil
    return {
        recipient_type = role_type,
        recipient_id = type(r.recipientId) == "string" and r.recipientId or nil,
        role_name = type(r.roleName) == "string" and r.roleName or nil,
        name = type(r.name) == "string" and r.name or nil,
        email = email or host_email or signer_email,
        host_email = host_email,
        signer_email = signer_email,
        status = type(r.status) == "string" and r.status or nil,
        routing_order = r.routingOrder ~= nil and tostring(r.routingOrder) or nil,
        signed_date_time = type(r.signedDateTime) == "string" and r.signedDateTime or nil,
        delivered_date_time = type(r.deliveredDateTime) == "string" and r.deliveredDateTime or nil,
        declined_reason = type(r.declinedReason) == "string" and r.declinedReason or nil,
    }
end

local function normalize_document(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        document_id = type(r.documentId) == "string" and r.documentId or "",
        name = type(r.name) == "string" and r.name or "",
        type = type(r.type) == "string" and r.type or nil,
        order = r.order ~= nil and tostring(r.order) or nil,
        pages = tonumber(r.pages) or (type(r.pages) == "table" and #(r.pages :: { any }) or nil),
        uri = type(r.uri) == "string" and r.uri or nil,
    }
end

local function extract_paging(data: { [string]: any }): { [string]: any }
    local result_set_size = tonumber(data.resultSetSize) or 0
    local start_pos = tonumber(data.startPosition) or 0
    local end_pos = tonumber(data.endPosition)
    local total_set_size = tonumber(data.totalSetSize) or 0
    local next_start: number? = nil
    if end_pos ~= nil and result_set_size > 0 and (end_pos + 1) < total_set_size then
        next_start = math.floor(end_pos + 1)
    elseif result_set_size > 0 and (start_pos + result_set_size) < total_set_size then
        next_start = math.floor(start_pos + result_set_size)
    end
    return {
        result_set_size = math.floor(result_set_size),
        start_position = math.floor(start_pos),
        end_position = end_pos and math.floor(end_pos) or nil,
        total_set_size = math.floor(total_set_size),
        next_start_position = next_start,
    }
end

local function check_recipient_emails_allowed(conn: any, emails: { string }): error?
    local allowed = conn.allowed_recipient_domains
    for i, raw_email in ipairs(emails) do
        local _, domain, e_err = url_guard.validate_email(raw_email, "recipient[" .. tostring(i) .. "].email")
        if e_err then return e_err end
        if allowed and not allowed[domain :: string] then
            return domain_not_allowed_error(domain :: string)
        end
    end
    return nil
end

local function check_recipients_table_allowed(
    conn: any,
    rec_data: any,
    overridden_roles: { [string]: boolean }?,
    require_non_empty: boolean
): error?
    if type(rec_data) ~= "table" then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "DocuSign recipients payload is malformed while allowed_recipient_domains is active",
        })
    end
    local d = rec_data :: { [string]: any }
    local emails: { string } = {}
    local verified_rows = 0
    local role_match_counts: { [string]: number } = {}

    for _, group in ipairs(RECIPIENT_GROUPS) do
        local group_key = group[1]
        local list = d[group_key]
        if list ~= nil then
            if not is_json_array(list) then
                return errors.new({
                    kind = errors.PERMISSION_DENIED,
                    message = "DocuSign recipient group " .. group_key .. " is not a JSON array while allowed_recipient_domains is active",
                })
            end
            for _, row in ipairs(list :: { any }) do
                if type(row) ~= "table" then
                    return errors.new({
                        kind = errors.PERMISSION_DENIED,
                        message = "Envelope recipient entry in " .. group_key .. " is malformed while allowed_recipient_domains is active",
                    })
                end
                local r = row :: { [string]: any }
                local role_name = type(r.roleName) == "string" and trim(r.roleName) or ""
                if overridden_roles ~= nil and role_name ~= "" and overridden_roles[role_name] == true then
                    role_match_counts[role_name] = (role_match_counts[role_name] or 0) + 1
                    if role_match_counts[role_name] > 1 then
                        return errors.new({
                            kind = errors.PERMISSION_DENIED,
                            message = "DocuSign template defines duplicate recipient roleName '" .. role_name .. "' while allowed_recipient_domains is active",
                        })
                    end
                end
                local has_host_email = type(r.hostEmail) == "string" and trim(r.hostEmail) ~= ""
                local is_overridden = overridden_roles ~= nil
                    and role_name ~= ""
                    and overridden_roles[role_name] == true
                    and group_key ~= "inPersonSigners"
                    and group_key ~= "seals"
                    and not has_host_email

                if is_overridden then
                    verified_rows = verified_rows + 1
                else
                    local row_emails = 0
                    for _, email_field in ipairs({ "email", "hostEmail", "signerEmail" }) do
                        local raw_val = r[email_field]
                        if raw_val ~= nil then
                            if type(raw_val) ~= "string" then
                                return errors.new({
                                    kind = errors.PERMISSION_DENIED,
                                    message = "Envelope recipient " .. email_field .. " is invalid while allowed_recipient_domains is active",
                                })
                            end
                            if trim(raw_val) ~= "" then
                                emails[#emails + 1] = raw_val
                                row_emails = row_emails + 1
                            end
                        end
                    end
                    if row_emails == 0 then
                        return errors.new({
                            kind = errors.PERMISSION_DENIED,
                            message = "Envelope recipient in " .. group_key .. " has no verifiable email address while allowed_recipient_domains is active",
                        })
                    end
                    verified_rows = verified_rows + 1
                end
            end
        end
    end

    if d.recipientCount ~= nil then
        local declared = tonumber(d.recipientCount)
        if type(declared) ~= "number" or declared ~= declared or declared ~= math.floor(declared) or declared < 0 or declared > verified_rows then
            return errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "DocuSign recipientCount (" .. tostring(d.recipientCount) .. ") exceeds verified recipients (" .. tostring(verified_rows) .. ") while allowed_recipient_domains is active",
            })
        end
    end

    if require_non_empty and #emails == 0 then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Envelope has no verifiable recipient emails while allowed_recipient_domains is active",
        })
    end
    if #emails > 0 then
        return check_recipient_emails_allowed(conn, emails)
    end
    return nil
end

local function check_envelope_recipients_allowed(conn: any, envelope_id: string, deadline: string?): (any?, error?)
    if not conn.allowed_recipient_domains then
        return { success = true }, nil
    end
    local rres, rerr = M._api.list_recipients(conn, envelope_id, deadline)
    if rerr then return nil, rerr end
    if type(rres) ~= "table" or rres.success ~= true then
        return rres, nil
    end
    if type(rres.data) ~= "table" then
        return invalid_response(rres.status_code, "DocuSign list_recipients returned unexpected response shape"), nil
    end
    local allow_err = check_recipients_table_allowed(conn, rres.data, nil, true)
    if allow_err then return nil, allow_err end
    return { success = true }, nil
end

local function check_template_recipients_allowed(
    conn: any,
    template_id: string,
    overridden_roles: { [string]: boolean },
    deadline: string?
): (any?, error?)
    if not conn.allowed_recipient_domains then
        return { success = true }, nil
    end
    local tres, terr = M._api.get_template(conn, template_id, deadline)
    if terr then return nil, terr end
    if type(tres) ~= "table" or tres.success ~= true then
        return tres, nil
    end
    if type(tres.data) ~= "table" then
        return invalid_response(tres.status_code, "DocuSign get_template returned unexpected response shape"), nil
    end
    local tpl_data = tres.data :: { [string]: any }
    local email_settings = tpl_data.emailSettings
    if email_settings ~= nil then
        if type(email_settings) ~= "table" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "DocuSign template emailSettings is malformed while allowed_recipient_domains is active",
            })
        end
        local bcc_list = (email_settings :: { [string]: any }).bccEmailAddresses
        if bcc_list ~= nil then
            if not is_json_array(bcc_list) then
                return nil, errors.new({
                    kind = errors.PERMISSION_DENIED,
                    message = "DocuSign template bccEmailAddresses is not a JSON array while allowed_recipient_domains is active",
                })
            end
            local bcc_emails: { string } = {}
            for _, entry in ipairs(bcc_list :: { any }) do
                local addr: any = nil
                if type(entry) == "table" then
                    addr = (entry :: { [string]: any }).email
                elseif type(entry) == "string" then
                    addr = entry
                end
                if type(addr) ~= "string" or trim(addr) == "" then
                    return nil, errors.new({
                        kind = errors.PERMISSION_DENIED,
                        message = "DocuSign template bccEmailAddresses contains an invalid entry while allowed_recipient_domains is active",
                    })
                end
                bcc_emails[#bcc_emails + 1] = addr
            end
            if #bcc_emails > 0 then
                local bcc_err = check_recipient_emails_allowed(conn, bcc_emails)
                if bcc_err then return nil, bcc_err end
            end
        end
    end

    local rec = tpl_data.recipients
    if rec == nil then
        return { success = true }, nil
    end
    local allow_err = check_recipients_table_allowed(conn, rec, overridden_roles, false)
    if allow_err then return nil, allow_err end
    return { success = true }, nil
end

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, fail_res, err = M.validate_connection(connection_id, false, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local res, a_err = M._api.get_account(conn, deadline)
    if a_err then return nil, a_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    local account = normalize_account(res.data, conn)
    if type(account.account_id) ~= "string" or account.account_id == "" then
        return invalid_response(res.status_code, "DocuSign get_account returned unexpected response shape"), nil
    end

    local out: { [string]: any } = {
        success = true,
        account = account,
        account_id = conn.account_id,
        base_uri = conn.base_uri,
        environment = conn.environment,
        access_mode = conn.access_mode,
        domain_restricted = conn.allowed_recipient_domains ~= nil,
    }
    -- Only report webhook_configured for manual connections whose private_context
    -- carries connect_hmac_key. OAuth test_connection runs with least-privilege
    -- settings_read (not settings_admin_read), so admin-scoped connect_hmac_key
    -- is intentionally omitted rather than falsely reported as false.
    if conn.auth_kind == "manual" then
        out.webhook_configured = conn.connect_hmac_key ~= ""
    end
    return out, nil
end

function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local start_pos = 0
    if a.cursor ~= nil and trim(tostring(a.cursor)) ~= "" then
        local sp, sp_err = parse_start_position(a.cursor)
        if sp_err then return nil, sp_err end
        start_pos = sp :: number
    elseif a.start_position ~= nil then
        local sp, sp_err = parse_start_position(a.start_position)
        if sp_err then return nil, sp_err end
        start_pos = sp :: number
    end
    local count, c_err = parse_count(a.limit or a.count, 50)
    if c_err then return nil, c_err end

    local conn, fail_res, err = M.validate_connection(connection_id, false, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local resources: { any } = {}
    -- On first page, include the active DocuSign account (and any userinfo accounts)
    -- as selectable resources; fail closed on account lookup failure (zero silent swallowing).
    if start_pos == 0 then
        local acct_res, acct_err = M._api.get_account(conn, deadline)
        if acct_err then return nil, acct_err end
        if type(acct_res) ~= "table" or acct_res.success ~= true then return acct_res, nil end
        local acct = normalize_account(acct_res.data, conn)
        resources[#resources + 1] = {
            type = "docusign_account",
            id = acct.account_id,
            name = acct.account_name or acct.account_id,
            icon = "tabler:writing-sign",
            selectable = true,
            base_uri = conn.base_uri,
        }
    end

    local tpl_res, tpl_err = M._api.list_templates(conn, {
        count = count,
        start_position = start_pos,
    }, deadline)
    if tpl_err then return nil, tpl_err end
    if type(tpl_res) ~= "table" or tpl_res.success ~= true then return tpl_res, nil end
    if type(tpl_res.data) ~= "table" then
        return invalid_response(tpl_res.status_code, "DocuSign list_templates returned unexpected response shape"), nil
    end
    local data = tpl_res.data :: { [string]: any }
    local rows = data.envelopeTemplates
    if rows ~= nil and not is_json_array(rows) then
        return invalid_response(tpl_res.status_code, "DocuSign list_templates envelopeTemplates must be an array"), nil
    end
    for _, row in ipairs((rows or {}) :: { any }) do
        if type(row) == "table" then
            local t = normalize_template(row)
            if t.template_id ~= "" then
                resources[#resources + 1] = {
                    type = "docusign_template",
                    id = t.template_id,
                    name = t.name ~= "" and t.name or t.template_id,
                    icon = "tabler:file-text",
                    parent_id = conn.account_id,
                    selectable = true,
                    last_modified = t.last_modified,
                }
            end
        end
    end

    local paging = extract_paging(data)
    return {
        success = true,
        account_id = conn.account_id,
        resources = resources,
        next_cursor = paging.next_start_position ~= nil and tostring(paging.next_start_position) or nil,
    }, nil
end

function M.get_account(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, fail_res, err = M.validate_connection(connection_id, false, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end
    local res, a_err = M._api.get_account(conn, deadline)
    if a_err then return nil, a_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    local acct = normalize_account(res.data, conn)
    if type(acct.account_id) ~= "string" or acct.account_id == "" then
        return invalid_response(res.status_code, "DocuSign get_account returned unexpected response shape"), nil
    end
    return { success = true, account = acct }, nil
end

function M.list_templates(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local count, c_err = parse_count(a.count or a.limit, DEFAULT_PAGE_COUNT)
    if c_err then return nil, c_err end
    local start_pos, sp_err = parse_start_position(a.start_position)
    if sp_err then return nil, sp_err end
    local search_text, st_err = url_guard.opt_string(a.search_text, "search_text", 256)
    if st_err then return nil, st_err end
    local folder_ids, fi_err = url_guard.opt_string(a.folder_ids, "folder_ids", 256)
    if fi_err then return nil, fi_err end
    local from_date, fd_err = url_guard.opt_string(a.from_date, "from_date", 64)
    if fd_err then return nil, fd_err end
    local order, o_err = url_guard.opt_string(a.order, "order", 16)
    if o_err then return nil, o_err end
    if order and order ~= "asc" and order ~= "desc" then
        return nil, errors.new({ kind = errors.INVALID, message = "order must be 'asc' or 'desc'" })
    end
    local order_by, ob_err = url_guard.opt_string(a.order_by, "order_by", 32)
    if ob_err then return nil, ob_err end

    local conn, fail_res, err = M.validate_connection(connection_id, false, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local res, r_err = M._api.list_templates(conn, {
        count = count,
        start_position = start_pos,
        search_text = search_text,
        folder_ids = folder_ids,
        from_date = from_date,
        order = order,
        order_by = order_by,
    }, deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "DocuSign list_templates returned unexpected response shape"), nil
    end
    local data = res.data :: { [string]: any }
    local rows = data.envelopeTemplates
    if rows ~= nil and not is_json_array(rows) then
        return invalid_response(res.status_code, "DocuSign list_templates envelopeTemplates must be an array"), nil
    end
    local out: { any } = {}
    for _, row in ipairs((rows or {}) :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_template(row)
        end
    end
    local paging = extract_paging(data)
    return {
        success = true,
        account_id = conn.account_id,
        templates = out,
        result_set_size = paging.result_set_size,
        start_position = paging.start_position,
        end_position = paging.end_position,
        total_set_size = paging.total_set_size,
        next_start_position = paging.next_start_position,
    }, nil
end

function M.get_template(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local template_id, tid_err = url_guard.validate_id(a.template_id, "template_id")
    if tid_err then return nil, tid_err end

    local conn, fail_res, err = M.validate_connection(connection_id, false, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local res, r_err = M._api.get_template(conn, template_id :: string, deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "DocuSign get_template returned unexpected response shape"), nil
    end
    local data = res.data :: { [string]: any }
    local tpl = normalize_template(data)
    if tpl.template_id == "" then
        tpl.template_id = template_id :: string
    end
    local roles: { any } = {}
    local rec = type(data.recipients) == "table" and (data.recipients :: { [string]: any }) or nil
    if rec then
        for _, g in ipairs(RECIPIENT_GROUPS) do
            local list = rec[g[1]]
            if type(list) == "table" then
                for _, row in ipairs(list :: { any }) do
                    if type(row) == "table" then
                        roles[#roles + 1] = normalize_recipient(row, g[2])
                    end
                end
            end
        end
    end
    local docs: { any } = {}
    if type(data.documents) == "table" then
        for _, row in ipairs(data.documents :: { any }) do
            if type(row) == "table" then
                docs[#docs + 1] = normalize_document(row)
            end
        end
    end
    tpl.roles = roles
    tpl.documents = docs
    return { success = true, account_id = conn.account_id, template = tpl }, nil
end

function M.list_envelopes(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local count, c_err = parse_count(a.count or a.limit, DEFAULT_PAGE_COUNT)
    if c_err then return nil, c_err end
    local start_pos, sp_err = parse_start_position(a.start_position)
    if sp_err then return nil, sp_err end
    local from_date, fd_err = url_guard.opt_string(a.from_date, "from_date", 64)
    if fd_err then return nil, fd_err end
    local to_date, td_err = url_guard.opt_string(a.to_date, "to_date", 64)
    if td_err then return nil, td_err end
    local status_str, s_err = url_guard.opt_string(a.status, "status", 128)
    if s_err then return nil, s_err end
    if status_str then
        for part in (status_str .. ","):gmatch("([^,]*),") do
            local st = trim(part):lower()
            if st == "" or not VALID_ENVELOPE_STATUSES[st] then
                return nil, errors.new({ kind = errors.INVALID, message = "Invalid envelope status filter: " .. st })
            end
        end
    end
    local search_text, st_err = url_guard.opt_string(a.search_text, "search_text", 256)
    if st_err then return nil, st_err end
    local folder_ids, fi_err = url_guard.opt_string(a.folder_ids, "folder_ids", 256)
    if fi_err then return nil, fi_err end
    local order, o_err = url_guard.opt_string(a.order, "order", 16)
    if o_err then return nil, o_err end
    if order and order ~= "asc" and order ~= "desc" then
        return nil, errors.new({ kind = errors.INVALID, message = "order must be 'asc' or 'desc'" })
    end
    local order_by, ob_err = url_guard.opt_string(a.order_by, "order_by", 32)
    if ob_err then return nil, ob_err end

    -- DocuSign /envelopes requires at least one of from_date, folder_ids, or search_text;
    -- default from_date to now - 30 days (UTC RFC3339) when caller omits all three.
    local effective_from = from_date
    if not effective_from and not folder_ids and not search_text then
        effective_from = time.unix(math.max(0, time.now():unix() - DEFAULT_LOOKBACK_SECONDS), 0):utc():format(time.RFC3339)
    end

    local conn, fail_res, err = M.validate_connection(connection_id, false, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local res, r_err = M._api.list_envelopes(conn, {
        from_date = effective_from,
        to_date = to_date,
        status = status_str,
        search_text = search_text,
        folder_ids = folder_ids,
        count = count,
        start_position = start_pos,
        order = order,
        order_by = order_by,
    }, deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "DocuSign list_envelopes returned unexpected response shape"), nil
    end
    local data = res.data :: { [string]: any }
    local rows = data.envelopes
    if rows ~= nil and not is_json_array(rows) then
        return invalid_response(res.status_code, "DocuSign list_envelopes envelopes must be an array"), nil
    end
    local out: { any } = {}
    for _, row in ipairs((rows or {}) :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_envelope(row)
        end
    end
    local paging = extract_paging(data)
    return {
        success = true,
        account_id = conn.account_id,
        envelopes = out,
        result_set_size = paging.result_set_size,
        start_position = paging.start_position,
        end_position = paging.end_position,
        total_set_size = paging.total_set_size,
        next_start_position = paging.next_start_position,
    }, nil
end

function M.get_envelope(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local envelope_id, eid_err = url_guard.validate_id(a.envelope_id, "envelope_id")
    if eid_err then return nil, eid_err end

    local conn, fail_res, err = M.validate_connection(connection_id, false, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local res, r_err = M._api.get_envelope(conn, envelope_id :: string, deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "DocuSign get_envelope returned unexpected response shape"), nil
    end
    local env = normalize_envelope(res.data)
    if env.envelope_id == "" then
        return invalid_response(res.status_code, "DocuSign get_envelope returned unexpected response shape"), nil
    end
    return { success = true, account_id = conn.account_id, envelope = env }, nil
end

function M.list_recipients(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local envelope_id, eid_err = url_guard.validate_id(a.envelope_id, "envelope_id")
    if eid_err then return nil, eid_err end

    local conn, fail_res, err = M.validate_connection(connection_id, false, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local res, r_err = M._api.list_recipients(conn, envelope_id :: string, deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "DocuSign list_recipients returned unexpected response shape"), nil
    end
    local d = res.data :: { [string]: any }
    local out: { any } = {}
    for _, g in ipairs(RECIPIENT_GROUPS) do
        local list = d[g[1]]
        if type(list) == "table" then
            for _, row in ipairs(list :: { any }) do
                if type(row) == "table" then
                    out[#out + 1] = normalize_recipient(row, g[2])
                end
            end
        end
    end
    return {
        success = true,
        account_id = conn.account_id,
        envelope_id = envelope_id,
        recipient_count = tonumber(d.recipientCount) or #out,
        recipients = out,
    }, nil
end

function M.list_documents(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local envelope_id, eid_err = url_guard.validate_id(a.envelope_id, "envelope_id")
    if eid_err then return nil, eid_err end

    local conn, fail_res, err = M.validate_connection(connection_id, false, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local res, r_err = M._api.list_documents(conn, envelope_id :: string, deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "DocuSign list_documents returned unexpected response shape"), nil
    end
    local d = res.data :: { [string]: any }
    local rows = d.envelopeDocuments
    if rows ~= nil and not is_json_array(rows) then
        return invalid_response(res.status_code, "DocuSign list_documents envelopeDocuments must be an array"), nil
    end
    local out: { any } = {}
    for _, row in ipairs((rows or {}) :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_document(row)
        end
    end
    return {
        success = true,
        account_id = conn.account_id,
        envelope_id = envelope_id,
        documents = out,
    }, nil
end

-- Write operations: all require ACCESS.WRITE, access_mode == "read_write",
-- confirm == true, and recipient email/domain guardrails BEFORE HTTP dispatch.
function M.create_envelope_from_template(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({ kind = errors.INVALID, message = "confirm=true is required to create or send a DocuSign envelope" })
    end
    local template_id, tid_err = url_guard.validate_id(a.template_id, "template_id")
    if tid_err then return nil, tid_err end

    local status, st_err = url_guard.opt_string(a.status, "status", 16)
    if st_err then return nil, st_err end
    local target_status = status or "created"
    if not VALID_CREATE_STATUSES[target_status] then
        return nil, errors.new({ kind = errors.INVALID, message = "status must be 'created' (draft) or 'sent'" })
    end

    local email_subject, es_err = url_guard.opt_string(a.email_subject, "email_subject", 256)
    if es_err then return nil, es_err end
    local email_blurb, eb_err = url_guard.opt_string(a.email_blurb, "email_blurb", 2000)
    if eb_err then return nil, eb_err end

    if type(a.template_roles) ~= "table" or not is_json_array(a.template_roles) or #(a.template_roles :: { any }) == 0 then
        return nil, errors.new({ kind = errors.INVALID, message = "template_roles must be a non-empty array of recipients" })
    end

    local normalized_roles: { any } = {}
    local recipient_emails: { string } = {}
    for i, raw_role in ipairs(a.template_roles :: { any }) do
        if type(raw_role) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "template_roles[" .. tostring(i) .. "] must be an object" })
        end
        local rr = raw_role :: { [string]: any }
        local role_name, rn_err = url_guard.req_string(rr.role_name or rr.roleName, "template_roles[" .. tostring(i) .. "].role_name", 128)
        if rn_err then return nil, rn_err end
        local name, nm_err = url_guard.req_string(rr.name, "template_roles[" .. tostring(i) .. "].name", 128)
        if nm_err then return nil, nm_err end
        local clean_email, _, em_err = url_guard.validate_email(rr.email, "template_roles[" .. tostring(i) .. "].email")
        if em_err then return nil, em_err end
        local role_entry: { [string]: any } = {
            roleName = role_name,
            name = name,
            email = clean_email,
        }
        if rr.routing_order ~= nil or rr.routingOrder ~= nil then
            local ro = tostring(rr.routing_order or rr.routingOrder)
            local ro_num = tonumber(ro)
            if not ro:match("^%d+$") or not ro_num or ro_num < 1 then
                return nil, errors.new({ kind = errors.INVALID, message = "routing_order must be a positive integer (>= 1)" })
            end
            role_entry.routingOrder = ro
        end
        normalized_roles[#normalized_roles + 1] = role_entry
        recipient_emails[#recipient_emails + 1] = clean_email :: string
    end

    local conn, fail_res, err = M.validate_connection(connection_id, true, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    -- Enforce allowed_recipient_domains on caller-supplied template_roles AND
    -- on any server-side recipients defined on the DocuSign template BEFORE HTTP POST.
    local dom_err = check_recipient_emails_allowed(conn, recipient_emails)
    if dom_err then return nil, dom_err end

    local overridden_roles: { [string]: boolean } = {}
    for _, role_entry in ipairs(normalized_roles) do
        local rn = type(role_entry) == "table" and type((role_entry :: { [string]: any }).roleName) == "string"
            and trim((role_entry :: { [string]: any }).roleName) or ""
        if rn ~= "" then
            overridden_roles[rn] = true
        end
    end
    local tpl_check, tpl_err = check_template_recipients_allowed(conn, template_id :: string, overridden_roles, deadline)
    if tpl_err then return nil, tpl_err end
    if type(tpl_check) == "table" and tpl_check.success ~= true then return tpl_check, nil end

    local payload: { [string]: any } = {
        templateId = template_id,
        templateRoles = normalized_roles,
        status = target_status,
    }
    if email_subject then payload.emailSubject = email_subject end
    if email_blurb then payload.emailBlurb = email_blurb end

    local res, r_err = M._api.create_envelope_from_template(conn, payload, deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "DocuSign create_envelope returned unexpected response shape"), nil
    end
    local d = res.data :: { [string]: any }
    local eid = type(d.envelopeId) == "string" and trim(d.envelopeId) or ""
    if eid == "" then
        return invalid_response(res.status_code, "DocuSign create_envelope returned missing envelopeId"), nil
    end
    return {
        success = true,
        account_id = conn.account_id,
        envelope_id = eid,
        status = type(d.status) == "string" and d.status or target_status,
        status_date_time = type(d.statusDateTime) == "string" and d.statusDateTime or nil,
        uri = type(d.uri) == "string" and d.uri or nil,
    }, nil
end

function M.send_draft_envelope(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({ kind = errors.INVALID, message = "confirm=true is required to send a draft DocuSign envelope" })
    end
    local envelope_id, eid_err = url_guard.validate_id(a.envelope_id, "envelope_id")
    if eid_err then return nil, eid_err end

    local conn, fail_res, err = M.validate_connection(connection_id, true, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    -- Verify recipient domains before transitioning draft -> sent.
    local dom_check, d_err = check_envelope_recipients_allowed(conn, envelope_id :: string, deadline)
    if d_err then return nil, d_err end
    if type(dom_check) == "table" and dom_check.success ~= true then return dom_check, nil end

    local res, r_err = M._api.update_envelope(conn, envelope_id :: string, { status = "sent" }, nil, deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    return {
        success = true,
        account_id = conn.account_id,
        envelope_id = envelope_id,
        status = "sent",
    }, nil
end

function M.void_envelope(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({ kind = errors.INVALID, message = "confirm=true is required to void a DocuSign envelope" })
    end
    local envelope_id, eid_err = url_guard.validate_id(a.envelope_id, "envelope_id")
    if eid_err then return nil, eid_err end
    local reason, rsn_err = url_guard.req_string(a.voided_reason, "voided_reason", 200)
    if rsn_err then return nil, rsn_err end

    local conn, fail_res, err = M.validate_connection(connection_id, true, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local res, r_err = M._api.update_envelope(conn, envelope_id :: string, {
        status = "voided",
        voidedReason = reason,
    }, nil, deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    return {
        success = true,
        account_id = conn.account_id,
        envelope_id = envelope_id,
        status = "voided",
        voided_reason = reason,
    }, nil
end

function M.resend_envelope(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({ kind = errors.INVALID, message = "confirm=true is required to resend a DocuSign envelope" })
    end
    local envelope_id, eid_err = url_guard.validate_id(a.envelope_id, "envelope_id")
    if eid_err then return nil, eid_err end

    local conn, fail_res, err = M.validate_connection(connection_id, true, deadline)
    if err then return nil, err end
    if not conn then return fail_res, nil end

    local dom_check, d_err = check_envelope_recipients_allowed(conn, envelope_id :: string, deadline)
    if d_err then return nil, d_err end
    if type(dom_check) == "table" and dom_check.success ~= true then return dom_check, nil end

    local res, r_err = M._api.update_envelope(conn, envelope_id :: string, {}, "resend_envelope=true", deadline)
    if r_err then return nil, r_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    return {
        success = true,
        account_id = conn.account_id,
        envelope_id = envelope_id,
        resent = true,
    }, nil
end

-- Secret-isolated webhook signature verification: NEVER performs outbound HTTP.
function M.verify_webhook_signature(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false, true)
    if not conn then return nil, err end
    local hmac_key = type(conn.connect_hmac_key) == "string" and conn.connect_hmac_key or ""
    if hmac_key == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "DocuSign connect_hmac_key is not configured on this connection" })
    end
    return webhook_lib.verify_signature(hmac_key, args)
end

-- Pure metadata-only Connect webhook payload normalization (zero secret reads).
function M.normalize_webhook_payload(args: any): (any?, error?)
    return webhook_lib.normalize_payload(args)
end

return M

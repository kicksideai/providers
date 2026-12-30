-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Calendly REST API v2 service supporting canonical
-- kickside/oauth OAuth 2.0 PKCE connections as well as Personal Access Token
-- connections. Enforces authenticated caller actor, component READ/WRITE ACLs,
-- strict NOT_FOUND hiding, authoritative opened:get_info({}) provider/state
-- verification (NEVER trusting user-writable public_meta), fail-closed
-- workspace policy reads, server-side read_only refusal, allowed_invitee_domains
-- lead qualification guardrails, strict Calendly resource URI validation, and
-- confirm=true on all mutations.

local contract = require("contract")
local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api
M._contract = contract

local OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
local SETTINGS_CONTRACT = "kickside.settings:settings"
local OAUTH_SETTINGS_NS = "kickside.calendly.oauth"

local DEFAULT_TIMEOUT_SECONDS = 30
local MAX_AVAILABLE_TIMES_DAYS = 31

local ALLOWED_EVENT_STATUSES: { [string]: boolean } = {
    active = true,
    canceled = true,
}

local ALLOWED_EVENT_SORTS: { [string]: boolean } = {
    ["start_time:asc"] = true,
    ["start_time:desc"] = true,
}

local ALLOWED_EVENT_TYPE_SORTS: { [string]: boolean } = {
    ["name:asc"] = true,
    ["name:desc"] = true,
    ["position:asc"] = true,
    ["position:desc"] = true,
    ["created_at:asc"] = true,
    ["created_at:desc"] = true,
}

local ALLOWED_INVITEE_SORTS: { [string]: boolean } = {
    ["created_at:asc"] = true,
    ["created_at:desc"] = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function clamp_int(v: any, default_val: number, min_val: number, max_val: number): number
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return math.floor(n)
end

local function is_json_array(v: any): boolean
    if type(v) ~= "table" then return false end
    local t = v :: { [any]: any }
    local count = 0
    for k, _ in pairs(t) do
        if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    return count == #t
end

local function invalid_shape(status: any, expected: string, retryable: boolean?): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "Calendly API returned unexpected response shape (expected " .. expected .. ")",
        retryable = retryable ~= false,
    }
end

local function opt_string(raw: any, label: string, max_len: number): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    if raw:find("[%c]") then
        return nil, invalid(label .. " must not contain control characters")
    end
    local v = trim(raw)
    if v == "" then
        return nil, invalid(label .. " must not be empty")
    end
    if #v > max_len then
        return nil, invalid(label .. " exceeds maximum length of " .. tostring(max_len))
    end
    return v, nil
end

local function opt_page_token(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("page_token must be a string")
    end
    if raw:find("[%c%s]") then
        return nil, invalid("page_token must not contain whitespace or control characters")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 512 then
        return nil, invalid("page_token exceeds maximum length of 512")
    end
    return v, nil
end

local function read_oauth_settings_namespace(): ({ [string]: any }?, error?)
    local def, def_err = M._contract.get(SETTINGS_CONTRACT)
    if def_err or not def then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Calendly OAuth workspace settings unavailable: " .. tostring(def_err or "settings contract not found"),
        })
    end
    local inst, open_err = (def :: any):open()
    if open_err or not inst then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Calendly OAuth workspace settings unavailable: " .. tostring(open_err or "failed to open settings contract"),
        })
    end
    local res, get_err = inst:get_namespace({ namespace = OAUTH_SETTINGS_NS })
    if get_err or type(res) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Calendly OAuth workspace settings unavailable: " .. tostring(get_err or "invalid settings response"),
        })
    end
    local rt = res :: { [string]: any }
    if rt.success ~= true or type(rt.values) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Calendly OAuth workspace settings unavailable: " .. tostring(rt.error or "settings read failed"),
        })
    end
    return rt.values :: { [string]: any }, nil
end

-- Reads per-connection configuration EXCLUSIVELY from admin-protected private_context.
-- NEVER reads guardrails or provider/state from user-writable public_meta!
local function pick_connection_setting(cfg: { [string]: any }, key: string): any
    if cfg[key] ~= nil then
        if type(cfg[key]) == "string" then
            local v = trim(cfg[key])
            if v ~= "" then return v end
        else
            return cfg[key]
        end
    end
    return nil
end

local function pick_setting_value(
    per_conn: any,
    workspace_defaults: { [string]: any }?,
    key: string,
    default_val: string?
): any
    if per_conn ~= nil then return per_conn end
    if type(workspace_defaults) == "table" then
        local wv = (workspace_defaults :: { [string]: any })[key]
        if type(wv) == "string" then
            local t = trim(wv)
            if t ~= "" then return t end
        elseif wv ~= nil then
            return wv
        end
    end
    return default_val
end

local function is_transient_error(err: any): boolean
    return errors.is(err, errors.UNAVAILABLE)
        or errors.is(err, errors.TIMEOUT)
        or errors.is(err, errors.INTERNAL)
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Calendly requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("Calendly connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Calendly connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Calendly connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local access_token = ""
    local oauth_handle: any = nil
    local is_oauth = cfg.access_token == nil

    if not is_oauth then
        -- Fail closed on corrupted or whitespace-only manual access_token — NEVER fall through to OAuth!
        if type(cfg.access_token) ~= "string" or trim(cfg.access_token) == "" then
            return nil, invalid("Calendly connection has an invalid or empty access_token")
        end
        access_token = trim(cfg.access_token)
    else
        -- Canonical kickside/oauth connection path: verify authoritative provider &
        -- connection_state via opened:get_info({}) — NEVER trust user-writable public_meta!
        if type(cmp.open) ~= "function" then
            return nil, invalid("Calendly connection is missing an access_token")
        end
        local opened, open_err = cmp.open(connection_id, required, OAUTH_CONTRACT)
        if open_err then
            if is_transient_error(open_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Calendly OAuth service temporarily unavailable: " .. tostring(open_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Calendly OAuth connection unavailable; reconnect Calendly",
                details = { code = "needs_reauth" },
            })
        end
        if not opened or type((opened :: any).get_info) ~= "function" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Calendly OAuth connection unavailable; reconnect Calendly",
                details = { code = "needs_reauth" },
            })
        end
        local info, info_err = (opened :: any):get_info({})
        if info_err then
            if is_transient_error(info_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Calendly OAuth connection info temporarily unavailable: " .. tostring(info_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Calendly OAuth connection unavailable; reconnect Calendly",
                details = { code = "needs_reauth" },
            })
        end
        if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "Calendly OAuth connection info unavailable: " .. tostring(type(info) == "table" and (info :: { [string]: any }).error or "invalid response"),
            })
        end
        local it = info :: { [string]: any }
        if it.provider ~= "calendly" then
            return nil, invalid("Calendly OAuth connection provider mismatch")
        end
        if it.connection_state == "needs_reauth" or it.connection_state == "disabled" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Calendly OAuth connection requires re-authorization",
                details = { code = "needs_reauth" },
            })
        end
        oauth_handle = opened
    end

    local pc_mode = pick_connection_setting(cfg, "access_mode")
    local pc_org = pick_connection_setting(cfg, "default_organization_uri")
    local pc_domains = pick_connection_setting(cfg, "allowed_invitee_domains")
    local pc_timeout = pick_connection_setting(cfg, "timeout_seconds")

    local workspace_defaults: { [string]: any }? = nil
    if is_oauth and (pc_mode == nil or pc_org == nil or pc_domains == nil or pc_timeout == nil) then
        local ws, ws_err = read_oauth_settings_namespace()
        if ws_err then
            return nil, ws_err
        end
        workspace_defaults = ws
    end

    local raw_mode = pick_setting_value(pc_mode, workspace_defaults, "access_mode", "read_only")
    local access_mode, mode_err = url_guard.validate_access_mode(raw_mode)
    if not access_mode then return nil, mode_err end
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Calendly connection is configured in read-only mode" })
    end

    local raw_org = pick_setting_value(pc_org, workspace_defaults, "default_organization_uri", nil)
    local default_org_uri: string? = nil
    if raw_org ~= nil then
        local valid_org, _, org_err = url_guard.validate_calendly_uri(raw_org, "organization")
        if not valid_org then return nil, org_err end
        default_org_uri = valid_org
    end

    local raw_domains = pick_setting_value(pc_domains, workspace_defaults, "allowed_invitee_domains", nil)
    local allowed_domains, dom_err = url_guard.validate_allowed_invitee_domains(raw_domains)
    if dom_err then return nil, dom_err end

    local raw_timeout = pick_setting_value(pc_timeout, workspace_defaults, "timeout_seconds", tostring(DEFAULT_TIMEOUT_SECONDS))
    local timeout_seconds, to_err = url_guard.validate_timeout_seconds(raw_timeout)
    if not timeout_seconds then return nil, to_err end

    local has_webhook_key: boolean? = nil
    if not is_oauth then
        has_webhook_key = type(cfg.webhook_signing_key) == "string" and trim(cfg.webhook_signing_key) ~= ""
    end

    return {
        component_id = connection_id,
        connection_id = connection_id,
        access_token = access_token ~= "" and access_token or nil,
        oauth = oauth_handle,
        is_oauth = is_oauth,
        access_mode = access_mode,
        default_organization_uri = default_org_uri,
        allowed_invitee_domains = allowed_domains or {},
        timeout_seconds = timeout_seconds,
        has_webhook_signing_key = has_webhook_key,
    }, nil
end

function M.validate_connection(connection_id: any, write: boolean): (any?, error?)
    return load_connection(connection_id, write)
end

-- ─── Normalizers ────────────────────────────────────────────────────────

local function extract_uuid_tail(uri: any): string?
    if type(uri) ~= "string" then return nil end
    local id = uri:match("/([A-Za-z0-9_%-]+)$")
    return id
end

local function normalize_user(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    if type(r.uri) ~= "string" or trim(r.uri) == "" then return nil end
    return {
        uri = r.uri,
        uuid = extract_uuid_tail(r.uri),
        name = type(r.name) == "string" and r.name or nil,
        slug = type(r.slug) == "string" and r.slug or nil,
        email = type(r.email) == "string" and r.email or nil,
        scheduling_url = type(r.scheduling_url) == "string" and r.scheduling_url or nil,
        timezone = type(r.timezone) == "string" and r.timezone or nil,
        current_organization = type(r.current_organization) == "string" and r.current_organization or nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
    }
end

local function normalize_event_type(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    if type(r.uri) ~= "string" or trim(r.uri) == "" then return nil end
    local profile = type(r.profile) == "table" and (r.profile :: { [string]: any }) or nil
    return {
        uri = r.uri,
        uuid = extract_uuid_tail(r.uri),
        name = type(r.name) == "string" and r.name or nil,
        active = r.active == true,
        slug = type(r.slug) == "string" and r.slug or nil,
        scheduling_url = type(r.scheduling_url) == "string" and r.scheduling_url or nil,
        duration = tonumber(r.duration),
        kind = type(r.kind) == "string" and r.kind or nil,
        type = type(r.type) == "string" and r.type or nil,
        pooling_type = type(r.pooling_type) == "string" and r.pooling_type or nil,
        booking_method = type(r.booking_method) == "string" and r.booking_method or nil,
        color = type(r.color) == "string" and r.color or nil,
        secret = r.secret == true,
        admin_managed = r.admin_managed == true,
        description_plain = type(r.description_plain) == "string" and r.description_plain or nil,
        profile_owner = profile and type(profile.owner) == "string" and profile.owner or nil,
        profile_name = profile and type(profile.name) == "string" and profile.name or nil,
        profile_type = profile and type(profile.type) == "string" and profile.type or nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
    }
end

local function normalize_scheduled_event(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    if type(r.uri) ~= "string" or trim(r.uri) == "" then return nil end
    local loc = type(r.location) == "table" and (r.location :: { [string]: any }) or nil
    local counter = type(r.invitees_counter) == "table" and (r.invitees_counter :: { [string]: any }) or nil
    local cancel = type(r.cancellation) == "table" and (r.cancellation :: { [string]: any }) or nil
    return {
        uri = r.uri,
        uuid = extract_uuid_tail(r.uri),
        name = type(r.name) == "string" and r.name or nil,
        status = type(r.status) == "string" and r.status or nil,
        start_time = type(r.start_time) == "string" and r.start_time or nil,
        end_time = type(r.end_time) == "string" and r.end_time or nil,
        event_type = type(r.event_type) == "string" and r.event_type or nil,
        location_type = loc and type(loc.type) == "string" and loc.type or nil,
        location = loc and type(loc.location) == "string" and loc.location or nil,
        join_url = loc and type(loc.join_url) == "string" and loc.join_url or nil,
        invitees_total = counter and tonumber(counter.total) or nil,
        invitees_active = counter and tonumber(counter.active) or nil,
        invitees_limit = counter and tonumber(counter.limit) or nil,
        canceled_by = cancel and type(cancel.canceled_by) == "string" and cancel.canceled_by or nil,
        cancel_reason = cancel and type(cancel.reason) == "string" and cancel.reason or nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
    }
end

local function normalize_invitee(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    if type(r.uri) ~= "string" or trim(r.uri) == "" then return nil end
    local cancel = type(r.cancellation) == "table" and (r.cancellation :: { [string]: any }) or nil
    local no_show = type(r.no_show) == "table" and (r.no_show :: { [string]: any }) or nil
    local tracking = type(r.tracking) == "table" and (r.tracking :: { [string]: any }) or nil
    return {
        uri = r.uri,
        uuid = extract_uuid_tail(r.uri),
        event = type(r.event) == "string" and r.event or nil,
        email = type(r.email) == "string" and r.email or nil,
        name = type(r.name) == "string" and r.name or nil,
        first_name = type(r.first_name) == "string" and r.first_name or nil,
        last_name = type(r.last_name) == "string" and r.last_name or nil,
        status = type(r.status) == "string" and r.status or nil,
        timezone = type(r.timezone) == "string" and r.timezone or nil,
        rescheduled = r.rescheduled == true,
        no_show = no_show ~= nil,
        no_show_uri = no_show and type(no_show.uri) == "string" and no_show.uri or nil,
        cancel_url = type(r.cancel_url) == "string" and r.cancel_url or nil,
        reschedule_url = type(r.reschedule_url) == "string" and r.reschedule_url or nil,
        canceled_by = cancel and type(cancel.canceled_by) == "string" and cancel.canceled_by or nil,
        cancel_reason = cancel and type(cancel.reason) == "string" and cancel.reason or nil,
        questions_and_answers = is_json_array(r.questions_and_answers) and r.questions_and_answers or {},
        tracking = tracking,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
    }
end

local function normalize_membership(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    if type(r.uri) ~= "string" or trim(r.uri) == "" then return nil end
    local u = normalize_user(r.user)
    return {
        uri = r.uri,
        uuid = extract_uuid_tail(r.uri),
        role = type(r.role) == "string" and r.role or nil,
        organization = type(r.organization) == "string" and r.organization or nil,
        user = u,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
    }
end

local function extract_pagination(data: { [string]: any }): { [string]: any }
    local pag = type(data.pagination) == "table" and (data.pagination :: { [string]: any }) or {}
    return {
        count = tonumber(pag.count),
        next_page_token = type(pag.next_page_token) == "string" and pag.next_page_token ~= "" and pag.next_page_token or nil,
        previous_page_token = type(pag.previous_page_token) == "string" and pag.previous_page_token ~= "" and pag.previous_page_token or nil,
    }
end

-- Resolves the organization/user query parameters Calendly requires. Explicit
-- args are all sent. Without them the connection's default_organization_uri
-- applies, else GET /users/me supplies the caller: their own user URI, or their
-- current organization when default_scope is "organization".
-- Returns the query pairs, then the key and URI of the narrowest scope.
local function resolve_scope(
    conn: any,
    raw_org: any,
    raw_user: any,
    default_scope: string,
    deadline: string?
): ({ { string } }?, string?, string?, any?, error?)
    local pairs_out: { { string } } = {}
    for _, explicit in ipairs({ { "organization", raw_org }, { "user", raw_user } }) do
        local key, raw = explicit[1] :: string, explicit[2]
        if raw ~= nil and trim(raw) ~= "" then
            local uri, _, err = url_guard.validate_calendly_uri(raw, key)
            if not uri then return nil, nil, nil, nil, err end
            pairs_out[#pairs_out + 1] = { key, uri :: string }
        end
    end
    local narrowest = pairs_out[#pairs_out]
    if narrowest then
        return pairs_out, narrowest[1], narrowest[2], nil, nil
    end
    if type(conn.default_organization_uri) == "string" and conn.default_organization_uri ~= "" then
        local uri = conn.default_organization_uri :: string
        return { { "organization", uri } }, "organization", uri, nil, nil
    end
    local me_res, me_err = M._api.get_current_user(conn, deadline)
    if not me_res then return nil, nil, nil, nil, me_err end
    if not me_res.success then return nil, nil, nil, me_res, nil end
    local res_obj = type(me_res.data) == "table" and (me_res.data :: { [string]: any }).resource or nil
    local user = normalize_user(res_obj)
    if not user then
        return nil, nil, nil, invalid_shape(me_res.status_code, "users/me resource object"), nil
    end
    local key, raw_uri = "user", user.uri
    if default_scope == "organization"
        and type(user.current_organization) == "string" and user.current_organization ~= "" then
        key, raw_uri = "organization", user.current_organization
    end
    local uri, _, u_err = url_guard.validate_calendly_uri(raw_uri, key)
    if not uri then
        return nil, nil, nil, invalid_shape(me_res.status_code, "valid " .. key .. " URI: " .. tostring(u_err)), nil
    end
    return { { key, uri :: string } }, key, uri, nil, nil
end

-- ─── Connection diagnostics & discovery ─────────────────────────────────

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.get_current_user(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then
        return {
            success = false,
            error = tostring(res.error or "Calendly test_connection failed"),
            status_code = res.status_code,
        }, nil
    end
    local raw_user = type(res.data) == "table" and (res.data :: { [string]: any }).resource or nil
    local user = normalize_user(raw_user)
    if not user then
        return {
            success = false,
            error = "Calendly API returned unexpected response shape for /users/me",
        }, nil
    end
    local details: { [string]: any } = {
        user_uri = user.uri,
        user_uuid = user.uuid,
        name = user.name,
        email = user.email,
        slug = user.slug,
        organization_uri = conn.default_organization_uri or user.current_organization,
        timezone = user.timezone,
        access_mode = conn.access_mode,
        auth_mode = conn.is_oauth and "oauth2" or "personal_access_token",
    }
    -- Omit webhook_configured on OAuth connections (settings_admin_read is NEVER attached here).
    if not conn.is_oauth then
        details.webhook_configured = conn.has_webhook_signing_key == true
    end
    return {
        success = true,
        details = details,
    }, nil
end

local function normalize_discovery_type(raw: string): string?
    local t = string.lower(raw)
    if t == "calendly_user" or t == "user" or t == "users" then
        return "calendly_user"
    elseif t == "calendly_organization" or t == "organization" or t == "organizations" then
        return "calendly_organization"
    elseif t == "calendly_event_type" or t == "event_type" or t == "event_types" then
        return "calendly_event_type"
    end
    return nil
end

local function matches_query(q_lower: string?, ...: any): boolean
    if not q_lower or q_lower == "" then return true end
    local n = select("#", ...)
    for i = 1, n do
        local v = select(i, ...)
        if type(v) == "string" and string.lower(v):find(q_lower, 1, true) ~= nil then
            return true
        end
    end
    return false
end

-- Paginated discovery of current user, organization, and event types.
-- Preserves non-retryable 401/403/404 errors verbatim (never swallows them).
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filter_raw = trim(a.type)
    local want_user = true
    local want_org = true
    local want_event_types = true
    if filter_raw ~= "" then
        local canonical = normalize_discovery_type(filter_raw)
        if not canonical then
            return { success = true, resources = {} }, nil
        end
        want_user = canonical == "calendly_user"
        want_org = canonical == "calendly_organization"
        want_event_types = canonical == "calendly_event_type"
    end

    local q_text, q_err = opt_string(a.q, "q", 128)
    if q_err then
        return { success = false, error = tostring(q_err) }, nil
    end
    local q_lower = q_text and string.lower(q_text) or nil
    local limit = clamp_int(a.limit, 50, 1, 100)

    local cursor_str = trim(a.cursor)
    local et_page_token: string? = nil
    if cursor_str ~= "" then
        local tok = cursor_str:match("^et=(.+)$")
        if not tok then
            return { success = false, error = "Invalid Calendly discovery cursor" }, nil
        end
        local valid_tok, tok_err = opt_page_token(tok)
        if not valid_tok or tok_err then
            return { success = false, error = "Invalid Calendly discovery cursor token" }, nil
        end
        et_page_token = valid_tok
        want_user = false
        want_org = false
    end

    local me_res, me_err = M._api.get_current_user(conn, deadline)
    if not me_res then return nil, me_err end
    if not me_res.success then
        return {
            success = false,
            status_code = me_res.status_code,
            error_kind = me_res.error_kind,
            retryable = me_res.retryable,
            error = tostring(me_res.error or "Failed to discover Calendly current user"),
        }, nil
    end
    local user = normalize_user(type(me_res.data) == "table" and (me_res.data :: { [string]: any }).resource or nil)
    if not user then
        return {
            success = false,
            error = "Calendly API returned unexpected response shape for /users/me",
        }, nil
    end

    local resources: { any } = {}
    local org_uri = conn.default_organization_uri or user.current_organization

    if want_user and matches_query(q_lower, user.name, user.email, user.slug, user.uri) then
        resources[#resources + 1] = {
            type = "calendly_user",
            id = "user:" .. tostring(user.uuid or user.uri),
            key = tostring(user.slug or user.uuid or user.uri),
            name = tostring(user.name or user.email or user.uri),
            description = tostring(user.email or ""),
            selectable = true,
            capabilities = { "read", "source" },
            metadata = {
                uri = user.uri,
                uuid = user.uuid,
                email = user.email,
                timezone = user.timezone,
            },
        }
    end

    if want_org and type(org_uri) == "string" and org_uri ~= "" then
        local valid_org, org_uuid = url_guard.validate_calendly_uri(org_uri, "organization")
        if valid_org and matches_query(q_lower, org_uuid, valid_org) then
            resources[#resources + 1] = {
                type = "calendly_organization",
                id = "organization:" .. tostring(org_uuid),
                key = tostring(org_uuid),
                name = "Calendly Organization (" .. tostring(org_uuid) .. ")",
                description = valid_org,
                selectable = true,
                capabilities = { "read", "source" },
                metadata = {
                    uri = valid_org,
                    uuid = org_uuid,
                },
            }
        end
    end

    local next_cursor: string? = nil
    if want_event_types then
        local scope_key = "user"
        local scope_val = user.uri
        if type(conn.default_organization_uri) == "string" and conn.default_organization_uri ~= "" then
            local valid_org = url_guard.validate_calendly_uri(conn.default_organization_uri, "organization")
            if valid_org then
                scope_key = "organization"
                scope_val = valid_org
            end
        end
        local qp: { { string } } = {
            { scope_key, scope_val :: string },
            { "count", tostring(limit) },
            { "sort", "name:asc" },
        }
        if et_page_token then
            qp[#qp + 1] = { "page_token", et_page_token }
        end
        local et_res, et_err = M._api.list_event_types(conn, qp, deadline)
        if not et_res then return nil, et_err end
        if not et_res.success then
            return {
                success = false,
                status_code = et_res.status_code,
                error_kind = et_res.error_kind,
                retryable = et_res.retryable,
                error = tostring(et_res.error or "Failed to discover Calendly event types"),
            }, nil
        end
        local raw_coll = type(et_res.data) == "table" and (et_res.data :: { [string]: any }).collection or nil
        if not is_json_array(raw_coll) then
            return {
                success = false,
                error = "Calendly API returned unexpected response shape while discovering event types",
            }, nil
        end
        local et_caps: { string } = conn.access_mode == "read_write"
            and { "read", "write", "source", "sink" }
            or { "read", "source" }
        for _, raw_et in ipairs(raw_coll :: { any }) do
            local et = normalize_event_type(raw_et)
            if et and matches_query(q_lower, et.name, et.slug, et.scheduling_url, et.uuid) then
                resources[#resources + 1] = {
                    type = "calendly_event_type",
                    id = "event_type:" .. tostring(et.uuid or et.uri),
                    key = tostring(et.slug or et.uuid or et.uri),
                    name = tostring(et.name or et.slug or et.uri),
                    description = tostring(et.duration and (tostring(et.duration) .. " min") or ""),
                    selectable = true,
                    capabilities = et_caps,
                    metadata = {
                        uri = et.uri,
                        uuid = et.uuid,
                        active = et.active,
                        duration = et.duration,
                        kind = et.kind,
                        scheduling_url = et.scheduling_url,
                    },
                }
            end
        end
        local pag = extract_pagination(et_res.data :: { [string]: any })
        if pag.next_page_token then
            next_cursor = "et=" .. tostring(pag.next_page_token)
        end
    end

    local out: { [string]: any } = {
        success = true,
        resources = resources,
    }
    if next_cursor ~= nil then
        out.next_cursor = next_cursor
    end
    return out, nil
end

-- ─── Read operations (ACCESS.READ) ──────────────────────────────────────

function M.get_current_user(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_current_user(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local user = normalize_user(type(res.data) == "table" and (res.data :: { [string]: any }).resource or nil)
    if not user then
        return invalid_shape(res.status_code, "users/me resource object"), nil
    end
    return {
        success = true,
        user = user,
    }, nil
end

function M.list_event_types(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local scope_qp, scope_key, scope_uri, scope_fail, scope_err = resolve_scope(conn, a.organization, a.user, "user", deadline)
    if scope_err then return nil, scope_err end
    if scope_fail then return scope_fail, nil end

    local qp = scope_qp :: { { string } }
    qp[#qp + 1] = { "count", tostring(clamp_int(a.count or a.limit, 20, 1, 100)) }
    if a.active ~= nil then
        if type(a.active) ~= "boolean" then
            return nil, invalid("active must be a boolean")
        end
        qp[#qp + 1] = { "active", a.active and "true" or "false" }
    end
    if a.admin_managed ~= nil then
        if type(a.admin_managed) ~= "boolean" then
            return nil, invalid("admin_managed must be a boolean")
        end
        qp[#qp + 1] = { "admin_managed", a.admin_managed and "true" or "false" }
    end
    if a.sort ~= nil then
        if type(a.sort) ~= "string" or not ALLOWED_EVENT_TYPE_SORTS[trim(a.sort)] then
            return nil, invalid("sort must be one of: name:asc, name:desc, position:asc, position:desc, created_at:asc, created_at:desc")
        end
        qp[#qp + 1] = { "sort", trim(a.sort) }
    end
    local pt, pt_err = opt_page_token(a.page_token)
    if pt_err then return nil, pt_err end
    if pt then qp[#qp + 1] = { "page_token", pt } end

    local res, r_err = M._api.list_event_types(conn, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw_coll = type(res.data) == "table" and (res.data :: { [string]: any }).collection or nil
    if not is_json_array(raw_coll) then
        return invalid_shape(res.status_code, "event_types collection array"), nil
    end
    local items: { any } = {}
    for _, raw in ipairs(raw_coll :: { any }) do
        local et = normalize_event_type(raw)
        if et then items[#items + 1] = et end
    end
    return {
        success = true,
        scope_key = scope_key,
        scope_uri = scope_uri,
        event_types = items,
        count = #items,
        pagination = extract_pagination(res.data :: { [string]: any }),
    }, nil
end

function M.get_event_type(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local raw_ref = a.event_type or a.event_type_uri or a.event_type_uuid or a.uuid
    local _, uuid, u_err = url_guard.validate_calendly_id_or_uri(raw_ref, "event_type", "event_type")
    if not uuid then return nil, u_err end

    local res, r_err = M._api.get_event_type(conn, uuid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local et = normalize_event_type(type(res.data) == "table" and (res.data :: { [string]: any }).resource or nil)
    if not et then
        return invalid_shape(res.status_code, "event_type resource object"), nil
    end
    return {
        success = true,
        event_type = et,
    }, nil
end

function M.list_scheduled_events(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local scope_qp, scope_key, scope_uri, scope_fail, scope_err = resolve_scope(conn, a.organization, a.user, "user", deadline)
    if scope_err then return nil, scope_err end
    if scope_fail then return scope_fail, nil end

    local qp = scope_qp :: { { string } }
    qp[#qp + 1] = { "count", tostring(clamp_int(a.count or a.limit, 20, 1, 100)) }
    if a.status ~= nil then
        if type(a.status) ~= "string" or not ALLOWED_EVENT_STATUSES[trim(a.status)] then
            return nil, invalid("status must be 'active' or 'canceled'")
        end
        qp[#qp + 1] = { "status", trim(a.status) }
    end
    if a.invitee_email ~= nil then
        local valid_email, e_err = url_guard.validate_email(a.invitee_email, "invitee_email")
        if not valid_email then return nil, e_err end
        qp[#qp + 1] = { "invitee_email", valid_email :: string }
    end
    if a.min_start_time ~= nil then
        local ts, _, ts_err = url_guard.validate_rfc3339(a.min_start_time, "min_start_time")
        if not ts then return nil, ts_err end
        qp[#qp + 1] = { "min_start_time", ts :: string }
    end
    if a.max_start_time ~= nil then
        local ts, _, ts_err = url_guard.validate_rfc3339(a.max_start_time, "max_start_time")
        if not ts then return nil, ts_err end
        qp[#qp + 1] = { "max_start_time", ts :: string }
    end
    if a.sort ~= nil then
        if type(a.sort) ~= "string" or not ALLOWED_EVENT_SORTS[trim(a.sort)] then
            return nil, invalid("sort must be 'start_time:asc' or 'start_time:desc'")
        end
        qp[#qp + 1] = { "sort", trim(a.sort) }
    end
    local pt, pt_err = opt_page_token(a.page_token)
    if pt_err then return nil, pt_err end
    if pt then qp[#qp + 1] = { "page_token", pt } end

    local res, r_err = M._api.list_scheduled_events(conn, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw_coll = type(res.data) == "table" and (res.data :: { [string]: any }).collection or nil
    if not is_json_array(raw_coll) then
        return invalid_shape(res.status_code, "scheduled_events collection array"), nil
    end
    local items: { any } = {}
    for _, raw in ipairs(raw_coll :: { any }) do
        local ev = normalize_scheduled_event(raw)
        if ev then items[#items + 1] = ev end
    end
    return {
        success = true,
        scope_key = scope_key,
        scope_uri = scope_uri,
        events = items,
        count = #items,
        pagination = extract_pagination(res.data :: { [string]: any }),
    }, nil
end

function M.get_scheduled_event(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local raw_ref = a.event or a.event_uri or a.event_uuid or a.uuid
    local _, uuid, u_err = url_guard.validate_calendly_id_or_uri(raw_ref, "scheduled_event", "event")
    if not uuid then return nil, u_err end

    local res, r_err = M._api.get_scheduled_event(conn, uuid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local ev = normalize_scheduled_event(type(res.data) == "table" and (res.data :: { [string]: any }).resource or nil)
    if not ev then
        return invalid_shape(res.status_code, "scheduled_event resource object"), nil
    end
    return {
        success = true,
        event = ev,
    }, nil
end

function M.list_event_invitees(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local raw_ref = a.event or a.event_uri or a.event_uuid or a.uuid
    local ev_uri, ev_uuid, u_err = url_guard.validate_calendly_id_or_uri(raw_ref, "scheduled_event", "event")
    if not ev_uuid then return nil, u_err end

    local qp: { { string } } = {
        { "count", tostring(clamp_int(a.count or a.limit, 20, 1, 100)) },
    }
    if a.email ~= nil then
        local valid_email, e_err = url_guard.validate_email(a.email, "email")
        if not valid_email then return nil, e_err end
        qp[#qp + 1] = { "email", valid_email :: string }
    end
    if a.status ~= nil then
        if type(a.status) ~= "string" or not ALLOWED_EVENT_STATUSES[trim(a.status)] then
            return nil, invalid("status must be 'active' or 'canceled'")
        end
        qp[#qp + 1] = { "status", trim(a.status) }
    end
    if a.sort ~= nil then
        if type(a.sort) ~= "string" or not ALLOWED_INVITEE_SORTS[trim(a.sort)] then
            return nil, invalid("sort must be 'created_at:asc' or 'created_at:desc'")
        end
        qp[#qp + 1] = { "sort", trim(a.sort) }
    end
    local pt, pt_err = opt_page_token(a.page_token)
    if pt_err then return nil, pt_err end
    if pt then qp[#qp + 1] = { "page_token", pt } end

    local res, r_err = M._api.list_event_invitees(conn, ev_uuid :: string, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw_coll = type(res.data) == "table" and (res.data :: { [string]: any }).collection or nil
    if not is_json_array(raw_coll) then
        return invalid_shape(res.status_code, "invitees collection array"), nil
    end
    local items: { any } = {}
    for _, raw in ipairs(raw_coll :: { any }) do
        local inv = normalize_invitee(raw)
        if inv then items[#items + 1] = inv end
    end
    return {
        success = true,
        event_uri = ev_uri,
        event_uuid = ev_uuid,
        invitees = items,
        count = #items,
        pagination = extract_pagination(res.data :: { [string]: any }),
    }, nil
end

function M.list_available_times(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local raw_et = a.event_type or a.event_type_uri or a.event_type_uuid
    local et_uri, _, et_err = url_guard.validate_calendly_id_or_uri(raw_et, "event_type", "event_type")
    if not et_uri then return nil, et_err end

    local start_str, start_t, s_err = url_guard.validate_rfc3339(a.start_time, "start_time")
    if not start_str or not start_t then return nil, s_err end
    local end_str, end_t, e_err = url_guard.validate_rfc3339(a.end_time, "end_time")
    if not end_str or not end_t then return nil, e_err end

    local span_sec = (end_t :: any):sub(start_t):seconds()
    if span_sec <= 0 then
        return nil, invalid("end_time must be strictly after start_time")
    end
    if span_sec > MAX_AVAILABLE_TIMES_DAYS * 86400 then
        return nil, invalid("Calendly available times window cannot exceed 31 days")
    end

    local qp: { { string } } = {
        { "event_type", et_uri :: string },
        { "start_time", start_str :: string },
        { "end_time", end_str :: string },
    }
    local res, r_err = M._api.list_available_times(conn, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw_coll = type(res.data) == "table" and (res.data :: { [string]: any }).collection or nil
    if not is_json_array(raw_coll) then
        return invalid_shape(res.status_code, "event_type_available_times collection array"), nil
    end
    local slots: { any } = {}
    for _, raw in ipairs(raw_coll :: { any }) do
        if type(raw) == "table" then
            local rt = raw :: { [string]: any }
            slots[#slots + 1] = {
                status = type(rt.status) == "string" and rt.status or nil,
                invitees_remaining = tonumber(rt.invitees_remaining),
                start_time = type(rt.start_time) == "string" and rt.start_time or nil,
                scheduling_url = type(rt.scheduling_url) == "string" and rt.scheduling_url or nil,
            }
        end
    end
    return {
        success = true,
        event_type = et_uri,
        available_times = slots,
        count = #slots,
    }, nil
end

function M.list_organization_memberships(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local scope_qp, scope_key, scope_uri, scope_fail, scope_err = resolve_scope(conn, a.organization, a.user, "organization", deadline)
    if scope_err then return nil, scope_err end
    if scope_fail then return scope_fail, nil end

    local qp = scope_qp :: { { string } }
    qp[#qp + 1] = { "count", tostring(clamp_int(a.count or a.limit, 20, 1, 100)) }
    if a.email ~= nil then
        local valid_email, e_err = url_guard.validate_email(a.email, "email")
        if not valid_email then return nil, e_err end
        qp[#qp + 1] = { "email", valid_email :: string }
    end
    local pt, pt_err = opt_page_token(a.page_token)
    if pt_err then return nil, pt_err end
    if pt then qp[#qp + 1] = { "page_token", pt } end

    local res, r_err = M._api.list_organization_memberships(conn, qp, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw_coll = type(res.data) == "table" and (res.data :: { [string]: any }).collection or nil
    if not is_json_array(raw_coll) then
        return invalid_shape(res.status_code, "organization_memberships collection array"), nil
    end
    local items: { any } = {}
    for _, raw in ipairs(raw_coll :: { any }) do
        local m = normalize_membership(raw)
        if m then items[#items + 1] = m end
    end
    return {
        success = true,
        scope_key = scope_key,
        scope_uri = scope_uri,
        memberships = items,
        count = #items,
        pagination = extract_pagination(res.data :: { [string]: any }),
    }, nil
end

-- ─── Write operations (ACCESS.WRITE + read_write + confirm=true) ────────

function M.create_scheduling_link(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to create a Calendly scheduling link")
    end

    local raw_owner = a.event_type or a.event_type_uri or a.owner
    local owner_uri, _, o_err = url_guard.validate_calendly_id_or_uri(raw_owner, "event_type", "event_type")
    if not owner_uri then return nil, o_err end

    local max_event_count = 1
    if a.max_event_count ~= nil then
        local mec = tonumber(a.max_event_count)
        if type(a.max_event_count) ~= "number" or mec ~= 1 then
            return nil, invalid("Calendly single-use scheduling links require max_event_count = 1")
        end
    end

    -- Caller-side pre-flight lead-qualification guardrail (Calendly single-use
    -- booking URLs are bearer links not email-bound by Calendly).
    local allowed_domains: { string } = conn.allowed_invitee_domains or {}
    local invitee_email: string? = nil
    if a.invitee_email ~= nil then
        local valid_email, e_err = url_guard.validate_email(a.invitee_email, "invitee_email")
        if not valid_email then return nil, e_err end
        invitee_email = valid_email
    end
    if #allowed_domains > 0 then
        if not invitee_email then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "invitee_email is required when allowed_invitee_domains is configured",
            })
        end
        if not url_guard.is_invitee_domain_allowed(invitee_email :: string, allowed_domains) then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Invitee email domain is not in Calendly allowed_invitee_domains",
            })
        end
    end

    local payload: { [string]: any } = {
        max_event_count = max_event_count,
        owner = owner_uri :: string,
        owner_type = "EventType",
    }
    local res, r_err = M._api.create_scheduling_link(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local r = type(res.data) == "table" and (res.data :: { [string]: any }).resource or nil
    if type(r) ~= "table" then
        return {
            success = false,
            status_code = tonumber(res.status_code) or 201,
            error_kind = "invalid_response",
            retryable = false,
            error = "Calendly POST /scheduling_links returned unexpected response shape (expected resource object)",
        }, nil
    end
    local rt = r :: { [string]: any }
    local booking_url = type(rt.booking_url) == "string" and trim(rt.booking_url) or ""
    if booking_url == "" then
        return {
            success = false,
            status_code = tonumber(res.status_code) or 201,
            error_kind = "invalid_response",
            retryable = false,
            error = "Calendly POST /scheduling_links succeeded (2xx) but response omitted booking_url",
        }, nil
    end
    local valid_burl, b_err = url_guard.validate_booking_url(booking_url)
    if not valid_burl then
        return {
            success = false,
            status_code = tonumber(res.status_code) or 201,
            error_kind = "invalid_response",
            retryable = false,
            error = "Calendly POST /scheduling_links succeeded (2xx) but returned invalid booking_url: " .. tostring(b_err),
        }, nil
    end
    local resp_owner = type(rt.owner) == "string" and trim(rt.owner) or ""
    local final_owner = owner_uri :: string
    if resp_owner ~= "" then
        local valid_owner, _, ro_err = url_guard.validate_calendly_uri(resp_owner, "event_type")
        if not valid_owner or ro_err or valid_owner ~= owner_uri then
            return {
                success = false,
                status_code = tonumber(res.status_code) or 201,
                error_kind = "invalid_response",
                retryable = false,
                error = "Calendly POST /scheduling_links succeeded (2xx) but returned unexpected owner URI",
            }, nil
        end
        final_owner = valid_owner :: string
    end
    local resp_owner_type = type(rt.owner_type) == "string" and trim(rt.owner_type) or ""
    if resp_owner_type ~= "" and resp_owner_type ~= "EventType" then
        return {
            success = false,
            status_code = tonumber(res.status_code) or 201,
            error_kind = "invalid_response",
            retryable = false,
            error = "Calendly POST /scheduling_links succeeded (2xx) but returned unexpected owner_type",
        }, nil
    end
    return {
        success = true,
        scheduling_link = {
            booking_url = valid_burl :: string,
            owner = final_owner,
            owner_type = "EventType",
        },
    }, nil
end

function M.cancel_event(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to cancel a Calendly scheduled event")
    end

    local raw_ref = a.event or a.event_uri or a.event_uuid or a.uuid
    local ev_uri, ev_uuid, u_err = url_guard.validate_calendly_id_or_uri(raw_ref, "scheduled_event", "event")
    if not ev_uuid then return nil, u_err end

    local reason, rsn_err = opt_string(a.reason, "reason", 1000)
    if rsn_err then return nil, rsn_err end

    local payload: { [string]: any } = {}
    if reason then payload.reason = reason end

    local res, r_err = M._api.cancel_event(conn, ev_uuid :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local r = type(res.data) == "table" and (res.data :: { [string]: any }).resource or nil
    if type(r) ~= "table" then
        return invalid_shape(res.status_code, "cancellation resource object", false), nil
    end
    local rt = r :: { [string]: any }
    return {
        success = true,
        event_uri = ev_uri,
        event_uuid = ev_uuid,
        cancellation = {
            canceled_by = type(rt.canceled_by) == "string" and rt.canceled_by or nil,
            reason = type(rt.reason) == "string" and rt.reason or reason,
            canceler_type = type(rt.canceler_type) == "string" and rt.canceler_type or nil,
            created_at = type(rt.created_at) == "string" and rt.created_at or nil,
        },
    }, nil
end

function M.mark_invitee_no_show(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to mark a Calendly invitee as no-show")
    end

    local raw_inv = a.invitee or a.invitee_uri
    local inv_uri, _, i_err = url_guard.validate_calendly_uri(raw_inv, "invitee")
    if not inv_uri then return nil, i_err end

    local res, r_err = M._api.mark_invitee_no_show(conn, inv_uri :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local r = type(res.data) == "table" and (res.data :: { [string]: any }).resource or nil
    if type(r) ~= "table" then
        return invalid_shape(res.status_code, "invitee_no_shows resource object", false), nil
    end
    local rt = r :: { [string]: any }
    return {
        success = true,
        no_show = {
            uri = type(rt.uri) == "string" and rt.uri or nil,
            invitee = type(rt.invitee) == "string" and rt.invitee or inv_uri,
            created_at = type(rt.created_at) == "string" and rt.created_at or nil,
        },
    }, nil
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Zoom REST API v2 service supporting canonical kickside/oauth
-- connections (persisted token storage, refresh-token rotation, needs_reauth,
-- authoritative opened:get_info({}) verification) as well as manual access-token
-- connections. Enforces authenticated caller actor, component READ/WRITE ACLs,
-- strict NOT_FOUND hiding, zero public_meta trust, server-side read_only refusal,
-- allowed_host_domains guardrails on mutations, confirm=true on all mutations,
-- paginated user + meeting resource discovery preserving 401/403/404 errors,
-- and structured recording + transcript metadata extraction.

local contract = require("contract")
local security = require("security")
local time = require("time")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api
M._contract = contract

local OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
local SETTINGS_CONTRACT = "kickside.settings:settings"
local OAUTH_SETTINGS_NS = "kickside.zoom.oauth"

local DEFAULT_TIMEOUT_SECONDS = 30
local MAX_RECORDING_WINDOW_DAYS = 29 -- 30 inclusive calendar days [from, from + 29d]

local ALLOWED_USER_STATUSES: { [string]: boolean } = {
    active = true,
    inactive = true,
    pending = true,
}

local ALLOWED_MEETING_TYPES: { [string]: boolean } = {
    scheduled = true,
    live = true,
    upcoming = true,
    upcoming_meetings = true,
    previous_meetings = true,
}

local ALLOWED_WEBINAR_TYPES: { [string]: boolean } = {
    scheduled = true,
    upcoming = true,
}

local ALLOWED_AUTO_RECORDING: { [string]: boolean } = {
    ["local"] = true,
    cloud = true,
    none = true,
}

local ALLOWED_CREATE_MEETING_TYPES: { [number]: boolean } = {
    [1] = true, -- instant
    [2] = true, -- scheduled
    [3] = true, -- recurring no fixed time
    [8] = true, -- recurring fixed time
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

local function invalid_shape(status: any, expected: string): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "Zoom API returned unexpected response shape (expected " .. expected .. ")",
        retryable = true,
    }
end

-- An unreadable success answer to a write leaves the write possibly applied.
local function unconfirmed_write(status: any, expected: string): { [string]: any }
    local res = invalid_shape(status, expected)
    res.retryable = false
    return res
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

local function validate_page_token(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("next_page_token must be a string")
    end
    if raw:find("[%c%s]") then
        return nil, invalid("next_page_token must not contain whitespace or control characters")
    end
    local v = trim(raw)
    if v == "" then return nil, nil end
    if #v > 512 then
        return nil, invalid("next_page_token exceeds maximum length")
    end
    return v, nil
end

local function validate_rfc3339(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be an RFC3339 timestamp string")
    end
    local v = trim(raw)
    if v == "" then
        return nil, invalid(label .. " must not be empty")
    end
    local parsed, err = time.parse(time.RFC3339, v)
    if err or not parsed then
        return nil, invalid(label .. " must be a valid RFC3339 timestamp (e.g. 2026-06-01T15:00:00Z)")
    end
    return v, nil
end

local function date_to_unix_days(date_str: string): number?
    local parsed, err = time.parse("2006-01-02", date_str)
    if err or not parsed then return nil end
    return math.floor(parsed:unix() / 86400)
end

local function is_transient_error(err: any): boolean
    return errors.is(err, errors.UNAVAILABLE)
        or errors.is(err, errors.TIMEOUT)
        or errors.is(err, errors.INTERNAL)
end

-- Fail-closed workspace OAuth defaults reader via kickside.settings:settings.
-- Never swallows contract/cache/DB/permission errors so guardrails (access_mode,
-- allowed_host_domains, timeout_seconds) can never fail open.
local function read_oauth_settings_namespace(): ({ [string]: any }?, error?)
    local def, def_err = M._contract.get(SETTINGS_CONTRACT)
    if def_err or not def then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Zoom OAuth workspace settings unavailable: " .. tostring(def_err or "settings contract not found"),
        })
    end
    local inst, open_err = (def :: any):open()
    if open_err or not inst then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Zoom OAuth workspace settings unavailable: " .. tostring(open_err or "failed to open settings contract"),
        })
    end
    local res, get_err = inst:get_namespace({ namespace = OAUTH_SETTINGS_NS })
    if get_err or type(res) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Zoom OAuth workspace settings unavailable: " .. tostring(get_err or "invalid settings response"),
        })
    end
    local rt = res :: { [string]: any }
    if rt.success ~= true or type(rt.values) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Zoom OAuth workspace settings unavailable: " .. tostring(rt.error or "settings read failed"),
        })
    end
    return rt.values :: { [string]: any }, nil
end

-- Reads per-connection configuration EXCLUSIVELY from protected private_context.
-- NEVER reads guardrails, provider, or connection_state from user-writable public_meta.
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

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Zoom requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("Zoom connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Zoom connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Zoom connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local access_token = ""
    local oauth_handle: any = nil
    local is_oauth = cfg.access_token == nil

    if not is_oauth then
        -- Fail closed on corrupted or whitespace-only manual access_token instead of falling through to OAuth.
        if type(cfg.access_token) ~= "string" or trim(cfg.access_token) == "" then
            return nil, invalid("Zoom connection has an invalid or empty access_token")
        end
        access_token = trim(cfg.access_token)
    else
        -- Canonical kickside/oauth connection path: open oauth_connection_contract and
        -- verify authoritative provider & connection_state via opened:get_info({}).
        if type(cmp.open) ~= "function" then
            return nil, invalid("Zoom connection is missing an access_token")
        end
        local opened, open_err = cmp.open(connection_id, required, OAUTH_CONTRACT)
        if open_err then
            if is_transient_error(open_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Zoom OAuth service temporarily unavailable: " .. tostring(open_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Zoom OAuth connection unavailable; reconnect Zoom",
                details = { code = "needs_reauth" },
            })
        end
        if not opened or type((opened :: any).get_info) ~= "function" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Zoom OAuth connection unavailable; reconnect Zoom",
                details = { code = "needs_reauth" },
            })
        end
        local info, info_err = (opened :: any):get_info({})
        if info_err then
            if is_transient_error(info_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Zoom OAuth connection info temporarily unavailable: " .. tostring(info_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Zoom OAuth connection unavailable; reconnect Zoom",
                details = { code = "needs_reauth" },
            })
        end
        if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "Zoom OAuth connection info unavailable: " .. tostring(type(info) == "table" and (info :: { [string]: any }).error or "invalid response"),
            })
        end
        local it = info :: { [string]: any }
        if it.provider ~= "zoom" then
            return nil, invalid("Zoom OAuth connection provider mismatch")
        end
        if it.connection_state == "needs_reauth" or it.connection_state == "disabled" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Zoom OAuth connection requires re-authorization",
                details = { code = "needs_reauth" },
            })
        end
        oauth_handle = opened
    end

    local pc_mode = pick_connection_setting(cfg, "access_mode")
    local pc_domains = pick_connection_setting(cfg, "allowed_host_domains")
    local pc_user = pick_connection_setting(cfg, "default_user_id")
    local pc_timeout = pick_connection_setting(cfg, "timeout_seconds")

    local workspace_defaults: { [string]: any }? = nil
    if is_oauth and (pc_mode == nil or pc_domains == nil or pc_user == nil or pc_timeout == nil) then
        local ws, ws_err = read_oauth_settings_namespace()
        if ws_err then return nil, ws_err end
        workspace_defaults = ws
    end

    local raw_mode = pick_setting_value(pc_mode, workspace_defaults, "access_mode", "read_only")
    local access_mode, mode_err = url_guard.validate_access_mode(raw_mode)
    if not access_mode then return nil, mode_err end
    if write and access_mode ~= "read_write" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zoom connection is configured in read-only mode",
            details = { code = "read_only" },
        })
    end

    local raw_domains = pick_setting_value(pc_domains, workspace_defaults, "allowed_host_domains", nil)
    local allowed_host_domains, dom_err = url_guard.validate_allowed_host_domains(raw_domains)
    if not allowed_host_domains then return nil, dom_err end

    local raw_user = pick_setting_value(pc_user, workspace_defaults, "default_user_id", "me")
    local default_user_id, uid_err = url_guard.validate_user_id(raw_user, "default_user_id")
    if not default_user_id then return nil, uid_err end

    local raw_timeout = pick_setting_value(pc_timeout, workspace_defaults, "timeout_seconds", tostring(DEFAULT_TIMEOUT_SECONDS))
    local timeout_seconds, to_err = url_guard.validate_timeout_seconds(raw_timeout)
    if not timeout_seconds then return nil, to_err end

    local has_manual_webhook = (not is_oauth)
        and type(cfg.webhook_secret_token) == "string"
        and trim(cfg.webhook_secret_token) ~= ""

    return {
        component_id = connection_id,
        connection_id = connection_id,
        access_token = access_token ~= "" and access_token or nil,
        oauth = oauth_handle,
        auth_mode = is_oauth and "oauth" or "manual",
        access_mode = access_mode,
        allowed_host_domains = allowed_host_domains,
        default_user_id = default_user_id,
        timeout_seconds = timeout_seconds,
        has_manual_webhook = has_manual_webhook,
    }, nil
end

-- Validates connection credentials and policy guardrails before item-level work.
function M.validate_connection(connection_id: any, write: boolean): (any?, error?)
    return load_connection(connection_id, write)
end

-- ─── Normalizers ────────────────────────────────────────────────────────

local function normalize_user(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.id) == "string" and trim(r.id) or ""
    if id == "" then return nil end
    local first = type(r.first_name) == "string" and r.first_name or ""
    local last = type(r.last_name) == "string" and r.last_name or ""
    local display = type(r.display_name) == "string" and trim(r.display_name) ~= ""
        and r.display_name
        or trim(first .. " " .. last)
    return {
        id = id,
        first_name = first ~= "" and first or nil,
        last_name = last ~= "" and last or nil,
        display_name = display ~= "" and display or nil,
        email = type(r.email) == "string" and r.email or nil,
        type = tonumber(r.type),
        status = type(r.status) == "string" and r.status or nil,
        role_name = type(r.role_name) == "string" and r.role_name or nil,
        pmi = r.pmi ~= nil and tostring(r.pmi) or nil,
        timezone = type(r.timezone) == "string" and r.timezone or nil,
        dept = type(r.dept) == "string" and r.dept or nil,
        account_id = type(r.account_id) == "string" and r.account_id or nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        last_login_time = type(r.last_login_time) == "string" and r.last_login_time or nil,
    }
end

local function meeting_id_str(v: any): string
    if type(v) == "number" then return string.format("%.0f", v) end
    if type(v) == "string" then return trim(v) end
    return ""
end

local function opt_bool(v: any): boolean?
    if type(v) == "boolean" then return v end
    return nil
end

local function normalize_meeting(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = meeting_id_str(r.id)
    if id == "" then return nil end
    local settings = type(r.settings) == "table" and (r.settings :: { [string]: any }) or nil
    local safe_settings: { [string]: any }? = nil
    if settings then
        safe_settings = {
            waiting_room = opt_bool(settings.waiting_room),
            join_before_host = opt_bool(settings.join_before_host),
            mute_upon_entry = opt_bool(settings.mute_upon_entry),
            auto_recording = type(settings.auto_recording) == "string" and settings.auto_recording or nil,
            approval_type = tonumber(settings.approval_type),
            alternative_hosts = type(settings.alternative_hosts) == "string" and settings.alternative_hosts or nil,
        }
    end
    return {
        id = id,
        uuid = type(r.uuid) == "string" and r.uuid or nil,
        host_id = type(r.host_id) == "string" and r.host_id or nil,
        host_email = type(r.host_email) == "string" and r.host_email or nil,
        topic = type(r.topic) == "string" and r.topic or nil,
        type = tonumber(r.type),
        status = type(r.status) == "string" and r.status or nil,
        start_time = type(r.start_time) == "string" and r.start_time or nil,
        duration = tonumber(r.duration),
        timezone = type(r.timezone) == "string" and r.timezone or nil,
        agenda = type(r.agenda) == "string" and r.agenda or nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        join_url = type(r.join_url) == "string" and r.join_url or nil,
        settings = safe_settings,
    }
end

local function normalize_recording_file(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.id) == "string" and r.id or ""
    if id == "" and type(r.file_type) ~= "string" then return nil end
    return {
        id = id ~= "" and id or nil,
        meeting_id = type(r.meeting_id) == "string" and r.meeting_id or nil,
        recording_start = type(r.recording_start) == "string" and r.recording_start or nil,
        recording_end = type(r.recording_end) == "string" and r.recording_end or nil,
        file_type = type(r.file_type) == "string" and r.file_type or nil,
        file_extension = type(r.file_extension) == "string" and r.file_extension or nil,
        file_size = tonumber(r.file_size),
        recording_type = type(r.recording_type) == "string" and r.recording_type or nil,
        status = type(r.status) == "string" and r.status or nil,
    }
end

local function normalize_recording(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = meeting_id_str(r.id)
    local uuid = type(r.uuid) == "string" and trim(r.uuid) or ""
    if id == "" and uuid == "" then return nil end

    local files: { any } = {}
    local transcripts: { any } = {}
    if is_json_array(r.recording_files) then
        for _, fraw in ipairs(r.recording_files :: { any }) do
            local nf = normalize_recording_file(fraw)
            if nf then
                files[#files + 1] = nf
                local ft = string.upper(tostring(nf.file_type or ""))
                local rt = string.lower(tostring(nf.recording_type or ""))
                if ft == "TRANSCRIPT" or ft == "CC" or rt == "audio_transcript" then
                    transcripts[#transcripts + 1] = nf
                end
            end
        end
    end

    return {
        id = id ~= "" and id or nil,
        uuid = uuid ~= "" and uuid or nil,
        account_id = type(r.account_id) == "string" and r.account_id or nil,
        host_id = type(r.host_id) == "string" and r.host_id or nil,
        host_email = type(r.host_email) == "string" and r.host_email or nil,
        topic = type(r.topic) == "string" and r.topic or nil,
        type = tonumber(r.type),
        start_time = type(r.start_time) == "string" and r.start_time or nil,
        timezone = type(r.timezone) == "string" and r.timezone or nil,
        duration = tonumber(r.duration),
        total_size = tonumber(r.total_size),
        recording_count = tonumber(r.recording_count) or #files,
        share_url = type(r.share_url) == "string" and r.share_url or nil,
        has_transcript = #transcripts > 0,
        recording_files = files,
        transcript_files = transcripts,
    }
end

local function normalize_participant(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    return {
        id = type(r.id) == "string" and r.id or nil,
        user_id = type(r.user_id) == "string" and r.user_id or nil,
        name = type(r.name) == "string" and r.name or nil,
        user_email = type(r.user_email) == "string" and r.user_email or nil,
        join_time = type(r.join_time) == "string" and r.join_time or nil,
        leave_time = type(r.leave_time) == "string" and r.leave_time or nil,
        duration = tonumber(r.duration),
        attentiveness_score = type(r.attentiveness_score) == "string" and r.attentiveness_score or nil,
        status = type(r.status) == "string" and r.status or nil,
    }
end

local function normalize_webinar(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = meeting_id_str(r.id)
    if id == "" then return nil end
    return {
        id = id,
        uuid = type(r.uuid) == "string" and r.uuid or nil,
        host_id = type(r.host_id) == "string" and r.host_id or nil,
        topic = type(r.topic) == "string" and r.topic or nil,
        type = tonumber(r.type),
        start_time = type(r.start_time) == "string" and r.start_time or nil,
        duration = tonumber(r.duration),
        timezone = type(r.timezone) == "string" and r.timezone or nil,
        agenda = type(r.agenda) == "string" and r.agenda or nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        join_url = type(r.join_url) == "string" and r.join_url or nil,
    }
end

-- ─── Domain allowlist enforcement helpers ───────────────────────────────

local function enforce_email_domain_allowed(conn: any, email: string, label: string): error?
    local domains = type(conn) == "table" and conn.allowed_host_domains or nil
    if type(domains) ~= "table" or #(domains :: { string }) == 0 then
        return nil
    end
    if not url_guard.is_email_domain_allowed(email, domains :: { string }) then
        local dom = url_guard.extract_email_domain(email) or "unknown"
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = label .. " domain '" .. dom .. "' is not permitted by allowed_host_domains",
            details = { code = "host_domain_not_allowed", domain = dom },
        })
    end
    return nil
end

local function verify_host_user_domain(conn: any, user_id: string, deadline: string?): (any?, error?)
    local domains = type(conn) == "table" and conn.allowed_host_domains or nil
    if type(domains) ~= "table" or #(domains :: { string }) == 0 then
        return nil, nil
    end
    if user_id:find("@", 1, true) then
        local derr = enforce_email_domain_allowed(conn, user_id, "host user_id")
        if derr then return nil, derr end
        return nil, nil
    end
    local ures, uerr = M._api.get_user(conn, user_id, deadline)
    if not ures then return nil, uerr end
    if ures.success ~= true then return ures, nil end
    local email = type(ures.data) == "table" and (ures.data :: { [string]: any }).email or nil
    if type(email) ~= "string" or trim(email) == "" then
        return nil, invalid("Zoom host user email is unavailable; cannot verify allowed_host_domains")
    end
    local derr = enforce_email_domain_allowed(conn, trim(email), "host email")
    if derr then return nil, derr end
    return nil, nil
end

local function verify_meeting_host_domain(conn: any, meeting_id: string, deadline: string?): (any?, error?)
    local domains = type(conn) == "table" and conn.allowed_host_domains or nil
    if type(domains) ~= "table" or #(domains :: { string }) == 0 then
        return nil, nil
    end
    local mres, merr = M._api.get_meeting(conn, meeting_id, nil, deadline)
    if not mres then return nil, merr end
    if mres.success ~= true then return mres, nil end
    local md = type(mres.data) == "table" and (mres.data :: { [string]: any }) or {}
    local host_email = type(md.host_email) == "string" and trim(md.host_email) or ""
    if host_email ~= "" then
        local derr = enforce_email_domain_allowed(conn, host_email, "meeting host_email")
        if derr then return nil, derr end
        return nil, nil
    end
    local host_id = type(md.host_id) == "string" and trim(md.host_id) or ""
    if host_id ~= "" then
        return verify_host_user_domain(conn, host_id, deadline)
    end
    return nil, invalid("Zoom meeting host_email is unavailable; cannot verify allowed_host_domains")
end

local function validate_alternative_hosts(conn: any, raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    local list: { string } = {}
    if type(raw) == "string" then
        local s = trim(raw)
        if s == "" then return nil, invalid("alternative_hosts must not be empty") end
        for token in (s .. ","):gmatch("([^,]*),") do
            local e, eerr = url_guard.validate_email(token, "alternative_hosts entry")
            if not e then return nil, eerr end
            local derr = enforce_email_domain_allowed(conn, e :: string, "alternative_hosts entry")
            if derr then return nil, derr end
            list[#list + 1] = e :: string
        end
    elseif is_json_array(raw) then
        for _, item in ipairs(raw :: { any }) do
            local e, eerr = url_guard.validate_email(item, "alternative_hosts entry")
            if not e then return nil, eerr end
            local derr = enforce_email_domain_allowed(conn, e :: string, "alternative_hosts entry")
            if derr then return nil, derr end
            list[#list + 1] = e :: string
        end
        if #list == 0 then return nil, invalid("alternative_hosts must not be empty") end
    else
        return nil, invalid("alternative_hosts must be a comma-separated string or array of emails")
    end
    if #list > 50 then
        return nil, invalid("alternative_hosts supports at most 50 emails")
    end
    return table.concat(list, ","), nil
end

local function build_meeting_settings(conn: any, raw_settings: any): ({ [string]: any }?, error?)
    if raw_settings == nil then return nil, nil end
    if type(raw_settings) ~= "table" then
        return nil, invalid("settings must be an object")
    end
    local s = raw_settings :: { [string]: any }
    local out: { [string]: any } = {}
    for _, bk in ipairs({ "waiting_room", "join_before_host", "mute_upon_entry", "host_video", "participant_video" }) do
        if s[bk] ~= nil then
            if type(s[bk]) ~= "boolean" then
                return nil, invalid("settings." .. bk .. " must be a boolean")
            end
            out[bk] = s[bk]
        end
    end
    if s.auto_recording ~= nil then
        local ar = trim(s.auto_recording)
        if not ALLOWED_AUTO_RECORDING[ar] then
            return nil, invalid("settings.auto_recording must be 'local', 'cloud', or 'none'")
        end
        out.auto_recording = ar
    end
    if s.approval_type ~= nil then
        local ap = tonumber(s.approval_type)
        if type(s.approval_type) ~= "number" or not ap or ap ~= math.floor(ap) or ap < 0 or ap > 2 then
            return nil, invalid("settings.approval_type must be 0, 1, or 2")
        end
        out.approval_type = ap
    end
    if s.alternative_hosts ~= nil then
        local ah, ah_err = validate_alternative_hosts(conn, s.alternative_hosts)
        if not ah then return nil, ah_err end
        out.alternative_hosts = ah
    end
    if next(out) == nil then return nil, nil end
    return out, nil
end

-- ─── Connection lifecycle diagnostics & discovery ───────────────────────

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.get_user(conn, "me", deadline)
    if not res then return nil, r_err end
    if not res.success then
        return {
            success = false,
            status_code = res.status_code,
            error = tostring(res.error or "Zoom test_connection failed"),
        }, nil
    end
    local user = normalize_user(res.data)
    if not user then
        return {
            success = false,
            error = "Zoom API returned unexpected response shape for GET /v2/users/me",
        }, nil
    end

    local details: { [string]: any } = {
        user_id = user.id,
        email = user.email,
        display_name = user.display_name,
        account_id = user.account_id,
        user_type = user.type,
        status = user.status,
        auth_mode = conn.auth_mode,
        access_mode = conn.access_mode,
        default_user_id = conn.default_user_id,
        allowed_host_domains_count = #(conn.allowed_host_domains :: { string }),
    }
    -- Omit webhook_configured on OAuth connections to avoid false negatives
    -- because OAuth runtime handlers intentionally do not carry settings_admin_read.
    if conn.auth_mode == "manual" then
        details.webhook_configured = conn.has_manual_webhook == true
    end

    return {
        success = true,
        details = details,
    }, nil
end

local function normalize_discovery_type(raw: string): string?
    local t = string.lower(raw)
    if t == "zoom_user" or t == "user" or t == "users" then
        return "zoom_user"
    elseif t == "zoom_meeting" or t == "meeting" or t == "meetings" then
        return "zoom_meeting"
    end
    return nil
end

-- Paginated discovery of Zoom Users and Upcoming/Scheduled Meetings.
-- Preserves non-retryable 401/403/404 upstream errors without masking.
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filter_type_raw = trim(a.type)
    local want_users = true
    local want_meetings = true
    if filter_type_raw ~= "" then
        local canonical = normalize_discovery_type(filter_type_raw)
        if not canonical then
            return { success = true, resources = {} }, nil
        end
        want_users = canonical == "zoom_user"
        want_meetings = canonical == "zoom_meeting"
    end

    local q_text, q_err = opt_string(a.q, "q", 128)
    if q_err then
        return { success = false, error = tostring(q_err) }, nil
    end
    local q_lower = q_text and string.lower(q_text) or nil

    local limit = clamp_int(a.limit, 50, 1, 300)
    local phase = want_users and "u" or "m"
    local page_token = ""

    local cursor_str = trim(a.cursor)
    if cursor_str ~= "" then
        local p, tok = cursor_str:match("^([um]):(.*)$")
        if not p then
            return { success = false, error = "Invalid Zoom discovery cursor" }, nil
        end
        if (p == "u" and not want_users) or (p == "m" and not want_meetings) then
            return { success = false, error = "Discovery cursor does not match requested resource type" }, nil
        end
        phase = p
        page_token = tok or ""
    end

    local resources: { any } = {}
    local next_cursor: string? = nil

    local function matches_q(haystack_parts: { string? }): boolean
        if not q_lower then return true end
        for _, part in ipairs(haystack_parts) do
            if type(part) == "string" and string.lower(part):find(q_lower, 1, true) ~= nil then
                return true
            end
        end
        return false
    end

    if phase == "u" and want_users then
        local function append_user_resource(u: { [string]: any })
            if matches_q({ u.display_name, u.email, u.id }) then
                resources[#resources + 1] = {
                    type = "zoom_user",
                    id = "user:" .. tostring(u.id),
                    key = tostring(u.email or u.id),
                    name = tostring(u.display_name or u.email or u.id),
                    description = tostring(u.email or ""),
                    selectable = true,
                    capabilities = { "read", "source" },
                    metadata = {
                        user_id = u.id,
                        email = u.email,
                        status = u.status,
                        user_type = u.type,
                        timezone = u.timezone,
                    },
                }
            end
        end

        local params: { { string } } = {
            { "status", "active" },
            { "page_size", tostring(limit) },
        }
        if page_token ~= "" then
            params[#params + 1] = { "next_page_token", page_token }
        end
        local res, r_err = M._api.list_users(conn, params, deadline)
        if not res then return nil, r_err end
        local npt = ""
        if not res.success then
            -- User-managed OAuth apps lack the account-level user:read:list_users:admin scope.
            -- When type is omitted (default discovery), fall back cleanly to GET /v2/users/me
            -- on HTTP 400/403 and continue to meetings. Fail closed on 401/404 or explicit type="zoom_user".
            local st = tonumber(res.status_code) or 0
            if filter_type_raw == "" and page_token == "" and (st == 400 or st == 403) then
                local me_res, me_err = M._api.get_user(conn, conn.default_user_id, deadline)
                if not me_res then return nil, me_err end
                if not me_res.success then
                    return {
                        success = false,
                        status_code = me_res.status_code,
                        error_kind = me_res.error_kind,
                        error = tostring(me_res.error or "Failed to discover Zoom user profile"),
                        retryable = me_res.retryable,
                    }, nil
                end
                local me_user = normalize_user(me_res.data)
                if me_user then append_user_resource(me_user) end
            else
                return {
                    success = false,
                    status_code = res.status_code,
                    error_kind = res.error_kind,
                    error = tostring(res.error or "Failed to discover Zoom users"),
                    retryable = res.retryable,
                }, nil
            end
        else
            local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
            if data.users ~= nil and not is_json_array(data.users) then
                return {
                    success = false,
                    error = "Zoom API returned unexpected response shape while discovering users",
                }, nil
            end
            for _, raw_u in ipairs(type(data.users) == "table" and (data.users :: { any }) or {}) do
                local u = normalize_user(raw_u)
                if u then append_user_resource(u) end
            end
            npt = type(data.next_page_token) == "string" and trim(data.next_page_token) or ""
        end
        if npt ~= "" then
            next_cursor = "u:" .. npt
        elseif want_meetings then
            if #resources < limit then
                phase = "m"
                page_token = ""
                limit = limit - #resources
            else
                next_cursor = "m:"
            end
        end
    end

    if phase == "m" and want_meetings and next_cursor == nil then
        local meeting_caps: { string } = conn.access_mode == "read_write"
            and { "read", "write", "source", "sink" }
            or { "read", "source" }
        local params: { { string } } = {
            { "type", "upcoming" },
            { "page_size", tostring(limit) },
        }
        if page_token ~= "" then
            params[#params + 1] = { "next_page_token", page_token }
        end
        local res, r_err = M._api.list_meetings(conn, conn.default_user_id, params, deadline)
        if not res then return nil, r_err end
        if not res.success then
            return {
                success = false,
                status_code = res.status_code,
                error_kind = res.error_kind,
                error = tostring(res.error or "Failed to discover Zoom meetings"),
                retryable = res.retryable,
            }, nil
        end
        local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
        if data.meetings ~= nil and not is_json_array(data.meetings) then
            return {
                success = false,
                error = "Zoom API returned unexpected response shape while discovering meetings",
            }, nil
        end
        for _, raw_m in ipairs(type(data.meetings) == "table" and (data.meetings :: { any }) or {}) do
            local m = normalize_meeting(raw_m)
            if m and matches_q({ m.topic, m.id, m.agenda }) then
                resources[#resources + 1] = {
                    type = "zoom_meeting",
                    id = "meeting:" .. tostring(m.id),
                    key = tostring(m.id),
                    name = tostring(m.topic or ("Meeting " .. tostring(m.id))),
                    description = tostring(m.start_time or ""),
                    selectable = true,
                    capabilities = meeting_caps,
                    metadata = {
                        meeting_id = m.id,
                        uuid = m.uuid,
                        host_id = m.host_id,
                        start_time = m.start_time,
                        duration = m.duration,
                        timezone = m.timezone,
                    },
                }
            end
        end
        local npt = type(data.next_page_token) == "string" and trim(data.next_page_token) or ""
        if npt ~= "" then
            next_cursor = "m:" .. npt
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

function M.get_user(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local raw_uid = a.user_id ~= nil and a.user_id or conn.default_user_id
    local uid, u_err = url_guard.validate_user_id(raw_uid, "user_id")
    if not uid then return nil, u_err end

    local res, r_err = M._api.get_user(conn, uid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local user = normalize_user(res.data)
    if not user then return invalid_shape(res.status_code, "Zoom user object"), nil end
    return { success = true, user = user }, nil
end

function M.list_users(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local status = "active"
    if a.status ~= nil then
        local st = trim(a.status)
        if not ALLOWED_USER_STATUSES[st] then
            return nil, invalid("status must be 'active', 'inactive', or 'pending'")
        end
        status = st
    end
    local page_size = clamp_int(a.page_size, 30, 1, 300)
    local npt, npt_err = validate_page_token(a.next_page_token)
    if npt_err then return nil, npt_err end
    local role_id, role_err = opt_string(a.role_id, "role_id", 64)
    if role_err then return nil, role_err end

    local params: { { string } } = {
        { "status", status },
        { "page_size", tostring(page_size) },
    }
    if role_id then params[#params + 1] = { "role_id", role_id } end
    if npt then params[#params + 1] = { "next_page_token", npt } end

    local res, r_err = M._api.list_users(conn, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    if data.users ~= nil and not is_json_array(data.users) then
        return invalid_shape(res.status_code, "users array"), nil
    end
    local users: { any } = {}
    for _, raw_u in ipairs(type(data.users) == "table" and (data.users :: { any }) or {}) do
        local nu = normalize_user(raw_u)
        if nu then users[#users + 1] = nu end
    end
    return {
        success = true,
        users = users,
        count = #users,
        total_records = tonumber(data.total_records) or #users,
        next_page_token = type(data.next_page_token) == "string" and data.next_page_token or "",
    }, nil
end

function M.list_meetings(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local raw_uid = a.user_id ~= nil and a.user_id or conn.default_user_id
    local uid, u_err = url_guard.validate_user_id(raw_uid, "user_id")
    if not uid then return nil, u_err end

    local mtype = "scheduled"
    if a.type ~= nil then
        local mt = trim(a.type)
        if not ALLOWED_MEETING_TYPES[mt] then
            return nil, invalid("type must be one of: scheduled, live, upcoming, upcoming_meetings, previous_meetings")
        end
        mtype = mt
    end
    local page_size = clamp_int(a.page_size, 30, 1, 300)
    local npt, npt_err = validate_page_token(a.next_page_token)
    if npt_err then return nil, npt_err end

    local params: { { string } } = {
        { "type", mtype },
        { "page_size", tostring(page_size) },
    }
    if npt then params[#params + 1] = { "next_page_token", npt } end

    local res, r_err = M._api.list_meetings(conn, uid :: string, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    if data.meetings ~= nil and not is_json_array(data.meetings) then
        return invalid_shape(res.status_code, "meetings array"), nil
    end
    local meetings: { any } = {}
    for _, raw_m in ipairs(type(data.meetings) == "table" and (data.meetings :: { any }) or {}) do
        local nm = normalize_meeting(raw_m)
        if nm then meetings[#meetings + 1] = nm end
    end
    return {
        success = true,
        user_id = uid,
        meetings = meetings,
        count = #meetings,
        total_records = tonumber(data.total_records) or #meetings,
        next_page_token = type(data.next_page_token) == "string" and data.next_page_token or "",
    }, nil
end

function M.get_meeting(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local mid, m_err = url_guard.validate_numeric_meeting_id(a.meeting_id, "meeting_id")
    if not mid then return nil, m_err end

    local params: { { string } } = {}
    if a.occurrence_id ~= nil then
        local occ, oerr = opt_string(a.occurrence_id, "occurrence_id", 64)
        if oerr then return nil, oerr end
        if occ then params[#params + 1] = { "occurrence_id", occ } end
    end
    if a.show_previous_occurrences ~= nil then
        if type(a.show_previous_occurrences) ~= "boolean" then
            return nil, invalid("show_previous_occurrences must be a boolean")
        end
        params[#params + 1] = { "show_previous_occurrences", a.show_previous_occurrences and "true" or "false" }
    end

    local res, r_err = M._api.get_meeting(conn, mid :: string, #params > 0 and params or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local meeting = normalize_meeting(res.data)
    if not meeting then return invalid_shape(res.status_code, "Zoom meeting object"), nil end
    return { success = true, meeting = meeting }, nil
end

function M.list_recordings(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local raw_uid = a.user_id ~= nil and a.user_id or conn.default_user_id
    local uid, u_err = url_guard.validate_user_id(raw_uid, "user_id")
    if not uid then return nil, u_err end

    local from_date: string? = nil
    local to_date: string? = nil
    if a.from ~= nil then
        local d, derr = url_guard.validate_date(a.from, "from")
        if not d then return nil, derr end
        from_date = d
    end
    if a.to ~= nil then
        local d, derr = url_guard.validate_date(a.to, "to")
        if not d then return nil, derr end
        to_date = d
    end
    if from_date and to_date then
        local fd = date_to_unix_days(from_date)
        local td = date_to_unix_days(to_date)
        if not fd or not td or td < fd then
            return nil, invalid("'to' date must be on or after 'from' date")
        end
        if (td - fd) > MAX_RECORDING_WINDOW_DAYS then
            return nil, invalid("Zoom limits recording date range to at most 30 days per request; split wider ranges into 30-day windows")
        end
    end

    local page_size = clamp_int(a.page_size, 30, 1, 300)
    local npt, npt_err = validate_page_token(a.next_page_token)
    if npt_err then return nil, npt_err end

    local params: { { string } } = {
        { "page_size", tostring(page_size) },
    }
    if from_date then params[#params + 1] = { "from", from_date } end
    if to_date then params[#params + 1] = { "to", to_date } end
    if a.trash ~= nil then
        if type(a.trash) ~= "boolean" then return nil, invalid("trash must be a boolean") end
        params[#params + 1] = { "trash", a.trash and "true" or "false" }
    end
    if npt then params[#params + 1] = { "next_page_token", npt } end

    local res, r_err = M._api.list_recordings(conn, uid :: string, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    if data.meetings ~= nil and not is_json_array(data.meetings) then
        return invalid_shape(res.status_code, "recordings meetings array"), nil
    end
    local recordings: { any } = {}
    for _, raw_rec in ipairs(type(data.meetings) == "table" and (data.meetings :: { any }) or {}) do
        local nr = normalize_recording(raw_rec)
        if nr then recordings[#recordings + 1] = nr end
    end
    return {
        success = true,
        user_id = uid,
        from = type(data.from) == "string" and data.from or from_date,
        to = type(data.to) == "string" and data.to or to_date,
        recordings = recordings,
        count = #recordings,
        total_records = tonumber(data.total_records) or #recordings,
        next_page_token = type(data.next_page_token) == "string" and data.next_page_token or "",
    }, nil
end

function M.get_recording(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local mid, m_err = url_guard.validate_meeting_id_or_uuid(a.meeting_id, "meeting_id")
    if not mid then return nil, m_err end

    local res, r_err = M._api.get_recording(conn, mid :: string, nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local recording = normalize_recording(res.data)
    if not recording then return invalid_shape(res.status_code, "Zoom recording object"), nil end
    return { success = true, recording = recording }, nil
end

function M.list_past_participants(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local mid, m_err = url_guard.validate_meeting_id_or_uuid(a.meeting_id, "meeting_id")
    if not mid then return nil, m_err end

    local page_size = clamp_int(a.page_size, 30, 1, 300)
    local npt, npt_err = validate_page_token(a.next_page_token)
    if npt_err then return nil, npt_err end

    local params: { { string } } = {
        { "page_size", tostring(page_size) },
    }
    if npt then params[#params + 1] = { "next_page_token", npt } end

    local res, r_err = M._api.list_past_participants(conn, mid :: string, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    if data.participants ~= nil and not is_json_array(data.participants) then
        return invalid_shape(res.status_code, "participants array"), nil
    end
    local participants: { any } = {}
    for _, raw_p in ipairs(type(data.participants) == "table" and (data.participants :: { any }) or {}) do
        local np = normalize_participant(raw_p)
        if np then participants[#participants + 1] = np end
    end
    return {
        success = true,
        meeting_id = mid,
        participants = participants,
        count = #participants,
        total_records = tonumber(data.total_records) or #participants,
        next_page_token = type(data.next_page_token) == "string" and data.next_page_token or "",
    }, nil
end

function M.list_webinars(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local raw_uid = a.user_id ~= nil and a.user_id or conn.default_user_id
    local uid, u_err = url_guard.validate_user_id(raw_uid, "user_id")
    if not uid then return nil, u_err end

    local wtype = "scheduled"
    if a.type ~= nil then
        local wt = trim(a.type)
        if not ALLOWED_WEBINAR_TYPES[wt] then
            return nil, invalid("type must be 'scheduled' or 'upcoming'")
        end
        wtype = wt
    end
    local page_size = clamp_int(a.page_size, 30, 1, 300)
    local npt, npt_err = validate_page_token(a.next_page_token)
    if npt_err then return nil, npt_err end

    local params: { { string } } = {
        { "type", wtype },
        { "page_size", tostring(page_size) },
    }
    if npt then params[#params + 1] = { "next_page_token", npt } end

    local res, r_err = M._api.list_webinars(conn, uid :: string, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    if data.webinars ~= nil and not is_json_array(data.webinars) then
        return invalid_shape(res.status_code, "webinars array"), nil
    end
    local webinars: { any } = {}
    for _, raw_w in ipairs(type(data.webinars) == "table" and (data.webinars :: { any }) or {}) do
        local nw = normalize_webinar(raw_w)
        if nw then webinars[#webinars + 1] = nw end
    end
    return {
        success = true,
        user_id = uid,
        webinars = webinars,
        count = #webinars,
        total_records = tonumber(data.total_records) or #webinars,
        next_page_token = type(data.next_page_token) == "string" and data.next_page_token or "",
    }, nil
end

-- ─── Write operations (ACCESS.WRITE + read_write + confirm=true) ────────

function M.create_meeting(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("confirm=true is required to create a Zoom meeting")
    end

    local raw_uid = a.user_id ~= nil and a.user_id or conn.default_user_id
    local uid, u_err = url_guard.validate_user_id(raw_uid, "user_id")
    if not uid then return nil, u_err end

    local topic, t_err = opt_string(a.topic, "topic", 200)
    if t_err or not topic then return nil, t_err or invalid("topic is required") end

    local mtype = 2
    if a.type ~= nil then
        if type(a.type) ~= "number" or not ALLOWED_CREATE_MEETING_TYPES[a.type] then
            return nil, invalid("type must be 1 (instant), 2 (scheduled), 3 (recurring no fixed time), or 8 (recurring fixed time)")
        end
        mtype = a.type
    end

    local payload: { [string]: any } = {
        topic = topic,
        type = mtype,
    }

    if a.start_time ~= nil then
        local st, st_err = validate_rfc3339(a.start_time, "start_time")
        if not st then return nil, st_err end
        payload.start_time = st
    end
    if a.duration ~= nil then
        local dur = tonumber(a.duration)
        if type(a.duration) ~= "number" or not dur or dur ~= math.floor(dur) or dur < 1 or dur > 1440 then
            return nil, invalid("duration must be an integer between 1 and 1440 minutes")
        end
        payload.duration = dur
    end
    if a.timezone ~= nil then
        local tz, tz_err = url_guard.validate_timezone(a.timezone)
        if not tz then return nil, tz_err end
        payload.timezone = tz
    end
    if a.agenda ~= nil then
        local ag, ag_err = opt_string(a.agenda, "agenda", 2000)
        if ag_err then return nil, ag_err end
        payload.agenda = ag
    end
    if a.password ~= nil then
        local pw, pw_err = opt_string(a.password, "password", 10)
        if pw_err then return nil, pw_err end
        payload.password = pw
    end
    if a.settings ~= nil then
        local s_obj, s_err = build_meeting_settings(conn, a.settings)
        if s_err then return nil, s_err end
        if s_obj then payload.settings = s_obj end
    end

    -- Enforce allowed_host_domains for host user BEFORE creating meeting
    local host_fail, host_err = verify_host_user_domain(conn, uid :: string, deadline)
    if host_err then return nil, host_err end
    if host_fail then return host_fail, nil end

    local res, r_err = M._api.create_meeting(conn, uid :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local meeting = normalize_meeting(res.data)
    if not meeting then return unconfirmed_write(res.status_code, "created Zoom meeting object"), nil end
    return { success = true, user_id = uid, meeting = meeting }, nil
end

function M.update_meeting(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("confirm=true is required to update a Zoom meeting")
    end

    local mid, m_err = url_guard.validate_numeric_meeting_id(a.meeting_id, "meeting_id")
    if not mid then return nil, m_err end

    local payload: { [string]: any } = {}
    if a.topic ~= nil then
        local t, terr = opt_string(a.topic, "topic", 200)
        if terr or not t then return nil, terr or invalid("topic must not be empty") end
        payload.topic = t
    end
    if a.type ~= nil then
        if type(a.type) ~= "number" or not ALLOWED_CREATE_MEETING_TYPES[a.type] then
            return nil, invalid("type must be 1 (instant), 2 (scheduled), 3 (recurring no fixed time), or 8 (recurring fixed time)")
        end
        payload.type = a.type
    end
    if a.start_time ~= nil then
        local st, st_err = validate_rfc3339(a.start_time, "start_time")
        if not st then return nil, st_err end
        payload.start_time = st
    end
    if a.duration ~= nil then
        local dur = tonumber(a.duration)
        if type(a.duration) ~= "number" or not dur or dur ~= math.floor(dur) or dur < 1 or dur > 1440 then
            return nil, invalid("duration must be an integer between 1 and 1440 minutes")
        end
        payload.duration = dur
    end
    if a.timezone ~= nil then
        local tz, tz_err = url_guard.validate_timezone(a.timezone)
        if not tz then return nil, tz_err end
        payload.timezone = tz
    end
    if a.agenda ~= nil then
        local ag, ag_err = opt_string(a.agenda, "agenda", 2000)
        if ag_err or not ag then return nil, ag_err or invalid("agenda must not be empty") end
        payload.agenda = ag
    end
    if a.password ~= nil then
        local pw, pw_err = opt_string(a.password, "password", 10)
        if pw_err or not pw then return nil, pw_err or invalid("password must not be empty") end
        payload.password = pw
    end
    if a.settings ~= nil then
        local s_obj, s_err = build_meeting_settings(conn, a.settings)
        if s_err then return nil, s_err end
        if s_obj then payload.settings = s_obj end
    end
    if next(payload) == nil then
        return nil, invalid("update_meeting requires at least one field to update")
    end

    -- Enforce allowed_host_domains on target meeting host BEFORE updating
    local host_fail, host_err = verify_meeting_host_domain(conn, mid :: string, deadline)
    if host_err then return nil, host_err end
    if host_fail then return host_fail, nil end

    local res, r_err = M._api.update_meeting(conn, mid :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return {
        success = true,
        meeting_id = mid,
        updated = true,
    }, nil
end

function M.delete_meeting(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("confirm=true is required to delete a Zoom meeting")
    end

    local mid, m_err = url_guard.validate_numeric_meeting_id(a.meeting_id, "meeting_id")
    if not mid then return nil, m_err end

    local params: { { string } } = {}
    if a.occurrence_id ~= nil then
        local occ, oerr = opt_string(a.occurrence_id, "occurrence_id", 64)
        if oerr then return nil, oerr end
        if occ then params[#params + 1] = { "occurrence_id", occ } end
    end
    if a.schedule_for_reminder ~= nil then
        if type(a.schedule_for_reminder) ~= "boolean" then
            return nil, invalid("schedule_for_reminder must be a boolean")
        end
        params[#params + 1] = { "schedule_for_reminder", a.schedule_for_reminder and "true" or "false" }
    end
    if a.cancel_meeting_reminder ~= nil then
        if type(a.cancel_meeting_reminder) ~= "boolean" then
            return nil, invalid("cancel_meeting_reminder must be a boolean")
        end
        params[#params + 1] = { "cancel_meeting_reminder", a.cancel_meeting_reminder and "true" or "false" }
    end

    -- Enforce allowed_host_domains on target meeting host BEFORE deleting
    local host_fail, host_err = verify_meeting_host_domain(conn, mid :: string, deadline)
    if host_err then return nil, host_err end
    if host_fail then return host_fail, nil end

    local res, r_err = M._api.delete_meeting(conn, mid :: string, #params > 0 and params or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return {
        success = true,
        meeting_id = mid,
        deleted = true,
    }, nil
end

function M.add_meeting_registrant(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("confirm=true is required to add a Zoom meeting registrant")
    end

    local mid, m_err = url_guard.validate_numeric_meeting_id(a.meeting_id, "meeting_id")
    if not mid then return nil, m_err end

    local email, e_err = url_guard.validate_email(a.email, "email")
    if not email then return nil, e_err end

    local derr = enforce_email_domain_allowed(conn, email :: string, "registrant email")
    if derr then return nil, derr end

    local first_name, fn_err = opt_string(a.first_name, "first_name", 64)
    if fn_err or not first_name then return nil, fn_err or invalid("first_name is required") end

    local payload: { [string]: any } = {
        email = email,
        first_name = first_name,
    }
    if a.last_name ~= nil then
        local ln, ln_err = opt_string(a.last_name, "last_name", 64)
        if ln_err then return nil, ln_err end
        payload.last_name = ln
    end
    if a.org ~= nil then
        local org, org_err = opt_string(a.org, "org", 128)
        if org_err then return nil, org_err end
        payload.org = org
    end
    if a.job_title ~= nil then
        local jt, jt_err = opt_string(a.job_title, "job_title", 128)
        if jt_err then return nil, jt_err end
        payload.job_title = jt
    end

    local params: { { string } } = {}
    if a.occurrence_ids ~= nil then
        local occs, oerr = opt_string(a.occurrence_ids, "occurrence_ids", 256)
        if oerr then return nil, oerr end
        if occs then params[#params + 1] = { "occurrence_ids", occs } end
    end

    -- Enforce allowed_host_domains on target meeting host BEFORE registering attendee
    local host_fail, host_err = verify_meeting_host_domain(conn, mid :: string, deadline)
    if host_err then return nil, host_err end
    if host_fail then return host_fail, nil end

    local res, r_err = M._api.add_meeting_registrant(conn, mid :: string, payload, #params > 0 and params or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    local reg_id = type(data.registrant_id) == "string" and trim(data.registrant_id) or ""
    if reg_id == "" then
        return unconfirmed_write(res.status_code, "Zoom registrant response with registrant_id"), nil
    end
    return {
        success = true,
        meeting_id = mid,
        registrant = {
            registrant_id = reg_id,
            meeting_id = meeting_id_str(data.id) ~= "" and meeting_id_str(data.id) or mid,
            topic = type(data.topic) == "string" and data.topic or nil,
            start_time = type(data.start_time) == "string" and data.start_time or nil,
            join_url = type(data.join_url) == "string" and data.join_url or nil,
        },
    }, nil
end

return M

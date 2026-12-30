-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Figma REST API v1 service supporting canonical kickside/oauth
-- connections (persisted token storage, refresh, authoritative get_info) as well
-- as manual Personal Access Token (X-Figma-Token) connections. Enforces:
--   - Authenticated caller actor & component READ/WRITE ACLs (NOT_FOUND hiding)
--   - Strict trust boundary: NEVER reads guardrails or provider/state from public_meta
--   - Fail-closed corrupted/whitespace manual access_token (never falls into OAuth)
--   - Authoritative OAuth get_info provider == "figma" + needs_reauth/disabled checks
--   - Clean propagation of transient DB/Raft errors (UNAVAILABLE/TIMEOUT/INTERNAL)
--   - Server-side read_only refusal, confirm=true on all mutations, allowed_file_keys
--   - Bounded depth (default 2) on get_file / get_file_nodes.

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
local OAUTH_SETTINGS_NS = "kickside.figma.oauth"

local DEFAULT_TIMEOUT_SECONDS = 30
local MAX_COMMENT_LENGTH = 4000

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
        error = "Figma API returned unexpected response shape (expected " .. expected .. ")",
        retryable = true,
    }
end

local function is_transient_error(err: any): boolean
    return errors.is(err, errors.UNAVAILABLE)
        or errors.is(err, errors.TIMEOUT)
        or errors.is(err, errors.INTERNAL)
end

-- Fail-closed workspace OAuth defaults reader via kickside.settings:settings.
-- Never swallows contract/cache/DB/permission errors so guardrails
-- (access_mode, allowed_file_keys, default_team_id, timeout_seconds) never fail open.
local function read_oauth_settings_namespace(): ({ [string]: any }?, error?)
    local def, def_err = M._contract.get(SETTINGS_CONTRACT)
    if def_err or not def then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Figma OAuth workspace settings unavailable: " .. tostring(def_err or "settings contract not found"),
        })
    end
    local inst, open_err = (def :: any):open()
    if open_err or not inst then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Figma OAuth workspace settings unavailable: " .. tostring(open_err or "failed to open settings contract"),
        })
    end
    local res, get_err = inst:get_namespace({ namespace = OAUTH_SETTINGS_NS })
    if get_err or type(res) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Figma OAuth workspace settings unavailable: " .. tostring(get_err or "invalid settings response"),
        })
    end
    local rt = res :: { [string]: any }
    if rt.success ~= true or type(rt.values) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "Figma OAuth workspace settings unavailable: " .. tostring(rt.error or "settings read failed"),
        })
    end
    return rt.values :: { [string]: any }, nil
end

-- Reads per-connection configuration EXCLUSIVELY from protected private_context.
-- NEVER reads guardrails or provider/state from user-writable public_meta.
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
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Figma requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" then
        return nil, invalid("Figma connection_id is required")
    end
    local cid = trim(connection_id)
    if cid == "" then
        return nil, invalid("Figma connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(cid, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Figma connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Figma connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local access_token = ""
    local oauth_handle: any = nil
    local is_oauth = cfg.access_token == nil

    if not is_oauth then
        -- Fail closed on corrupted or whitespace-only manual PAT instead of falling into OAuth.
        if type(cfg.access_token) ~= "string" or trim(cfg.access_token) == "" then
            return nil, invalid("Figma connection has an invalid or empty access_token")
        end
        access_token = trim(cfg.access_token)
    else
        -- Canonical kickside/oauth connection path: verify authoritative provider
        -- & connection_state via opened:get_info({}).
        if type(cmp.open) ~= "function" then
            return nil, invalid("Figma connection is missing an access_token")
        end
        local opened, open_err = cmp.open(cid, required, OAUTH_CONTRACT)
        if open_err then
            if is_transient_error(open_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Figma OAuth service temporarily unavailable: " .. tostring(open_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Figma OAuth connection unavailable; reconnect Figma",
                details = { code = "needs_reauth" },
            })
        end
        if not opened or type((opened :: any).get_info) ~= "function" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Figma OAuth connection unavailable; reconnect Figma",
                details = { code = "needs_reauth" },
            })
        end
        local info, info_err = (opened :: any):get_info({})
        if info_err then
            if is_transient_error(info_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "Figma OAuth connection info temporarily unavailable: " .. tostring(info_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Figma OAuth connection unavailable; reconnect Figma",
                details = { code = "needs_reauth" },
            })
        end
        if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "Figma OAuth connection info unavailable: " .. tostring(type(info) == "table" and (info :: { [string]: any }).error or "invalid response"),
            })
        end
        local it = info :: { [string]: any }
        if it.provider ~= "figma" then
            return nil, invalid("Figma OAuth connection provider mismatch")
        end
        if it.connection_state == "needs_reauth" or it.connection_state == "disabled" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Figma OAuth connection requires re-authorization",
                details = { code = "needs_reauth" },
            })
        end
        oauth_handle = opened
    end

    local pc_team = pick_connection_setting(cfg, "default_team_id")
    local pc_mode = pick_connection_setting(cfg, "access_mode")
    local pc_allowed = pick_connection_setting(cfg, "allowed_file_keys")
    local pc_timeout = pick_connection_setting(cfg, "timeout_seconds")

    local workspace_defaults: { [string]: any }? = nil
    if is_oauth and (pc_team == nil or pc_mode == nil or pc_allowed == nil or pc_timeout == nil) then
        local ws, ws_err = read_oauth_settings_namespace()
        if ws_err then
            return nil, ws_err
        end
        workspace_defaults = ws
    end

    local raw_team = pick_setting_value(pc_team, workspace_defaults, "default_team_id", nil)
    local default_team_id: string? = nil
    if raw_team ~= nil then
        local tid, tid_err = url_guard.validate_team_id(raw_team, "default_team_id")
        if not tid then return nil, tid_err end
        default_team_id = tid
    end

    local raw_mode = pick_setting_value(pc_mode, workspace_defaults, "access_mode", "read_only")
    local access_mode, mode_err = url_guard.validate_access_mode(raw_mode)
    if not access_mode then return nil, mode_err end
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Figma connection is configured in read-only mode" })
    end

    local raw_allowed = pick_setting_value(pc_allowed, workspace_defaults, "allowed_file_keys", nil)
    local allowed_parsed, allow_err = url_guard.validate_allowed_file_keys(raw_allowed)
    if allow_err then return nil, allow_err end

    local raw_timeout = pick_setting_value(pc_timeout, workspace_defaults, "timeout_seconds", tostring(DEFAULT_TIMEOUT_SECONDS))
    local timeout_seconds, to_err = url_guard.validate_timeout_seconds(raw_timeout)
    if not timeout_seconds then return nil, to_err end

    local webhook_configured: boolean? = nil
    if not is_oauth then
        local wp = pick_connection_setting(cfg, "webhook_passcode")
        if wp ~= nil then
            local valid_wp, wp_err = url_guard.validate_webhook_passcode(wp)
            if wp_err then return nil, wp_err end
            webhook_configured = valid_wp ~= nil
        else
            webhook_configured = false
        end
    end

    return {
        component_id = cid,
        connection_id = cid,
        auth_mode = is_oauth and "oauth" or "pat",
        access_token = access_token ~= "" and access_token or nil,
        oauth = oauth_handle,
        default_team_id = default_team_id,
        access_mode = access_mode,
        allowed_file_keys_list = allowed_parsed and allowed_parsed.list or nil,
        allowed_file_keys_set = allowed_parsed and allowed_parsed.set or nil,
        timeout_seconds = timeout_seconds,
        webhook_configured = webhook_configured,
    }, nil
end

function M.validate_connection(connection_id: any, write: boolean): (any?, error?)
    return load_connection(connection_id, write)
end

local function is_file_allowed(conn: any, file_key: string): boolean
    local set = type(conn) == "table" and conn.allowed_file_keys_set or nil
    if type(set) ~= "table" then return true end
    return (set :: { [string]: boolean })[file_key] == true
end

local function enforce_file_allowed(conn: any, file_key: string): error?
    if not is_file_allowed(conn, file_key) then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Figma file_key '" .. file_key .. "' is not permitted by connection allowed_file_keys",
            details = { code = "file_key_not_allowed", file_key = file_key },
        })
    end
    return nil
end

local function resolve_team_id(conn: any, supplied: any): (string?, error?)
    if supplied ~= nil and not (type(supplied) == "string" and trim(supplied) == "") then
        return url_guard.validate_team_id(supplied, "team_id")
    end
    if type(conn.default_team_id) == "string" and conn.default_team_id ~= "" then
        return conn.default_team_id, nil
    end
    return nil, invalid("team_id is required (pass team_id or configure default_team_id on the connection)")
end

local function normalize_user(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = url_guard.id_to_string(r.id)
    if not id then return nil end
    return {
        id = id,
        handle = type(r.handle) == "string" and r.handle or nil,
        email = type(r.email) == "string" and r.email or nil,
        img_url = type(r.img_url) == "string" and r.img_url or nil,
    }
end

local function normalize_comment(raw: any, file_key: string): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = url_guard.id_to_string(r.id)
    if not id then return nil end
    local user = normalize_user(r.user)
    local out: { [string]: any } = {
        id = id,
        file_key = type(r.file_key) == "string" and r.file_key or file_key,
        parent_id = url_guard.id_to_string(r.parent_id),
        message = type(r.message) == "string" and r.message or "",
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        resolved_at = type(r.resolved_at) == "string" and r.resolved_at ~= "" and r.resolved_at or nil,
        order_id = url_guard.id_to_string(r.order_id),
        user = user,
    }
    if type(r.client_meta) == "table" then
        out.client_meta = r.client_meta
    end
    if is_json_array(r.reactions) then
        out.reactions = r.reactions
    end
    return out
end

local function normalize_component(raw: any, fallback_team_id: string?): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local key = type(r.key) == "string" and trim(r.key) or ""
    if key == "" then return nil end
    local containing = type(r.containing_frame) == "table" and (r.containing_frame :: { [string]: any }) or nil
    return {
        key = key,
        file_key = type(r.file_key) == "string" and r.file_key or nil,
        node_id = type(r.node_id) == "string" and r.node_id or nil,
        name = type(r.name) == "string" and r.name or nil,
        description = type(r.description) == "string" and r.description or "",
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
        thumbnail_url = type(r.thumbnail_url) == "string" and r.thumbnail_url or nil,
        user = normalize_user(r.user),
        containing_frame = containing and {
            name = type(containing.name) == "string" and containing.name or nil,
            node_id = type(containing.nodeId) == "string" and containing.nodeId or nil,
            page_name = type(containing.pageName) == "string" and containing.pageName or nil,
            page_id = type(containing.pageId) == "string" and containing.pageId or nil,
        } or nil,
        team_id = fallback_team_id,
    }
end

-- ─── Connection lifecycle diagnostics & discovery ───────────────────────

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.get_me(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then
        return {
            success = false,
            error = tostring(res.error or "Figma test_connection failed"),
        }, nil
    end
    local user = normalize_user(res.data)
    if not user then
        return {
            success = false,
            error = "Figma API returned unexpected response shape for /v1/me",
        }, nil
    end
    local details: { [string]: any } = {
        user_id = user.id,
        handle = user.handle,
        email = user.email,
        auth_mode = conn.auth_mode,
        default_team_id = conn.default_team_id,
        access_mode = conn.access_mode,
        allowed_file_keys_count = type(conn.allowed_file_keys_list) == "table" and #(conn.allowed_file_keys_list :: { string }) or 0,
    }
    -- Omit webhook_configured on OAuth connections to avoid false negatives
    -- when the passcode lives in admin-protected workspace settings.
    if conn.auth_mode == "pat" then
        details.webhook_configured = conn.webhook_configured == true
    end
    return {
        success = true,
        details = details,
    }, nil
end

local function matches_query(q_lower: string, ...: any): boolean
    if q_lower == "" then return true end
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) == "string" and string.lower(v):find(q_lower, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function page_of(resources: { any }, offset: number, limit: number): { [string]: any }
    local rows: { any } = {}
    for i = offset + 1, math.min(#resources, offset + limit) do
        rows[#rows + 1] = resources[i]
    end
    local page: { [string]: any } = { success = true, resources = rows }
    if #resources > offset + limit then
        page.next_cursor = tostring(math.floor(offset + limit))
    end
    return page
end

function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filter_type = string.lower(trim(a.type))
    local q_lower = string.lower(trim(a.q))
    local parent_id = trim(a.parent_id)
    local limit = clamp_int(a.limit, 100, 1, 500)
    local cursor = trim(a.cursor)
    if cursor ~= "" and not cursor:match("^[0-9]+$") then
        return nil, invalid("cursor must come from a previous discovery call")
    end
    -- The cursor counts resources already returned; one extra row tells whether more exist.
    local offset = tonumber(cursor) or 0
    local wanted = offset + limit + 1

    local want_user = filter_type == "" or filter_type == "figma_user" or filter_type == "user"
    local want_projects = filter_type == "" or filter_type == "figma_project" or filter_type == "project"
    local want_files = filter_type == "" or filter_type == "figma_file" or filter_type == "file"

    local resources: { any } = {}
    local file_caps: { string } = conn.access_mode == "read_write"
        and { "read", "write", "source", "sink" }
        or { "read", "source" }

    -- Always verify/include authenticated profile unless drilling into a specific parent_id
    if want_user and parent_id == "" then
        local me_res, me_err = M._api.get_me(conn, deadline)
        if not me_res then return nil, me_err end
        if not me_res.success then
            return {
                success = false,
                status_code = me_res.status_code,
                error = tostring(me_res.error or "Failed to discover Figma user profile"),
            }, nil
        end
        local user = normalize_user(me_res.data)
        if not user then
            return {
                success = false,
                error = "Figma API returned unexpected response shape for /v1/me",
            }, nil
        end
        if matches_query(q_lower, user.handle, user.email, user.id) then
            resources[#resources + 1] = {
                type = "figma_user",
                id = "user:" .. tostring(user.id),
                key = tostring(user.id),
                name = tostring(user.handle or user.email or user.id),
                description = tostring(user.email or "Authenticated Figma user"),
                selectable = true,
                capabilities = { "read" },
                metadata = {
                    user_id = user.id,
                    handle = user.handle,
                    email = user.email,
                },
            }
        end
    end

    -- Drill-down directly into a specific project if parent_id = "project:<id>" or numeric project_id
    local explicit_project_id = parent_id:match("^project:([0-9]+)$")
    if explicit_project_id and want_files and #resources < wanted then
        local f_res, f_err = M._api.list_project_files(conn, explicit_project_id, false, deadline)
        if not f_res then return nil, f_err end
        if not f_res.success then
            return {
                success = false,
                status_code = f_res.status_code,
                error = tostring(f_res.error or "Failed to list Figma project files"),
            }, nil
        end
        local files = type(f_res.data) == "table" and (f_res.data :: { [string]: any }).files or nil
        if not is_json_array(files) then
            return {
                success = false,
                error = "Figma API returned unexpected response shape while listing project files",
            }, nil
        end
        for _, raw_file in ipairs(files :: { any }) do
            if #resources >= wanted then break end
            if type(raw_file) == "table" then
                local f = raw_file :: { [string]: any }
                local fk = type(f.key) == "string" and trim(f.key) or ""
                if fk ~= "" and is_file_allowed(conn, fk) and matches_query(q_lower, f.name, fk) then
                    resources[#resources + 1] = {
                        type = "figma_file",
                        id = fk,
                        key = fk,
                        name = tostring(f.name or fk),
                        description = tostring(f.last_modified or ""),
                        url = "https://www.figma.com/file/" .. fk,
                        selectable = true,
                        parent_id = "project:" .. explicit_project_id,
                        capabilities = file_caps,
                        metadata = {
                            file_key = fk,
                            project_id = explicit_project_id,
                            last_modified = f.last_modified,
                            thumbnail_url = f.thumbnail_url,
                        },
                    }
                end
            end
        end
        return page_of(resources, offset, limit), nil
    end

    -- Team projects + project files discovery when default_team_id is configured (or parent_id = "team:<id>")
    local target_team_id = parent_id:match("^team:([0-9]+)$") or conn.default_team_id
    if type(target_team_id) == "string" and target_team_id ~= "" and (want_projects or want_files) and #resources < wanted then
        local p_res, p_err = M._api.list_team_projects(conn, target_team_id, deadline)
        if not p_res then return nil, p_err end
        if not p_res.success then
            return {
                success = false,
                status_code = p_res.status_code,
                error = tostring(p_res.error or "Failed to discover Figma team projects"),
            }, nil
        end
        local projects = type(p_res.data) == "table" and (p_res.data :: { [string]: any }).projects or nil
        if not is_json_array(projects) then
            return {
                success = false,
                error = "Figma API returned unexpected response shape while discovering team projects",
            }, nil
        end
        for _, raw_proj in ipairs(projects :: { any }) do
            if #resources >= wanted then break end
            if type(raw_proj) == "table" then
                local p = raw_proj :: { [string]: any }
                local pid = url_guard.id_to_string(p.id) or ""
                if pid ~= "" then
                    if want_projects and matches_query(q_lower, p.name, pid) then
                        resources[#resources + 1] = {
                            type = "figma_project",
                            id = "project:" .. pid,
                            key = pid,
                            name = tostring(p.name or pid),
                            description = "Figma project in team " .. target_team_id,
                            selectable = true,
                            parent_id = "team:" .. target_team_id,
                            capabilities = { "read", "source" },
                            metadata = {
                                project_id = pid,
                                team_id = target_team_id,
                            },
                        }
                    end
                    if want_files and #resources < wanted then
                        local f_res, f_err = M._api.list_project_files(conn, pid, false, deadline)
                        if not f_res then return nil, f_err end
                        if not f_res.success then
                            return {
                                success = false,
                                status_code = f_res.status_code,
                                error = tostring(f_res.error or "Failed to discover Figma project files"),
                            }, nil
                        end
                        local files = type(f_res.data) == "table" and (f_res.data :: { [string]: any }).files or nil
                        if not is_json_array(files) then
                            return {
                                success = false,
                                error = "Figma API returned unexpected response shape while discovering project files",
                            }, nil
                        end
                        for _, raw_file in ipairs(files :: { any }) do
                            if #resources >= wanted then break end
                            if type(raw_file) == "table" then
                                local f = raw_file :: { [string]: any }
                                local fk = type(f.key) == "string" and trim(f.key) or ""
                                if fk ~= "" and is_file_allowed(conn, fk) and matches_query(q_lower, f.name, fk, p.name) then
                                    resources[#resources + 1] = {
                                        type = "figma_file",
                                        id = fk,
                                        key = fk,
                                        name = tostring(f.name or fk),
                                        description = tostring(p.name or ""),
                                        url = "https://www.figma.com/file/" .. fk,
                                        selectable = true,
                                        parent_id = "project:" .. pid,
                                        capabilities = file_caps,
                                        metadata = {
                                            file_key = fk,
                                            project_id = pid,
                                            project_name = p.name,
                                            team_id = target_team_id,
                                            last_modified = f.last_modified,
                                            thumbnail_url = f.thumbnail_url,
                                        },
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return page_of(resources, offset, limit), nil
end

-- ─── 10 Read Operations (ACCESS.READ) ───────────────────────────────────

function M.get_me(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_me(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local user = normalize_user(res.data)
    if not user then
        return invalid_shape(res.status_code, "Figma user object"), nil
    end
    return {
        success = true,
        user = user,
    }, nil
end

function M.list_team_projects(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local team_id, t_err = resolve_team_id(conn, a.team_id)
    if not team_id then return nil, t_err end

    local res, r_err = M._api.list_team_projects(conn, team_id, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    if not is_json_array(data.projects) then
        return invalid_shape(res.status_code, "projects array"), nil
    end
    local projects: { any } = {}
    for _, raw in ipairs(data.projects :: { any }) do
        if type(raw) == "table" then
            local p = raw :: { [string]: any }
            local pid = url_guard.id_to_string(p.id)
            if pid then
                projects[#projects + 1] = {
                    id = pid,
                    name = type(p.name) == "string" and p.name or nil,
                }
            end
        end
    end
    return {
        success = true,
        team_id = team_id,
        team_name = type(data.name) == "string" and data.name or nil,
        projects = projects,
        count = #projects,
    }, nil
end

function M.list_project_files(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project_id, p_err = url_guard.validate_project_id(a.project_id)
    if not project_id then return nil, p_err end
    if a.branch_data ~= nil and type(a.branch_data) ~= "boolean" then
        return nil, invalid("branch_data must be a boolean")
    end

    local res, r_err = M._api.list_project_files(conn, project_id, a.branch_data == true, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    if not is_json_array(data.files) then
        return invalid_shape(res.status_code, "files array"), nil
    end
    local files: { any } = {}
    local filtered_out = 0
    for _, raw in ipairs(data.files :: { any }) do
        if type(raw) == "table" then
            local f = raw :: { [string]: any }
            local fk = type(f.key) == "string" and trim(f.key) or ""
            if fk ~= "" then
                if is_file_allowed(conn, fk) then
                    local entry: { [string]: any } = {
                        key = fk,
                        name = type(f.name) == "string" and f.name or nil,
                        thumbnail_url = type(f.thumbnail_url) == "string" and f.thumbnail_url or nil,
                        last_modified = type(f.last_modified) == "string" and f.last_modified or nil,
                        project_id = project_id,
                    }
                    if is_json_array(f.branches) then
                        entry.branches = f.branches
                    end
                    files[#files + 1] = entry
                else
                    filtered_out = filtered_out + 1
                end
            end
        end
    end
    return {
        success = true,
        project_id = project_id,
        project_name = type(data.name) == "string" and data.name or nil,
        files = files,
        count = #files,
        filtered_out_by_allowlist = filtered_out,
    }, nil
end

function M.get_file(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local file_key, fk_err = url_guard.validate_file_key(a.file_key)
    if not file_key then return nil, fk_err end
    local allow_err = enforce_file_allowed(conn, file_key :: string)
    if allow_err then return nil, allow_err end

    local depth, d_err = url_guard.validate_depth(a.depth, 2)
    if not depth then return nil, d_err end

    local params: { { string } } = {
        { "depth", tostring(depth) },
    }
    if a.node_ids ~= nil then
        local nids, n_err = url_guard.validate_node_ids(a.node_ids, "node_ids")
        if not nids then return nil, n_err end
        params[#params + 1] = { "ids", table.concat(nids :: { string }, ",") }
    end
    if a.version ~= nil then
        if type(a.version) ~= "string" or not trim(a.version):match("^[A-Za-z0-9_%-]+$") then
            return nil, invalid("version must be an alphanumeric version identifier")
        end
        params[#params + 1] = { "version", trim(a.version) }
    end
    if a.geometry ~= nil then
        if a.geometry ~= "paths" then
            return nil, invalid("geometry must be 'paths' when specified")
        end
        params[#params + 1] = { "geometry", "paths" }
    end
    if a.branch_data ~= nil then
        if type(a.branch_data) ~= "boolean" then
            return nil, invalid("branch_data must be a boolean")
        end
        if a.branch_data then
            params[#params + 1] = { "branch_data", "true" }
        end
    end

    local res, r_err = M._api.get_file(conn, file_key, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    if type(data.name) ~= "string" and type(data.document) ~= "table" then
        return invalid_shape(res.status_code, "Figma file object"), nil
    end
    return {
        success = true,
        file_key = file_key,
        depth = depth,
        name = type(data.name) == "string" and data.name or nil,
        role = type(data.role) == "string" and data.role or nil,
        editor_type = type(data.editorType) == "string" and data.editorType or nil,
        last_modified = type(data.lastModified) == "string" and data.lastModified or nil,
        version = type(data.version) == "string" and data.version or nil,
        thumbnail_url = type(data.thumbnailUrl) == "string" and data.thumbnailUrl or nil,
        document = type(data.document) == "table" and data.document or nil,
        components = type(data.components) == "table" and data.components or {},
        component_sets = type(data.componentSets) == "table" and data.componentSets or {},
        styles = type(data.styles) == "table" and data.styles or {},
        branches = is_json_array(data.branches) and data.branches or nil,
    }, nil
end

function M.get_file_nodes(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local file_key, fk_err = url_guard.validate_file_key(a.file_key)
    if not file_key then return nil, fk_err end
    local allow_err = enforce_file_allowed(conn, file_key :: string)
    if allow_err then return nil, allow_err end

    local node_ids, n_err = url_guard.validate_node_ids(a.node_ids, "node_ids")
    if not node_ids then return nil, n_err end
    local depth, d_err = url_guard.validate_depth(a.depth, 2)
    if not depth then return nil, d_err end

    local params: { { string } } = {
        { "ids", table.concat(node_ids :: { string }, ",") },
        { "depth", tostring(depth) },
    }
    if a.version ~= nil then
        if type(a.version) ~= "string" or not trim(a.version):match("^[A-Za-z0-9_%-]+$") then
            return nil, invalid("version must be an alphanumeric version identifier")
        end
        params[#params + 1] = { "version", trim(a.version) }
    end
    if a.geometry ~= nil then
        if a.geometry ~= "paths" then
            return nil, invalid("geometry must be 'paths' when specified")
        end
        params[#params + 1] = { "geometry", "paths" }
    end

    local res, r_err = M._api.get_file_nodes(conn, file_key, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    if type(data.nodes) ~= "table" then
        return invalid_shape(res.status_code, "nodes map"), nil
    end
    return {
        success = true,
        file_key = file_key,
        name = type(data.name) == "string" and data.name or nil,
        last_modified = type(data.lastModified) == "string" and data.lastModified or nil,
        version = type(data.version) == "string" and data.version or nil,
        editor_type = type(data.editorType) == "string" and data.editorType or nil,
        depth = depth,
        nodes = data.nodes,
    }, nil
end

function M.get_file_metadata(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local file_key, fk_err = url_guard.validate_file_key(a.file_key)
    if not file_key then return nil, fk_err end
    local allow_err = enforce_file_allowed(conn, file_key :: string)
    if allow_err then return nil, allow_err end

    local res, r_err = M._api.get_file_metadata(conn, file_key, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    local meta_obj = type(data.file) == "table" and (data.file :: { [string]: any }) or data
    if type(meta_obj.name) ~= "string" then
        return invalid_shape(res.status_code, "file metadata object"), nil
    end
    return {
        success = true,
        file_key = file_key,
        name = meta_obj.name,
        folder_name = type(meta_obj.folder_name) == "string" and meta_obj.folder_name or nil,
        last_touched_at = type(meta_obj.last_touched_at) == "string" and meta_obj.last_touched_at or nil,
        last_touched_by = normalize_user(meta_obj.last_touched_by),
        creator = normalize_user(meta_obj.creator),
        thumbnail_url = type(meta_obj.thumbnail_url) == "string" and meta_obj.thumbnail_url or nil,
        editor_type = type(meta_obj.editorType) == "string" and meta_obj.editorType or (type(meta_obj.editor_type) == "string" and meta_obj.editor_type or nil),
        version = type(meta_obj.version) == "string" and meta_obj.version or nil,
        role = type(meta_obj.role) == "string" and meta_obj.role or nil,
        url = type(meta_obj.url) == "string" and meta_obj.url or ("https://www.figma.com/file/" .. (file_key :: string)),
    }, nil
end

function M.list_file_comments(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local file_key, fk_err = url_guard.validate_file_key(a.file_key)
    if not file_key then return nil, fk_err end
    local allow_err = enforce_file_allowed(conn, file_key :: string)
    if allow_err then return nil, allow_err end
    if a.as_md ~= nil and type(a.as_md) ~= "boolean" then
        return nil, invalid("as_md must be a boolean")
    end

    local res, r_err = M._api.list_file_comments(conn, file_key, a.as_md == true, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    if not is_json_array(data.comments) then
        return invalid_shape(res.status_code, "comments array"), nil
    end
    local comments: { any } = {}
    for _, raw in ipairs(data.comments :: { any }) do
        local c = normalize_comment(raw, file_key :: string)
        if c then
            comments[#comments + 1] = c
        end
    end
    return {
        success = true,
        file_key = file_key,
        comments = comments,
        count = #comments,
    }, nil
end

function M.list_file_versions(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local file_key, fk_err = url_guard.validate_file_key(a.file_key)
    if not file_key then return nil, fk_err end
    local allow_err = enforce_file_allowed(conn, file_key :: string)
    if allow_err then return nil, allow_err end

    local params: { { string } } = {}
    if a.page_size ~= nil then
        local ps = tonumber(a.page_size)
        if type(a.page_size) ~= "number" or not ps or ps ~= math.floor(ps) or ps < 1 or ps > 50 then
            return nil, invalid("page_size must be an integer between 1 and 50")
        end
        params[#params + 1] = { "page_size", tostring(ps) }
    end
    if a.after ~= nil and a.before ~= nil then
        return nil, invalid("after and before cursors are mutually exclusive")
    end
    if a.after ~= nil then
        local af = trim(a.after)
        if af == "" or not af:match("^[0-9]+$") then
            return nil, invalid("after cursor must be a numeric string")
        end
        params[#params + 1] = { "after", af }
    end
    if a.before ~= nil then
        local bf = trim(a.before)
        if bf == "" or not bf:match("^[0-9]+$") then
            return nil, invalid("before cursor must be a numeric string")
        end
        params[#params + 1] = { "before", bf }
    end

    local res, r_err = M._api.list_file_versions(conn, file_key, #params > 0 and params or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    if not is_json_array(data.versions) then
        return invalid_shape(res.status_code, "versions array"), nil
    end
    local versions: { any } = {}
    for _, raw in ipairs(data.versions :: { any }) do
        if type(raw) == "table" then
            local v = raw :: { [string]: any }
            local vid = url_guard.id_to_string(v.id)
            if vid then
                versions[#versions + 1] = {
                    id = vid,
                    created_at = type(v.created_at) == "string" and v.created_at or nil,
                    label = type(v.label) == "string" and v.label or nil,
                    description = type(v.description) == "string" and v.description or nil,
                    thumbnail_url = type(v.thumbnail_url) == "string" and v.thumbnail_url or nil,
                    user = normalize_user(v.user),
                }
            end
        end
    end
    return {
        success = true,
        file_key = file_key,
        versions = versions,
        count = #versions,
        pagination = type(data.pagination) == "table" and data.pagination or nil,
    }, nil
end

function M.list_team_components(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local team_id, t_err = resolve_team_id(conn, a.team_id)
    if not team_id then return nil, t_err end

    local params: { { string } } = {}
    local page_size = 100
    if a.page_size ~= nil then
        local ps = tonumber(a.page_size)
        if type(a.page_size) ~= "number" or not ps or ps ~= math.floor(ps) or ps < 1 or ps > 1000 then
            return nil, invalid("page_size must be an integer between 1 and 1000")
        end
        page_size = ps
    end
    params[#params + 1] = { "page_size", tostring(page_size) }

    if a.after ~= nil and a.before ~= nil then
        return nil, invalid("after and before cursors are mutually exclusive")
    end
    if a.after ~= nil then
        local af = trim(a.after)
        if af == "" or not af:match("^[0-9]+$") then
            return nil, invalid("after cursor must be a numeric string")
        end
        params[#params + 1] = { "after", af }
    end
    if a.before ~= nil then
        local bf = trim(a.before)
        if bf == "" or not bf:match("^[0-9]+$") then
            return nil, invalid("before cursor must be a numeric string")
        end
        params[#params + 1] = { "before", bf }
    end

    local res, r_err = M._api.list_team_components(conn, team_id, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    if data.error == true then
        local msg = type(data.message) == "string" and data.message ~= "" and url_guard.redact(data.message) or "Figma returned error=true"
        return {
            success = false,
            status_code = tonumber(data.status) or res.status_code,
            error = "Figma team components error: " .. msg,
            retryable = false,
        }, nil
    end
    local meta_obj = type(data.meta) == "table" and (data.meta :: { [string]: any }) or nil
    local raw_list = meta_obj and meta_obj.components or nil
    if not is_json_array(raw_list) then
        return invalid_shape(res.status_code, "meta.components array"), nil
    end

    local components: { any } = {}
    local filtered_out = 0
    for _, raw in ipairs(raw_list :: { any }) do
        local comp = normalize_component(raw, team_id)
        if comp then
            local fk = comp.file_key
            if conn.allowed_file_keys_set == nil or (type(fk) == "string" and fk ~= "" and is_file_allowed(conn, fk)) then
                components[#components + 1] = comp
            else
                filtered_out = filtered_out + 1
            end
        end
    end

    local cursor_obj = meta_obj and type(meta_obj.cursor) == "table" and (meta_obj.cursor :: { [string]: any }) or nil
    local next_after: string? = nil
    if cursor_obj and cursor_obj.after ~= nil then
        local candidate = url_guard.id_to_string(cursor_obj.after)
        if not candidate or not candidate:match("^[0-9]+$") then
            return invalid_shape(res.status_code, "numeric meta.cursor.after"), nil
        end
        next_after = candidate
    end

    return {
        success = true,
        team_id = team_id,
        components = components,
        count = #components,
        raw_count = #(raw_list :: { any }),
        filtered_out_by_allowlist = filtered_out,
        next_after = next_after,
    }, nil
end

function M.get_file_images(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local file_key, fk_err = url_guard.validate_file_key(a.file_key)
    if not file_key then return nil, fk_err end
    local allow_err = enforce_file_allowed(conn, file_key :: string)
    if allow_err then return nil, allow_err end

    local node_ids, n_err = url_guard.validate_node_ids(a.node_ids, "node_ids")
    if not node_ids then return nil, n_err end
    local fmt, fmt_err = url_guard.validate_image_format(a.format)
    if not fmt then return nil, fmt_err end
    local scale, sc_err = url_guard.validate_image_scale(a.scale)
    if not scale then return nil, sc_err end

    local params: { { string } } = {
        { "ids", table.concat(node_ids :: { string }, ",") },
        { "format", fmt :: string },
        { "scale", tostring(scale) },
    }
    if a.version ~= nil then
        if type(a.version) ~= "string" or not trim(a.version):match("^[A-Za-z0-9_%-]+$") then
            return nil, invalid("version must be an alphanumeric version identifier")
        end
        params[#params + 1] = { "version", trim(a.version) }
    end

    local res, r_err = M._api.get_file_images(conn, file_key, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    if data.err ~= nil and data.err ~= "" then
        return {
            success = false,
            status_code = res.status_code,
            error = "Figma image render failed: " .. url_guard.redact(tostring(data.err)),
            retryable = false,
        }, nil
    end
    if type(data.images) ~= "table" then
        return invalid_shape(res.status_code, "images map"), nil
    end
    return {
        success = true,
        file_key = file_key,
        format = fmt,
        scale = scale,
        images = data.images,
    }, nil
end

-- ─── 3 Write Operations (ACCESS.WRITE + read_write + confirm=true) ──────

local function is_finite_number(v: any): boolean
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function validate_client_meta(raw: any): ({ [string]: any }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "table" then
        return nil, invalid("client_meta must be an object")
    end
    local cm = raw :: { [string]: any }
    if cm.node_id ~= nil then
        if cm.x ~= nil or cm.y ~= nil then
            return nil, invalid("client_meta must not specify both node_id and top-level x/y coordinates")
        end
        local nid, n_err = url_guard.validate_node_id(cm.node_id, "client_meta.node_id")
        if not nid then return nil, n_err end
        local out: { [string]: any } = { node_id = nid }
        if type(cm.node_offset) ~= "table" then
            return nil, invalid("client_meta.node_id requires node_offset with finite x and y numbers")
        end
        local off = cm.node_offset :: { [string]: any }
        if not is_finite_number(off.x) or not is_finite_number(off.y) then
            return nil, invalid("client_meta.node_offset requires finite numeric x and y")
        end
        out.node_offset = { x = off.x, y = off.y }
        return out, nil
    end
    if cm.node_offset ~= nil then
        return nil, invalid("client_meta.node_offset requires node_id")
    end
    if is_finite_number(cm.x) and is_finite_number(cm.y) then
        return { x = cm.x, y = cm.y }, nil
    end
    return nil, invalid("client_meta must specify either finite { x, y } or { node_id, node_offset }")
end

function M.post_comment(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm=true) is required to post a Figma comment")
    end
    local file_key, fk_err = url_guard.validate_file_key(a.file_key)
    if not file_key then return nil, fk_err end
    local allow_err = enforce_file_allowed(conn, file_key :: string)
    if allow_err then return nil, allow_err end

    if type(a.message) ~= "string" then
        return nil, invalid("message must be a non-empty string")
    end
    if a.message:find("[%z\1-\8\11\12\14-\31]") then
        return nil, invalid("message must not contain control characters")
    end
    local msg = trim(a.message)
    if msg == "" or #msg > MAX_COMMENT_LENGTH then
        return nil, invalid("message must be between 1 and " .. tostring(MAX_COMMENT_LENGTH) .. " characters")
    end

    local payload: { [string]: any } = { message = msg }
    if a.comment_id ~= nil and not (type(a.comment_id) == "string" and trim(a.comment_id) == "") then
        local pid, pid_err = url_guard.validate_comment_id(a.comment_id, "comment_id")
        if not pid then return nil, pid_err end
        payload.comment_id = pid
    end
    if a.client_meta ~= nil then
        local cm, cm_err = validate_client_meta(a.client_meta)
        if not cm then return nil, cm_err end
        payload.client_meta = cm
    end

    local res, r_err = M._api.post_comment(conn, file_key, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local comment = normalize_comment(res.data, file_key :: string)
    if not comment then
        return {
            success = false,
            status_code = res.status_code,
            error_kind = "invalid_response",
            retryable = false,
            error = "Figma comment POST succeeded (2xx) but response omitted comment id; delivery outcome uncertain",
        }, nil
    end
    return {
        success = true,
        file_key = file_key,
        comment = comment,
    }, nil
end

function M.delete_comment(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm=true) is required to delete a Figma comment")
    end
    local file_key, fk_err = url_guard.validate_file_key(a.file_key)
    if not file_key then return nil, fk_err end
    local allow_err = enforce_file_allowed(conn, file_key :: string)
    if allow_err then return nil, allow_err end

    local comment_id, cid_err = url_guard.validate_comment_id(a.comment_id)
    if not comment_id then return nil, cid_err end

    local res, r_err = M._api.delete_comment(conn, file_key, comment_id, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return {
        success = true,
        file_key = file_key,
        comment_id = comment_id,
        deleted = true,
    }, nil
end

function M.add_comment_reaction(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm=true) is required to add a Figma comment reaction")
    end
    local file_key, fk_err = url_guard.validate_file_key(a.file_key)
    if not file_key then return nil, fk_err end
    local allow_err = enforce_file_allowed(conn, file_key :: string)
    if allow_err then return nil, allow_err end

    local comment_id, cid_err = url_guard.validate_comment_id(a.comment_id)
    if not comment_id then return nil, cid_err end
    local emoji, e_err = url_guard.validate_emoji(a.emoji)
    if not emoji then return nil, e_err end

    local res, r_err = M._api.add_comment_reaction(conn, file_key, comment_id, emoji :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return {
        success = true,
        file_key = file_key,
        comment_id = comment_id,
        emoji = emoji,
        added = true,
    }, nil
end

return M

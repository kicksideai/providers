-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Asana REST API v1.0 service enforcing:
--   * Workspace & project GID allowlists (reads AND writes, pre-dispatch on mutations)
--   * Tighten-only read_only refusal + explicit confirm=true guards on mutations
--   * Strict numeric GID validation (^[0-9]+$) on all path segments and identifiers
--   * Deterministic ISO-8601/RFC3339NANO timestamps
--   * Non-retryable post-2xx mutation error signaling (post_2xx_ambiguous = true)

local config = require("config")
local api = require("api")
local url_guard = require("url_guard")
local timestamp = require("timestamp")

local M = {}

M._config = config
M._api = api

local PROJECT_OPT_FIELDS = "gid,name,archived,completed,color,created_at,modified_at,due_on,public,notes,owner.gid,owner.name,workspace.gid,workspace.name,permalink_url"
local SECTION_OPT_FIELDS = "gid,name,created_at,project.gid,project.name,project.workspace.gid"
local TASK_OPT_FIELDS = "gid,name,notes,completed,completed_at,created_at,modified_at,due_on,due_at,start_on,assignee.gid,assignee.name,workspace.gid,projects.gid,projects.name,memberships.project.gid,memberships.project.name,memberships.section.gid,memberships.section.name,tags.gid,tags.name,permalink_url,resource_subtype"
local TASK_SCOPE_OPT_FIELDS = "gid,workspace.gid,projects.gid"
local STORY_OPT_FIELDS = "gid,created_at,resource_subtype,text,type,created_by.gid,created_by.name"
local USER_OPT_FIELDS = "gid,name,email,workspaces.gid"
local TAG_OPT_FIELDS = "gid,name,color,created_at,workspace.gid"
local WORKSPACE_OPT_FIELDS = "gid,name,is_organization"
local ME_OPT_FIELDS = "gid,name,email,workspaces.gid,workspaces.name"

local VALID_SORT_BY: { [string]: boolean } = {
    due_date = true,
    created_at = true,
    completed_at = true,
    likes = true,
    modified_at = true,
}

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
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

local function invalid_response(status_code: any, msg: string, is_mutation: boolean?): { [string]: any }
    local mut = (is_mutation == true)
    return {
        success = false,
        status_code = tonumber(status_code) or 200,
        error_code = "invalid_response",
        error_kind = "invalid_response",
        error = msg,
        message = msg,
        post_2xx_ambiguous = mut,
        retryable = not mut,
    }
end

local function opt_limit(raw: any, default_limit: integer?): (integer?, error?)
    if raw == nil then return default_limit, nil end
    if type(raw) ~= "number" or raw ~= raw or raw ~= math.floor(raw) or raw < 1 or raw > 100 then
        return nil, invalid("limit must be an integer between 1 and 100")
    end
    return math.floor(raw) :: integer, nil
end

local function opt_bool(raw: any, label: string): (boolean?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "boolean" then
        return nil, invalid(label .. " must be a boolean")
    end
    return raw :: boolean, nil
end

local function opt_offset(raw: any): (string?, error?)
    return url_guard.opt_string(raw, "offset", 1024)
end

local function opt_iso_timestamp(raw: any, label: string): (string?, error?)
    local s, s_err = url_guard.opt_string(raw, label, 64)
    if s_err then return nil, s_err end
    if not s then return nil, nil end
    local parsed = timestamp.parse(s)
    if not parsed then
        return nil, invalid(label .. " must be a valid RFC3339/ISO-8601 timestamp")
    end
    return parsed.rfc3339, nil
end

local function require_confirm(args: { [string]: any }, action: string): error?
    if args.confirm ~= true then
        return invalid(action .. " requires explicit confirm=true")
    end
    return nil
end

local function check_workspace_allowed(conn: any, workspace_gid: string): error?
    local allow = conn.allowed_workspace_gids
    if allow ~= nil and not allow[workspace_gid] then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Asana workspace " .. workspace_gid .. " is not permitted by allowed_workspace_gids",
            details = { reason = "workspace_not_allowed", workspace_gid = workspace_gid },
        })
    end
    return nil
end

local function check_project_allowed(conn: any, project_gid: string): error?
    local allow = conn.allowed_project_gids
    if allow ~= nil and not allow[project_gid] then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Asana project " .. project_gid .. " is not permitted by allowed_project_gids",
            details = { reason = "project_not_allowed", project_gid = project_gid },
        })
    end
    return nil
end

local function check_task_scope_allowed(conn: any, raw_task: { [string]: any }): error?
    local ws = type(raw_task.workspace) == "table" and (raw_task.workspace :: { [string]: any }) or nil
    local ws_gid = ws and trim(ws.gid) or ""
    if conn.allowed_workspace_gids ~= nil then
        if ws_gid == "" or not conn.allowed_workspace_gids[ws_gid] then
            return errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana task workspace is not permitted by allowed_workspace_gids",
                details = { reason = "workspace_not_allowed", workspace_gid = ws_gid },
            })
        end
    end
    if conn.allowed_project_gids ~= nil then
        local projs = type(raw_task.projects) == "table" and (raw_task.projects :: { any }) or {}
        local matched = false
        for _, p in ipairs(projs) do
            if type(p) == "table" then
                local pgid = trim((p :: { [string]: any }).gid)
                if pgid ~= "" and conn.allowed_project_gids[pgid] then
                    matched = true
                    break
                end
            end
        end
        if not matched then
            return errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana task is not in any project permitted by allowed_project_gids",
                details = { reason = "project_not_allowed" },
            })
        end
    end
    return nil
end

local function extract_next_offset(parsed: any): string?
    if type(parsed) ~= "table" then return nil end
    local np = (parsed :: { [string]: any }).next_page
    if type(np) ~= "table" then return nil end
    local off = (np :: { [string]: any }).offset
    if type(off) == "string" and trim(off) ~= "" then
        return trim(off)
    end
    return nil
end

local function normalize_workspace(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        gid = trim(r.gid),
        name = tostring(r.name or ""),
        is_organization = r.is_organization == true,
    }
end

local function normalize_project(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local ws = type(r.workspace) == "table" and (r.workspace :: { [string]: any }) or {}
    local owner = type(r.owner) == "table" and (r.owner :: { [string]: any }) or {}
    local mod = timestamp.parse(r.modified_at)
    local cre = timestamp.parse(r.created_at)
    return {
        gid = trim(r.gid),
        name = tostring(r.name or ""),
        archived = r.archived == true,
        completed = r.completed == true,
        color = type(r.color) == "string" and r.color or nil,
        public = r.public == true,
        notes = type(r.notes) == "string" and r.notes or nil,
        due_on = type(r.due_on) == "string" and r.due_on or nil,
        owner_gid = trim(owner.gid) ~= "" and trim(owner.gid) or nil,
        owner_name = type(owner.name) == "string" and owner.name or nil,
        workspace_gid = trim(ws.gid) ~= "" and trim(ws.gid) or nil,
        workspace_name = type(ws.name) == "string" and ws.name or nil,
        permalink_url = type(r.permalink_url) == "string" and r.permalink_url or nil,
        created_at = cre and cre.rfc3339nano or (type(r.created_at) == "string" and r.created_at or nil),
        modified_at = mod and mod.rfc3339nano or (type(r.modified_at) == "string" and r.modified_at or nil),
    }
end

local function normalize_section(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local proj = type(r.project) == "table" and (r.project :: { [string]: any }) or {}
    local cre = timestamp.parse(r.created_at)
    return {
        gid = trim(r.gid),
        name = tostring(r.name or ""),
        project_gid = trim(proj.gid) ~= "" and trim(proj.gid) or nil,
        project_name = type(proj.name) == "string" and proj.name or nil,
        created_at = cre and cre.rfc3339nano or (type(r.created_at) == "string" and r.created_at or nil),
    }
end

local function normalize_task(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local ws = type(r.workspace) == "table" and (r.workspace :: { [string]: any }) or {}
    local assignee = type(r.assignee) == "table" and (r.assignee :: { [string]: any }) or {}
    local mod = timestamp.parse(r.modified_at)
    local cre = timestamp.parse(r.created_at)
    local comp = timestamp.parse(r.completed_at)

    local project_gids: { string } = {}
    if type(r.projects) == "table" then
        for _, p in ipairs(r.projects :: { any }) do
            if type(p) == "table" and trim((p :: { [string]: any }).gid) ~= "" then
                project_gids[#project_gids + 1] = trim((p :: { [string]: any }).gid)
            end
        end
    end

    local memberships: { any } = {}
    if type(r.memberships) == "table" then
        for _, m in ipairs(r.memberships :: { any }) do
            if type(m) == "table" then
                local mt = m :: { [string]: any }
                local mp = type(mt.project) == "table" and (mt.project :: { [string]: any }) or {}
                local ms = type(mt.section) == "table" and (mt.section :: { [string]: any }) or {}
                memberships[#memberships + 1] = {
                    project_gid = trim(mp.gid) ~= "" and trim(mp.gid) or nil,
                    project_name = type(mp.name) == "string" and mp.name or nil,
                    section_gid = trim(ms.gid) ~= "" and trim(ms.gid) or nil,
                    section_name = type(ms.name) == "string" and ms.name or nil,
                }
            end
        end
    end

    local tags: { any } = {}
    if type(r.tags) == "table" then
        for _, tg in ipairs(r.tags :: { any }) do
            if type(tg) == "table" and trim((tg :: { [string]: any }).gid) ~= "" then
                tags[#tags + 1] = {
                    gid = trim((tg :: { [string]: any }).gid),
                    name = type((tg :: { [string]: any }).name) == "string" and (tg :: { [string]: any }).name or nil,
                }
            end
        end
    end

    return {
        gid = trim(r.gid),
        name = tostring(r.name or ""),
        notes = type(r.notes) == "string" and r.notes or nil,
        completed = r.completed == true,
        completed_at = comp and comp.rfc3339nano or (type(r.completed_at) == "string" and r.completed_at or nil),
        due_on = type(r.due_on) == "string" and r.due_on or nil,
        due_at = type(r.due_at) == "string" and r.due_at or nil,
        start_on = type(r.start_on) == "string" and r.start_on or nil,
        assignee_gid = trim(assignee.gid) ~= "" and trim(assignee.gid) or nil,
        assignee_name = type(assignee.name) == "string" and assignee.name or nil,
        workspace_gid = trim(ws.gid) ~= "" and trim(ws.gid) or nil,
        project_gids = project_gids,
        memberships = memberships,
        tags = tags,
        resource_subtype = type(r.resource_subtype) == "string" and r.resource_subtype or nil,
        permalink_url = type(r.permalink_url) == "string" and r.permalink_url or nil,
        created_at = cre and cre.rfc3339nano or (type(r.created_at) == "string" and r.created_at or nil),
        modified_at = mod and mod.rfc3339nano or (type(r.modified_at) == "string" and r.modified_at or nil),
    }
end

local function normalize_story(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local by = type(r.created_by) == "table" and (r.created_by :: { [string]: any }) or {}
    local cre = timestamp.parse(r.created_at)
    return {
        gid = trim(r.gid),
        type = type(r.type) == "string" and r.type or nil,
        resource_subtype = type(r.resource_subtype) == "string" and r.resource_subtype or nil,
        text = type(r.text) == "string" and r.text or "",
        created_by_gid = trim(by.gid) ~= "" and trim(by.gid) or nil,
        created_by_name = type(by.name) == "string" and by.name or nil,
        created_at = cre and cre.rfc3339nano or (type(r.created_at) == "string" and r.created_at or nil),
    }
end

local function normalize_user(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        gid = trim(r.gid),
        name = tostring(r.name or ""),
        email = type(r.email) == "string" and r.email or nil,
    }
end

local function normalize_tag(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local ws = type(r.workspace) == "table" and (r.workspace :: { [string]: any }) or {}
    local cre = timestamp.parse(r.created_at)
    return {
        gid = trim(r.gid),
        name = tostring(r.name or ""),
        color = type(r.color) == "string" and r.color or nil,
        workspace_gid = trim(ws.gid) ~= "" and trim(ws.gid) or nil,
        created_at = cre and cre.rfc3339nano or (type(r.created_at) == "string" and r.created_at or nil),
    }
end

local MAX_DISCOVERY_PAGES = 20

local function discovery_failure(res: any, label: string): error
    local status = type(res) == "table" and tonumber((res :: { [string]: any }).status_code) or 0
    local detail = type(res) == "table" and tostring((res :: { [string]: any }).error or "") or ""
    local msg = "Asana " .. label .. " discovery failed"
    if detail ~= "" then msg = msg .. ": " .. detail end
    if status == 401 or status == 403 then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = msg,
            details = { status_code = status },
        })
    end
    if status == 404 then
        return errors.new({
            kind = errors.NOT_FOUND,
            message = msg,
            details = { status_code = status },
        })
    end
    if status == 429 then
        return errors.new({
            kind = errors.RATE_LIMITED,
            retryable = true,
            message = msg,
            details = {
                status_code = 429,
                retry_after_ms = type(res) == "table" and (res :: { [string]: any }).retry_after_ms or nil,
            },
        })
    end
    return errors.new({
        kind = errors.UNAVAILABLE,
        retryable = true,
        message = msg,
    })
end

-- Resolves workspace_gid: explicit arg -> default_workspace_gid -> single-workspace
-- auto-discovery via paginated GET /workspaces (filtered by allowed_workspace_gids),
-- failing closed when 0 or >1 workspaces match.
function M.resolve_workspace_gid(conn: any, explicit_gid: any, deadline: string?): (string?, any?, error?)
    local gid: string? = nil
    if explicit_gid ~= nil then
        local v, v_err = url_guard.validate_gid(explicit_gid, "workspace_gid")
        if v_err or not v then return nil, nil, v_err end
        gid = v
    elseif type(conn.default_workspace_gid) == "string" and conn.default_workspace_gid ~= "" then
        gid = conn.default_workspace_gid
    end

    if gid then
        local allow_err = check_workspace_allowed(conn, gid)
        if allow_err then return nil, nil, allow_err end
        return gid, nil, nil
    end

    local candidates: { string } = {}
    local seen: { [string]: boolean } = {}
    local current_offset: string? = nil

    for _page = 1, MAX_DISCOVERY_PAGES do
        local params: { [string]: string? } = {
            opt_fields = WORKSPACE_OPT_FIELDS,
            limit = "100",
        }
        if current_offset then params.offset = current_offset end

        local res, req_err = M._api.get(conn, "/api/1.0/workspaces", params, deadline)
        if req_err then return nil, nil, req_err end
        if type(res) ~= "table" or res.success ~= true then return nil, res, nil end

        local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
        if not is_json_array(raw_list) then
            return nil, invalid_response(res.status_code, "Asana workspaces response missing data array", false), nil
        end

        for _, row in ipairs(raw_list :: { any }) do
            if type(row) == "table" then
                local wgid = trim((row :: { [string]: any }).gid)
                if wgid:match("^[0-9]+$") and not seen[wgid] then
                    seen[wgid] = true
                    if conn.allowed_workspace_gids == nil or conn.allowed_workspace_gids[wgid] then
                        candidates[#candidates + 1] = wgid
                    end
                end
            end
        end
        if #candidates > 1 then
            return nil, nil, invalid(
                "Multiple Asana workspaces (" .. tostring(#candidates) .. "+) are accessible; pass workspace_gid or configure default_workspace_gid"
            )
        end
        local next_off = extract_next_offset(res.data)
        if not next_off or next_off == current_offset then
            break
        end
        current_offset = next_off
    end

    if #candidates == 0 then
        return nil, nil, errors.new({
            kind = errors.NOT_FOUND,
            message = "No permitted Asana workspaces found for this connection",
        })
    end
    return candidates[1], nil, nil
end

-- Pre-fetches a task's workspace/projects and enforces allowlists when configured.
local function verify_task_allowlists(conn: any, task_gid: string, deadline: string?): (any?, error?)
    if conn.allowed_workspace_gids == nil and conn.allowed_project_gids == nil then
        return nil, nil
    end
    local res, req_err = M._api.get(conn, "/api/1.0/tasks/" .. task_gid, {
        opt_fields = TASK_SCOPE_OPT_FIELDS,
    }, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    local raw_task = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if type(raw_task) ~= "table" then
        return invalid_response(res.status_code, "Asana task scope lookup missing data object", false), nil
    end
    local scope_err = check_task_scope_allowed(conn, raw_task :: { [string]: any })
    if scope_err then return nil, scope_err end
    return nil, nil
end

-- Pre-fetches a section's parent project/workspace and enforces allowlists when configured.
local function verify_section_allowlists(conn: any, section_gid: string, deadline: string?): (string?, any?, error?)
    if conn.allowed_workspace_gids == nil and conn.allowed_project_gids == nil then
        return nil, nil, nil
    end
    local res, req_err = M._api.get(conn, "/api/1.0/sections/" .. section_gid, {
        opt_fields = SECTION_OPT_FIELDS,
    }, deadline)
    if req_err then return nil, nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return nil, res, nil end
    local raw_sec = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if type(raw_sec) ~= "table" then
        return nil, invalid_response(res.status_code, "Asana section lookup missing data object", false), nil
    end
    local proj = type((raw_sec :: { [string]: any }).project) == "table" and ((raw_sec :: { [string]: any }).project :: { [string]: any }) or {}
    local pgid = trim(proj.gid)
    local pws = type(proj.workspace) == "table" and (proj.workspace :: { [string]: any }) or {}
    local wgid = trim(pws.gid)
    if conn.allowed_workspace_gids ~= nil then
        if wgid == "" or not conn.allowed_workspace_gids[wgid] then
            return nil, nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana section workspace is not permitted by allowed_workspace_gids",
                details = { reason = "workspace_not_allowed", workspace_gid = wgid },
            })
        end
    end
    if conn.allowed_project_gids ~= nil then
        if pgid == "" or not conn.allowed_project_gids[pgid] then
            return nil, nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana section project is not permitted by allowed_project_gids",
                details = { reason = "project_not_allowed", project_gid = pgid },
            })
        end
    end
    return pgid ~= "" and pgid or nil, nil, nil
end

function M.load_connection(connection_id: string, write: boolean): (any?, error?)
    return M._config.load_connection(connection_id, write)
end

-- ─── Read Operations ─────────────────────────────────────────────────────────

function M.get_me(connection_id: string, _args: any?, deadline: string?): (any?, error?)
    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/1.0/users/me", { opt_fields = ME_OPT_FIELDS }, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if type(data) ~= "table" or trim((data :: { [string]: any }).gid) == "" then
        return invalid_response(res.status_code, "Asana /users/me response missing user data", false), nil
    end
    local dt = data :: { [string]: any }
    local workspaces: { any } = {}
    if type(dt.workspaces) == "table" then
        for _, w in ipairs(dt.workspaces :: { any }) do
            if type(w) == "table" then
                local wgid = trim((w :: { [string]: any }).gid)
                if wgid ~= "" and (conn.allowed_workspace_gids == nil or conn.allowed_workspace_gids[wgid]) then
                    workspaces[#workspaces + 1] = normalize_workspace(w)
                end
            end
        end
    end
    return {
        success = true,
        user = {
            gid = trim(dt.gid),
            name = tostring(dt.name or ""),
            email = type(dt.email) == "string" and dt.email or nil,
        },
        workspaces = workspaces,
        default_workspace_gid = conn.default_workspace_gid,
    }, nil
end

function M.test_connection(connection_id: string, deadline: string?): (any?, error?)
    local res, err = M.get_me(connection_id, nil, deadline)
    if err then
        return { success = false, error = tostring(err) }, nil
    end
    if type(res) ~= "table" or res.success ~= true then
        return {
            success = false,
            error = type(res) == "table" and tostring((res :: any).error or "Asana connection test failed") or "Asana connection test failed",
            status_code = type(res) == "table" and (res :: any).status_code or nil,
        }, nil
    end
    local user = (res :: { [string]: any }).user or {}
    local ws = (res :: { [string]: any }).workspaces or {}
    return {
        success = true,
        message = "Connected to Asana as " .. tostring((user :: any).name or "Unknown"),
        details = {
            user_gid = (user :: any).gid,
            name = (user :: any).name,
            email = (user :: any).email,
            workspace_count = #ws,
            default_workspace_gid = (res :: any).default_workspace_gid,
        },
    }, nil
end

function M.list_workspaces(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit, l_err = opt_limit(a.limit, 100)
    if l_err then return nil, l_err end
    local offset, o_err = opt_offset(a.offset)
    if o_err then return nil, o_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local params: { [string]: string? } = {
        opt_fields = WORKSPACE_OPT_FIELDS,
        limit = tostring(limit),
    }
    if offset then params.offset = offset end

    local res, req_err = M._api.get(conn, "/api/1.0/workspaces", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Asana workspaces response missing data array", false), nil
    end
    local workspaces: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        if type(row) == "table" then
            local nw = normalize_workspace(row)
            if nw.gid ~= "" and (conn.allowed_workspace_gids == nil or conn.allowed_workspace_gids[nw.gid]) then
                workspaces[#workspaces + 1] = nw
            end
        end
    end
    local next_offset = extract_next_offset(res.data)
    return {
        success = true,
        workspaces = workspaces,
        count = #workspaces,
        next_offset = next_offset,
        has_more = (next_offset ~= nil),
    }, nil
end

function M.list_projects(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit, l_err = opt_limit(a.limit, 100)
    if l_err then return nil, l_err end
    local offset, o_err = opt_offset(a.offset)
    if o_err then return nil, o_err end
    local archived, ar_err = opt_bool(a.archived, "archived")
    if ar_err then return nil, ar_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local ws_gid, ws_fail, ws_err = M.resolve_workspace_gid(conn, a.workspace_gid, deadline)
    if ws_err then return nil, ws_err end
    if ws_fail or not ws_gid then return ws_fail, nil end

    local params: { [string]: string? } = {
        opt_fields = PROJECT_OPT_FIELDS,
        limit = tostring(limit),
    }
    if offset then params.offset = offset end
    if archived ~= nil then params.archived = tostring(archived) end

    local res, req_err = M._api.get(conn, "/api/1.0/workspaces/" .. ws_gid .. "/projects", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Asana projects response missing data array", false), nil
    end
    local projects: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        if type(row) == "table" then
            local np = normalize_project(row)
            if np.gid ~= "" and (conn.allowed_project_gids == nil or conn.allowed_project_gids[np.gid]) then
                if not np.workspace_gid then np.workspace_gid = ws_gid end
                projects[#projects + 1] = np
            end
        end
    end
    local next_offset = extract_next_offset(res.data)
    return {
        success = true,
        workspace_gid = ws_gid,
        projects = projects,
        count = #projects,
        next_offset = next_offset,
        has_more = (next_offset ~= nil),
    }, nil
end

function M.get_project(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project_gid, pg_err = url_guard.validate_gid(a.project_gid, "project_gid")
    if pg_err or not project_gid then return nil, pg_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local allow_p = check_project_allowed(conn, project_gid)
    if allow_p then return nil, allow_p end

    local res, req_err = M._api.get(conn, "/api/1.0/projects/" .. project_gid, {
        opt_fields = PROJECT_OPT_FIELDS,
    }, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if type(data) ~= "table" or trim((data :: { [string]: any }).gid) == "" then
        return invalid_response(res.status_code, "Asana project response missing data object", false), nil
    end
    local proj = normalize_project(data)
    if conn.allowed_workspace_gids ~= nil then
        if not proj.workspace_gid or not conn.allowed_workspace_gids[proj.workspace_gid] then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana project workspace is not permitted by allowed_workspace_gids",
                details = { reason = "workspace_not_allowed", workspace_gid = proj.workspace_gid },
            })
        end
    end
    return {
        success = true,
        project = proj,
    }, nil
end

function M.list_sections(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project_gid, pg_err = url_guard.validate_gid(a.project_gid, "project_gid")
    if pg_err or not project_gid then return nil, pg_err end
    local limit, l_err = opt_limit(a.limit, 100)
    if l_err then return nil, l_err end
    local offset, o_err = opt_offset(a.offset)
    if o_err then return nil, o_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local allow_p = check_project_allowed(conn, project_gid)
    if allow_p then return nil, allow_p end

    if conn.allowed_workspace_gids ~= nil then
        local proj_check, p_err = M._api.get(conn, "/api/1.0/projects/" .. project_gid, {
            opt_fields = "gid,workspace.gid",
        }, deadline)
        if p_err then return nil, p_err end
        if type(proj_check) ~= "table" or proj_check.success ~= true then return proj_check, nil end
        local pdata = type(proj_check.data) == "table" and (proj_check.data :: { [string]: any }).data or nil
        local pws = type(pdata) == "table" and type((pdata :: { [string]: any }).workspace) == "table"
            and trim(((pdata :: { [string]: any }).workspace :: { [string]: any }).gid) or ""
        if pws == "" or not conn.allowed_workspace_gids[pws] then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Asana project workspace is not permitted by allowed_workspace_gids",
                details = { reason = "workspace_not_allowed", workspace_gid = pws },
            })
        end
    end

    local params: { [string]: string? } = {
        opt_fields = SECTION_OPT_FIELDS,
        limit = tostring(limit),
    }
    if offset then params.offset = offset end

    local res, req_err = M._api.get(conn, "/api/1.0/projects/" .. project_gid .. "/sections", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Asana sections response missing data array", false), nil
    end
    local sections: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        if type(row) == "table" then
            sections[#sections + 1] = normalize_section(row)
        end
    end
    local next_offset = extract_next_offset(res.data)
    return {
        success = true,
        project_gid = project_gid,
        sections = sections,
        count = #sections,
        next_offset = next_offset,
        has_more = (next_offset ~= nil),
    }, nil
end

function M.list_tasks(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project_gid, pg_err = url_guard.opt_gid(a.project_gid, "project_gid")
    if pg_err then return nil, pg_err end
    local section_gid, sg_err = url_guard.opt_gid(a.section_gid, "section_gid")
    if sg_err then return nil, sg_err end
    local workspace_gid_arg, wg_err = url_guard.opt_gid(a.workspace_gid, "workspace_gid")
    if wg_err then return nil, wg_err end
    local assignee, as_err = url_guard.opt_string(a.assignee, "assignee", 64)
    if as_err then return nil, as_err end
    if assignee and assignee ~= "me" and not assignee:match("^[0-9]+$") then
        return nil, invalid("assignee must be 'me' or a numeric Asana user GID")
    end
    local modified_since, ms_err = opt_iso_timestamp(a.modified_since, "modified_since")
    if ms_err then return nil, ms_err end
    local completed_since: string? = nil
    if a.completed_since ~= nil then
        local cs_raw, cs_err = url_guard.opt_string(a.completed_since, "completed_since", 64)
        if cs_err then return nil, cs_err end
        if cs_raw == "now" then
            completed_since = "now"
        else
            local cs_ts, cst_err = opt_iso_timestamp(cs_raw, "completed_since")
            if cst_err then return nil, cst_err end
            completed_since = cs_ts
        end
    end
    local limit, l_err = opt_limit(a.limit, 100)
    if l_err then return nil, l_err end
    local offset, o_err = opt_offset(a.offset)
    if o_err then return nil, o_err end

    local scope_count = (project_gid and 1 or 0) + (section_gid and 1 or 0) + (assignee and 1 or 0)
    if scope_count == 0 then
        return nil, invalid("list_tasks requires exactly one of project_gid, section_gid, or assignee (with workspace_gid)")
    end
    if scope_count > 1 then
        return nil, invalid("list_tasks accepts only one of project_gid, section_gid, or assignee; these scopes are mutually exclusive in Asana")
    end
    if workspace_gid_arg ~= nil and not assignee then
        return nil, invalid("workspace_gid in list_tasks is only valid when paired with assignee")
    end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local params: { [string]: string? } = {
        opt_fields = TASK_OPT_FIELDS,
        limit = tostring(limit),
    }
    if offset then params.offset = offset end
    if modified_since then params.modified_since = modified_since end
    if completed_since then params.completed_since = completed_since end

    local resolved_ws: string? = nil
    if project_gid then
        local ap_err = check_project_allowed(conn, project_gid)
        if ap_err then return nil, ap_err end
        if conn.allowed_workspace_gids ~= nil then
            local pcheck, perr = M._api.get(conn, "/api/1.0/projects/" .. project_gid, { opt_fields = "gid,workspace.gid" }, deadline)
            if perr then return nil, perr end
            if type(pcheck) ~= "table" or pcheck.success ~= true then return pcheck, nil end
            local pdata = type(pcheck.data) == "table" and (pcheck.data :: { [string]: any }).data or nil
            local pws = type(pdata) == "table" and type((pdata :: { [string]: any }).workspace) == "table"
                and trim(((pdata :: { [string]: any }).workspace :: { [string]: any }).gid) or ""
            if pws == "" or not conn.allowed_workspace_gids[pws] then
                return nil, errors.new({
                    kind = errors.PERMISSION_DENIED,
                    message = "Asana project workspace is not permitted by allowed_workspace_gids",
                    details = { reason = "workspace_not_allowed", workspace_gid = pws },
                })
            end
            resolved_ws = pws
        end
        params.project = project_gid
    elseif section_gid then
        local _, sec_fail, sec_err = verify_section_allowlists(conn, section_gid, deadline)
        if sec_err then return nil, sec_err end
        if sec_fail then return sec_fail, nil end
        params.section = section_gid
    else
        local ws_gid, ws_fail, ws_err = M.resolve_workspace_gid(conn, workspace_gid_arg, deadline)
        if ws_err then return nil, ws_err end
        if ws_fail or not ws_gid then return ws_fail, nil end
        resolved_ws = ws_gid
        params.workspace = ws_gid
        params.assignee = assignee
    end

    local res, req_err = M._api.get(conn, "/api/1.0/tasks", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Asana tasks response missing data array", false), nil
    end
    local tasks: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        if type(row) == "table" then
            local rt = row :: { [string]: any }
            if conn.allowed_project_gids == nil or project_gid ~= nil or section_gid ~= nil or check_task_scope_allowed(conn, rt) == nil then
                local nt = normalize_task(rt)
                if not resolved_ws and nt.workspace_gid then resolved_ws = nt.workspace_gid end
                tasks[#tasks + 1] = nt
            end
        end
    end
    local next_offset = extract_next_offset(res.data)
    return {
        success = true,
        workspace_gid = resolved_ws,
        tasks = tasks,
        count = #tasks,
        next_offset = next_offset,
        has_more = (next_offset ~= nil),
    }, nil
end

function M.search_tasks(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local text, t_err = url_guard.opt_string(a.text, "text", 500)
    if t_err then return nil, t_err end
    local completed, cp_err = opt_bool(a.completed, "completed")
    if cp_err then return nil, cp_err end
    local assignee_gid, ag_err = url_guard.opt_string(a.assignee_gid, "assignee_gid", 64)
    if ag_err then return nil, ag_err end
    if assignee_gid and assignee_gid ~= "me" and not assignee_gid:match("^[0-9]+$") then
        return nil, invalid("assignee_gid must be 'me' or a numeric Asana user GID")
    end
    local project_gid, pg_err = url_guard.opt_gid(a.project_gid, "project_gid")
    if pg_err then return nil, pg_err end
    local section_gid, sg_err = url_guard.opt_gid(a.section_gid, "section_gid")
    if sg_err then return nil, sg_err end
    local tag_gid, tg_err = url_guard.opt_gid(a.tag_gid, "tag_gid")
    if tg_err then return nil, tg_err end
    local modified_after, ma_err = opt_iso_timestamp(a.modified_after, "modified_after")
    if ma_err then return nil, ma_err end
    local due_before: string? = nil
    if a.due_on_before ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.due_on_before, "due_on_before")
        if d_err then return nil, d_err end
        due_before = d
    end
    local due_after: string? = nil
    if a.due_on_after ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.due_on_after, "due_on_after")
        if d_err then return nil, d_err end
        due_after = d
    end
    local sort_by, sb_err = url_guard.opt_string(a.sort_by, "sort_by", 32)
    if sb_err then return nil, sb_err end
    if sort_by and not VALID_SORT_BY[sort_by] then
        return nil, invalid("sort_by must be due_date, created_at, completed_at, likes, or modified_at")
    end
    local sort_asc, sa_err = opt_bool(a.sort_ascending, "sort_ascending")
    if sa_err then return nil, sa_err end
    local limit, l_err = opt_limit(a.limit, 50)
    if l_err then return nil, l_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local ws_gid, ws_fail, ws_err = M.resolve_workspace_gid(conn, a.workspace_gid, deadline)
    if ws_err then return nil, ws_err end
    if ws_fail or not ws_gid then return ws_fail, nil end

    if project_gid then
        local ap_err = check_project_allowed(conn, project_gid)
        if ap_err then return nil, ap_err end
        if conn.allowed_workspace_gids ~= nil then
            local pcheck, perr = M._api.get(conn, "/api/1.0/projects/" .. project_gid, { opt_fields = "gid,workspace.gid" }, deadline)
            if perr then return nil, perr end
            if type(pcheck) ~= "table" or pcheck.success ~= true then return pcheck, nil end
            local pdata = type(pcheck.data) == "table" and (pcheck.data :: { [string]: any }).data or nil
            local pws = type(pdata) == "table" and type((pdata :: { [string]: any }).workspace) == "table"
                and trim(((pdata :: { [string]: any }).workspace :: { [string]: any }).gid) or ""
            if pws == "" or not conn.allowed_workspace_gids[pws] then
                return nil, errors.new({
                    kind = errors.PERMISSION_DENIED,
                    message = "Asana target project workspace is not permitted by allowed_workspace_gids",
                    details = { reason = "workspace_not_allowed", workspace_gid = pws },
                })
            end
        end
    end
    if section_gid then
        local _, sec_fail, sec_err = verify_section_allowlists(conn, section_gid, deadline)
        if sec_err then return nil, sec_err end
        if sec_fail then return sec_fail, nil end
    end

    local params: { [string]: string? } = {
        opt_fields = TASK_OPT_FIELDS,
        limit = tostring(limit),
    }
    if text then params.text = text end
    if completed ~= nil then params.completed = tostring(completed) end
    if assignee_gid then params["assignee.any"] = assignee_gid end
    if project_gid then params["projects.any"] = project_gid end
    if section_gid then params["sections.any"] = section_gid end
    if tag_gid then params["tags.any"] = tag_gid end
    if modified_after then params["modified_at.after"] = modified_after end
    if due_before then params["due_on.before"] = due_before end
    if due_after then params["due_on.after"] = due_after end
    if sort_by then params.sort_by = sort_by end
    if sort_asc ~= nil then params.sort_ascending = tostring(sort_asc) end

    local res, req_err = M._api.get(conn, "/api/1.0/workspaces/" .. ws_gid .. "/tasks/search", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Asana search_tasks response missing data array", false), nil
    end
    local tasks: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        if type(row) == "table" then
            local rt = row :: { [string]: any }
            if conn.allowed_project_gids == nil or check_task_scope_allowed(conn, rt) == nil then
                tasks[#tasks + 1] = normalize_task(rt)
            end
        end
    end
    return {
        success = true,
        workspace_gid = ws_gid,
        tasks = tasks,
        count = #tasks,
    }, nil
end

function M.get_task(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local task_gid, tg_err = url_guard.validate_gid(a.task_gid, "task_gid")
    if tg_err or not task_gid then return nil, tg_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/1.0/tasks/" .. task_gid, {
        opt_fields = TASK_OPT_FIELDS,
    }, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if type(data) ~= "table" or trim((data :: { [string]: any }).gid) == "" then
        return invalid_response(res.status_code, "Asana task response missing data object", false), nil
    end
    local scope_err = check_task_scope_allowed(conn, data :: { [string]: any })
    if scope_err then return nil, scope_err end

    return {
        success = true,
        task = normalize_task(data),
    }, nil
end

function M.list_task_stories(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local task_gid, tg_err = url_guard.validate_gid(a.task_gid, "task_gid")
    if tg_err or not task_gid then return nil, tg_err end
    local limit, l_err = opt_limit(a.limit, 100)
    if l_err then return nil, l_err end
    local offset, o_err = opt_offset(a.offset)
    if o_err then return nil, o_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local scope_fail, scope_err = verify_task_allowlists(conn, task_gid, deadline)
    if scope_err then return nil, scope_err end
    if scope_fail then return scope_fail, nil end

    local params: { [string]: string? } = {
        opt_fields = STORY_OPT_FIELDS,
        limit = tostring(limit),
    }
    if offset then params.offset = offset end

    local res, req_err = M._api.get(conn, "/api/1.0/tasks/" .. task_gid .. "/stories", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Asana stories response missing data array", false), nil
    end
    local stories: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        if type(row) == "table" then
            stories[#stories + 1] = normalize_story(row)
        end
    end
    local next_offset = extract_next_offset(res.data)
    return {
        success = true,
        task_gid = task_gid,
        stories = stories,
        count = #stories,
        next_offset = next_offset,
        has_more = (next_offset ~= nil),
    }, nil
end

function M.list_users(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit, l_err = opt_limit(a.limit, 100)
    if l_err then return nil, l_err end
    local offset, o_err = opt_offset(a.offset)
    if o_err then return nil, o_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local ws_gid, ws_fail, ws_err = M.resolve_workspace_gid(conn, a.workspace_gid, deadline)
    if ws_err then return nil, ws_err end
    if ws_fail or not ws_gid then return ws_fail, nil end

    -- /workspaces/{gid}/users stops at 2000 users; /users pages through all.
    local params: { [string]: string? } = {
        workspace = ws_gid,
        opt_fields = USER_OPT_FIELDS,
        limit = tostring(limit),
    }
    if offset then params.offset = offset end

    local res, req_err = M._api.get(conn, "/api/1.0/users", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Asana users response missing data array", false), nil
    end
    local users: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        if type(row) == "table" then
            users[#users + 1] = normalize_user(row)
        end
    end
    local next_offset = extract_next_offset(res.data)
    return {
        success = true,
        workspace_gid = ws_gid,
        users = users,
        count = #users,
        next_offset = next_offset,
        has_more = (next_offset ~= nil),
    }, nil
end

function M.list_tags(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit, l_err = opt_limit(a.limit, 100)
    if l_err then return nil, l_err end
    local offset, o_err = opt_offset(a.offset)
    if o_err then return nil, o_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local ws_gid, ws_fail, ws_err = M.resolve_workspace_gid(conn, a.workspace_gid, deadline)
    if ws_err then return nil, ws_err end
    if ws_fail or not ws_gid then return ws_fail, nil end

    local params: { [string]: string? } = {
        opt_fields = TAG_OPT_FIELDS,
        limit = tostring(limit),
    }
    if offset then params.offset = offset end

    local res, req_err = M._api.get(conn, "/api/1.0/workspaces/" .. ws_gid .. "/tags", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Asana tags response missing data array", false), nil
    end
    local tags: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        if type(row) == "table" then
            tags[#tags + 1] = normalize_tag(row)
        end
    end
    local next_offset = extract_next_offset(res.data)
    return {
        success = true,
        workspace_gid = ws_gid,
        tags = tags,
        count = #tags,
        next_offset = next_offset,
        has_more = (next_offset ~= nil),
    }, nil
end

function M.discover_resources(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local explicit_ws: string? = nil
    if a.workspace_gid ~= nil then
        local wg, wg_err = url_guard.validate_gid(a.workspace_gid, "workspace_gid")
        if wg_err or not wg then return nil, wg_err end
        explicit_ws = wg
    end

    local resources: { any } = {}
    local workspaces: { any } = {}
    local ws_offset: string? = nil

    for _page = 1, MAX_DISCOVERY_PAGES do
        local ws_res, ws_err = M.list_workspaces(connection_id, { limit = 100, offset = ws_offset }, deadline)
        if ws_err then return nil, ws_err end
        if type(ws_res) ~= "table" or ws_res.success ~= true then
            return nil, discovery_failure(ws_res, "workspaces")
        end
        for _, w in ipairs((ws_res :: { [string]: any }).workspaces :: { any }) do
            local wt = w :: { [string]: any }
            workspaces[#workspaces + 1] = wt
            resources[#resources + 1] = {
                kind = "workspace",
                type = "workspace",
                id = wt.gid,
                name = wt.name,
                icon = "tabler:building",
                selectable = true,
                drillable = false,
            }
        end
        local next_off = (ws_res :: { [string]: any }).next_offset
        if type(next_off) ~= "string" or next_off == "" or next_off == ws_offset then
            break
        end
        ws_offset = next_off
    end

    local target_ws: string? = explicit_ws
    if not target_ws and #workspaces == 1 then
        target_ws = tostring((workspaces[1] :: { [string]: any }).gid or "")
        if target_ws == "" then target_ws = nil end
    end

    if target_ws ~= nil then
        local proj_offset: string? = nil
        for _page = 1, MAX_DISCOVERY_PAGES do
            local proj_res, p_err = M.list_projects(connection_id, {
                workspace_gid = target_ws,
                limit = 100,
                offset = proj_offset,
            }, deadline)
            if p_err then return nil, p_err end
            if type(proj_res) ~= "table" or proj_res.success ~= true then
                return nil, discovery_failure(proj_res, "projects")
            end
            for _, p in ipairs((proj_res :: { [string]: any }).projects :: { any }) do
                local pt = p :: { [string]: any }
                resources[#resources + 1] = {
                    kind = "project",
                    type = "project",
                    id = pt.gid,
                    name = pt.name,
                    icon = "tabler:folders",
                    selectable = true,
                    drillable = false,
                    workspace_gid = pt.workspace_gid,
                }
            end
            local next_off = (proj_res :: { [string]: any }).next_offset
            if type(next_off) ~= "string" or next_off == "" or next_off == proj_offset then
                break
            end
            proj_offset = next_off
        end
    end

    return {
        success = true,
        resources = resources,
        count = #resources,
    }, nil
end

-- ─── Approval-Gated Write Operations ─────────────────────────────────────────

function M.create_task(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cf_err = require_confirm(a, "create_task")
    if cf_err then return nil, cf_err end

    local name, n_err = url_guard.req_string(a.name, "name", 1024)
    if n_err or not name then return nil, n_err end
    local notes, nt_err = url_guard.opt_string(a.notes, "notes", 65536, true)
    if nt_err then return nil, nt_err end
    local assignee, as_err = url_guard.opt_string(a.assignee, "assignee", 64)
    if as_err then return nil, as_err end
    if assignee and assignee ~= "me" and not assignee:match("^[0-9]+$") then
        return nil, invalid("assignee must be 'me' or a numeric Asana user GID")
    end
    local due_on: string? = nil
    if a.due_on ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.due_on, "due_on")
        if d_err then return nil, d_err end
        due_on = d
    end
    local start_on: string? = nil
    if a.start_on ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.start_on, "start_on")
        if d_err then return nil, d_err end
        start_on = d
    end
    local completed, cp_err = opt_bool(a.completed, "completed")
    if cp_err then return nil, cp_err end
    local project_gid, pg_err = url_guard.opt_gid(a.project_gid, "project_gid")
    if pg_err then return nil, pg_err end
    local section_gid, sg_err = url_guard.opt_gid(a.section_gid, "section_gid")
    if sg_err then return nil, sg_err end
    if section_gid and not project_gid then
        return nil, invalid("section_gid requires project_gid when creating a task")
    end

    local projects: { string } = {}
    local seen_proj: { [string]: boolean } = {}
    if project_gid then
        projects[#projects + 1] = project_gid
        seen_proj[project_gid] = true
    end
    if a.project_gids ~= nil then
        if not is_json_array(a.project_gids) then
            return nil, invalid("project_gids must be an array of numeric Asana project GIDs")
        end
        local plist = a.project_gids :: { any }
        if #plist > 20 then
            return nil, invalid("project_gids exceeds maximum of 20 projects")
        end
        for i, raw_pg in ipairs(plist) do
            local pg, perr = url_guard.validate_gid(raw_pg, "project_gids[" .. tostring(i) .. "]")
            if perr or not pg then return nil, perr end
            if not seen_proj[pg] then
                projects[#projects + 1] = pg
                seen_proj[pg] = true
            end
        end
    end

    local tags: { string }? = nil
    if a.tag_gids ~= nil then
        if not is_json_array(a.tag_gids) then
            return nil, invalid("tag_gids must be an array of numeric Asana tag GIDs")
        end
        local tlist = a.tag_gids :: { any }
        if #tlist > 20 then
            return nil, invalid("tag_gids exceeds maximum of 20 tags")
        end
        tags = {}
        for i, raw_tg in ipairs(tlist) do
            local tg, terr = url_guard.validate_gid(raw_tg, "tag_gids[" .. tostring(i) .. "]")
            if terr or not tg then return nil, terr end
            (tags :: { string })[#(tags :: { string }) + 1] = tg
        end
    end

    local conn, c_err = M._config.load_connection(connection_id, true)
    if c_err or not conn then return nil, c_err end

    local ws_gid, ws_fail, ws_err = M.resolve_workspace_gid(conn, a.workspace_gid, deadline)
    if ws_err then return nil, ws_err end
    if ws_fail or not ws_gid then return ws_fail, nil end

    -- Enforce project allowlist on all target projects (and require at least one allowed project if allowlist is set).
    if conn.allowed_project_gids ~= nil then
        if #projects == 0 then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "create_task must specify a permitted project_gid when allowed_project_gids is configured",
                details = { reason = "project_not_allowed" },
            })
        end
    end
    for _, pg in ipairs(projects) do
        local ap_err = check_project_allowed(conn, pg)
        if ap_err then return nil, ap_err end
    end

    local body_data: { [string]: any } = {
        name = name,
        workspace = ws_gid,
    }
    if notes ~= nil then body_data.notes = notes end
    if assignee ~= nil then body_data.assignee = assignee end
    if due_on ~= nil then body_data.due_on = due_on end
    if start_on ~= nil then body_data.start_on = start_on end
    if completed ~= nil then body_data.completed = completed end
    if tags and #tags > 0 then body_data.tags = tags end
    if section_gid and project_gid then
        body_data.memberships = { { project = project_gid, section = section_gid } }
        if #projects > 1 then
            local extra_projects: { string } = {}
            for _, pg in ipairs(projects) do
                if pg ~= project_gid then extra_projects[#extra_projects + 1] = pg end
            end
            if #extra_projects > 0 then
                body_data.projects = extra_projects
            end
        end
    elseif #projects > 0 then
        body_data.projects = projects
    end

    local res, req_err = M._api.post(conn, "/api/1.0/tasks", { data = body_data }, {
        opt_fields = TASK_OPT_FIELDS,
    }, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if type(data) ~= "table" or not trim((data :: { [string]: any }).gid):match("^[0-9]+$") then
        return invalid_response(res.status_code, "Asana create_task response missing valid task gid", true), nil
    end
    return {
        success = true,
        workspace_gid = ws_gid,
        task = normalize_task(data),
    }, nil
end

function M.update_task(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cf_err = require_confirm(a, "update_task")
    if cf_err then return nil, cf_err end

    local task_gid, tg_err = url_guard.validate_gid(a.task_gid, "task_gid")
    if tg_err or not task_gid then return nil, tg_err end

    local body_data: { [string]: any } = {}
    if a.name ~= nil then
        local name, n_err = url_guard.req_string(a.name, "name", 1024)
        if n_err then return nil, n_err end
        body_data.name = name
    end
    if a.notes ~= nil then
        local notes, nt_err = url_guard.opt_string(a.notes, "notes", 65536, true)
        if nt_err then return nil, nt_err end
        body_data.notes = notes
    end
    if a.assignee ~= nil then
        local assignee, as_err = url_guard.req_string(a.assignee, "assignee", 64)
        if as_err then return nil, as_err end
        if assignee ~= "me" and not (assignee :: string):match("^[0-9]+$") then
            return nil, invalid("assignee must be 'me' or a numeric Asana user GID")
        end
        body_data.assignee = assignee
    end
    if a.due_on ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.due_on, "due_on")
        if d_err then return nil, d_err end
        body_data.due_on = d
    end
    if a.start_on ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.start_on, "start_on")
        if d_err then return nil, d_err end
        body_data.start_on = d
    end
    if a.completed ~= nil then
        local cp, cp_err = opt_bool(a.completed, "completed")
        if cp_err then return nil, cp_err end
        body_data.completed = cp
    end
    if next(body_data) == nil then
        return nil, invalid("update_task requires at least one updatable field (name, notes, assignee, due_on, start_on, completed)")
    end

    local conn, c_err = M._config.load_connection(connection_id, true)
    if c_err or not conn then return nil, c_err end

    local scope_fail, scope_err = verify_task_allowlists(conn, task_gid, deadline)
    if scope_err then return nil, scope_err end
    if scope_fail then return scope_fail, nil end

    local res, req_err = M._api.put(conn, "/api/1.0/tasks/" .. task_gid, { data = body_data }, {
        opt_fields = TASK_OPT_FIELDS,
    }, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if type(data) ~= "table" or not trim((data :: { [string]: any }).gid):match("^[0-9]+$") then
        return invalid_response(res.status_code, "Asana update_task response missing valid task gid", true), nil
    end
    return {
        success = true,
        task = normalize_task(data),
    }, nil
end

function M.add_comment(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cf_err = require_confirm(a, "add_comment")
    if cf_err then return nil, cf_err end

    local task_gid, tg_err = url_guard.validate_gid(a.task_gid, "task_gid")
    if tg_err or not task_gid then return nil, tg_err end
    local text, tx_err = url_guard.req_string(a.text, "text", 65536, true)
    if tx_err or not text then return nil, tx_err end
    local is_pinned, ip_err = opt_bool(a.is_pinned, "is_pinned")
    if ip_err then return nil, ip_err end

    local conn, c_err = M._config.load_connection(connection_id, true)
    if c_err or not conn then return nil, c_err end

    local scope_fail, scope_err = verify_task_allowlists(conn, task_gid, deadline)
    if scope_err then return nil, scope_err end
    if scope_fail then return scope_fail, nil end

    local body_data: { [string]: any } = { text = text }
    if is_pinned ~= nil then body_data.is_pinned = is_pinned end

    local res, req_err = M._api.post(conn, "/api/1.0/tasks/" .. task_gid .. "/stories", { data = body_data }, {
        opt_fields = STORY_OPT_FIELDS,
    }, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if type(data) ~= "table" or not trim((data :: { [string]: any }).gid):match("^[0-9]+$") then
        return invalid_response(res.status_code, "Asana add_comment response missing valid story gid", true), nil
    end
    return {
        success = true,
        task_gid = task_gid,
        story = normalize_story(data),
    }, nil
end

function M.add_task_to_project_section(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cf_err = require_confirm(a, "add_task_to_project_section")
    if cf_err then return nil, cf_err end

    local task_gid, tg_err = url_guard.validate_gid(a.task_gid, "task_gid")
    if tg_err or not task_gid then return nil, tg_err end
    local project_gid, pg_err = url_guard.opt_gid(a.project_gid, "project_gid")
    if pg_err then return nil, pg_err end
    local section_gid, sg_err = url_guard.opt_gid(a.section_gid, "section_gid")
    if sg_err then return nil, sg_err end
    if not project_gid and not section_gid then
        return nil, invalid("add_task_to_project_section requires project_gid, section_gid, or both")
    end

    local conn, c_err = M._config.load_connection(connection_id, true)
    if c_err or not conn then return nil, c_err end

    if project_gid then
        local ap_err = check_project_allowed(conn, project_gid)
        if ap_err then return nil, ap_err end
        if conn.allowed_workspace_gids ~= nil then
            local pcheck, perr = M._api.get(conn, "/api/1.0/projects/" .. project_gid, { opt_fields = "gid,workspace.gid" }, deadline)
            if perr then return nil, perr end
            if type(pcheck) ~= "table" or pcheck.success ~= true then return pcheck, nil end
            local pdata = type(pcheck.data) == "table" and (pcheck.data :: { [string]: any }).data or nil
            local pws = type(pdata) == "table" and type((pdata :: { [string]: any }).workspace) == "table"
                and trim(((pdata :: { [string]: any }).workspace :: { [string]: any }).gid) or ""
            if pws == "" or not conn.allowed_workspace_gids[pws] then
                return nil, errors.new({
                    kind = errors.PERMISSION_DENIED,
                    message = "Asana target project workspace is not permitted by allowed_workspace_gids",
                    details = { reason = "workspace_not_allowed", workspace_gid = pws },
                })
            end
        end
    end
    if section_gid then
        local sec_proj, sec_fail, sec_err = verify_section_allowlists(conn, section_gid, deadline)
        if sec_err then return nil, sec_err end
        if sec_fail then return sec_fail, nil end
        if project_gid and sec_proj and sec_proj ~= project_gid then
            return nil, invalid("section_gid does not belong to the specified project_gid")
        end
    end

    local scope_fail, scope_err = verify_task_allowlists(conn, task_gid, deadline)
    if scope_err then return nil, scope_err end
    if scope_fail then return scope_fail, nil end

    local res: any
    local req_err: error?
    if project_gid then
        local body_data: { [string]: any } = { project = project_gid }
        if section_gid then body_data.section = section_gid end
        res, req_err = M._api.post(conn, "/api/1.0/tasks/" .. task_gid .. "/addProject", { data = body_data }, nil, deadline)
    else
        res, req_err = M._api.post(conn, "/api/1.0/sections/" .. (section_gid :: string) .. "/addTask", {
            data = { task = task_gid },
        }, nil, deadline)
    end
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    if type(res.data) ~= "table" or (res.data :: { [string]: any }).data == nil then
        return invalid_response(res.status_code, "Asana add_task_to_project_section response missing data field", true), nil
    end
    return {
        success = true,
        task_gid = task_gid,
        project_gid = project_gid,
        section_gid = section_gid,
    }, nil
end

return M

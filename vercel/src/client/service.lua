-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Vercel service enforcing authenticated caller actor,
-- component READ/WRITE ACLs, strict NOT_FOUND hiding, server-side read_only
-- refusal, allowed_project_ids enforcement, explicit confirm=true guards,
-- constant-time HMAC-SHA1 webhook verification, and permanent env-var value
-- stripping.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api

local DEFAULT_TIMEOUT_SECONDS = 15
local MAX_EVENTS = 200
local MAX_LIST_LIMIT = 100

local VALID_DEPLOY_STATES: { [string]: boolean } = {
    BUILDING = true,
    BLOCKED = true,
    ERROR = true,
    INITIALIZING = true,
    QUEUED = true,
    READY = true,
    CANCELED = true,
}

local VALID_DEPLOY_TARGETS: { [string]: boolean } = {
    production = true,
    preview = true,
}

local VALID_ENV_TYPES: { [string]: boolean } = {
    plain = true,
    encrypted = true,
    sensitive = true,
    system = true,
}

local VALID_ENV_TARGETS: { [string]: boolean } = {
    production = true,
    preview = true,
    development = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function nonempty(a: any, b: any): string
    if type(a) == "string" and a ~= "" then return a end
    if type(b) == "string" and b ~= "" then return b end
    return ""
end

local function clamp_int(v: any, default_val: number, min_val: number, max_val: number): number
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    local i = math.floor(n)
    if i < min_val then return min_val end
    if i > max_val then return max_val end
    return i
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Vercel requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Vercel connection_id is required" })
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err or type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Vercel connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local token = type(cfg.token) == "string" and cfg.token or ""
    if token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Vercel connection is missing an API token" })
    end
    local team_id: string? = nil
    if type(cfg.team_id) == "string" and trim(cfg.team_id) ~= "" then
        local tid, t_err = url_guard.validate_id(cfg.team_id, "team_id")
        if not tid then return nil, t_err end
        team_id = tid
    end
    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Connection is configured in read-only mode" })
    end
    local allowed_projects = url_guard.parse_allowed_projects(cfg.allowed_project_ids)
    local webhook_secret = type(cfg.webhook_secret) == "string" and cfg.webhook_secret or ""

    return {
        connection_id = connection_id,
        token = token,
        team_id = team_id,
        access_mode = access_mode,
        allowed_projects = allowed_projects,
        webhook_secret = webhook_secret,
        timeout_seconds = clamp_int(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

local function project_not_allowed_error(msg: string?): error
    return errors.new({
        kind = errors.PERMISSION_DENIED,
        details = { reason = "project_not_allowed" },
        message = msg or "Project is not permitted by connection allowed_project_ids",
    })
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

local function assert_project_allowed(conn: any, project_id: any, project_name: any): error?
    if not url_guard.project_allowed(project_id, project_name, conn.allowed_projects) then
        return project_not_allowed_error()
    end
    return nil
end

local function extract_pagination_next(data: any): number?
    if type(data) ~= "table" then return nil end
    local pag = (data :: { [string]: any }).pagination
    if type(pag) == "table" and tonumber((pag :: { [string]: any }).next) then
        return tonumber((pag :: { [string]: any }).next)
    end
    return nil
end

-- Project pages continue with a token or a timestamp, both passed back as `from`.
local function extract_project_cursor(data: any): string?
    local pag = (data :: { [string]: any }).pagination
    if type(pag) ~= "table" then return nil end
    local next_page = (pag :: { [string]: any }).next
    if type(next_page) == "number" then return string.format("%d", math.floor(next_page)) end
    if type(next_page) == "string" and next_page ~= "" then return next_page end
    return nil
end

local function normalize_user(data: any): { [string]: any }
    local root = type(data) == "table" and (data :: { [string]: any }) or {}
    local u = type(root.user) == "table" and (root.user :: { [string]: any }) or root
    return {
        id = nonempty(u.id, u.uid),
        username = type(u.username) == "string" and u.username or nil,
        email = type(u.email) == "string" and u.email or nil,
        name = type(u.name) == "string" and u.name or nil,
        default_team_id = type(u.defaultTeamId) == "string" and u.defaultTeamId or nil,
    }
end

local function normalize_project(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local link = type(rt.link) == "table" and (rt.link :: { [string]: any }) or nil
    return {
        id = tostring(rt.id or ""),
        name = tostring(rt.name or rt.id or ""),
        framework = type(rt.framework) == "string" and rt.framework or nil,
        node_version = type(rt.nodeVersion) == "string" and rt.nodeVersion or nil,
        root_directory = type(rt.rootDirectory) == "string" and rt.rootDirectory or nil,
        updated_at = rt.updatedAt,
        created_at = rt.createdAt,
        git_repo = link and (type(link.repo) == "string" and link.repo or nil) or nil,
        git_org = link and (type(link.org) == "string" and link.org or nil) or nil,
    }
end

local function normalize_deployment(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local meta = type(rt.meta) == "table" and (rt.meta :: { [string]: any }) or {}
    local creator = type(rt.creator) == "table" and (rt.creator :: { [string]: any }) or {}
    local uid = nonempty(rt.uid, rt.id)
    return {
        id = uid,
        uid = uid,
        name = tostring(rt.name or ""),
        project_id = type(rt.projectId) == "string" and rt.projectId or nil,
        url = type(rt.url) == "string" and rt.url or nil,
        state = type(rt.readyState) == "string" and rt.readyState or (type(rt.state) == "string" and rt.state or nil),
        target = type(rt.target) == "string" and rt.target or "preview",
        created_at = rt.createdAt or rt.created,
        ready_at = rt.ready,
        building_at = rt.buildingAt,
        creator = type(creator.username) == "string" and creator.username or (type(creator.email) == "string" and creator.email or nil),
        inspector_url = type(rt.inspectorUrl) == "string" and rt.inspectorUrl or nil,
        git_ref = type(meta.githubCommitRef) == "string" and meta.githubCommitRef
            or (type(meta.gitlabCommitRef) == "string" and meta.gitlabCommitRef or nil),
        git_sha = type(meta.githubCommitSha) == "string" and meta.githubCommitSha
            or (type(meta.gitlabCommitSha) == "string" and meta.gitlabCommitSha or nil),
        git_repo = type(meta.githubCommitRepo) == "string" and meta.githubCommitRepo
            or (type(meta.gitlabProjectName) == "string" and meta.gitlabProjectName or nil),
        error_code = type(rt.errorCode) == "string" and rt.errorCode or nil,
        error_message = type(rt.errorMessage) == "string" and rt.errorMessage or nil,
    }
end

local function normalize_domain(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        name = tostring(rt.name or ""),
        project_id = type(rt.projectId) == "string" and rt.projectId or nil,
        verified = rt.verified == true,
        git_branch = type(rt.gitBranch) == "string" and rt.gitBranch or nil,
        redirect = type(rt.redirect) == "string" and rt.redirect or nil,
        created_at = rt.createdAt,
        updated_at = rt.updatedAt,
    }
end

-- HARD SECRET REDACTION INVARIANT:
-- Returns ONLY { id, key, type, target, updatedAt }.
-- NEVER returns `value` (or decrypted secret content) for ANY env var type.
local function normalize_env_var(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local targets: { string } = {}
    if type(rt.target) == "table" then
        for _, t in ipairs(rt.target :: { any }) do
            if type(t) == "string" and t ~= "" then
                targets[#targets + 1] = t
            end
        end
    elseif type(rt.target) == "string" and rt.target ~= "" then
        targets[#targets + 1] = rt.target
    end
    return {
        id = tostring(rt.id or ""),
        key = tostring(rt.key or ""),
        type = type(rt.type) == "string" and rt.type or "encrypted",
        target = targets,
        updatedAt = rt.updatedAt,
    }
end

local function normalize_event(row: any, secrets: { string }): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local payload = type(rt.payload) == "table" and (rt.payload :: { [string]: any }) or {}
    local text = rt.text or payload.text
    return {
        id = type(rt.id) == "string" and rt.id or (type(payload.id) == "string" and payload.id or nil),
        type = type(rt.type) == "string" and rt.type or nil,
        created = rt.created or payload.date,
        text = type(text) == "string" and url_guard.redact(text, secrets) or nil,
        level = type(rt.level) == "string" and rt.level or nil,
    }
end

-- Resolves and validates a project reference (ID or name) against allowed_project_ids.
-- Returns (canonical_project_id_or_ref, project_or_upstream_fail, err).
-- Non-404 upstream failures (401/403/429/5xx) are propagated cleanly rather than
-- masked as project_not_allowed.
local function check_project_ref_allowed(conn: any, project_ref: string, deadline: string?): (string?, any?, error?)
    local allowed = conn.allowed_projects
    if not allowed then
        return project_ref, nil, nil
    end
    local lower_ref = project_ref:lower()
    if allowed[lower_ref] then
        return project_ref, nil, nil
    end
    -- Fast fail-closed denial without upstream HTTP when ref is an explicit prj_* ID
    -- and the allowlist contains only prj_* IDs.
    if lower_ref:sub(1, 4) == "prj_" and not url_guard.has_non_id_entries(allowed) then
        return nil, nil, project_not_allowed_error()
    end
    -- Resolve authoritative project record to handle ID vs name allowlist entries.
    local pres, perr = M._api.get_project(conn, project_ref, deadline)
    if not pres then return nil, nil, perr end
    if not pres.success then
        if tonumber(pres.status_code) == 404 then
            return nil, nil, project_not_allowed_error()
        end
        return nil, pres, nil
    end
    local proj = normalize_project(pres.data)
    if proj.id == "" then
        return nil, invalid_response(pres.status_code, "Vercel get_project returned unexpected response shape"), nil
    end
    if not url_guard.project_allowed(proj.id, proj.name, allowed) then
        return nil, nil, project_not_allowed_error()
    end
    return proj.id, proj, nil
end

-- Authoritatively checks whether a deployment's project_id is permitted by
-- connection allowed_project_ids (never trusts mutable deployment.name alone).
-- Returns (allowed_ok, upstream_fail, err). Non-404 upstream errors are
-- propagated and never cached as false.
local function deployment_project_allowed(
    conn: any,
    dep_project_id: string?,
    deadline: string?,
    cache: { [string]: boolean }?
): (boolean, any?, error?)
    local allowed = conn.allowed_projects
    if not allowed then return true, nil, nil end
    if type(dep_project_id) ~= "string" or dep_project_id == "" then
        return false, nil, nil
    end
    if url_guard.deployment_project_id_allowed(dep_project_id, allowed) then
        return true, nil, nil
    end
    if not url_guard.has_non_id_entries(allowed) then
        return false, nil, nil
    end
    local key = dep_project_id:lower()
    if cache and cache[key] ~= nil then
        return cache[key], nil, nil
    end
    local pres, perr = M._api.get_project(conn, dep_project_id, deadline)
    if perr then return false, nil, perr end
    if not pres then return false, nil, nil end
    if not pres.success then
        if tonumber(pres.status_code) == 404 then
            if cache then cache[key] = false end
            return false, nil, nil
        end
        return false, pres, nil
    end
    local proj = normalize_project(pres.data)
    if proj.id == "" then
        return false, invalid_response(pres.status_code, "Vercel get_project returned unexpected response shape"), nil
    end
    local ok = proj.id == dep_project_id and url_guard.project_allowed(proj.id, proj.name, allowed)
    if cache then cache[key] = ok end
    return ok, nil, nil
end

-- Fetches a deployment and verifies it belongs to an allowed project when
-- allowed_project_ids is configured, matching authoritatively on dep.project_id.
local function verify_deployment_in_allowlist(conn: any, deployment_ref: string, deadline: string?): (any?, error?)
    local res, err = M._api.get_deployment(conn, deployment_ref, deadline)
    if not res then return nil, err end
    if not res.success then return res, nil end
    local dep = normalize_deployment(res.data)
    if dep.id == "" then
        return invalid_response(res.status_code, "Vercel get_deployment returned unexpected response shape"), nil
    end
    if conn.allowed_projects then
        local allowed_ok, upstream_fail, a_err = deployment_project_allowed(conn, dep.project_id, deadline, nil)
        if a_err then return nil, a_err end
        if upstream_fail then return upstream_fail, nil end
        if not allowed_ok then
            return nil, project_not_allowed_error("Deployment project is not permitted by connection allowed_project_ids")
        end
    end
    return { success = true, deployment = dep }, nil
end

-- Verifies both the target project_ref (resolving name <-> ID when needed) and
-- the target deployment_id, ensuring the deployment authoritatively belongs to
-- the target project and satisfies allowed_project_ids.
local function verify_deployment_belongs_to_project(
    conn: any,
    project_ref: string,
    dep_id: string,
    deadline: string?
): (string?, any?, error?)
    local canonical_ref, cached_proj_or_fail, p_err = check_project_ref_allowed(conn, project_ref, deadline)
    if p_err then return nil, nil, p_err end
    if not canonical_ref then return nil, cached_proj_or_fail, nil end
    local cached_proj = cached_proj_or_fail

    local dep_check, d_err = verify_deployment_in_allowlist(conn, dep_id, deadline)
    if not dep_check then return nil, nil, d_err end
    if not dep_check.success then return nil, dep_check, nil end
    local dep = dep_check.deployment

    if type(dep.project_id) ~= "string" or dep.project_id == "" then
        return nil, nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Deployment is missing project_id and cannot be verified against target project",
        })
    end

    local target_project_id = canonical_ref :: string
    if dep.project_id ~= target_project_id then
        -- If caller passed a project name (or non-canonical ref) and we haven't
        -- fetched the authoritative project yet, resolve it now.
        if not cached_proj then
            local pres, pr_err = M._api.get_project(conn, project_ref, deadline)
            if pr_err then return nil, nil, pr_err end
            if pres and not pres.success and tonumber(pres.status_code) ~= 404 then
                return nil, pres, nil
            end
            if pres and pres.success then
                local proj = normalize_project(pres.data)
                if proj.id == "" then
                    return nil, invalid_response(pres.status_code, "Vercel get_project returned unexpected response shape"), nil
                end
                if conn.allowed_projects and not url_guard.project_allowed(proj.id, proj.name, conn.allowed_projects) then
                    return nil, nil, project_not_allowed_error()
                end
                target_project_id = proj.id
            end
        end
    end

    if dep.project_id ~= target_project_id then
        return nil, nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Deployment does not belong to target project",
        })
    end

    return target_project_id, dep, nil
end

local function env_has_target(targets: { string }, want: string): boolean
    for _, t in ipairs(targets) do
        if t:lower() == want then return true end
    end
    return false
end

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, u_err = M._api.get_user(conn, deadline)
    if not res then return nil, u_err end
    if not res.success then return res, nil end
    local user = normalize_user(res.data)
    if user.id == "" then
        return invalid_response(res.status_code, "Vercel get_user returned unexpected response shape"), nil
    end

    local team_summary: { [string]: any }? = nil
    if conn.team_id then
        local tres, t_err = M._api.get_team(conn, conn.team_id, deadline)
        if not tres then return nil, t_err end
        if not tres.success then return tres, nil end
        local td = type(tres.data) == "table" and (tres.data :: { [string]: any }) or {}
        local resolved_team_id = nonempty(td.id, nil)
        if resolved_team_id == "" then
            return invalid_response(tres.status_code, "Vercel get_team returned unexpected response shape"), nil
        end
        team_summary = {
            id = resolved_team_id,
            slug = type(td.slug) == "string" and td.slug or nil,
            name = type(td.name) == "string" and td.name or nil,
        }
    end

    return {
        success = true,
        user = user,
        team = team_summary,
        team_id = conn.team_id,
        access_mode = conn.access_mode,
        project_scoped = conn.allowed_projects ~= nil,
        webhook_configured = conn.webhook_secret ~= "",
    }, nil
end

function M.get_user(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, u_err = M._api.get_user(conn, deadline)
    if not res then return nil, u_err end
    if not res.success then return res, nil end
    local user = normalize_user(res.data)
    if user.id == "" then
        return invalid_response(res.status_code, "Vercel get_user returned unexpected response shape"), nil
    end
    return { success = true, user = user }, nil
end

function M.list_projects(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit = clamp_int(a.limit, 20, 1, MAX_LIST_LIMIT)
    local res, r_err = M._api.list_projects(conn, {
        limit = limit,
        from = a.from,
        search = a.search,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).projects) then
        return invalid_response(res.status_code, "Vercel list_projects returned unexpected response shape"), nil
    end
    local rows = (res.data :: { [string]: any }).projects :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local p = normalize_project(row)
            if url_guard.project_allowed(p.id, p.name, conn.allowed_projects) then
                out[#out + 1] = p
            end
        end
    end
    return {
        success = true,
        projects = out,
        next_from = extract_project_cursor(res.data),
    }, nil
end

function M.discover_resources(connection_id: any, deadline: string?): (any?, error?)
    local resources: { any } = {}
    local from: string? = nil
    repeat
        local proj_res, err = M.list_projects(connection_id, { limit = MAX_LIST_LIMIT, from = from }, deadline)
        if not proj_res then return nil, err end
        if not proj_res.success then return proj_res, nil end
        for _, p in ipairs(proj_res.projects or {}) do
            resources[#resources + 1] = {
                type = "vercel_project",
                id = p.id,
                name = p.name,
                selectable = true,
                framework = p.framework,
                updated_at = p.updated_at,
            }
        end
        from = proj_res.next_from
    until not from
    return { success = true, resources = resources }, nil
end

function M.get_project(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project_ref, id_err = url_guard.validate_project_ref(a.project_id or a.id_or_name, "project_id")
    if not project_ref then return nil, id_err end
    local canonical_ref, proj_or_fail, pre_err = check_project_ref_allowed(conn, project_ref :: string, deadline)
    if pre_err then return nil, pre_err end
    if not canonical_ref then return proj_or_fail, nil end
    if proj_or_fail then
        return { success = true, project = proj_or_fail }, nil
    end

    local res, r_err = M._api.get_project(conn, project_ref :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local proj = normalize_project(res.data)
    if proj.id == "" then
        return invalid_response(res.status_code, "Vercel get_project returned unexpected response shape"), nil
    end
    local post_err = assert_project_allowed(conn, proj.id, proj.name)
    if post_err then return nil, post_err end
    return { success = true, project = proj }, nil
end

function M.list_deployments(
    connection_id: any,
    args: any?,
    deadline: string?,
    internal_opts: { include_cursor_meta?: boolean }?
): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local project_id: string? = nil
    if type(a.project_id) == "string" and trim(a.project_id) ~= "" then
        local ref, ref_err = url_guard.validate_project_ref(a.project_id, "project_id")
        if not ref then return nil, ref_err end
        local canonical_ref, upstream_fail, allow_err = check_project_ref_allowed(conn, ref :: string, deadline)
        if allow_err then return nil, allow_err end
        if not canonical_ref then return upstream_fail, nil end
        project_id = canonical_ref
    end

    local state: string? = nil
    if type(a.state) == "string" and trim(a.state) ~= "" then
        local s = trim(a.state):upper()
        if not VALID_DEPLOY_STATES[s] then
            return nil, errors.new({ kind = errors.INVALID, message = "Invalid deployment state: " .. s })
        end
        state = s
    end

    local target: string? = nil
    if type(a.target) == "string" and trim(a.target) ~= "" then
        local t = trim(a.target):lower()
        if not VALID_DEPLOY_TARGETS[t] then
            return nil, errors.new({ kind = errors.INVALID, message = "target must be production or preview" })
        end
        target = t
    end

    local limit = clamp_int(a.limit, 20, 1, MAX_LIST_LIMIT)
    local res, r_err = M._api.list_deployments(conn, {
        project_id = project_id,
        state = state,
        target = target,
        limit = limit,
        until_ts = a["until"] or a.until_ts,
        since_ts = a.since or a.since_ts,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).deployments) then
        return invalid_response(res.status_code, "Vercel list_deployments returned unexpected response shape"), nil
    end
    local rows = (res.data :: { [string]: any }).deployments :: { any }
    local out: { any } = {}
    local proj_cache: { [string]: boolean } = {}
    local raw_max_created_ms = 0
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local d = normalize_deployment(row)
            local created_ms = tonumber(d.created_at) or 0
            if created_ms > raw_max_created_ms then
                raw_max_created_ms = created_ms
            end
            local ok, upstream_fail, a_err = deployment_project_allowed(conn, d.project_id, deadline, proj_cache)
            if a_err then return nil, a_err end
            if upstream_fail then return upstream_fail, nil end
            if ok then
                out[#out + 1] = d
            end
        end
    end
    local reply: { [string]: any } = {
        success = true,
        deployments = out,
        next_until = extract_pagination_next(res.data),
    }
    -- Keep unfiltered cursor metadata internal to pull_core (never exposed via public contract/tools).
    if type(internal_opts) == "table" and internal_opts.include_cursor_meta == true then
        reply.raw_count = #rows
        reply.raw_max_created_ms = raw_max_created_ms > 0 and raw_max_created_ms or nil
    end
    return reply, nil
end

function M.get_deployment(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local dep_ref, id_err = url_guard.validate_deployment_ref(a.deployment_id or a.id_or_url, "deployment_id")
    if not dep_ref then return nil, id_err end
    return verify_deployment_in_allowlist(conn, dep_ref :: string, deadline)
end

function M.get_deployment_events(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local dep_ref, id_err = url_guard.validate_deployment_ref(a.deployment_id or a.id_or_url, "deployment_id")
    if not dep_ref then return nil, id_err end

    local target_dep_id: string = dep_ref :: string
    if conn.allowed_projects then
        local check, c_err = verify_deployment_in_allowlist(conn, dep_ref :: string, deadline)
        if not check then return nil, c_err end
        if not check.success then return check, nil end
        -- Fail closed: require an immutable resolved deployment ID under allowlist
        -- rather than falling back to a mutable hostname/alias.
        if type(check.deployment) ~= "table" or type(check.deployment.id) ~= "string" or check.deployment.id == "" then
            return nil, project_not_allowed_error("Deployment is missing an immutable id required for allowed_project_ids verification")
        end
        target_dep_id = check.deployment.id
    end

    local limit = clamp_int(a.limit, 100, 1, MAX_EVENTS)
    -- One extra event tells whether the log continues past the limit.
    local res, r_err = M._api.get_deployment_events(conn, target_dep_id, {
        limit = limit + 1,
        direction = a.direction,
        builds = a.builds == true,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_response(res.status_code, "Vercel get_deployment_events returned unexpected response shape"), nil
    end

    local secrets: { string } = { conn.token }
    if conn.webhook_secret ~= "" then secrets[#secrets + 1] = conn.webhook_secret end
    local rows = res.data :: { any }
    local out: { any } = {}
    for i = 1, math.min(#rows, limit) do
        if type(rows[i]) == "table" then
            out[#out + 1] = normalize_event(rows[i], secrets)
        end
    end
    return {
        success = true,
        deployment_id = target_dep_id,
        events = out,
        truncated = #rows > limit or nil,
    }, nil
end

function M.list_domains(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project_id: string? = nil
    if type(a.project_id) == "string" and trim(a.project_id) ~= "" then
        local ref, ref_err = url_guard.validate_project_ref(a.project_id, "project_id")
        if not ref then return nil, ref_err end
        local canonical_ref, upstream_fail, allow_err = check_project_ref_allowed(conn, ref :: string, deadline)
        if allow_err then return nil, allow_err end
        if not canonical_ref then return upstream_fail, nil end
        project_id = canonical_ref
    elseif conn.allowed_projects then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "project_id is required when allowed_project_ids is configured",
        })
    end

    local limit = clamp_int(a.limit, 20, 1, MAX_LIST_LIMIT)
    local res, r_err = M._api.list_domains(conn, {
        project_id = project_id,
        limit = limit,
        until_ts = a["until"] or a.until_ts,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).domains) then
        return invalid_response(res.status_code, "Vercel list_domains returned unexpected response shape"), nil
    end

    local rows = (res.data :: { [string]: any }).domains :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            out[#out + 1] = normalize_domain(row)
        end
    end
    return {
        success = true,
        project_id = project_id,
        domains = out,
        next_until = extract_pagination_next(res.data),
    }, nil
end

-- HARD SECRET REDACTION INVARIANT:
-- Returns ONLY env var metadata ({ id, key, type, target, updatedAt }).
-- NEVER returns env var values for any type (plain, encrypted, secret, sensitive, system).
-- Filters by `target` client-side because Vercel's /v9/projects/{idOrName}/env
-- endpoint does not provide a server-side target filter.
function M.list_env_vars(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project_ref, ref_err = url_guard.validate_project_ref(a.project_id, "project_id")
    if not project_ref then return nil, ref_err end
    local canonical_ref, upstream_fail, allow_err = check_project_ref_allowed(conn, project_ref :: string, deadline)
    if allow_err then return nil, allow_err end
    if not canonical_ref then return upstream_fail, nil end

    local target: string? = nil
    if type(a.target) == "string" and trim(a.target) ~= "" then
        local t = trim(a.target):lower()
        if not VALID_ENV_TARGETS[t] then
            return nil, errors.new({ kind = errors.INVALID, message = "target must be production, preview, or development" })
        end
        target = t
    end

    local git_branch: string? = nil
    if type(a.git_branch) == "string" and trim(a.git_branch) ~= "" then
        if target ~= "preview" then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "git_branch requires target to be preview",
            })
        end
        git_branch = trim(a.git_branch)
    end

    local res, r_err = M._api.list_env_vars(conn, canonical_ref :: string, {
        git_branch = git_branch,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).envs) then
        return invalid_response(res.status_code, "Vercel list_env_vars returned unexpected response shape"), nil
    end

    local rows = (res.data :: { [string]: any }).envs :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local ev = normalize_env_var(row)
            if not target or env_has_target(ev.target, target :: string) then
                out[#out + 1] = ev
            end
        end
    end
    return {
        success = true,
        project_id = canonical_ref,
        env_vars = out,
        values_redacted = true,
    }, nil
end

function M.redeploy(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local dep_id, d_err = url_guard.validate_id(a.deployment_id, "deployment_id")
    if not dep_id then return nil, d_err end

    local caller_name = ""
    if a.name ~= nil and trim(a.name) ~= "" then
        local valid_name, name_err = url_guard.validate_project_ref(a.name, "name")
        if not valid_name then return nil, name_err end
        caller_name = valid_name :: string
    end

    local target: string? = nil
    if type(a.target) == "string" and trim(a.target) ~= "" then
        local t = trim(a.target):lower()
        if not VALID_DEPLOY_TARGETS[t] then
            return nil, errors.new({ kind = errors.INVALID, message = "target must be production or preview" })
        end
        target = t
    end

    local project_name = caller_name
    local project_id: string? = nil
    local source: { [string]: any }? = nil
    if type(a.project_id) == "string" and trim(a.project_id) ~= "" then
        local pref, p_err = url_guard.validate_project_ref(a.project_id, "project_id")
        if not pref then return nil, p_err end
        local target_project_id, dep_or_fail, v_err = verify_deployment_belongs_to_project(
            conn,
            pref :: string,
            dep_id :: string,
            deadline
        )
        if v_err then return nil, v_err end
        if not target_project_id then return dep_or_fail, nil end
        project_id = target_project_id
        source = dep_or_fail
        local existing_name = type(dep_or_fail) == "table" and trim((dep_or_fail :: { [string]: any }).name) or ""
        if caller_name ~= "" then
            if existing_name == "" or caller_name:lower() ~= existing_name:lower() then
                return nil, project_not_allowed_error("Redeploy name does not match deployment project name")
            end
        end
        project_name = existing_name
    elseif conn.allowed_projects or caller_name == "" or not target then
        -- The source deployment supplies the allowlist check, the name and the target.
        local existing, ex_err = verify_deployment_in_allowlist(conn, dep_id :: string, deadline)
        if not existing then return nil, ex_err end
        if not existing.success then return existing, nil end
        local existing_name = trim(existing.deployment.name)
        if caller_name ~= "" then
            if existing_name == "" or caller_name:lower() ~= existing_name:lower() then
                return nil, project_not_allowed_error("Redeploy name does not match deployment project name")
            end
        end
        project_name = existing_name
        source = existing.deployment
        if existing.deployment.project_id then
            project_id = existing.deployment.project_id
        end
    end
    if project_name == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Project name could not be determined for redeploy" })
    end

    -- An omitted target creates a preview, which is also how a preview source reads.
    if not target and source and source.target ~= "preview" then
        target = source.target
    end

    local payload: { [string]: any } = {
        name = project_name,
        deploymentId = dep_id,
    }
    if project_id then payload.project = project_id end
    if target then payload.target = target end

    local res, r_err = M._api.redeploy(conn, payload, a.force_new == true, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local created_dep = normalize_deployment(res.data)
    if created_dep.id == "" then
        return invalid_response(res.status_code, "Vercel redeploy returned unexpected response shape"), nil
    end
    return {
        success = true,
        deployment = created_dep,
    }, nil
end

function M.promote_deployment(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Explicit confirmation (confirm: true) is required to promote a Vercel deployment to production",
        })
    end
    local project_ref, p_err = url_guard.validate_project_ref(a.project_id, "project_id")
    if not project_ref then return nil, p_err end
    local dep_id, d_err = url_guard.validate_id(a.deployment_id, "deployment_id")
    if not dep_id then return nil, d_err end

    local target_project_id, dep_or_fail, v_err = verify_deployment_belongs_to_project(
        conn,
        project_ref :: string,
        dep_id :: string,
        deadline
    )
    if v_err then return nil, v_err end
    if not target_project_id then return dep_or_fail, nil end

    local res, r_err = M._api.promote_deployment(conn, target_project_id :: string, dep_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return {
        success = true,
        promoted = true,
        project_id = target_project_id,
        deployment_id = dep_id,
    }, nil
end

function M.rollback_deployment(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Explicit confirmation (confirm: true) is required to roll back a Vercel production deployment",
        })
    end
    local project_ref, p_err = url_guard.validate_project_ref(a.project_id, "project_id")
    if not project_ref then return nil, p_err end
    local dep_id, d_err = url_guard.validate_id(a.deployment_id, "deployment_id")
    if not dep_id then return nil, d_err end

    local target_project_id, dep_or_fail, v_err = verify_deployment_belongs_to_project(
        conn,
        project_ref :: string,
        dep_id :: string,
        deadline
    )
    if v_err then return nil, v_err end
    if not target_project_id then return dep_or_fail, nil end

    local res, r_err = M._api.rollback_deployment(conn, target_project_id :: string, dep_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return {
        success = true,
        rolled_back = true,
        project_id = target_project_id,
        deployment_id = dep_id,
    }, nil
end

function M.cancel_deployment(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local dep_id, d_err = url_guard.validate_id(a.deployment_id, "deployment_id")
    if not dep_id then return nil, d_err end

    if conn.allowed_projects then
        local check, c_err = verify_deployment_in_allowlist(conn, dep_id :: string, deadline)
        if not check then return nil, c_err end
        if not check.success then return check, nil end
    end

    local res, r_err = M._api.cancel_deployment(conn, dep_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    return {
        success = true,
        canceled = true,
        deployment_id = dep_id,
        deployment = type(res.data) == "table" and normalize_deployment(res.data) or nil,
    }, nil
end

function M.upsert_env_var(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if a.confirm ~= true then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Explicit confirmation (confirm: true) is required to upsert a Vercel environment variable",
        })
    end
    local project_ref, p_err = url_guard.validate_project_ref(a.project_id, "project_id")
    if not project_ref then return nil, p_err end
    local canonical_ref, upstream_fail, allow_err = check_project_ref_allowed(conn, project_ref :: string, deadline)
    if allow_err then return nil, allow_err end
    if not canonical_ref then return upstream_fail, nil end
    project_ref = canonical_ref

    local key, k_err = url_guard.validate_env_key(a.key)
    if not key then return nil, k_err end
    if type(a.value) ~= "string" or a.value == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Environment variable value must be a non-empty string" })
    end

    local env_type = "encrypted"
    if a.type ~= nil then
        if type(a.type) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "Env var type must be plain, encrypted, sensitive, or system" })
        end
        env_type = trim(a.type):lower()
    end
    if not VALID_ENV_TYPES[env_type] then
        return nil, errors.new({ kind = errors.INVALID, message = "Env var type must be plain, encrypted, sensitive, or system" })
    end

    local targets: { string } = {}
    if type(a.target) == "table" then
        if #(a.target :: { any }) == 0 then
            return nil, errors.new({ kind = errors.INVALID, message = "target array must not be empty" })
        end
        for _, raw_t in ipairs(a.target :: { any }) do
            local t = trim(raw_t):lower()
            if not VALID_ENV_TARGETS[t] then
                return nil, errors.new({ kind = errors.INVALID, message = "Each target must be production, preview, or development" })
            end
            targets[#targets + 1] = t
        end
    elseif type(a.target) == "string" and trim(a.target) ~= "" then
        local t = trim(a.target):lower()
        if not VALID_ENV_TARGETS[t] then
            return nil, errors.new({ kind = errors.INVALID, message = "target must be production, preview, or development" })
        end
        targets[#targets + 1] = t
    elseif a.target == nil then
        targets = { "preview" }
    else
        return nil, errors.new({ kind = errors.INVALID, message = "target must be production, preview, or development" })
    end

    local payload: { [string]: any } = {
        key = key,
        value = a.value,
        type = env_type,
        target = targets,
    }
    if type(a.git_branch) == "string" and trim(a.git_branch) ~= "" then
        if #targets ~= 1 or targets[1] ~= "preview" then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "git_branch requires target to be preview only",
            })
        end
        payload.gitBranch = trim(a.git_branch)
    end

    local res, r_err = M._api.upsert_env_var(conn, project_ref :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    -- Never fabricate created metadata from caller input; require a valid object with key.
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "Vercel upsert_env_var returned unexpected response shape"), nil
    end
    local failed = (res.data :: { [string]: any }).failed
    if type(failed) == "table" and #failed > 0 then
        local entry = type(failed[1]) == "table" and (failed[1] :: { [string]: any }).error or nil
        local rejection = type(entry) == "table" and (entry :: { [string]: any }) or {}
        local reason = url_guard.redact(tostring(rejection.message or ""), { conn.token, a.value })
        return {
            success = false,
            status_code = res.status_code,
            error_code = type(rejection.code) == "string" and rejection.code or nil,
            error_kind = "request_failed",
            error = "Vercel rejected the environment variable: " .. reason,
            retryable = false,
        }, nil
    end
    local raw_created = (res.data :: { [string]: any }).created or res.data
    if type(raw_created) ~= "table" or trim((raw_created :: { [string]: any }).key) == "" then
        return invalid_response(res.status_code, "Vercel upsert_env_var returned unexpected response shape"), nil
    end
    return {
        success = true,
        upserted = true,
        project_id = project_ref,
        env_var = normalize_env_var(raw_created),
        values_redacted = true,
    }, nil
end

function M.verify_webhook_signature(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    if conn.webhook_secret == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Vercel connection does not have a webhook_secret configured" })
    end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local payload = a.payload
    local signature = a.signature or a.x_vercel_signature
    if type(payload) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "payload string is required" })
    end
    if type(signature) ~= "string" or trim(signature) == "" then
        return { success = true, valid = false, algorithm = "hmac-sha1" }, nil
    end
    local valid, v_err = M._api.verify_webhook_signature(conn.webhook_secret, payload, signature)
    if v_err then return nil, v_err end
    return {
        success = true,
        valid = valid,
        algorithm = "hmac-sha1",
    }, nil
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Sentry service enforcing caller actor, component READ/WRITE
-- ACLs, strict NOT_FOUND hiding, server-side read_only mode refusal,
-- allowed_projects enforcement across reads & writes, fail-closed JSON shape
-- checks, and webhook HMAC verification.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")
local webhook = require("webhook")

local M = {}
M._component = component
M._api = api
M._webhook = webhook

local DEFAULT_TIMEOUT_SECONDS = 15

local VALID_ISSUE_STATUS: { [string]: boolean } = {
    resolved = true,
    ignored = true,
    unresolved = true,
}

local VALID_ISSUE_SORT: { [string]: boolean } = {
    date = true,
    new = true,
    priority = true,
    freq = true,
    user = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clamp_number(v: any, default_val: number, min_val: number, max_val: number): number
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return math.floor(n)
end

local function is_json_array(v: any): boolean
    if type(v) ~= "table" then return false end
    local count = 0
    for k, _ in pairs(v :: { [any]: any }) do
        if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    return count == #(v :: { any })
end

local function is_json_object(v: any): boolean
    if type(v) ~= "table" then return false end
    local t = v :: { [any]: any }
    if next(t) == nil then return false end
    for k, _ in pairs(t) do
        if type(k) ~= "string" then return false end
    end
    return true
end

local function invalid_shape(status: any, expected: string): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "Sentry API returned unexpected response shape (expected " .. expected .. ")",
        retryable = true,
    }
end

local function parse_allowed_projects(raw: any): ({ [string]: boolean }, { string }, error?)
    local set: { [string]: boolean } = {}
    local list: { string } = {}
    local text = trim(raw)
    if text == "" then return set, list, nil end
    for part in text:gmatch("[^,]+") do
        local cleaned = trim(part)
        if cleaned ~= "" then
            local slug, err = url_guard.validate_slug(cleaned, "allowed_projects entry")
            if not slug then return {}, {}, err end
            local key = string.lower(slug :: string)
            if not set[key] then
                set[key] = true
                list[#list + 1] = slug :: string
            end
        end
    end
    return set, list, nil
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Sentry requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Sentry connection_id is required" })
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err or type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Sentry connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local auth_token = type(cfg.auth_token) == "string" and cfg.auth_token or ""
    if auth_token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Sentry connection is missing an auth_token" })
    end
    local org, org_err = url_guard.validate_slug(cfg.organization_slug, "organization_slug")
    if not org then return nil, org_err end

    local region_url, reg_err = url_guard.validate_region_url(cfg.region_url)
    if not region_url then return nil, reg_err end

    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Connection is configured in read-only mode" })
    end

    local proj_set, proj_list, proj_err = parse_allowed_projects(cfg.allowed_projects)
    if proj_err then return nil, proj_err end

    return {
        component_id = connection_id,
        connection_id = connection_id,
        auth_token = auth_token,
        webhook_secret = type(cfg.webhook_secret) == "string" and cfg.webhook_secret or "",
        organization_slug = org,
        region_url = region_url,
        access_mode = access_mode,
        allowed_projects = proj_list,
        allowed_projects_set = proj_set,
        has_project_allowlist = #proj_list > 0,
        timeout_seconds = clamp_number(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

local function project_is_allowed(conn: any, slug: any): boolean
    if not conn.has_project_allowlist then return true end
    if type(slug) ~= "string" or slug == "" then return false end
    return conn.allowed_projects_set[string.lower(slug)] == true
end

local function require_project_allowed(conn: any, slug: any): error?
    if not conn.has_project_allowlist then return nil end
    if not project_is_allowed(conn, slug) then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Sentry project '" .. tostring(slug or "unknown") .. "' is not in connection allowed_projects",
        })
    end
    return nil
end

local function normalize_org(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local status = type(r.status) == "table" and (r.status :: { [string]: any }).name or r.status
    return {
        id = tostring(r.id or ""),
        slug = tostring(r.slug or ""),
        name = tostring(r.name or r.slug or ""),
        status = type(status) == "string" and status or nil,
        date_created = type(r.dateCreated) == "string" and r.dateCreated or nil,
    }
end

local function normalize_project(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(r.id or ""),
        slug = tostring(r.slug or ""),
        name = tostring(r.name or r.slug or ""),
        platform = type(r.platform) == "string" and r.platform or nil,
        status = type(r.status) == "string" and r.status or nil,
        date_created = type(r.dateCreated) == "string" and r.dateCreated or nil,
    }
end

local function normalize_assigned(raw: any): any
    if type(raw) ~= "table" then return nil end
    local a = raw :: { [string]: any }
    return {
        type = type(a.type) == "string" and a.type or nil,
        id = a.id ~= nil and tostring(a.id) or nil,
        name = type(a.name) == "string" and a.name or nil,
        email = type(a.email) == "string" and a.email or nil,
    }
end

local function normalize_issue(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local proj = type(r.project) == "table" and (r.project :: { [string]: any }) or {}
    return {
        id = tostring(r.id or ""),
        short_id = tostring(r.shortId or ""),
        title = tostring(r.title or ""),
        culprit = tostring(r.culprit or ""),
        level = type(r.level) == "string" and r.level or "error",
        status = type(r.status) == "string" and r.status or "unresolved",
        substatus = type(r.substatus) == "string" and r.substatus or nil,
        count = tonumber(r.count) or 0,
        user_count = tonumber(r.userCount) or 0,
        first_seen = type(r.firstSeen) == "string" and r.firstSeen or nil,
        last_seen = type(r.lastSeen) == "string" and r.lastSeen or nil,
        permalink = type(r.permalink) == "string" and r.permalink or nil,
        is_unhandled = r.isUnhandled == true,
        assigned_to = normalize_assigned(r.assignedTo),
        project = {
            id = proj.id ~= nil and tostring(proj.id) or "",
            slug = type(proj.slug) == "string" and proj.slug or "",
            name = type(proj.name) == "string" and proj.name or (type(proj.slug) == "string" and proj.slug or ""),
        },
        metadata = type(r.metadata) == "table" and r.metadata or nil,
    }
end

local function extract_exceptions(entries: any): { any }
    local out: { any } = {}
    if type(entries) ~= "table" then return out end
    for _, ent in ipairs(entries :: { any }) do
        if type(ent) == "table" and (ent :: { [string]: any }).type == "exception" then
            local data = (ent :: { [string]: any }).data
            local values = type(data) == "table" and type((data :: { [string]: any }).values) == "table"
                and ((data :: { [string]: any }).values :: { any }) or {}
            for _, exc in ipairs(values) do
                if type(exc) == "table" then
                    local ex = exc :: { [string]: any }
                    local frames_out: { any } = {}
                    local st = type(ex.stacktrace) == "table" and (ex.stacktrace :: { [string]: any }) or nil
                    local frames = st and type(st.frames) == "table" and (st.frames :: { any }) or {}
                    local start_idx = math.max(1, #frames - 24)
                    for i = start_idx, #frames do
                        local f = frames[i]
                        if type(f) == "table" then
                            local ft = f :: { [string]: any }
                            frames_out[#frames_out + 1] = {
                                filename = type(ft.filename) == "string" and ft.filename or nil,
                                abs_path = type(ft.absPath) == "string" and ft.absPath or nil,
                                ["function"] = type(ft["function"]) == "string" and ft["function"] or nil,
                                lineno = tonumber(ft.lineNo or ft.lineno),
                                colno = tonumber(ft.colNo or ft.colno),
                                context_line = type(ft.contextLine) == "string" and ft.contextLine or nil,
                                in_app = ft.inApp == true or ft.in_app == true,
                            }
                        end
                    end
                    local mech = type(ex.mechanism) == "table" and (ex.mechanism :: { [string]: any }) or nil
                    out[#out + 1] = {
                        type = type(ex.type) == "string" and ex.type or nil,
                        value = type(ex.value) == "string" and ex.value or nil,
                        handled = mech and mech.handled or nil,
                        frames = frames_out,
                    }
                end
            end
        end
    end
    return out
end

local function extract_breadcrumbs(entries: any): { any }
    local out: { any } = {}
    if type(entries) ~= "table" then return out end
    for _, ent in ipairs(entries :: { any }) do
        if type(ent) == "table" and (ent :: { [string]: any }).type == "breadcrumbs" then
            local data = (ent :: { [string]: any }).data
            local values = type(data) == "table" and type((data :: { [string]: any }).values) == "table"
                and ((data :: { [string]: any }).values :: { any }) or {}
            local start_idx = math.max(1, #values - 19)
            for i = start_idx, #values do
                local bc = values[i]
                if type(bc) == "table" then
                    local b = bc :: { [string]: any }
                    out[#out + 1] = {
                        category = type(b.category) == "string" and b.category or nil,
                        level = type(b.level) == "string" and b.level or nil,
                        message = type(b.message) == "string" and b.message or nil,
                        timestamp = type(b.timestamp) == "string" and b.timestamp or nil,
                    }
                end
            end
        end
    end
    return out
end

local function extract_tags(tags: any): { [string]: string }
    local out: { [string]: string } = {}
    if type(tags) ~= "table" then return out end
    for _, item in ipairs(tags :: { any }) do
        if type(item) == "table" then
            local t = item :: { [string]: any }
            if type(t.key) == "string" and t.key ~= "" and t.value ~= nil then
                out[t.key] = tostring(t.value)
            end
        end
    end
    return out
end

local function normalize_event(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local tags = extract_tags(r.tags)
    local rel = r.release
    local release_version: string? = nil
    if type(rel) == "string" and rel ~= "" then
        release_version = rel
    elseif type(rel) == "table" and type((rel :: { [string]: any }).version) == "string" then
        release_version = (rel :: { [string]: any }).version
    end
    local env = tags.environment or (type(r.environment) == "string" and r.environment or nil)
    return {
        event_id = tostring(r.eventID or r.id or ""),
        group_id = r.groupID ~= nil and tostring(r.groupID) or nil,
        title = tostring(r.title or ""),
        message = tostring(r.message or ""),
        culprit = tostring(r.culprit or ""),
        date_created = type(r.dateCreated) == "string" and r.dateCreated or nil,
        platform = type(r.platform) == "string" and r.platform or nil,
        release = release_version,
        environment = env,
        tags = tags,
        exceptions = extract_exceptions(r.entries),
        breadcrumbs = extract_breadcrumbs(r.entries),
    }
end

local function normalize_release(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local projs: { string } = {}
    if type(r.projects) == "table" then
        for _, p in ipairs(r.projects :: { any }) do
            if type(p) == "table" and type((p :: { [string]: any }).slug) == "string" then
                projs[#projs + 1] = (p :: { [string]: any }).slug
            elseif type(p) == "string" and p ~= "" then
                projs[#projs + 1] = p
            end
        end
    end
    local ld = type(r.lastDeploy) == "table" and (r.lastDeploy :: { [string]: any }) or nil
    return {
        version = tostring(r.version or ""),
        short_version = tostring(r.shortVersion or r.version or ""),
        date_created = type(r.dateCreated) == "string" and r.dateCreated or nil,
        date_released = type(r.dateReleased) == "string" and r.dateReleased or nil,
        first_event = type(r.firstEvent) == "string" and r.firstEvent or nil,
        last_event = type(r.lastEvent) == "string" and r.lastEvent or nil,
        new_groups = tonumber(r.newGroups) or 0,
        commit_count = tonumber(r.commitCount) or 0,
        deploy_count = tonumber(r.deployCount) or 0,
        projects = projs,
        last_deploy = ld and {
            id = ld.id ~= nil and tostring(ld.id) or nil,
            environment = type(ld.environment) == "string" and ld.environment or nil,
            name = type(ld.name) == "string" and ld.name or nil,
            date_finished = type(ld.dateFinished) == "string" and ld.dateFinished or nil,
        } or nil,
        url = type(r.url) == "string" and r.url or nil,
    }
end

local function normalize_alert_rule(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local projs = type(r.projects) == "table" and (r.projects :: { any }) or nil
    local project = type(r.project) == "string" and r.project or (projs and type(projs[1]) == "string" and projs[1] or nil)
    return {
        id = tostring(r.id or ""),
        name = tostring(r.name or ""),
        project = project,
        environment = type(r.environment) == "string" and r.environment or nil,
        action_match = type(r.actionMatch) == "string" and r.actionMatch or nil,
        filter_match = type(r.filterMatch) == "string" and r.filterMatch or nil,
        frequency = tonumber(r.frequency),
        status = type(r.status) == "string" and r.status or nil,
        date_created = type(r.dateCreated) == "string" and r.dateCreated or nil,
        conditions = type(r.conditions) == "table" and r.conditions or {},
        actions = type(r.actions) == "table" and r.actions or {},
    }
end

-- Verifies that an issue belongs to an allowed project before exposing events or mutating.
local function verify_issue_project_allowed(conn: any, issue_id: string, deadline: string?): (any?, error?)
    if not conn.has_project_allowlist then return nil, nil end
    local res, err = M._api.get_issue(conn, conn.organization_slug, issue_id, deadline)
    if not res then return nil, err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then return invalid_shape(res.status_code, "issue object"), nil end
    local issue = normalize_issue(res.data)
    local p_err = require_project_allowed(conn, issue.project.slug)
    if p_err then return nil, p_err end
    return { success = true, issue = issue }, nil
end

function M.get_organization(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_organization(conn, conn.organization_slug, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then return invalid_shape(res.status_code, "organization object"), nil end
    local org = normalize_org(res.data)
    if org.slug == "" and org.id == "" then
        return invalid_shape(res.status_code, "organization object with slug or id"), nil
    end
    return {
        success = true,
        organization = org,
        region_url = conn.region_url,
        access_mode = conn.access_mode,
        allowed_projects = conn.allowed_projects,
    }, nil
end

-- Conforms strictly to kickside.connection:connection.test_connection output schema
-- ({ success, details, error?, warnings? }).
function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local res, err = M.get_organization(connection_id, deadline)
    if not res then return nil, err end
    if res.success ~= true then
        return {
            success = false,
            error = tostring(res.error or "Sentry test_connection failed"),
        }, nil
    end
    return {
        success = true,
        details = {
            organization = res.organization,
            region_url = res.region_url,
            access_mode = res.access_mode,
            allowed_projects = res.allowed_projects,
        },
    }, nil
end

function M.list_projects(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local res, r_err = M._api.list_projects(conn, conn.organization_slug, type(a.cursor) == "string" and a.cursor or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then return invalid_shape(res.status_code, "projects array"), nil end
    local rows = res.data :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local p = normalize_project(row)
            if project_is_allowed(conn, p.slug) then
                out[#out + 1] = p
            end
        end
    end
    return { success = true, organization = conn.organization_slug, projects = out, next_cursor = res.next_cursor }, nil
end

-- Conforms strictly to kickside.connection:connection.discover_resources schema
-- (additionalProperties: false -> ONLY { success, resources?, next_cursor?, error? }).
-- Loads connection ONCE and supports type, q, cursor, and limit filters.
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local filter_type = trim(a.type)
    if filter_type ~= "" and filter_type ~= "sentry_project" then
        return { success = true, resources = {} }, nil
    end

    local cursor = trim(a.cursor)
    local res, r_err = M._api.list_projects(conn, conn.organization_slug, cursor ~= "" and cursor or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then
        return {
            success = false,
            error = tostring(res.error or "Failed to discover Sentry projects"),
        }, nil
    end
    if not is_json_array(res.data) then
        return {
            success = false,
            error = "Sentry API returned unexpected response shape while discovering projects",
        }, nil
    end

    local q = string.lower(trim(a.q))
    local limit: number? = nil
    if a.limit ~= nil then
        limit = clamp_number(a.limit, 100, 1, 1000)
    end
    local caps: { string } = conn.access_mode == "read_write"
        and { "read", "write", "source" }
        or { "read", "source" }

    local resources: { any } = {}
    for _, row in ipairs(res.data :: { any }) do
        if type(row) == "table" then
            local p = normalize_project(row)
            if p.slug ~= "" and project_is_allowed(conn, p.slug) then
                local matches = q == ""
                    or string.lower(p.slug):find(q, 1, true) ~= nil
                    or string.lower(p.name):find(q, 1, true) ~= nil
                    or (type(p.platform) == "string" and string.lower(p.platform):find(q, 1, true) ~= nil)
                if matches then
                    resources[#resources + 1] = {
                        type = "sentry_project",
                        id = p.slug,
                        key = p.slug,
                        name = p.name,
                        selectable = true,
                        capabilities = caps,
                        metadata = {
                            project_id = p.id,
                            slug = p.slug,
                            platform = p.platform,
                            organization = conn.organization_slug,
                        },
                    }
                    if limit and #resources >= (limit :: number) then
                        break
                    end
                end
            end
        end
    end

    local out: { [string]: any } = {
        success = true,
        resources = resources,
    }
    if type(res.next_cursor) == "string" and res.next_cursor ~= "" then
        out.next_cursor = res.next_cursor
    end
    return out, nil
end

function M.list_issues(
    connection_id: any,
    args: any?,
    deadline: string?,
    internal_opts: { include_cursor_meta?: boolean }?
): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project = trim(a.project)
    if project ~= "" then
        local valid_p, p_err = url_guard.validate_slug(project, "project")
        if not valid_p then return nil, p_err end
        local allow_err = require_project_allowed(conn, valid_p)
        if allow_err then return nil, allow_err end
        project = valid_p :: string
    end
    local sort = trim(a.sort)
    if sort ~= "" and not VALID_ISSUE_SORT[sort] then
        return nil, errors.new({ kind = errors.INVALID, message = "sort must be one of: date, new, priority, freq, user" })
    end
    local limit = a.limit ~= nil and clamp_number(a.limit, 25, 1, 100) or 25
    local query = trim(a.query)
    if query == "" then query = "is:unresolved" end

    local res, r_err = M._api.list_issues(conn, conn.organization_slug, {
        project = project ~= "" and project or nil,
        query = query,
        stats_period = trim(a.stats_period) ~= "" and trim(a.stats_period) or nil,
        sort = sort ~= "" and sort or nil,
        environment = trim(a.environment) ~= "" and trim(a.environment) or nil,
        limit = limit,
        cursor = trim(a.cursor) ~= "" and trim(a.cursor) or nil,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then return invalid_shape(res.status_code, "issues array"), nil end
    local rows = res.data :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local issue = normalize_issue(row)
            if project_is_allowed(conn, issue.project.slug) then
                out[#out + 1] = issue
            end
        end
    end
    local result: { [string]: any } = {
        success = true,
        organization = conn.organization_slug,
        issues = out,
        next_cursor = res.next_cursor,
    }
    if type(internal_opts) == "table" and (internal_opts :: { include_cursor_meta?: boolean }).include_cursor_meta == true then
        result.raw_count = #rows
    end
    return result, nil
end

function M.get_issue(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local issue_id, id_err = url_guard.validate_id(a.issue_id, "issue_id")
    if not issue_id then return nil, id_err end
    local res, r_err = M._api.get_issue(conn, conn.organization_slug, issue_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then return invalid_shape(res.status_code, "issue object"), nil end
    local issue = normalize_issue(res.data)
    local allow_err = require_project_allowed(conn, issue.project.slug)
    if allow_err then return nil, allow_err end
    return { success = true, issue = issue }, nil
end

function M.get_latest_event(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local issue_id, id_err = url_guard.validate_id(a.issue_id, "issue_id")
    if not issue_id then return nil, id_err end

    local check, c_err = verify_issue_project_allowed(conn, issue_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local res, r_err = M._api.get_latest_event(conn, conn.organization_slug, issue_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then return invalid_shape(res.status_code, "event object"), nil end
    return { success = true, issue_id = issue_id, event = normalize_event(res.data) }, nil
end

function M.list_releases(
    connection_id: any,
    args: any?,
    deadline: string?,
    internal_opts: { include_cursor_meta?: boolean }?
): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project = trim(a.project)
    if project ~= "" then
        local valid_p, p_err = url_guard.validate_slug(project, "project")
        if not valid_p then return nil, p_err end
        local allow_err = require_project_allowed(conn, valid_p)
        if allow_err then return nil, allow_err end
        project = valid_p :: string
    end
    local limit = a.limit ~= nil and clamp_number(a.limit, 25, 1, 100) or 25
    local res, r_err = M._api.list_releases(conn, conn.organization_slug, {
        project = project ~= "" and project or nil,
        query = trim(a.query) ~= "" and trim(a.query) or nil,
        limit = limit,
        cursor = trim(a.cursor) ~= "" and trim(a.cursor) or nil,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then return invalid_shape(res.status_code, "releases array"), nil end
    local rows = res.data :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local rel = normalize_release(row)
            if not conn.has_project_allowlist then
                out[#out + 1] = rel
            else
                local allowed_projs: { string } = {}
                for _, pslug in ipairs(rel.projects) do
                    if project_is_allowed(conn, pslug) then
                        allowed_projs[#allowed_projs + 1] = pslug
                    end
                end
                if #allowed_projs > 0 then
                    rel.projects = allowed_projs
                    out[#out + 1] = rel
                end
            end
        end
    end
    local result: { [string]: any } = {
        success = true,
        organization = conn.organization_slug,
        releases = out,
        next_cursor = res.next_cursor,
    }
    if type(internal_opts) == "table" and (internal_opts :: { include_cursor_meta?: boolean }).include_cursor_meta == true then
        result.raw_count = #rows
    end
    return result, nil
end

local MAX_PROJECT_LOOKUP_PAGES = 5

-- Resolves a Sentry project slug or numeric ID to { id, slug } via list_projects.
local function resolve_project_ref(conn: any, target_slug: string?, target_id: string?, deadline: string?): ({ id: string, slug: string }?, any?, error?)
    local want_slug = target_slug and string.lower(target_slug) or nil
    local cursor: string? = nil
    for _ = 1, MAX_PROJECT_LOOKUP_PAGES do
        local res, err = M._api.list_projects(conn, conn.organization_slug, cursor, deadline)
        if not res then return nil, nil, err end
        if not res.success then return nil, res, nil end
        if not is_json_array(res.data) then return nil, invalid_shape(res.status_code, "projects array"), nil end
        for _, row in ipairs(res.data :: { any }) do
            if type(row) == "table" then
                local p = normalize_project(row)
                if p.id ~= "" and p.id:match("^%d+$") then
                    if want_slug and string.lower(p.slug) == want_slug then
                        return { id = p.id, slug = p.slug }, nil, nil
                    end
                    if target_id and p.id == target_id then
                        return { id = p.id, slug = p.slug }, nil, nil
                    end
                end
            end
        end
        local next_c = type(res.next_cursor) == "string" and res.next_cursor ~= "" and res.next_cursor or nil
        if not next_c then break end
        cursor = next_c
    end
    return nil, nil, nil
end

function M.get_release_health(
    connection_id: any,
    args: any?,
    deadline: string?,
    internal_opts: { verified_project_id?: boolean }?
): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project = trim(a.project)
    local explicit_id = a.project_id ~= nil and trim(tostring(a.project_id)) or ""
    if explicit_id ~= "" and not explicit_id:match("^%d+$") then
        return nil, errors.new({ kind = errors.INVALID, message = "project_id must be a numeric Sentry project ID" })
    end
    local trusted_id = type(internal_opts) == "table"
        and (internal_opts :: { verified_project_id?: boolean }).verified_project_id == true

    local resolved_id: string? = nil
    local resolved_slug: string? = nil

    if project ~= "" then
        if project:match("^%d+$") then
            if conn.has_project_allowlist then
                local found, api_fail, lookup_err = resolve_project_ref(conn, nil, project, deadline)
                if lookup_err then return nil, lookup_err end
                if api_fail then return api_fail, nil end
                if not found then
                    return nil, errors.new({
                        kind = errors.PERMISSION_DENIED,
                        message = "Sentry project '" .. project .. "' is not in connection allowed_projects",
                    })
                end
                local allow_err = require_project_allowed(conn, found.slug)
                if allow_err then return nil, allow_err end
                resolved_id = found.id
                resolved_slug = found.slug
            else
                resolved_id = project
            end
        else
            local valid_p, p_err = url_guard.validate_slug(project, "project")
            if not valid_p then return nil, p_err end
            local allow_err = require_project_allowed(conn, valid_p)
            if allow_err then return nil, allow_err end
            resolved_slug = valid_p :: string
            if explicit_id ~= "" and (not conn.has_project_allowlist or trusted_id) then
                resolved_id = explicit_id
            else
                local found, api_fail, lookup_err = resolve_project_ref(conn, valid_p :: string, nil, deadline)
                if lookup_err then return nil, lookup_err end
                if api_fail then return api_fail, nil end
                if not found then
                    return {
                        success = false,
                        status_code = 404,
                        error = "Sentry project '" .. (valid_p :: string) .. "' not found while resolving numeric project ID for release health",
                    }, nil
                end
                if explicit_id ~= "" and found.id ~= explicit_id then
                    return nil, errors.new({
                        kind = errors.PERMISSION_DENIED,
                        message = "project_id '" .. explicit_id .. "' does not match allowed project '" .. (valid_p :: string) .. "'",
                    })
                end
                resolved_id = found.id
            end
        end
    elseif explicit_id ~= "" then
        if conn.has_project_allowlist then
            local found, api_fail, lookup_err = resolve_project_ref(conn, nil, explicit_id, deadline)
            if lookup_err then return nil, lookup_err end
            if api_fail then return api_fail, nil end
            if not found then
                return nil, errors.new({
                    kind = errors.PERMISSION_DENIED,
                    message = "Sentry project '" .. explicit_id .. "' is not in connection allowed_projects",
                })
            end
            local allow_err = require_project_allowed(conn, found.slug)
            if allow_err then return nil, allow_err end
            resolved_id = found.id
            resolved_slug = found.slug
        else
            resolved_id = explicit_id
        end
    elseif conn.has_project_allowlist then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "project must be specified and within connection allowed_projects when querying release health",
        })
    end

    local stats_period = trim(a.stats_period) ~= "" and trim(a.stats_period) or "24h"
    local interval = trim(a.interval) ~= "" and trim(a.interval) or "1h"
    local release = trim(a.release)
    local res, r_err = M._api.get_release_health(conn, conn.organization_slug, {
        project_id = resolved_id,
        release = release ~= "" and release or nil,
        environment = trim(a.environment) ~= "" and trim(a.environment) or nil,
        stats_period = stats_period,
        interval = interval,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then return invalid_shape(res.status_code, "sessions object"), nil end
    local data = res.data :: { [string]: any }
    local groups = type(data.groups) == "table" and (data.groups :: { any }) or {}
    local first_group = type(groups[1]) == "table" and (groups[1] :: { [string]: any }) or {}
    local totals = type(first_group.totals) == "table" and (first_group.totals :: { [string]: any }) or {}
    return {
        success = true,
        organization = conn.organization_slug,
        release = release ~= "" and release or nil,
        project = resolved_slug or resolved_id,
        project_id = resolved_id,
        stats_period = stats_period,
        interval = interval,
        total_sessions = tonumber(totals["sum(session)"]),
        crash_free_session_rate = tonumber(totals["crash_free_rate(session)"]),
        crash_free_user_rate = tonumber(totals["crash_free_rate(user)"]),
        totals = totals,
        intervals = type(data.intervals) == "table" and data.intervals or {},
        groups = groups,
    }, nil
end

local MAX_ALERT_RULE_PROJECTS = 10
local MAX_ALERT_RULE_PAGES_PER_PROJECT = 5

function M.list_alert_rules(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local project = trim(a.project)
    if project ~= "" then
        local valid_p, p_err = url_guard.validate_slug(project, "project")
        if not valid_p then return nil, p_err end
        local allow_err = require_project_allowed(conn, valid_p)
        if allow_err then return nil, allow_err end
        project = valid_p :: string

        local res, r_err = M._api.list_alert_rules(
            conn,
            conn.organization_slug,
            project,
            trim(a.cursor) ~= "" and trim(a.cursor) or nil,
            deadline
        )
        if not res then return nil, r_err end
        if not res.success then return res, nil end
        if not is_json_array(res.data) then return invalid_shape(res.status_code, "alert rules array"), nil end
        local out: { any } = {}
        for _, row in ipairs(res.data :: { any }) do
            if type(row) == "table" then
                local rule = normalize_alert_rule(row)
                if not rule.project or rule.project == "" then rule.project = project end
                out[#out + 1] = rule
            end
        end
        return {
            success = true,
            organization = conn.organization_slug,
            project = project,
            alert_rules = out,
            next_cursor = res.next_cursor,
        }, nil
    end

    -- When project is omitted, iterate documented per-project /projects/{org}/{project}/rules/
    -- across allowed_projects (or up to MAX_ALERT_RULE_PROJECTS discovered projects),
    -- following up to MAX_ALERT_RULE_PAGES_PER_PROJECT pages per project and surfacing
    -- any 403/404 skipped projects explicitly in `warnings`.
    local target_slugs: { string } = {}
    local truncated = false
    if conn.has_project_allowlist then
        for _, slug in ipairs(conn.allowed_projects) do
            if #target_slugs < MAX_ALERT_RULE_PROJECTS then
                target_slugs[#target_slugs + 1] = slug
            else
                truncated = true
                break
            end
        end
    else
        local proj_res, proj_err = M._api.list_projects(conn, conn.organization_slug, nil, deadline)
        if not proj_res then return nil, proj_err end
        if not proj_res.success then return proj_res, nil end
        if not is_json_array(proj_res.data) then return invalid_shape(proj_res.status_code, "projects array"), nil end
        for _, row in ipairs(proj_res.data :: { any }) do
            if type(row) == "table" then
                local p = normalize_project(row)
                if p.slug ~= "" then
                    if #target_slugs < MAX_ALERT_RULE_PROJECTS then
                        target_slugs[#target_slugs + 1] = p.slug
                    else
                        truncated = true
                        break
                    end
                end
            end
        end
        if type(proj_res.next_cursor) == "string" and proj_res.next_cursor ~= "" then
            truncated = true
        end
    end

    local out: { any } = {}
    local warnings: { any } = {}
    local succeeded = 0
    local first_err_res: any = nil
    for _, slug in ipairs(target_slugs) do
        local page_cursor: string? = nil
        for page_num = 1, MAX_ALERT_RULE_PAGES_PER_PROJECT do
            local res, r_err = M._api.list_alert_rules(conn, conn.organization_slug, slug, page_cursor, deadline)
            if not res then return nil, r_err end
            if not res.success then
                local status = tonumber(res.status_code) or 0
                if status ~= 403 and status ~= 404 then
                    return res, nil
                end
                if not first_err_res then first_err_res = res end
                warnings[#warnings + 1] = {
                    project = slug,
                    status_code = status,
                    message = tostring(res.error or "inaccessible"),
                }
                break
            end
            if not is_json_array(res.data) then return invalid_shape(res.status_code, "alert rules array"), nil end
            if page_num == 1 then succeeded = succeeded + 1 end
            for _, row in ipairs(res.data :: { any }) do
                if type(row) == "table" then
                    local rule = normalize_alert_rule(row)
                    if not rule.project or rule.project == "" then rule.project = slug end
                    out[#out + 1] = rule
                end
            end
            local next_c = type(res.next_cursor) == "string" and res.next_cursor ~= "" and res.next_cursor or nil
            if not next_c then break end
            if page_num == MAX_ALERT_RULE_PAGES_PER_PROJECT then
                warnings[#warnings + 1] = {
                    project = slug,
                    status_code = 200,
                    message = "Project alert rules truncated after " .. tostring(MAX_ALERT_RULE_PAGES_PER_PROJECT) .. " pages; pass explicit project + cursor to paginate further.",
                }
            end
            page_cursor = next_c
        end
    end
    if #target_slugs > 0 and succeeded == 0 and first_err_res then
        return first_err_res, nil
    end

    local result: { [string]: any } = {
        success = true,
        organization = conn.organization_slug,
        alert_rules = out,
    }
    if truncated then result.projects_truncated = true end
    if #warnings > 0 then result.warnings = warnings end
    return result, nil
end

function M.update_issue_status(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local issue_id, id_err = url_guard.validate_id(a.issue_id, "issue_id")
    if not issue_id then return nil, id_err end
    local status = trim(a.status)
    if not VALID_ISSUE_STATUS[status] then
        return nil, errors.new({ kind = errors.INVALID, message = "status must be one of: resolved, ignored, unresolved" })
    end

    local check, c_err = verify_issue_project_allowed(conn, issue_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local payload: { [string]: any } = { status = status }
    if type(a.status_details) == "table" then payload.statusDetails = a.status_details end
    if type(a.substatus) == "string" and a.substatus ~= "" then payload.substatus = a.substatus end

    local res, r_err = M._api.update_issue(conn, conn.organization_slug, issue_id :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then return invalid_shape(res.status_code, "updated issue object"), nil end
    return { success = true, issue = normalize_issue(res.data) }, nil
end

function M.assign_issue(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local issue_id, id_err = url_guard.validate_id(a.issue_id, "issue_id")
    if not issue_id then return nil, id_err end
    if a.assigned_to == nil or type(a.assigned_to) ~= "string" then
        return nil, errors.new({ kind = errors.INVALID, message = "assigned_to must be a string (user email, user:<id>, team:<id>, or empty string to unassign)" })
    end
    local assigned = trim(a.assigned_to)
    if #assigned > 256 or assigned:find("[%c]") then
        return nil, errors.new({ kind = errors.INVALID, message = "assigned_to is invalid" })
    end

    local check, c_err = verify_issue_project_allowed(conn, issue_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local res, r_err
    if assigned == "" then
        res, r_err = M._api.unassign_issue(conn, conn.organization_slug, issue_id :: string, deadline)
    else
        res, r_err = M._api.update_issue(conn, conn.organization_slug, issue_id :: string, { assignedTo = assigned }, deadline)
    end
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then return invalid_shape(res.status_code, "updated issue object"), nil end
    return { success = true, issue = normalize_issue(res.data) }, nil
end

function M.add_issue_comment(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local issue_id, id_err = url_guard.validate_id(a.issue_id, "issue_id")
    if not issue_id then return nil, id_err end
    local text = trim(a.text)
    if text == "" or #text > 8192 then
        return nil, errors.new({ kind = errors.INVALID, message = "text is required (1-8192 characters)" })
    end

    local check, c_err = verify_issue_project_allowed(conn, issue_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local res, r_err = M._api.add_issue_comment(conn, conn.organization_slug, issue_id :: string, text, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then return invalid_shape(res.status_code, "comment object"), nil end
    local d = res.data :: { [string]: any }
    local inner = type(d.data) == "table" and (d.data :: { [string]: any }) or {}
    return {
        success = true,
        issue_id = issue_id,
        comment = {
            id = tostring(d.id or ""),
            text = type(inner.text) == "string" and inner.text or text,
            date_created = type(d.dateCreated) == "string" and d.dateCreated or nil,
        },
    }, nil
end

function M.create_deploy(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local version, v_err = url_guard.validate_release_version(a.version)
    if not version then return nil, v_err end
    local env = trim(a.environment)
    if env == "" or #env > 64 or env:find("[%c%s]") then
        return nil, errors.new({ kind = errors.INVALID, message = "environment is required (1-64 non-whitespace characters)" })
    end

    local payload: { [string]: any } = { environment = env }
    if a.name ~= nil then
        if type(a.name) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "deploy name must be a string" })
        end
        local nm = trim(a.name)
        if nm ~= "" then
            if #nm > 128 then return nil, errors.new({ kind = errors.INVALID, message = "deploy name must be at most 128 characters" }) end
            payload.name = nm
        end
    end
    if a.url ~= nil then
        if type(a.url) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "deploy url must be a string" })
        end
        if trim(a.url) ~= "" then
            local safe_url, u_err = url_guard.validate_external_https_url(a.url, "deploy url")
            if u_err then return nil, u_err end
            payload.url = safe_url
        end
    end
    if a.date_started ~= nil then
        if type(a.date_started) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "date_started must be an ISO-8601 string" })
        end
        if trim(a.date_started) ~= "" then payload.dateStarted = trim(a.date_started) end
    end
    if a.date_finished ~= nil then
        if type(a.date_finished) ~= "string" then
            return nil, errors.new({ kind = errors.INVALID, message = "date_finished must be an ISO-8601 string" })
        end
        if trim(a.date_finished) ~= "" then payload.dateFinished = trim(a.date_finished) end
    end

    if a.projects ~= nil and type(a.projects) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "projects must be an array of project slugs" })
    end
    if type(a.projects) == "table" and #(a.projects :: { any }) > 0 then
        local projs: { string } = {}
        for _, p in ipairs(a.projects :: { any }) do
            local slug, p_err = url_guard.validate_slug(p, "projects entry")
            if not slug then return nil, p_err end
            local allow_err = require_project_allowed(conn, slug)
            if allow_err then return nil, allow_err end
            projs[#projs + 1] = slug :: string
        end
        payload.projects = projs
    elseif conn.has_project_allowlist then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "projects must be specified and within connection allowed_projects when creating a deploy",
        })
    end

    local res, r_err = M._api.create_deploy(conn, conn.organization_slug, version :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then return invalid_shape(res.status_code, "deploy object"), nil end
    local d = res.data :: { [string]: any }
    return {
        success = true,
        version = version,
        deploy = {
            id = tostring(d.id or ""),
            environment = tostring(d.environment or env),
            name = type(d.name) == "string" and d.name or payload.name,
            url = type(d.url) == "string" and d.url or payload.url,
            date_started = type(d.dateStarted) == "string" and d.dateStarted or nil,
            date_finished = type(d.dateFinished) == "string" and d.dateFinished or nil,
        },
    }, nil
end

function M.verify_webhook_signature(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local verified, v_err = M._webhook.verify_signature(a.raw_body, a.signature, conn.webhook_secret)
    if v_err then return nil, v_err end
    return { success = true, verified = verified }, nil
end

return M

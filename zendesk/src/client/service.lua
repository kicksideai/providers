-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Zendesk Support & Help Center service enforcing caller
-- actor, component READ/WRITE ACLs, strict NOT_FOUND hiding (while preserving
-- transient UNAVAILABLE/INTERNAL errors), strict input type validation,
-- server-side read_only refusal, allowed_group_ids scoping across ALL read and
-- write paths, and double-gated allow_public_replies + confirm enforcement.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local markdown = require("markdown")
local api = require("api")

local M = {}
M._component = component
M._api = api

local DEFAULT_TIMEOUT_SECONDS = 15

local VALID_TICKET_STATUSES: { [string]: boolean } = {
    new = true, open = true, pending = true, hold = true, solved = true, closed = true,
}
local VALID_TICKET_PRIORITIES: { [string]: boolean } = {
    low = true, normal = true, high = true, urgent = true,
}
local VALID_TICKET_TYPES: { [string]: boolean } = {
    problem = true, incident = true, question = true, task = true,
}
local VALID_USER_ROLES: { [string]: boolean } = {
    ["end-user"] = true, agent = true, admin = true,
}
local VALID_SORT_ORDERS: { [string]: boolean } = {
    asc = true, desc = true,
}
local VALID_TICKET_SORTS: { [string]: boolean } = {
    id = true, ["-id"] = true, updated_at = true, ["-updated_at"] = true,
    status = true, ["-status"] = true,
}
local VALID_SEARCH_SORT_BY: { [string]: boolean } = {
    updated_at = true, created_at = true, priority = true, status = true, ticket_type = true,
}
local VALID_HC_SORT_BY: { [string]: boolean } = {
    updated_at = true, created_at = true, title = true, position = true,
}
local VALID_DISCOVERY_TYPES: { [string]: boolean } = {
    zendesk_group = true, zendesk_view = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function clamp_number(v: any, default_val: number, min_val: number, max_val: number): number
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return math.floor(n)
end

local function str_id(v: any): string?
    if v == nil then return nil end
    if type(v) == "number" then
        if v ~= v or v >= math.huge or v <= -math.huge then return nil end
        local i = math.tointeger(v)
        if i ~= nil then return tostring(i) end
        return string.format("%.0f", v)
    end
    local s = trim(v)
    return s ~= "" and s or nil
end

local function as_args_table(args: any): ({ [string]: any }?, error?)
    if args == nil then return {}, nil end
    if type(args) ~= "table" then
        return nil, invalid("Arguments must be an object")
    end
    return args :: { [string]: any }, nil
end

local function opt_string(a: { [string]: any }, key: string, max_len: number?): (string?, error?)
    local v = a[key]
    if v == nil then return nil, nil end
    if type(v) ~= "string" then
        return nil, invalid(key .. " must be a string")
    end
    local s = trim(v)
    if s == "" then return nil, nil end
    if max_len and #s > max_len then
        return nil, invalid(key .. " exceeds maximum length of " .. tostring(max_len))
    end
    return s, nil
end

local function opt_int(a: { [string]: any }, key: string, min_v: number, max_v: number): (number?, error?)
    local v = a[key]
    if v == nil then return nil, nil end
    if type(v) ~= "number" or v ~= v or v ~= math.floor(v) then
        return nil, invalid(key .. " must be an integer")
    end
    if v < min_v or v > max_v then
        return nil, invalid(key .. " must be between " .. tostring(min_v) .. " and " .. tostring(max_v))
    end
    return v, nil
end

local function opt_bool(a: { [string]: any }, key: string): (boolean?, error?)
    local v = a[key]
    if v == nil then return nil, nil end
    if type(v) ~= "boolean" then
        return nil, invalid(key .. " must be a boolean")
    end
    return v, nil
end

local function opt_enum(a: { [string]: any }, key: string, allowed: { [string]: boolean }, label: string, lowercase: boolean?): (string?, error?)
    local v = a[key]
    if v == nil then return nil, nil end
    if type(v) ~= "string" then
        return nil, invalid(key .. " must be a string")
    end
    local s = trim(v)
    if s == "" then return nil, nil end
    if lowercase then s = s:lower() end
    if not allowed[s] then
        return nil, invalid(key .. " must be one of: " .. label)
    end
    return s, nil
end

function M.load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Zendesk requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("Zendesk connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.UNAVAILABLE) or errors.is(err, errors.INTERNAL) then
            return nil, err
        end
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Zendesk connection not found or inaccessible" })
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Zendesk connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local subdomain, s_err = url_guard.validate_subdomain(cfg.subdomain)
    if not subdomain then return nil, s_err end

    local email, e_err = url_guard.validate_email(cfg.email)
    if not email then return nil, e_err end

    local api_token = type(cfg.api_token) == "string" and cfg.api_token or ""
    if api_token == "" or api_token:find("%c") then
        return nil, invalid("Zendesk connection is missing a valid API token")
    end

    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Zendesk connection is configured in read-only mode" })
    end

    local allow_public_replies = cfg.allow_public_replies == true
    local allowed_groups, g_err = url_guard.parse_allowed_group_ids(cfg.allowed_group_ids)
    if g_err then return nil, g_err end

    return {
        connection_id = connection_id,
        subdomain = subdomain :: string,
        email = email :: string,
        api_token = api_token,
        access_mode = access_mode,
        allow_public_replies = allow_public_replies,
        allowed_group_ids = allowed_groups and allowed_groups.set or nil,
        allowed_group_list = allowed_groups and allowed_groups.list or nil,
        timeout_seconds = clamp_number(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

local function is_group_allowed(conn: any, group_id: string?): boolean
    local allow = conn.allowed_group_ids
    if not allow then return true end
    return group_id ~= nil and group_id ~= "" and allow[group_id] == true
end

local function check_allowed_group(conn: any, group_id: string?, reason: string): error?
    local allow = conn.allowed_group_ids
    if not allow then return nil end
    if not group_id or group_id == "" then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zendesk connection restricts access to allowed_group_ids; " .. reason,
        })
    end
    if not allow[group_id] then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Zendesk group_id " .. group_id .. " is not permitted by connection allowed_group_ids",
        })
    end
    return nil
end

-- When allowed_group_ids is configured, verify the existing ticket belongs to an
-- allowed support group before reading comments/metrics or mutating it.
local function check_existing_ticket_group(conn: any, ticket_id: string, deadline: string?): (any?, error?)
    if not conn.allowed_group_ids then return nil, nil end
    local res, r_err = M._api.get_ticket(conn, ticket_id, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local ticket = type(res.data) == "table" and (res.data :: { [string]: any }).ticket or nil
    if type(ticket) ~= "table" then
        return { success = false, status_code = res.status_code, error_code = "invalid_response", retryable = true, error = "Zendesk API response missing ticket object" }, nil
    end
    local gid = str_id((ticket :: { [string]: any }).group_id)
    local g_err = check_allowed_group(conn, gid, "ticket " .. ticket_id .. " has no allowed group_id")
    if g_err then return nil, g_err end
    return nil, nil
end

local function extract_cursor(data: any): (string?, boolean)
    if type(data) ~= "table" then return nil, false end
    local dt = data :: { [string]: any }
    local meta = type(dt.meta) == "table" and (dt.meta :: { [string]: any }) or nil
    if meta then
        local has_more = meta.has_more == true
        local after = type(meta.after_cursor) == "string" and meta.after_cursor ~= "" and meta.after_cursor or nil
        return has_more and after or nil, has_more
    end
    local next_page = type(dt.next_page) == "string" and dt.next_page ~= ""
    return nil, next_page
end

local function ticket_web_url(conn: any, id: string): string
    return "https://" .. tostring(conn.subdomain) .. ".zendesk.com/agent/tickets/" .. id
end

local function normalize_ticket(conn: any, row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local id = str_id(rt.id) or ""
    return {
        id = id,
        subject = type(rt.subject) == "string" and rt.subject or "",
        description = type(rt.description) == "string" and rt.description or "",
        status = type(rt.status) == "string" and rt.status or nil,
        priority = type(rt.priority) == "string" and rt.priority or nil,
        type = type(rt.type) == "string" and rt.type or nil,
        requester_id = str_id(rt.requester_id),
        assignee_id = str_id(rt.assignee_id),
        group_id = str_id(rt.group_id),
        organization_id = str_id(rt.organization_id),
        tags = type(rt.tags) == "table" and rt.tags or {},
        external_id = type(rt.external_id) == "string" and rt.external_id or nil,
        created_at = type(rt.created_at) == "string" and rt.created_at or nil,
        updated_at = type(rt.updated_at) == "string" and rt.updated_at or nil,
        url = id ~= "" and ticket_web_url(conn, id) or nil,
    }
end

local function normalize_comment(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local body = type(rt.plain_body) == "string" and rt.plain_body or (type(rt.body) == "string" and rt.body or "")
    return {
        id = str_id(rt.id) or "",
        author_id = str_id(rt.author_id),
        public = rt.public == true,
        body = body,
        created_at = type(rt.created_at) == "string" and rt.created_at or nil,
    }
end

local function normalize_user(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = str_id(rt.id) or "",
        name = type(rt.name) == "string" and rt.name or "",
        email = type(rt.email) == "string" and rt.email or nil,
        role = type(rt.role) == "string" and rt.role or nil,
        organization_id = str_id(rt.organization_id),
        default_group_id = str_id(rt.default_group_id),
        active = rt.active ~= false,
        suspended = rt.suspended == true,
        created_at = type(rt.created_at) == "string" and rt.created_at or nil,
        updated_at = type(rt.updated_at) == "string" and rt.updated_at or nil,
    }
end

local function normalize_organization(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = str_id(rt.id) or "",
        name = type(rt.name) == "string" and rt.name or "",
        domain_names = type(rt.domain_names) == "table" and rt.domain_names or {},
        tags = type(rt.tags) == "table" and rt.tags or {},
        external_id = type(rt.external_id) == "string" and rt.external_id or nil,
        created_at = type(rt.created_at) == "string" and rt.created_at or nil,
        updated_at = type(rt.updated_at) == "string" and rt.updated_at or nil,
    }
end

local function normalize_group(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = str_id(rt.id) or "",
        name = type(rt.name) == "string" and rt.name or "",
        description = type(rt.description) == "string" and rt.description or nil,
        default = rt.default == true,
        is_public = rt.is_public ~= false,
        deleted = rt.deleted == true,
        created_at = type(rt.created_at) == "string" and rt.created_at or nil,
        updated_at = type(rt.updated_at) == "string" and rt.updated_at or nil,
    }
end

local function normalize_view(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = str_id(rt.id) or "",
        title = type(rt.title) == "string" and rt.title or "",
        active = rt.active ~= false,
        default = rt.default == true,
    }
end

local function normalize_article(conn: any, row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local id = str_id(rt.id) or ""
    local title = type(rt.title) == "string" and rt.title or ("Article " .. id)
    local md = markdown.from_html(rt.body)
    local html_url: string? = nil
    if rt.html_url ~= nil then
        html_url = url_guard.sanitize_https_url(rt.html_url)
    elseif id ~= "" then
        html_url = "https://" .. tostring(conn.subdomain) .. ".zendesk.com/hc/articles/" .. id
    end
    return {
        id = id,
        title = title,
        body_markdown = md,
        locale = type(rt.locale) == "string" and rt.locale or nil,
        section_id = str_id(rt.section_id),
        author_id = str_id(rt.author_id),
        draft = rt.draft == true,
        outdated = rt.outdated == true,
        promoted = rt.promoted == true,
        label_names = type(rt.label_names) == "table" and rt.label_names or {},
        html_url = html_url,
        created_at = type(rt.created_at) == "string" and rt.created_at or nil,
        updated_at = type(rt.updated_at) == "string" and rt.updated_at or nil,
    }
end

local function normalize_metrics(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = str_id(rt.id) or "",
        ticket_id = str_id(rt.ticket_id),
        reopens = tonumber(rt.reopens),
        replies = tonumber(rt.replies),
        assignee_stations = tonumber(rt.assignee_stations),
        group_stations = tonumber(rt.group_stations),
        reply_time_in_minutes = type(rt.reply_time_in_minutes) == "table" and rt.reply_time_in_minutes or nil,
        first_resolution_time_in_minutes = type(rt.first_resolution_time_in_minutes) == "table" and rt.first_resolution_time_in_minutes or nil,
        full_resolution_time_in_minutes = type(rt.full_resolution_time_in_minutes) == "table" and rt.full_resolution_time_in_minutes or nil,
        agent_wait_time_in_minutes = type(rt.agent_wait_time_in_minutes) == "table" and rt.agent_wait_time_in_minutes or nil,
        requester_wait_time_in_minutes = type(rt.requester_wait_time_in_minutes) == "table" and rt.requester_wait_time_in_minutes or nil,
        created_at = type(rt.created_at) == "string" and rt.created_at or nil,
        updated_at = type(rt.updated_at) == "string" and rt.updated_at or nil,
    }
end

local function get_me_with_conn(conn: any, deadline: string?): (any?, error?)
    local res, r_err = M._api.get_me(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = (res.data :: { [string]: any }).user
    local user = normalize_user(raw)
    if user.id == "" then
        return {
            success = false,
            status_code = 401,
            error = "Zendesk credentials did not authenticate an active user",
        }, nil
    end
    return { success = true, subdomain = conn.subdomain, user = user }, nil
end

function M.get_me(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    return get_me_with_conn(conn, deadline)
end

-- Returns { success = true, details = { ... } } matching kickside.connection:connection
-- and platform/connection/src/registry/connections.lua:validate.
function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local me, m_err = get_me_with_conn(conn, deadline)
    if not me then return nil, m_err end
    if not me.success then
        return { success = false, error = tostring(me.error or "Zendesk test_connection failed") }, nil
    end
    return {
        success = true,
        details = {
            subdomain = conn.subdomain,
            access_mode = conn.access_mode,
            allow_public_replies = conn.allow_public_replies,
            allowed_group_ids = conn.allowed_group_list,
            user = me.user,
        },
    }, nil
end

-- Loads conn ONCE, supports optional { type, q, limit, cursor } with cursor
-- continuation across >100 groups/views, enforces allowed_group_ids, tolerates
-- partial 403 only if >= 1 probe succeeds, and returns strictly
-- { success, resources?, next_cursor?, error? } (additionalProperties: false).
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local filter_type, t_err = opt_enum(a_tbl, "type", VALID_DISCOVERY_TYPES, "zendesk_group, zendesk_view")
    if t_err then return nil, t_err end
    local q, q_err = opt_string(a_tbl, "q", 256)
    if q_err then return nil, q_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 1000)
    if l_err then return nil, l_err end
    local raw_cursor, c_err = opt_string(a_tbl, "cursor", 512)
    if c_err then return nil, c_err end

    local start_phase = filter_type == "zendesk_view" and "v" or "g"
    local phase_cursor: string? = nil
    local phase_skip = 0
    if raw_cursor then
        local p, skip_str, rest = (raw_cursor :: string):match("^([gv]):(%d+):(.*)$")
        if p then
            local sk = tonumber(skip_str)
            if not sk or sk < 0 or sk ~= math.floor(sk) then
                return nil, invalid("cursor has invalid offset")
            end
            phase_skip = sk
        else
            p, rest = (raw_cursor :: string):match("^([gv]):(.*)$")
            if not p then
                return nil, invalid("cursor has invalid format")
            end
        end
        if filter_type == "zendesk_group" and p ~= "g" then
            return nil, invalid("cursor does not match type=zendesk_group")
        end
        if filter_type == "zendesk_view" and p ~= "v" then
            return nil, invalid("cursor does not match type=zendesk_view")
        end
        start_phase = p :: string
        if rest and rest ~= "" then
            phase_cursor = rest
        end
    end

    local function format_cursor(phase: string, skip: number, page_cur: string?): string
        if skip > 0 then
            return phase .. ":" .. tostring(skip) .. ":" .. (page_cur or "")
        end
        return phase .. ":" .. (page_cur or "")
    end

    local max_items = limit or 100
    local needle = q and q:lower() or nil

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local resources: { any } = {}
    local succeeded = 0
    local first_err: string? = nil
    local next_cursor: string? = nil

    local function matches_q(id: string, name: string): boolean
        if not needle then return true end
        return name:lower():find(needle, 1, true) ~= nil or id:lower():find(needle, 1, true) ~= nil
    end

    local want_groups = (not filter_type or filter_type == "zendesk_group") and start_phase == "g"
    local want_views = (not filter_type or filter_type == "zendesk_view")

    if want_groups then
        local g_cur = phase_cursor
        local g_skip = phase_skip
        local groups_done = false
        local has_group_allowlist = conn.allowed_group_ids ~= nil
        for page_idx = 1, 10 do
            local remaining = max_items - #resources
            if remaining <= 0 then break end
            local page_sz = (needle or g_skip > 0 or has_group_allowlist) and 100 or math.min(remaining, 100)
            local g_res, g_err = M._api.list_groups(conn, { per_page = page_sz, cursor = g_cur }, deadline)
            if g_err then return nil, g_err end
            if g_res and g_res.success then
                succeeded = succeeded + 1
                local data = g_res.data :: { [string]: any }
                local rows = data.groups :: { any }
                local matched_on_page = 0
                local consumed_on_page = g_skip
                local has_unemitted_on_page = false
                for _, row in ipairs(rows) do
                    if type(row) == "table" then
                        local g = normalize_group(row)
                        if g.id ~= "" and is_group_allowed(conn, g.id) and matches_q(g.id, g.name) then
                            matched_on_page = matched_on_page + 1
                            if matched_on_page > g_skip then
                                if #resources < max_items then
                                    resources[#resources + 1] = {
                                        type = "zendesk_group",
                                        id = g.id,
                                        name = g.name,
                                        description = g.description,
                                        selectable = true,
                                        metadata = { default = g.default, is_public = g.is_public },
                                    }
                                    consumed_on_page = matched_on_page
                                else
                                    has_unemitted_on_page = true
                                end
                            end
                        end
                    end
                end
                if has_unemitted_on_page then
                    next_cursor = format_cursor("g", consumed_on_page, g_cur)
                    break
                end
                g_skip = 0
                local after_cur, has_more = extract_cursor(data)
                if has_more then
                    if not after_cur or after_cur == "" or after_cur == g_cur then
                        return { success = false, error = "Zendesk returned a non-advancing or missing pagination cursor" }, nil
                    end
                    g_cur = after_cur
                    if #resources >= max_items then
                        next_cursor = format_cursor("g", 0, after_cur)
                        break
                    end
                else
                    groups_done = true
                    break
                end
            else
                local err_msg = g_res and tostring(g_res.error or "Failed to list Zendesk groups") or "Failed to list Zendesk groups"
                local status = g_res and tonumber(g_res.status_code) or 0
                -- Partial 403 is only tolerated on initial page 1 when another resource may still succeed.
                -- Any continuation-page failure or non-403 error fails closed rather than silently truncating.
                if page_idx > 1 or g_cur ~= nil or g_skip > 0 or status ~= 403 then
                    return { success = false, error = err_msg }, nil
                end
                first_err = first_err or err_msg
                groups_done = true
                break
            end
        end
        if not groups_done and not next_cursor and g_cur then
            next_cursor = format_cursor("g", 0, g_cur)
        end
        if groups_done and want_views and #resources >= max_items then
            next_cursor = "v:"
            want_views = false
        elseif next_cursor then
            want_views = false
        end
    end

    if want_views then
        local v_cur = start_phase == "v" and phase_cursor or nil
        local v_skip = start_phase == "v" and phase_skip or 0
        local views_done = false
        for page_idx = 1, 10 do
            local remaining = max_items - #resources
            if remaining <= 0 then break end
            local page_sz = (needle or v_skip > 0) and 100 or math.min(remaining, 100)
            local v_res, v_err = M._api.list_views(conn, { per_page = page_sz, cursor = v_cur }, deadline)
            if v_err then return nil, v_err end
            if v_res and v_res.success then
                succeeded = succeeded + 1
                local data = v_res.data :: { [string]: any }
                local rows = data.views :: { any }
                local matched_on_page = 0
                local consumed_on_page = v_skip
                local has_unemitted_on_page = false
                for _, row in ipairs(rows) do
                    if type(row) == "table" then
                        local v = normalize_view(row)
                        if v.id ~= "" and matches_q(v.id, v.title) then
                            matched_on_page = matched_on_page + 1
                            if matched_on_page > v_skip then
                                if #resources < max_items then
                                    resources[#resources + 1] = {
                                        type = "zendesk_view",
                                        id = v.id,
                                        name = v.title,
                                        selectable = true,
                                        metadata = { active = v.active, default = v.default },
                                    }
                                    consumed_on_page = matched_on_page
                                else
                                    has_unemitted_on_page = true
                                end
                            end
                        end
                    end
                end
                if has_unemitted_on_page then
                    next_cursor = format_cursor("v", consumed_on_page, v_cur)
                    break
                end
                v_skip = 0
                local after_cur, has_more = extract_cursor(data)
                if has_more then
                    if not after_cur or after_cur == "" or after_cur == v_cur then
                        return { success = false, error = "Zendesk returned a non-advancing or missing pagination cursor" }, nil
                    end
                    v_cur = after_cur
                    if #resources >= max_items then
                        next_cursor = format_cursor("v", 0, after_cur)
                        break
                    end
                else
                    views_done = true
                    break
                end
            else
                local err_msg = v_res and tostring(v_res.error or "Failed to list Zendesk views") or "Failed to list Zendesk views"
                local status = v_res and tonumber(v_res.status_code) or 0
                if page_idx > 1 or v_cur ~= nil or v_skip > 0 or status ~= 403 then
                    return { success = false, error = err_msg }, nil
                end
                first_err = first_err or err_msg
                views_done = true
                break
            end
        end
        if not views_done and not next_cursor and v_cur then
            next_cursor = format_cursor("v", 0, v_cur)
        end
    end

    if succeeded == 0 then
        return { success = false, error = first_err or "Failed to discover Zendesk resources" }, nil
    end
    local out: { [string]: any } = { success = true, resources = resources }
    if next_cursor then
        out.next_cursor = next_cursor
    end
    return out, nil
end

function M.list_tickets(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local per_page, pp_err = opt_int(a_tbl, "per_page", 1, 100)
    if pp_err then return nil, pp_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 100)
    if l_err then return nil, l_err end
    local cursor, c_err = opt_string(a_tbl, "cursor", 512)
    if c_err then return nil, c_err end
    local sort, s_err = opt_enum(a_tbl, "sort", VALID_TICKET_SORTS, "id, -id, updated_at, -updated_at, status, -status")
    if s_err then return nil, s_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.list_tickets(conn, {
        per_page = per_page or limit,
        cursor = cursor,
        sort = sort,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    local rows = data.tickets :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local t = normalize_ticket(conn, row)
            if is_group_allowed(conn, t.group_id) then
                out[#out + 1] = t
            end
        end
    end
    local next_cursor, has_more = extract_cursor(data)
    return { success = true, tickets = out, next_cursor = next_cursor, has_more = has_more }, nil
end

function M.get_ticket(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local tid, id_err = url_guard.validate_numeric_id((a :: { [string]: any }).ticket_id, "ticket_id")
    if not tid then return nil, id_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_ticket(conn, tid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = (res.data :: { [string]: any }).ticket
    local ticket = normalize_ticket(conn, raw)
    local grp_err = check_allowed_group(conn, ticket.group_id, "ticket " .. (tid :: string) .. " is outside allowed_group_ids")
    if grp_err then return nil, grp_err end
    return { success = true, ticket = ticket }, nil
end

function M.list_ticket_comments(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local tid, id_err = url_guard.validate_numeric_id(a_tbl.ticket_id, "ticket_id")
    if not tid then return nil, id_err end
    local per_page, pp_err = opt_int(a_tbl, "per_page", 1, 100)
    if pp_err then return nil, pp_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 100)
    if l_err then return nil, l_err end
    local cursor, c_err = opt_string(a_tbl, "cursor", 512)
    if c_err then return nil, c_err end
    local sort_order, so_err = opt_enum(a_tbl, "sort_order", VALID_SORT_ORDERS, "asc, desc", true)
    if so_err then return nil, so_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local grp_res, grp_err = check_existing_ticket_group(conn, tid :: string, deadline)
    if grp_err then return nil, grp_err end
    if grp_res then return grp_res, nil end

    local res, r_err = M._api.list_ticket_comments(conn, tid :: string, {
        per_page = per_page or limit,
        cursor = cursor,
        sort_order = sort_order,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    local rows = data.comments :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then out[#out + 1] = normalize_comment(row) end
    end
    local next_cursor, has_more = extract_cursor(data)
    return { success = true, ticket_id = tid, comments = out, next_cursor = next_cursor, has_more = has_more }, nil
end

function M.search_tickets(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    if type(a_tbl.query) ~= "string" then
        return nil, invalid("search_tickets requires query to be a string")
    end
    local query = trim(a_tbl.query)
    if query == "" or #query > 512 then
        return nil, invalid("search_tickets requires a non-empty query (1-512 characters)")
    end
    local per_page, pp_err = opt_int(a_tbl, "per_page", 1, 100)
    if pp_err then return nil, pp_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 100)
    if l_err then return nil, l_err end
    local page, pg_err = opt_int(a_tbl, "page", 1, 1000)
    if pg_err then return nil, pg_err end
    local sort_by, sb_err = opt_enum(a_tbl, "sort_by", VALID_SEARCH_SORT_BY, "updated_at, created_at, priority, status, ticket_type")
    if sb_err then return nil, sb_err end
    local sort_order, so_err = opt_enum(a_tbl, "sort_order", VALID_SORT_ORDERS, "asc, desc", true)
    if so_err then return nil, so_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.search_tickets(conn, query, {
        per_page = per_page or limit,
        page = page,
        sort_by = sort_by,
        sort_order = sort_order,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    local rows = data.results :: { any }
    local out: { any } = {}
    local skipped = false
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local rt = (row :: { [string]: any }).result_type
            if rt == nil or rt == "ticket" then
                local t = normalize_ticket(conn, row)
                if is_group_allowed(conn, t.group_id) then
                    out[#out + 1] = t
                else
                    skipped = true
                end
            else
                skipped = true
            end
        end
    end
    local _, has_more = extract_cursor(data)
    local count = (skipped or conn.allowed_group_ids) and #out or (tonumber(data.count) or #out)
    return {
        success = true,
        tickets = out,
        count = count,
        has_more = has_more,
    }, nil
end

function M.list_users(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local role, r_err_v = opt_enum(a_tbl, "role", VALID_USER_ROLES, "end-user, agent, admin")
    if r_err_v then return nil, r_err_v end
    local per_page, pp_err = opt_int(a_tbl, "per_page", 1, 100)
    if pp_err then return nil, pp_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 100)
    if l_err then return nil, l_err end
    local cursor, c_err = opt_string(a_tbl, "cursor", 512)
    if c_err then return nil, c_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.list_users(conn, {
        per_page = per_page or limit,
        cursor = cursor,
        role = role,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    local rows = data.users :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then out[#out + 1] = normalize_user(row) end
    end
    local next_cursor, has_more = extract_cursor(data)
    return { success = true, users = out, next_cursor = next_cursor, has_more = has_more }, nil
end

function M.list_organizations(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local per_page, pp_err = opt_int(a_tbl, "per_page", 1, 100)
    if pp_err then return nil, pp_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 100)
    if l_err then return nil, l_err end
    local cursor, c_err = opt_string(a_tbl, "cursor", 512)
    if c_err then return nil, c_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.list_organizations(conn, {
        per_page = per_page or limit,
        cursor = cursor,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    local rows = data.organizations :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then out[#out + 1] = normalize_organization(row) end
    end
    local next_cursor, has_more = extract_cursor(data)
    return { success = true, organizations = out, next_cursor = next_cursor, has_more = has_more }, nil
end

function M.list_groups(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local per_page, pp_err = opt_int(a_tbl, "per_page", 1, 100)
    if pp_err then return nil, pp_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 100)
    if l_err then return nil, l_err end
    local cursor, c_err = opt_string(a_tbl, "cursor", 512)
    if c_err then return nil, c_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.list_groups(conn, {
        per_page = per_page or limit,
        cursor = cursor,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    local rows = data.groups :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local g = normalize_group(row)
            if is_group_allowed(conn, g.id) then
                out[#out + 1] = g
            end
        end
    end
    local next_cursor, has_more = extract_cursor(data)
    return { success = true, groups = out, next_cursor = next_cursor, has_more = has_more }, nil
end

function M.list_help_center_articles(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local locale, loc_err = url_guard.validate_locale(a_tbl.locale)
    if loc_err then return nil, loc_err end
    local per_page, pp_err = opt_int(a_tbl, "per_page", 1, 100)
    if pp_err then return nil, pp_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 100)
    if l_err then return nil, l_err end
    local page, pg_err = opt_int(a_tbl, "page", 1, 1000)
    if pg_err then return nil, pg_err end
    local cursor, c_err = opt_string(a_tbl, "cursor", 512)
    if c_err then return nil, c_err end
    local sort_by, sb_err = opt_enum(a_tbl, "sort_by", VALID_HC_SORT_BY, "updated_at, created_at, title, position")
    if sb_err then return nil, sb_err end
    local sort_order, so_err = opt_enum(a_tbl, "sort_order", VALID_SORT_ORDERS, "asc, desc", true)
    if so_err then return nil, so_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.list_help_center_articles(conn, {
        locale = locale,
        per_page = per_page or limit,
        page = page,
        cursor = cursor,
        sort_by = sort_by,
        sort_order = sort_order,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local data = res.data :: { [string]: any }
    local rows = data.articles :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then out[#out + 1] = normalize_article(conn, row) end
    end
    local has_more, next_cursor = M._api.extract_hc_cursor(data)
    if not has_more and type(data.next_page) == "string" and trim(data.next_page) ~= "" then
        has_more = true
    end
    local resp: { [string]: any } = {
        success = true,
        articles = out,
        count = tonumber(data.count) or #out,
        next_cursor = next_cursor,
        has_more = has_more,
    }
    if type(data.page) == "number" then
        resp.page = data.page
    end
    if type(data.page_count) == "number" then
        resp.page_count = data.page_count
    end
    return resp, nil
end

function M.get_ticket_metrics(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local tid, id_err = url_guard.validate_numeric_id((a :: { [string]: any }).ticket_id, "ticket_id")
    if not tid then return nil, id_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local grp_res, grp_err = check_existing_ticket_group(conn, tid :: string, deadline)
    if grp_err then return nil, grp_err end
    if grp_res then return grp_res, nil end

    local res, r_err = M._api.get_ticket_metrics(conn, tid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = (res.data :: { [string]: any }).ticket_metric
    return { success = true, metrics = normalize_metrics(raw) }, nil
end

local function validate_tags(raw: any): ({ string }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "table" then
        return nil, invalid("tags must be an array of strings")
    end
    local tbl = raw :: { [any]: any }
    local count = 0
    for k, _ in pairs(tbl) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            return nil, invalid("tags must be an array of strings")
        end
        count = count + 1
    end
    if count ~= #tbl then
        return nil, invalid("tags must be a contiguous array of strings")
    end
    local tags: { string } = {}
    for _, t in ipairs(tbl) do
        if type(t) ~= "string" then
            return nil, invalid("Each tag must be a string")
        end
        local clean = trim(t)
        if clean == "" or #clean > 64 or clean:find("[%c%s]") then
            return nil, invalid("Tags must be non-empty single tokens (1-64 chars)")
        end
        tags[#tags + 1] = clean
    end
    return tags, nil
end

function M.create_ticket(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    if type(a_tbl.subject) ~= "string" then
        return nil, invalid("subject is required and must be a string (1-255 characters)")
    end
    local subject = trim(a_tbl.subject)
    if subject == "" or #subject > 255 then
        return nil, invalid("subject is required (1-255 characters)")
    end

    local raw_body = a_tbl.body ~= nil and a_tbl.body or a_tbl.comment
    if type(raw_body) ~= "string" then
        return nil, invalid("body is required and must be a string (1-65536 characters)")
    end
    local body = trim(raw_body)
    if body == "" or #body > 65536 then
        return nil, invalid("body is required (1-65536 characters)")
    end

    local pub_opt, pub_err = opt_bool(a_tbl, "public")
    if pub_err then return nil, pub_err end
    local is_public = pub_opt == true
    if is_public and not conn.allow_public_replies then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Public customer replies are disabled on this connection (allow_public_replies is false)",
        })
    end

    local group_id: string? = nil
    if a_tbl.group_id ~= nil and a_tbl.group_id ~= "" then
        local gid, g_err = url_guard.validate_numeric_id(a_tbl.group_id, "group_id")
        if not gid then return nil, g_err end
        group_id = gid
    end
    local allow_err = check_allowed_group(conn, group_id, "group_id is required when creating a ticket")
    if allow_err then return nil, allow_err end

    local payload: { [string]: any } = {
        subject = subject,
        comment = {
            body = body,
            public = is_public,
        },
    }
    if group_id then payload.group_id = M._api.int64(group_id) end

    local priority, p_err = opt_enum(a_tbl, "priority", VALID_TICKET_PRIORITIES, "low, normal, high, urgent", true)
    if p_err then return nil, p_err end
    if priority then payload.priority = priority end

    local ttype, tt_err = opt_enum(a_tbl, "type", VALID_TICKET_TYPES, "problem, incident, question, task", true)
    if tt_err then return nil, tt_err end
    if ttype then payload.type = ttype end

    local status, st_err = opt_enum(a_tbl, "status", VALID_TICKET_STATUSES, "new, open, pending, hold, solved, closed", true)
    if st_err then return nil, st_err end
    if status then payload.status = status end

    if a_tbl.assignee_id ~= nil and a_tbl.assignee_id ~= "" then
        local aid, aid_err = url_guard.validate_numeric_id(a_tbl.assignee_id, "assignee_id")
        if not aid then return nil, aid_err end
        payload.assignee_id = M._api.int64(aid :: string)
    end
    if a_tbl.organization_id ~= nil and a_tbl.organization_id ~= "" then
        local oid, oid_err = url_guard.validate_numeric_id(a_tbl.organization_id, "organization_id")
        if not oid then return nil, oid_err end
        payload.organization_id = M._api.int64(oid :: string)
    end
    if a_tbl.requester_id ~= nil and a_tbl.requester_id ~= "" then
        local rid, rid_err = url_guard.validate_numeric_id(a_tbl.requester_id, "requester_id")
        if not rid then return nil, rid_err end
        payload.requester_id = M._api.int64(rid :: string)
    elseif a_tbl.requester_email ~= nil and a_tbl.requester_email ~= "" then
        local remail, re_err = url_guard.validate_email(a_tbl.requester_email)
        if not remail then return nil, re_err end
        local rname, rn_err = opt_string(a_tbl, "requester_name", 128)
        if rn_err then return nil, rn_err end
        payload.requester = {
            email = remail,
            name = rname or remail,
        }
    end
    if a_tbl.tags ~= nil then
        local tags, t_err = validate_tags(a_tbl.tags)
        if t_err then return nil, t_err end
        payload.tags = (tags and #tags == 0) and M._api.empty_array() or tags
    end
    local ext_id, ext_err = opt_string(a_tbl, "external_id", 255)
    if ext_err then return nil, ext_err end
    if ext_id then payload.external_id = ext_id end

    local res, r_err = M._api.create_ticket(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = (res.data :: { [string]: any }).ticket
    return { success = true, ticket = normalize_ticket(conn, raw) }, nil
end

function M.add_internal_note(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local tid, id_err = url_guard.validate_numeric_id(a_tbl.ticket_id, "ticket_id")
    if not tid then return nil, id_err end
    if type(a_tbl.body) ~= "string" then
        return nil, invalid("body is required and must be a string (1-65536 characters)")
    end
    local body = trim(a_tbl.body)
    if body == "" or #body > 65536 then
        return nil, invalid("body is required (1-65536 characters)")
    end

    local grp_res, grp_err = check_existing_ticket_group(conn, tid :: string, deadline)
    if grp_err then return nil, grp_err end
    if grp_res then return grp_res, nil end

    -- Unconditionally private (public = false): add_internal_note can NEVER email customers.
    local payload: { [string]: any } = {
        comment = {
            body = body,
            public = false,
        },
    }
    local res, r_err = M._api.update_ticket(conn, tid :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = (res.data :: { [string]: any }).ticket
    return {
        success = true,
        ticket_id = tid,
        public = false,
        ticket = normalize_ticket(conn, raw),
    }, nil
end

function M.post_public_reply(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end
    if not conn.allow_public_replies then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Public customer replies are disabled on this connection (allow_public_replies is false); use add_internal_note instead",
        })
    end
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local confirmed, conf_err = opt_bool(a_tbl, "confirm")
    if conf_err then return nil, conf_err end
    if confirmed ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to send a public customer reply")
    end
    local tid, id_err = url_guard.validate_numeric_id(a_tbl.ticket_id, "ticket_id")
    if not tid then return nil, id_err end
    if type(a_tbl.body) ~= "string" then
        return nil, invalid("body is required and must be a string (1-65536 characters)")
    end
    local body = trim(a_tbl.body)
    if body == "" or #body > 65536 then
        return nil, invalid("body is required (1-65536 characters)")
    end
    local status, st_err = opt_enum(a_tbl, "status", VALID_TICKET_STATUSES, "new, open, pending, hold, solved, closed", true)
    if st_err then return nil, st_err end

    local grp_res, grp_err = check_existing_ticket_group(conn, tid :: string, deadline)
    if grp_err then return nil, grp_err end
    if grp_res then return grp_res, nil end

    local payload: { [string]: any } = {
        comment = {
            body = body,
            public = true,
        },
    }
    if status then payload.status = status end

    local res, r_err = M._api.update_ticket(conn, tid :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = (res.data :: { [string]: any }).ticket
    return {
        success = true,
        ticket_id = tid,
        public = true,
        ticket = normalize_ticket(conn, raw),
    }, nil
end

function M.update_ticket(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }
    local tid, id_err = url_guard.validate_numeric_id(a_tbl.ticket_id, "ticket_id")
    if not tid then return nil, id_err end

    local payload: { [string]: any } = {}
    local changed = false

    local status, st_err = opt_enum(a_tbl, "status", VALID_TICKET_STATUSES, "new, open, pending, hold, solved, closed", true)
    if st_err then return nil, st_err end
    if status then payload.status = status; changed = true end

    local priority, p_err = opt_enum(a_tbl, "priority", VALID_TICKET_PRIORITIES, "low, normal, high, urgent", true)
    if p_err then return nil, p_err end
    if priority then payload.priority = priority; changed = true end

    local ttype, tt_err = opt_enum(a_tbl, "type", VALID_TICKET_TYPES, "problem, incident, question, task", true)
    if tt_err then return nil, tt_err end
    if ttype then payload.type = ttype; changed = true end

    if a_tbl.subject ~= nil then
        local subj, s_err = opt_string(a_tbl, "subject", 255)
        if s_err then return nil, s_err end
        if not subj then return nil, invalid("subject must be 1-255 characters") end
        payload.subject = subj
        changed = true
    end
    if a_tbl.assignee_id ~= nil and a_tbl.assignee_id ~= "" then
        local aid, aid_err = url_guard.validate_numeric_id(a_tbl.assignee_id, "assignee_id")
        if not aid then return nil, aid_err end
        payload.assignee_id = M._api.int64(aid :: string)
        changed = true
    end
    if a_tbl.organization_id ~= nil and a_tbl.organization_id ~= "" then
        local oid, oid_err = url_guard.validate_numeric_id(a_tbl.organization_id, "organization_id")
        if not oid then return nil, oid_err end
        payload.organization_id = M._api.int64(oid :: string)
        changed = true
    end
    if a_tbl.group_id ~= nil and a_tbl.group_id ~= "" then
        local gid, g_err = url_guard.validate_numeric_id(a_tbl.group_id, "group_id")
        if not gid then return nil, g_err end
        local allow_err = check_allowed_group(conn, gid, "target group_id is not allowed")
        if allow_err then return nil, allow_err end
        payload.group_id = M._api.int64(gid :: string)
        changed = true
    end
    if a_tbl.tags ~= nil then
        local tags, t_err = validate_tags(a_tbl.tags)
        if t_err then return nil, t_err end
        payload.tags = (tags and #tags == 0) and M._api.empty_array() or tags
        changed = true
    end

    if not changed then
        return nil, invalid("update_ticket requires at least one updatable field (status, priority, type, subject, assignee_id, group_id, tags)")
    end

    local grp_res, grp_err = check_existing_ticket_group(conn, tid :: string, deadline)
    if grp_err then return nil, grp_err end
    if grp_res then return grp_res, nil end

    local res, r_err = M._api.update_ticket(conn, tid :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = (res.data :: { [string]: any }).ticket
    return {
        success = true,
        ticket_id = tid,
        ticket = normalize_ticket(conn, raw),
    }, nil
end

return M

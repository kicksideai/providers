-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Intercom REST API v2.11 service enforcing authenticated
-- actor, admin-only private_context config (NEVER public_meta), component
-- READ/WRITE ACLs, strict NOT_FOUND hiding, read_only refusal, strict
-- opt_string validation, and confirm=true guards on all mutations.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api

local MAX_PER_PAGE = 150
local MAX_BODY_CHARS = 65536

local VALID_CONVERSATION_STATES: { [string]: boolean } = {
    open = true,
    closed = true,
    snoozed = true,
}

local VALID_STATE_ACTIONS: { [string]: boolean } = {
    open = true,
    close = true,
    snooze = true,
    assign = true,
}

local VALID_CONTACT_ROLES: { [string]: boolean } = {
    user = true,
    lead = true,
}

local VALID_DISPLAY_AS: { [string]: boolean } = {
    plaintext = true,
    html = true,
}

local VALID_TAG_ACTIONS: { [string]: boolean } = {
    tag = true,
    untag = true,
}

local VALID_SEARCH_SORT_FIELDS: { [string]: boolean } = {
    updated_at = true,
    created_at = true,
    waiting_since = true,
}

local VALID_SEARCH_SORT_ORDERS: { [string]: boolean } = {
    ascending = true,
    descending = true,
}

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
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

-- An unreadable success answer to a write leaves the write possibly applied.
local function unconfirmed_write(status_code: any, msg: string): { [string]: any }
    local res = invalid_response(status_code, msg)
    res.retryable = false
    return res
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

local function opt_int(raw: any, label: string, min_val: number, max_val: number): (number?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "number" or raw ~= raw or raw ~= math.floor(raw) then
        return nil, invalid(label .. " must be an integer")
    end
    if raw < min_val or raw > max_val then
        return nil, invalid(label .. " must be between " .. tostring(min_val) .. " and " .. tostring(max_val))
    end
    return math.floor(raw), nil
end

local function str_or_nil(v: any): string?
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

local function id_str(v: any): string
    if type(v) == "string" then return v end
    if type(v) == "number" and v == math.floor(v) then return tostring(math.floor(v)) end
    return ""
end

local function extract_starting_after(pages: any): string?
    if type(pages) ~= "table" then return nil end
    local nxt = (pages :: { [string]: any }).next
    if type(nxt) == "table" then
        return str_or_nil((nxt :: { [string]: any }).starting_after)
    end
    return nil
end

local function extract_next_page(pages: any): number?
    if type(pages) ~= "table" then return nil end
    local pt = pages :: { [string]: any }
    local page = tonumber(pt.page)
    local total = tonumber(pt.total_pages)
    if page and total and page < total then
        return math.floor(page + 1)
    end
    if type(pt.next) == "string" and pt.next ~= "" and page then
        return math.floor(page + 1)
    end
    return nil
end

-- CRITICAL TRUST BOUNDARY:
-- Reads region, access_mode, default_admin_id, timeout_seconds, access_token,
-- and client_secret EXCLUSIVELY from admin-protected private_context returned
-- by component.get_runtime_context. NEVER reads user-writable public_meta.
function M.load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Intercom requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("Intercom connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Intercom connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Intercom connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local access_token = type(cfg.access_token) == "string" and cfg.access_token or ""
    if access_token == "" then
        return nil, invalid("Intercom connection is missing access_token")
    end

    local region, reg_err = url_guard.validate_region(cfg.region)
    if not region then return nil, reg_err end

    local access_mode, mode_err = url_guard.validate_access_mode(cfg.access_mode)
    if not access_mode then return nil, mode_err end

    if write and access_mode ~= "read_write" then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Intercom connection is configured in read_only mode",
        })
    end

    local timeout_seconds, timeout_err = url_guard.validate_timeout_seconds(cfg.timeout_seconds)
    if not timeout_seconds then return nil, timeout_err end

    local default_admin_id: string? = nil
    if cfg.default_admin_id ~= nil and cfg.default_admin_id ~= "" then
        local aid, a_err = url_guard.validate_id(cfg.default_admin_id, "default_admin_id")
        if not aid then return nil, a_err end
        default_admin_id = aid
    end

    local client_secret = type(cfg.client_secret) == "string" and cfg.client_secret or ""

    return {
        component_id = connection_id,
        connection_id = connection_id,
        access_token = access_token,
        client_secret = client_secret,
        region = region,
        access_mode = access_mode,
        default_admin_id = default_admin_id,
        timeout_seconds = timeout_seconds,
    }, nil
end

local function resolve_admin_id(conn: any, raw_admin_id: any): (string?, error?)
    if raw_admin_id ~= nil then
        return url_guard.validate_id(raw_admin_id, "admin_id")
    end
    if type(conn.default_admin_id) == "string" and conn.default_admin_id ~= "" then
        return conn.default_admin_id, nil
    end
    return nil, invalid("admin_id is required (pass admin_id or configure default_admin_id on the connection)")
end

local function require_confirm(args: { [string]: any }, action_label: string): error?
    if args.confirm ~= true then
        return invalid(action_label .. " requires confirm=true")
    end
    return nil
end

local function normalize_workspace(data: any, conn: any): { [string]: any }
    local d = type(data) == "table" and (data :: { [string]: any }) or {}
    local app = type(d.app) == "table" and (d.app :: { [string]: any }) or {}
    return {
        id = id_str(d.id),
        type = str_or_nil(d.type),
        name = str_or_nil(d.name),
        email = str_or_nil(d.email),
        app_id_code = str_or_nil(app.id_code),
        app_name = str_or_nil(app.name),
        app_region = str_or_nil(app.region) or conn.region,
        region = conn.region,
        access_mode = conn.access_mode,
        default_admin_id = conn.default_admin_id,
        webhook_configured = conn.client_secret ~= "",
    }
end

local function normalize_tag_names(tags_obj: any): { string }
    local out: { string } = {}
    local list = type(tags_obj) == "table" and (tags_obj :: { [string]: any }).tags or nil
    if type(list) == "table" then
        for _, t in ipairs(list :: { any }) do
            if type(t) == "table" then
                local name = str_or_nil((t :: { [string]: any }).name)
                if name then out[#out + 1] = name end
            end
        end
    end
    return out
end

local function normalize_conversation(row: any, include_parts: boolean?): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local src = type(rt.source) == "table" and (rt.source :: { [string]: any }) or {}
    local author = type(src.author) == "table" and (src.author :: { [string]: any }) or {}
    local contacts_obj = type(rt.contacts) == "table" and (rt.contacts :: { [string]: any }) or {}
    local contact_ids: { string } = {}
    if type(contacts_obj.contacts) == "table" then
        for _, c in ipairs(contacts_obj.contacts :: { any }) do
            if type(c) == "table" then
                local cid = id_str((c :: { [string]: any }).id)
                if cid ~= "" then contact_ids[#contact_ids + 1] = cid end
            end
        end
    end

    local out: { [string]: any } = {
        id = id_str(rt.id),
        title = str_or_nil(rt.title) or str_or_nil(src.subject),
        state = str_or_nil(rt.state),
        open = rt.open == true,
        read = rt.read == true,
        priority = str_or_nil(rt.priority),
        admin_assignee_id = id_str(rt.admin_assignee_id) ~= "" and id_str(rt.admin_assignee_id) or nil,
        team_assignee_id = id_str(rt.team_assignee_id) ~= "" and id_str(rt.team_assignee_id) or nil,
        created_at = tonumber(rt.created_at),
        updated_at = tonumber(rt.updated_at),
        waiting_since = tonumber(rt.waiting_since),
        snoozed_until = tonumber(rt.snoozed_until),
        source_type = str_or_nil(src.type),
        source_subject = str_or_nil(src.subject),
        source_body = str_or_nil(src.body),
        author_id = id_str(author.id) ~= "" and id_str(author.id) or nil,
        author_type = str_or_nil(author.type),
        author_name = str_or_nil(author.name),
        author_email = str_or_nil(author.email),
        contact_ids = contact_ids,
        tags = normalize_tag_names(rt.tags),
    }

    if include_parts == true then
        local parts_out: { any } = {}
        local parts_wrap = type(rt.conversation_parts) == "table" and (rt.conversation_parts :: { [string]: any }) or {}
        if type(parts_wrap.conversation_parts) == "table" then
            for _, p in ipairs(parts_wrap.conversation_parts :: { any }) do
                if type(p) == "table" then
                    local pt = p :: { [string]: any }
                    local p_author = type(pt.author) == "table" and (pt.author :: { [string]: any }) or {}
                    parts_out[#parts_out + 1] = {
                        id = id_str(pt.id),
                        part_type = str_or_nil(pt.part_type),
                        body = str_or_nil(pt.body),
                        created_at = tonumber(pt.created_at),
                        updated_at = tonumber(pt.updated_at),
                        author_id = id_str(p_author.id) ~= "" and id_str(p_author.id) or nil,
                        author_type = str_or_nil(p_author.type),
                        author_name = str_or_nil(p_author.name),
                    }
                end
            end
        end
        out.conversation_parts = parts_out
    end
    return out
end

local function normalize_contact(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = id_str(rt.id),
        external_id = str_or_nil(rt.external_id),
        role = str_or_nil(rt.role),
        email = str_or_nil(rt.email),
        phone = str_or_nil(rt.phone),
        name = str_or_nil(rt.name),
        workspace_id = str_or_nil(rt.workspace_id),
        created_at = tonumber(rt.created_at),
        updated_at = tonumber(rt.updated_at),
        last_seen_at = tonumber(rt.last_seen_at),
        unsubscribed_from_emails = rt.unsubscribed_from_emails == true,
        custom_attributes = type(rt.custom_attributes) == "table" and rt.custom_attributes or nil,
    }
end

local function normalize_company(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local plan = type(rt.plan) == "table" and (rt.plan :: { [string]: any }) or {}
    return {
        id = id_str(rt.id),
        company_id = str_or_nil(rt.company_id),
        name = str_or_nil(rt.name),
        website = str_or_nil(rt.website),
        industry = str_or_nil(rt.industry),
        size = tonumber(rt.size),
        monthly_spend = tonumber(rt.monthly_spend),
        user_count = tonumber(rt.user_count),
        plan_name = str_or_nil(plan.name),
        created_at = tonumber(rt.created_at),
        updated_at = tonumber(rt.updated_at),
    }
end

local function normalize_article(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = id_str(rt.id),
        workspace_id = str_or_nil(rt.workspace_id),
        title = str_or_nil(rt.title),
        description = str_or_nil(rt.description),
        body = str_or_nil(rt.body),
        author_id = id_str(rt.author_id) ~= "" and id_str(rt.author_id) or nil,
        state = str_or_nil(rt.state),
        url = str_or_nil(rt.url),
        parent_id = id_str(rt.parent_id) ~= "" and id_str(rt.parent_id) or nil,
        parent_type = str_or_nil(rt.parent_type),
        default_locale = str_or_nil(rt.default_locale),
        created_at = tonumber(rt.created_at),
        updated_at = tonumber(rt.updated_at),
    }
end

local function normalize_admin(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local team_ids: { string } = {}
    if type(rt.team_ids) == "table" then
        for _, tid in ipairs(rt.team_ids :: { any }) do
            local s = id_str(tid)
            if s ~= "" then team_ids[#team_ids + 1] = s end
        end
    end
    return {
        id = id_str(rt.id),
        name = str_or_nil(rt.name),
        email = str_or_nil(rt.email),
        job_title = str_or_nil(rt.job_title),
        away_mode_enabled = rt.away_mode_enabled == true,
        away_mode_reassign = rt.away_mode_reassign == true,
        has_inbox_seat = rt.has_inbox_seat == true,
        team_ids = team_ids,
    }
end

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_me(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local ws = normalize_workspace(res.data, conn)
    if ws.id == "" and not ws.app_id_code then
        return invalid_response(res.status_code, "Intercom GET /me returned unexpected response shape"), nil
    end
    return {
        success = true,
        workspace = ws,
        region = conn.region,
        access_mode = conn.access_mode,
        default_admin_id = conn.default_admin_id,
        webhook_configured = conn.client_secret ~= "",
    }, nil
end

function M.get_workspace(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_me(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local ws = normalize_workspace(res.data, conn)
    if ws.id == "" and not ws.app_id_code then
        return invalid_response(res.status_code, "Intercom GET /me returned unexpected response shape"), nil
    end
    return { success = true, workspace = ws }, nil
end

-- Paginated discovery of Teams, Admins, Tags, and Help Center Collections.
-- Every resource sets selectable=true. Zero silent error swallowing: any
-- upstream failure or transport error terminates immediately and is returned.
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cursor, c_err = url_guard.opt_string(a.cursor, "cursor", 128)
    if c_err then return nil, c_err end

    local resources: { any } = {}
    local collections_page = 1

    if cursor then
        local page_str = (cursor :: string):match("^collections:(%d+)$")
        local parsed_page = page_str and tonumber(page_str) or nil
        if not parsed_page or parsed_page < 2 then
            return nil, invalid("Invalid discover_resources cursor")
        end
        collections_page = math.floor(parsed_page)
    else
        -- 1. Teams
        local teams_res, teams_err = M._api.list_teams(conn, deadline)
        if not teams_res then return nil, teams_err end
        if not teams_res.success then return teams_res, nil end
        if type(teams_res.data) ~= "table" or not is_json_array((teams_res.data :: { [string]: any }).teams) then
            return invalid_response(teams_res.status_code, "Intercom list_teams returned unexpected response shape"), nil
        end
        for _, row in ipairs((teams_res.data :: { [string]: any }).teams :: { any }) do
            if type(row) == "table" then
                local rt = row :: { [string]: any }
                local tid = id_str(rt.id)
                if tid ~= "" then
                    resources[#resources + 1] = {
                        type = "intercom_team",
                        id = tid,
                        name = str_or_nil(rt.name) or ("Team " .. tid),
                        icon = "tabler:users-group",
                        selectable = true,
                    }
                end
            end
        end

        -- 2. Admins
        local admins_res, admins_err = M._api.list_admins(conn, deadline)
        if not admins_res then return nil, admins_err end
        if not admins_res.success then return admins_res, nil end
        if type(admins_res.data) ~= "table" or not is_json_array((admins_res.data :: { [string]: any }).admins) then
            return invalid_response(admins_res.status_code, "Intercom list_admins returned unexpected response shape"), nil
        end
        for _, row in ipairs((admins_res.data :: { [string]: any }).admins :: { any }) do
            if type(row) == "table" then
                local adm = normalize_admin(row)
                if adm.id ~= "" then
                    resources[#resources + 1] = {
                        type = "intercom_admin",
                        id = adm.id,
                        name = adm.name or adm.email or ("Admin " .. adm.id),
                        email = adm.email,
                        icon = "tabler:user-shield",
                        selectable = true,
                    }
                end
            end
        end

        -- 3. Tags
        local tags_res, tags_err = M._api.list_tags(conn, deadline)
        if not tags_res then return nil, tags_err end
        if not tags_res.success then return tags_res, nil end
        if type(tags_res.data) ~= "table" or not is_json_array((tags_res.data :: { [string]: any }).data) then
            return invalid_response(tags_res.status_code, "Intercom list_tags returned unexpected response shape"), nil
        end
        for _, row in ipairs((tags_res.data :: { [string]: any }).data :: { any }) do
            if type(row) == "table" then
                local rt = row :: { [string]: any }
                local tid = id_str(rt.id)
                if tid ~= "" then
                    resources[#resources + 1] = {
                        type = "intercom_tag",
                        id = tid,
                        name = str_or_nil(rt.name) or ("Tag " .. tid),
                        icon = "tabler:tag",
                        selectable = true,
                    }
                end
            end
        end
    end

    -- 4. Help Center Collections (paginated)
    local col_res, col_err = M._api.list_collections(conn, { page = collections_page, per_page = 50 }, deadline)
    if not col_res then return nil, col_err end
    if not col_res.success then return col_res, nil end
    if type(col_res.data) ~= "table" or not is_json_array((col_res.data :: { [string]: any }).data) then
        return invalid_response(col_res.status_code, "Intercom list_collections returned unexpected response shape"), nil
    end
    for _, row in ipairs((col_res.data :: { [string]: any }).data :: { any }) do
        if type(row) == "table" then
            local rt = row :: { [string]: any }
            local cid = id_str(rt.id)
            if cid ~= "" then
                resources[#resources + 1] = {
                    type = "intercom_collection",
                    id = cid,
                    name = str_or_nil(rt.name) or ("Collection " .. cid),
                    description = str_or_nil(rt.description),
                    icon = "tabler:book",
                    selectable = true,
                }
            end
        end
    end

    local next_page = extract_next_page((col_res.data :: { [string]: any }).pages)
    local next_cursor: string? = next_page and ("collections:" .. tostring(next_page)) or nil

    return {
        success = true,
        resources = resources,
        next_cursor = next_cursor,
    }, nil
end

function M.list_conversations(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local per_page, p_err = opt_int(a.per_page, "per_page", 1, MAX_PER_PAGE)
    if p_err then return nil, p_err end
    local starting_after, sa_err = url_guard.opt_string(a.starting_after, "starting_after", 512)
    if sa_err then return nil, sa_err end

    local res, r_err = M._api.list_conversations(conn, {
        per_page = per_page or 20,
        starting_after = starting_after,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).conversations) then
        return invalid_response(res.status_code, "Intercom list_conversations returned unexpected response shape"), nil
    end
    local out: { any } = {}
    for _, row in ipairs((res.data :: { [string]: any }).conversations :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_conversation(row, false)
        end
    end
    return {
        success = true,
        conversations = out,
        starting_after = extract_starting_after((res.data :: { [string]: any }).pages),
        total_count = tonumber((res.data :: { [string]: any }).total_count),
    }, nil
end

function M.get_conversation(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cid, c_err = url_guard.validate_id(a.conversation_id, "conversation_id")
    if not cid then return nil, c_err end
    local display_as, d_err = url_guard.opt_string(a.display_as, "display_as", 32)
    if d_err then return nil, d_err end
    if display_as then
        local lower = (display_as :: string):lower()
        if not VALID_DISPLAY_AS[lower] then
            return nil, invalid("display_as must be plaintext or html")
        end
        display_as = lower
    end

    local res, r_err = M._api.get_conversation(conn, cid :: string, { display_as = display_as }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local conv = normalize_conversation(res.data, true)
    if conv.id == "" then
        return invalid_response(res.status_code, "Intercom get_conversation returned unexpected response shape"), nil
    end
    return { success = true, conversation = conv }, nil
end

function M.search_conversations(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local state, st_err = url_guard.opt_string(a.state, "state", 32)
    if st_err then return nil, st_err end
    if state then
        local lower = (state :: string):lower()
        if not VALID_CONVERSATION_STATES[lower] then
            return nil, invalid("state must be open, closed, or snoozed")
        end
        state = lower
    end

    local team_assignee_id, ta_err = url_guard.opt_id(a.team_assignee_id, "team_assignee_id")
    if ta_err then return nil, ta_err end
    local admin_assignee_id, aa_err = url_guard.opt_id(a.admin_assignee_id, "admin_assignee_id")
    if aa_err then return nil, aa_err end
    local contact_id, cid_err = url_guard.opt_id(a.contact_id, "contact_id")
    if cid_err then return nil, cid_err end
    local tag_id, tid_err = url_guard.opt_id(a.tag_id, "tag_id")
    if tid_err then return nil, tid_err end
    local priority, pr_err = url_guard.opt_string(a.priority, "priority", 32)
    if pr_err then return nil, pr_err end
    if priority and priority ~= "priority" and priority ~= "not_priority" then
        return nil, invalid("priority must be priority or not_priority")
    end

    local updated_after, ua_err = opt_int(a.updated_after, "updated_after", 0, 4102444800)
    if ua_err then return nil, ua_err end
    local updated_before, ub_err = opt_int(a.updated_before, "updated_before", 0, 4102444800)
    if ub_err then return nil, ub_err end
    local per_page, pp_err = opt_int(a.per_page, "per_page", 1, MAX_PER_PAGE)
    if pp_err then return nil, pp_err end
    local starting_after, sa_err = url_guard.opt_string(a.starting_after, "starting_after", 512)
    if sa_err then return nil, sa_err end

    local sort_field, sf_err = url_guard.opt_string(a.sort_field, "sort_field", 32)
    if sf_err then return nil, sf_err end
    if sort_field and not VALID_SEARCH_SORT_FIELDS[sort_field :: string] then
        return nil, invalid("sort_field must be updated_at, created_at, or waiting_since")
    end
    local sort_order, so_err = url_guard.opt_string(a.sort_order, "sort_order", 16)
    if so_err then return nil, so_err end
    if sort_order and not VALID_SEARCH_SORT_ORDERS[sort_order :: string] then
        return nil, invalid("sort_order must be ascending or descending")
    end

    local filters: { { [string]: any } } = {}
    if state then
        filters[#filters + 1] = { field = "state", operator = "=", value = state }
    end
    if team_assignee_id then
        filters[#filters + 1] = { field = "team_assignee_id", operator = "=", value = team_assignee_id }
    end
    if admin_assignee_id then
        filters[#filters + 1] = { field = "admin_assignee_id", operator = "=", value = admin_assignee_id }
    end
    if contact_id then
        filters[#filters + 1] = { field = "contact_ids", operator = "=", value = contact_id }
    end
    if tag_id then
        filters[#filters + 1] = { field = "tag_ids", operator = "=", value = tag_id }
    end
    if priority then
        filters[#filters + 1] = { field = "priority", operator = "=", value = priority }
    end
    if updated_after ~= nil then
        -- Intercom SingleFilterSearchRequest does not support ">="; always use ">".
        local floor_val = updated_after > 0 and (updated_after - 1) or 0
        filters[#filters + 1] = { field = "updated_at", operator = ">", value = floor_val }
    end
    if updated_before ~= nil then
        filters[#filters + 1] = { field = "updated_at", operator = "<", value = updated_before }
    end
    if #filters == 0 then
        filters[#filters + 1] = { field = "updated_at", operator = ">", value = 0 }
    end

    local query_obj: { [string]: any }
    if #filters == 1 then
        query_obj = filters[1]
    else
        query_obj = { operator = "AND", value = filters }
    end

    local pagination: { [string]: any } = { per_page = per_page or 20 }
    if starting_after then
        pagination.starting_after = starting_after
    end

    local payload: { [string]: any } = {
        query = query_obj,
        pagination = pagination,
    }
    if sort_field or sort_order then
        payload.sort = {
            field = sort_field or "updated_at",
            order = sort_order or "descending",
        }
    end

    local res, r_err = M._api.search_conversations(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).conversations) then
        return invalid_response(res.status_code, "Intercom search_conversations returned unexpected response shape"), nil
    end
    local out: { any } = {}
    for _, row in ipairs((res.data :: { [string]: any }).conversations :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_conversation(row, false)
        end
    end
    return {
        success = true,
        conversations = out,
        starting_after = extract_starting_after((res.data :: { [string]: any }).pages),
        total_count = tonumber((res.data :: { [string]: any }).total_count),
    }, nil
end

function M.list_contacts(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local per_page, p_err = opt_int(a.per_page, "per_page", 1, MAX_PER_PAGE)
    if p_err then return nil, p_err end
    local starting_after, sa_err = url_guard.opt_string(a.starting_after, "starting_after", 512)
    if sa_err then return nil, sa_err end

    local res, r_err = M._api.list_contacts(conn, {
        per_page = per_page or 20,
        starting_after = starting_after,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).data) then
        return invalid_response(res.status_code, "Intercom list_contacts returned unexpected response shape"), nil
    end
    local out: { any } = {}
    for _, row in ipairs((res.data :: { [string]: any }).data :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_contact(row)
        end
    end
    return {
        success = true,
        contacts = out,
        starting_after = extract_starting_after((res.data :: { [string]: any }).pages),
        total_count = tonumber((res.data :: { [string]: any }).total_count),
    }, nil
end

function M.get_contact(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local cid, c_err = url_guard.validate_id(a.contact_id, "contact_id")
    if not cid then return nil, c_err end

    local res, r_err = M._api.get_contact(conn, cid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local contact = normalize_contact(res.data)
    if contact.id == "" then
        return invalid_response(res.status_code, "Intercom get_contact returned unexpected response shape"), nil
    end
    return { success = true, contact = contact }, nil
end

function M.search_contacts(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local role, r_err = url_guard.opt_string(a.role, "role", 16)
    if r_err then return nil, r_err end
    if role then
        local lower = (role :: string):lower()
        if not VALID_CONTACT_ROLES[lower] then
            return nil, invalid("role must be user or lead")
        end
        role = lower
    end

    local updated_after, ua_err = opt_int(a.updated_after, "updated_after", 0, 4102444800)
    if ua_err then return nil, ua_err end
    local per_page, pp_err = opt_int(a.per_page, "per_page", 1, MAX_PER_PAGE)
    if pp_err then return nil, pp_err end
    local starting_after, sa_err = url_guard.opt_string(a.starting_after, "starting_after", 512)
    if sa_err then return nil, sa_err end
    local sort_order, so_err = url_guard.opt_string(a.sort_order, "sort_order", 16)
    if so_err then return nil, so_err end
    if sort_order and not VALID_SEARCH_SORT_ORDERS[sort_order :: string] then
        return nil, invalid("sort_order must be ascending or descending")
    end

    local filters: { { [string]: any } } = {}
    if role then
        filters[#filters + 1] = { field = "role", operator = "=", value = role }
    end
    if updated_after ~= nil then
        -- Intercom matches timestamps by calendar day in the workspace timezone and
        -- ">" starts at the next day, so step back one day of at most 25 hours.
        local floor_val = math.max(0, updated_after - 90000)
        filters[#filters + 1] = { field = "updated_at", operator = ">", value = floor_val }
    end
    if #filters == 0 then
        filters[#filters + 1] = { field = "updated_at", operator = ">", value = 0 }
    end

    local query_obj: { [string]: any } = #filters == 1 and filters[1] or { operator = "AND", value = filters }
    local pagination: { [string]: any } = { per_page = per_page or 50 }
    if starting_after then pagination.starting_after = starting_after end

    local payload: { [string]: any } = {
        query = query_obj,
        pagination = pagination,
        sort = { field = "updated_at", order = sort_order or "ascending" },
    }
    local res, s_err = M._api.search_contacts(conn, payload, deadline)
    if not res then return nil, s_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).data) then
        return invalid_response(res.status_code, "Intercom search_contacts returned unexpected response shape"), nil
    end
    local out: { any } = {}
    for _, row in ipairs((res.data :: { [string]: any }).data :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_contact(row)
        end
    end
    return {
        success = true,
        contacts = out,
        starting_after = extract_starting_after((res.data :: { [string]: any }).pages),
        total_count = tonumber((res.data :: { [string]: any }).total_count),
    }, nil
end

function M.list_companies(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local page, pg_err = opt_int(a.page, "page", 1, 100000)
    if pg_err then return nil, pg_err end
    local per_page, pp_err = opt_int(a.per_page, "per_page", 1, 60)
    if pp_err then return nil, pp_err end
    local name, n_err = url_guard.opt_string(a.name, "name", 256)
    if n_err then return nil, n_err end
    local company_id, c_err = url_guard.opt_string(a.company_id, "company_id", 256)
    if c_err then return nil, c_err end

    local res, r_err = M._api.list_companies(conn, {
        page = page,
        per_page = per_page or 20,
        name = name,
        company_id = company_id,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "Intercom list_companies returned unexpected response shape"), nil
    end
    local dt = res.data :: { [string]: any }
    local out: { any } = {}
    if is_json_array(dt.data) then
        for _, row in ipairs(dt.data :: { any }) do
            if type(row) == "table" then
                out[#out + 1] = normalize_company(row)
            end
        end
    elseif dt.type == "company" and id_str(dt.id) ~= "" then
        -- Single-company response when querying by name or company_id.
        out[#out + 1] = normalize_company(dt)
    else
        return invalid_response(res.status_code, "Intercom list_companies returned unexpected response shape"), nil
    end
    return {
        success = true,
        companies = out,
        next_page = extract_next_page(dt.pages),
        total_count = tonumber(dt.total_count),
    }, nil
end

function M.list_articles(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local page, pg_err = opt_int(a.page, "page", 1, 100000)
    if pg_err then return nil, pg_err end
    local per_page, pp_err = opt_int(a.per_page, "per_page", 1, MAX_PER_PAGE)
    if pp_err then return nil, pp_err end

    local res, r_err = M._api.list_articles(conn, {
        page = page or 1,
        per_page = per_page or 25,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).data) then
        return invalid_response(res.status_code, "Intercom list_articles returned unexpected response shape"), nil
    end
    local dt = res.data :: { [string]: any }
    local out: { any } = {}
    for _, row in ipairs(dt.data :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_article(row)
        end
    end
    return {
        success = true,
        articles = out,
        next_page = extract_next_page(dt.pages),
        total_count = tonumber(dt.total_count),
    }, nil
end

function M.list_admins(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.list_admins(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" or not is_json_array((res.data :: { [string]: any }).admins) then
        return invalid_response(res.status_code, "Intercom list_admins returned unexpected response shape"), nil
    end
    local out: { any } = {}
    for _, row in ipairs((res.data :: { [string]: any }).admins :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_admin(row)
        end
    end
    return { success = true, admins = out }, nil
end

local function extract_latest_part_id(data: any): string?
    if type(data) ~= "table" then return nil end
    local dt = data :: { [string]: any }
    local parts_wrap = type(dt.conversation_parts) == "table" and (dt.conversation_parts :: { [string]: any }) or nil
    if parts_wrap and type(parts_wrap.conversation_parts) == "table" then
        local list = parts_wrap.conversation_parts :: { any }
        if #list > 0 and type(list[#list]) == "table" then
            local pid = id_str((list[#list] :: { [string]: any }).id)
            if pid ~= "" then return pid end
        end
    end
    local direct = id_str(dt.part_id)
    if direct ~= "" then return direct end
    return nil
end

local function post_conversation_reply(
    connection_id: any,
    args: any,
    message_type: string,
    action_label: string,
    require_confirm_flag: boolean,
    deadline: string?
): (any?, error?)
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    if require_confirm_flag then
        local c_err = require_confirm(a, action_label)
        if c_err then return nil, c_err end
    end

    local cid, cid_err = url_guard.validate_id(a.conversation_id, "conversation_id")
    if not cid then return nil, cid_err end
    local body, b_err = url_guard.req_string(a.body, "body", MAX_BODY_CHARS)
    if not body then return nil, b_err end
    local admin_id, aid_err = resolve_admin_id(conn, a.admin_id)
    if not admin_id then return nil, aid_err end

    local res, r_err = M._api.reply_conversation(conn, cid :: string, {
        message_type = message_type,
        type = "admin",
        admin_id = admin_id,
        body = body,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local conv = normalize_conversation(res.data, false)
    if conv.id == "" then
        return unconfirmed_write(res.status_code, "Intercom reply_conversation returned unexpected response shape"), nil
    end
    return {
        success = true,
        conversation = conv,
        part_id = extract_latest_part_id(res.data),
        message_type = message_type,
        region = conn.region,
    }, nil
end

function M.add_internal_note(connection_id: any, args: any, deadline: string?): (any?, error?)
    return post_conversation_reply(connection_id, args, "note", "add_internal_note", true, deadline)
end

function M.reply_conversation(connection_id: any, args: any, deadline: string?): (any?, error?)
    return post_conversation_reply(connection_id, args, "comment", "reply_conversation", true, deadline)
end

-- Internal helper used by the writable conversation-note sink (which enforces
-- its own origin, idempotency, and opt-in public reply policy).
function M.write_conversation_note_for_sink(
    connection_id: any,
    conversation_id: string,
    body: string,
    message_type: string,
    admin_id_override: string?,
    deadline: string?
): (any?, error?)
    return post_conversation_reply(connection_id, {
        conversation_id = conversation_id,
        body = body,
        admin_id = admin_id_override,
    }, message_type, "sink_write", false, deadline)
end

function M.update_conversation_state(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "update_conversation_state")
    if c_err then return nil, c_err end

    local cid, cid_err = url_guard.validate_id(a.conversation_id, "conversation_id")
    if not cid then return nil, cid_err end
    local action, act_err = url_guard.req_string(a.action, "action", 32)
    if not action then return nil, act_err end
    local act = (action :: string):lower()
    if not VALID_STATE_ACTIONS[act] then
        return nil, invalid("action must be one of: open, close, snooze, assign")
    end

    local admin_id, aid_err = resolve_admin_id(conn, a.admin_id)
    if not admin_id then return nil, aid_err end

    local body, b_err = url_guard.opt_string(a.body, "body", MAX_BODY_CHARS)
    if b_err then return nil, b_err end

    local payload: { [string]: any } = {
        type = "admin",
        admin_id = admin_id,
    }
    if act == "open" then
        payload.message_type = "open"
    elseif act == "close" then
        payload.message_type = "close"
        if body then payload.body = body end
    elseif act == "snooze" then
        local snoozed_until, s_err = opt_int(a.snoozed_until, "snoozed_until", 1, 4102444800)
        if s_err then return nil, s_err end
        if not snoozed_until then
            return nil, invalid("snoozed_until (Unix timestamp in seconds) is required when action is snooze")
        end
        payload.message_type = "snoozed"
        payload.snoozed_until = snoozed_until
    elseif act == "assign" then
        local assignee_id, as_err = url_guard.validate_id(a.assignee_id, "assignee_id")
        if not assignee_id then return nil, as_err end
        local teams_res, teams_err = M._api.list_teams(conn, deadline)
        if not teams_res then return nil, teams_err end
        if not teams_res.success then return teams_res, nil end
        local teams = type(teams_res.data) == "table" and (teams_res.data :: { [string]: any }).teams
        if not is_json_array(teams) then
            return invalid_response(teams_res.status_code, "Intercom list_teams returned unexpected response shape"), nil
        end
        for _, team in ipairs(teams :: { any }) do
            if type(team) == "table" and tostring((team :: { [string]: any }).id) == assignee_id then
                payload.type = "team"
            end
        end
        payload.message_type = "assignment"
        payload.assignee_id = assignee_id
        if body then payload.body = body end
    end

    local res, r_err = M._api.update_conversation_parts(conn, cid :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local conv = normalize_conversation(res.data, false)
    if conv.id == "" then
        return unconfirmed_write(res.status_code, "Intercom update_conversation_state returned unexpected response shape"), nil
    end
    return {
        success = true,
        action = act,
        conversation = conv,
    }, nil
end

function M.tag_conversation(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "tag_conversation")
    if c_err then return nil, c_err end

    local cid, cid_err = url_guard.validate_id(a.conversation_id, "conversation_id")
    if not cid then return nil, cid_err end
    local tag_id, tid_err = url_guard.validate_id(a.tag_id, "tag_id")
    if not tag_id then return nil, tid_err end
    local admin_id, aid_err = resolve_admin_id(conn, a.admin_id)
    if not admin_id then return nil, aid_err end

    local action_raw, act_err = url_guard.opt_string(a.action, "action", 16)
    if act_err then return nil, act_err end
    local action = action_raw and (action_raw :: string):lower() or "tag"
    if not VALID_TAG_ACTIONS[action] then
        return nil, invalid("action must be tag or untag")
    end

    if action == "untag" then
        local res, r_err = M._api.detach_conversation_tag(conn, cid :: string, tag_id :: string, admin_id :: string, deadline)
        if not res then return nil, r_err end
        if not res.success then return res, nil end
        return {
            success = true,
            action = "untag",
            conversation_id = cid,
            tag_id = tag_id,
        }, nil
    end

    local res, r_err = M._api.attach_conversation_tag(conn, cid :: string, {
        id = tag_id,
        admin_id = admin_id,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local dt = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    local resolved_id = id_str(dt.id)
    if resolved_id == "" then
        return unconfirmed_write(res.status_code, "Intercom tag_conversation returned unexpected response shape"), nil
    end
    return {
        success = true,
        action = "tag",
        conversation_id = cid,
        tag = {
            id = resolved_id,
            name = str_or_nil(dt.name),
        },
    }, nil
end

function M.create_or_update_contact(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "create_or_update_contact")
    if c_err then return nil, c_err end

    local contact_id, cid_err = url_guard.opt_id(a.contact_id, "contact_id")
    if cid_err then return nil, cid_err end

    local role, r_err = url_guard.opt_string(a.role, "role", 16)
    if r_err then return nil, r_err end
    if role then
        local lower = (role :: string):lower()
        if not VALID_CONTACT_ROLES[lower] then
            return nil, invalid("role must be user or lead")
        end
        role = lower
    end

    local email, em_err = url_guard.opt_string(a.email, "email", 320)
    if em_err then return nil, em_err end
    local external_id, ex_err = url_guard.opt_string(a.external_id, "external_id", 256)
    if ex_err then return nil, ex_err end
    local name, n_err = url_guard.opt_string(a.name, "name", 256)
    if n_err then return nil, n_err end
    local phone, ph_err = url_guard.opt_string(a.phone, "phone", 64)
    if ph_err then return nil, ph_err end

    local custom_attributes: { [string]: any }? = nil
    if a.custom_attributes ~= nil then
        if type(a.custom_attributes) ~= "table" then
            return nil, invalid("custom_attributes must be an object")
        end
        custom_attributes = a.custom_attributes :: { [string]: any }
    end

    local payload: { [string]: any } = {}
    if role then payload.role = role end
    if email then payload.email = email end
    if external_id then payload.external_id = external_id end
    if name then payload.name = name end
    if phone then payload.phone = phone end
    if custom_attributes then payload.custom_attributes = custom_attributes end

    if contact_id then
        if next(payload) == nil then
            return nil, invalid("At least one field (role, email, external_id, name, phone, custom_attributes) is required to update a contact")
        end
        local res, u_err = M._api.update_contact(conn, contact_id :: string, payload, deadline)
        if not res then return nil, u_err end
        if not res.success then return res, nil end
        local contact = normalize_contact(res.data)
        if contact.id == "" then
            return unconfirmed_write(res.status_code, "Intercom update_contact returned unexpected response shape"), nil
        end
        return { success = true, operation = "updated", contact = contact }, nil
    end

    if not email and not external_id and (role ~= "lead") then
        return nil, invalid("Creating a contact requires email, external_id, or role=lead")
    end
    if not payload.role then
        payload.role = "user"
    end
    local res, cr_err = M._api.create_contact(conn, payload, deadline)
    if not res then return nil, cr_err end
    if not res.success then return res, nil end
    local contact = normalize_contact(res.data)
    if contact.id == "" then
        return unconfirmed_write(res.status_code, "Intercom create_contact returned unexpected response shape"), nil
    end
    return { success = true, operation = "created", contact = contact }, nil
end

return M

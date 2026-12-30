-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Pipedrive CRM REST API v2/v1 service enforcing tighten-only
-- workspace/connection guardrails (access_mode, allowed_pipeline_ids,
-- max_deal_value), confirm=true guards, strict positive integer ID validation,
-- paginated discover_resources, and zero silent error swallowing.

local config = require("config")
local api = require("api")
local url_guard = require("url_guard")
local timestamp = require("timestamp")

local M = {}

M._config = config
M._api = api

local MAX_V2_LIMIT = 500
local MAX_SEARCH_LIMIT = 100
local MAX_DISCOVER_PAGES = 20
local MAX_CURSOR_LEN = 4096

local VALID_DEAL_STATUSES: { [string]: boolean } = {
    open = true,
    won = true,
    lost = true,
    deleted = true,
}

local VALID_WRITE_DEAL_STATUSES: { [string]: boolean } = {
    open = true,
    won = true,
    lost = true,
}

local VALID_SORT_BY: { [string]: boolean } = {
    id = true,
    update_time = true,
    add_time = true,
}

local VALID_SORT_DIR: { [string]: boolean } = {
    asc = true,
    desc = true,
}

local VALID_SEARCH_ITEM_TYPES: { [string]: boolean } = {
    deal = true,
    person = true,
    organization = true,
    product = true,
    lead = true,
    file = true,
    mail_attachment = true,
    project = true,
}

local VALID_VISIBLE_TO: { [integer]: boolean } = {
    [1] = true,
    [3] = true,
    [5] = true,
    [7] = true,
}

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function denied(msg: string): error
    return errors.new({ kind = errors.PERMISSION_DENIED, message = msg })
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
    local mut = is_mutation == true
    return {
        success = false,
        status_code = tonumber(status_code) or 200,
        error_code = "invalid_response",
        error_kind = "invalid_response",
        error = msg,
        message = msg,
        retryable = not mut,
        ambiguous_mutation = mut,
    }
end

local function opt_bool(raw: any, label: string): (boolean?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "boolean" then
        return nil, invalid(label .. " must be a boolean")
    end
    return raw :: boolean, nil
end

local function opt_limit(raw: any, max_val: number): (integer?, error?)
    if raw == nil then return nil, nil end
    return url_guard.validate_positive_int(raw, "limit", max_val)
end

local function opt_cursor(raw: any): (string?, error?)
    return url_guard.opt_string(raw, "cursor", MAX_CURSOR_LEN)
end

local function opt_sort_params(a: { [string]: any }, params: { [string]: string? }): error?
    local sort_by, sb_err = url_guard.opt_string(a.sort_by, "sort_by", 32)
    if sb_err then return sb_err end
    if sort_by then
        if not VALID_SORT_BY[sort_by] then
            return invalid("sort_by must be id, update_time, or add_time")
        end
        params.sort_by = sort_by
    end
    local sort_dir, sd_err = url_guard.opt_string(a.sort_direction, "sort_direction", 8)
    if sd_err then return sd_err end
    if sort_dir then
        local lower = sort_dir:lower()
        if not VALID_SORT_DIR[lower] then
            return invalid("sort_direction must be asc or desc")
        end
        params.sort_direction = lower
    end
    return nil
end

local function opt_updated_since(raw: any): (string?, error?)
    local s, s_err = url_guard.opt_string(raw, "updated_since", 64)
    if s_err then return nil, s_err end
    if not s then return nil, nil end
    local parsed = timestamp.parse(s)
    if not parsed then
        return nil, invalid("updated_since must be a valid RFC3339 timestamp")
    end
    return parsed.rfc3339, nil
end

local function require_confirm(args: { [string]: any }, action: string): error?
    if args.confirm ~= true then
        return invalid(action .. " requires explicit confirm=true")
    end
    return nil
end

local function next_cursor_of(res: { [string]: any }): string?
    local add = res.additional_data
    if type(add) == "table" then
        local nc = (add :: { [string]: any }).next_cursor
        if type(nc) == "string" and trim(nc) ~= "" then
            return trim(nc)
        end
    end
    return nil
end

local function normalize_ts(raw: any): string?
    local parsed = timestamp.parse(raw)
    if parsed then return parsed.rfc3339nano end
    if type(raw) == "string" and trim(raw) ~= "" then return trim(raw) end
    return nil
end

local function normalize_pipeline(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tonumber(r.id),
        name = tostring(r.name or ""),
        order_nr = tonumber(r.order_nr),
        is_deleted = r.is_deleted == true,
        is_deal_probability_enabled = r.is_deal_probability_enabled == true,
        add_time = normalize_ts(r.add_time),
        update_time = normalize_ts(r.update_time),
    }
end

local function normalize_stage(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tonumber(r.id),
        name = tostring(r.name or ""),
        pipeline_id = tonumber(r.pipeline_id),
        order_nr = tonumber(r.order_nr),
        deal_probability = tonumber(r.deal_probability),
        is_deleted = r.is_deleted == true,
        add_time = normalize_ts(r.add_time),
        update_time = normalize_ts(r.update_time),
    }
end

local function normalize_deal(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tonumber(r.id),
        title = tostring(r.title or ""),
        value = tonumber(r.value),
        currency = type(r.currency) == "string" and r.currency or nil,
        status = type(r.status) == "string" and r.status or nil,
        pipeline_id = tonumber(r.pipeline_id),
        stage_id = tonumber(r.stage_id),
        owner_id = tonumber(r.owner_id),
        person_id = tonumber(r.person_id),
        org_id = tonumber(r.org_id),
        probability = tonumber(r.probability),
        expected_close_date = type(r.expected_close_date) == "string" and r.expected_close_date or nil,
        lost_reason = type(r.lost_reason) == "string" and r.lost_reason or nil,
        is_deleted = r.is_deleted == true or r.status == "deleted",
        add_time = normalize_ts(r.add_time),
        update_time = normalize_ts(r.update_time),
    }
end

local function normalize_contact_list(raw: any): { any }
    if type(raw) ~= "table" then return {} end
    local out: { any } = {}
    for _, item in ipairs(raw :: { any }) do
        if type(item) == "table" then
            local t = item :: { [string]: any }
            if type(t.value) == "string" and trim(t.value) ~= "" then
                out[#out + 1] = {
                    value = trim(t.value),
                    primary = t.primary == true,
                    label = type(t.label) == "string" and t.label or nil,
                }
            end
        end
    end
    return out
end

local function normalize_person(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tonumber(r.id),
        name = tostring(r.name or ""),
        first_name = type(r.first_name) == "string" and r.first_name or nil,
        last_name = type(r.last_name) == "string" and r.last_name or nil,
        org_id = tonumber(r.org_id),
        owner_id = tonumber(r.owner_id),
        emails = normalize_contact_list(r.emails),
        phones = normalize_contact_list(r.phones),
        is_deleted = r.is_deleted == true,
        add_time = normalize_ts(r.add_time),
        update_time = normalize_ts(r.update_time),
    }
end

local function normalize_organization(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local addr = type(r.address) == "table" and (r.address :: { [string]: any }).value or (type(r.address) == "string" and r.address or nil)
    return {
        id = tonumber(r.id),
        name = tostring(r.name or ""),
        owner_id = tonumber(r.owner_id),
        address = type(addr) == "string" and addr or nil,
        is_deleted = r.is_deleted == true,
        add_time = normalize_ts(r.add_time),
        update_time = normalize_ts(r.update_time),
    }
end

local function normalize_activity(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tonumber(r.id),
        subject = tostring(r.subject or ""),
        type = type(r.type) == "string" and r.type or nil,
        done = r.done == true,
        due_date = type(r.due_date) == "string" and r.due_date or nil,
        due_time = type(r.due_time) == "string" and r.due_time or nil,
        duration = type(r.duration) == "string" and r.duration or nil,
        deal_id = tonumber(r.deal_id),
        person_id = tonumber(r.person_id),
        org_id = tonumber(r.org_id),
        owner_id = tonumber(r.owner_id),
        note = type(r.note) == "string" and r.note or nil,
        is_deleted = r.is_deleted == true,
        add_time = normalize_ts(r.add_time),
        update_time = normalize_ts(r.update_time),
    }
end

local function normalize_user(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tonumber(r.id),
        name = tostring(r.name or ""),
        email = type(r.email) == "string" and r.email or nil,
        active_flag = r.active_flag == true,
        is_admin = tonumber(r.is_admin) == 1 or r.is_admin == true,
        role_id = tonumber(r.role_id),
        locale = type(r.locale) == "string" and r.locale or nil,
        timezone_name = type(r.timezone_name) == "string" and r.timezone_name or nil,
    }
end

local function normalize_note(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tonumber(r.id),
        content = type(r.content) == "string" and r.content or "",
        deal_id = tonumber(r.deal_id),
        person_id = tonumber(r.person_id),
        org_id = tonumber(r.org_id),
        user_id = tonumber(r.user_id),
        pinned_to_deal_flag = r.pinned_to_deal_flag == true or tonumber(r.pinned_to_deal_flag) == 1,
        pinned_to_person_flag = r.pinned_to_person_flag == true or tonumber(r.pinned_to_person_flag) == 1,
        pinned_to_organization_flag = r.pinned_to_organization_flag == true or tonumber(r.pinned_to_organization_flag) == 1,
        add_time = normalize_ts(r.add_time),
        update_time = normalize_ts(r.update_time),
    }
end

-- Enforces tighten-only pipeline allowlist and max_deal_value cap BEFORE dispatch.
function M.enforce_deal_guardrails(conn: any, pipeline_id: integer?, value: number?, require_pipeline_when_scoped: boolean): error?
    if conn.pipeline_allowlist_empty == true then
        return denied("Workspace and connection allowed_pipeline_ids have no overlap; deal mutations are blocked")
    end
    if conn.allowed_pipeline_ids ~= nil then
        if pipeline_id == nil then
            if require_pipeline_when_scoped then
                return denied("pipeline_id is required when allowed_pipeline_ids guardrail is configured")
            end
        elseif not conn.allowed_pipeline_ids[pipeline_id] then
            return denied("pipeline_id " .. tostring(pipeline_id) .. " is not permitted by allowed_pipeline_ids")
        end
    end
    if conn.max_deal_value ~= nil and value ~= nil and value > conn.max_deal_value then
        return denied(
            "Deal value " .. tostring(value) .. " exceeds max_deal_value limit of " .. tostring(conn.max_deal_value)
        )
    end
    return nil
end

function M.load_connection(connection_id: string, write: boolean): (any?, error?)
    return M._config.load_connection(connection_id, write)
end

-- ─── Connection Lifecycle Probes ─────────────────────────────────────────

function M.test_connection(connection_id: string, deadline: string?): (any?, error?)
    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then
        return {
            success = false,
            error = tostring(c_err or "Pipedrive connection could not be loaded"),
        }, nil
    end

    local res, req_err = M._api.get(conn, "/api/v1/users/me", nil, deadline)
    if req_err then
        return {
            success = false,
            error = tostring(req_err),
        }, nil
    end
    if type(res) ~= "table" or res.success ~= true then
        return {
            success = false,
            error = type(res) == "table" and tostring((res :: any).error or "Pipedrive connection test failed") or "Pipedrive connection test failed",
            status_code = type(res) == "table" and (res :: any).status_code or nil,
        }, nil
    end
    if type(res.data) ~= "table" then
        return {
            success = false,
            error = "Pipedrive /api/v1/users/me returned missing user data",
        }, nil
    end
    local me = res.data :: { [string]: any }
    return {
        success = true,
        message = "Connected to Pipedrive as " .. tostring(me.name or me.email or "authorized user"),
        details = {
            user_id = tonumber(me.id),
            name = type(me.name) == "string" and me.name or nil,
            email = type(me.email) == "string" and me.email or nil,
            company_id = tonumber(me.company_id),
            company_name = type(me.company_name) == "string" and me.company_name or nil,
            company_domain = type(me.company_domain) == "string" and me.company_domain or conn.domain_key,
            api_origin = conn.api_origin,
        },
    }, nil
end

-- Paginates all Pipedrive pipelines via GET /api/v2/pipelines and propagates
-- ALL transport/API errors (zero silent error swallowing).
function M.discover_resources(connection_id: string, _args: any?, deadline: string?): (any?, error?)
    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local resources: { any } = {}
    local seen_cursors: { [string]: boolean } = {}
    local cursor: string? = nil

    for _page = 1, MAX_DISCOVER_PAGES do
        local params: { [string]: string? } = { limit = "100" }
        if cursor then params.cursor = cursor end

        local res, req_err = M._api.get(conn, "/api/v2/pipelines", params, deadline)
        if req_err then return nil, req_err end
        if type(res) ~= "table" or res.success ~= true then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = type(res) == "table" and tostring((res :: any).error or "Failed to discover Pipedrive pipelines") or "Failed to discover Pipedrive pipelines",
                retryable = type(res) == "table" and (res :: any).retryable == true,
            })
        end
        if res.data ~= nil and not is_json_array(res.data) then
            return nil, errors.new({
                kind = errors.INTERNAL,
                message = "Pipedrive pipelines discovery returned non-array data",
            })
        end
        local rows = type(res.data) == "table" and (res.data :: { any }) or {}
        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local p = normalize_pipeline(raw)
                if p.id and not p.is_deleted then
                    resources[#resources + 1] = {
                        id = "pipeline:" .. tostring(p.id),
                        type = "pipeline",
                        name = p.name,
                        metadata = {
                            pipeline_id = p.id,
                            order_nr = p.order_nr,
                            domain = conn.domain_key,
                        },
                    }
                end
            end
        end

        local nc = next_cursor_of(res :: { [string]: any })
        if not nc or seen_cursors[nc] then
            break
        end
        seen_cursors[nc] = true
        cursor = nc
    end

    return {
        success = true,
        resources = resources,
        count = #resources,
    }, nil
end

-- ─── 10 Read Operations ──────────────────────────────────────────────────

function M.list_pipelines(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit, l_err = opt_limit(a.limit, MAX_V2_LIMIT)
    if l_err then return nil, l_err end
    local cursor, cur_err = opt_cursor(a.cursor)
    if cur_err then return nil, cur_err end

    local params: { [string]: string? } = {}
    if limit then params.limit = tostring(limit) end
    if cursor then params.cursor = cursor end
    local sort_err = opt_sort_params(a, params)
    if sort_err then return nil, sort_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/v2/pipelines", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.data ~= nil and not is_json_array(res.data) then
        return invalid_response(res.status_code, "Pipedrive pipelines response returned non-array data"), nil
    end
    local pipelines: { any } = {}
    for _, row in ipairs(type(res.data) == "table" and (res.data :: { any }) or {}) do
        pipelines[#pipelines + 1] = normalize_pipeline(row)
    end
    local nc = next_cursor_of(res :: { [string]: any })
    return {
        success = true,
        domain = conn.domain_key,
        pipelines = pipelines,
        count = #pipelines,
        next_cursor = nc,
        has_more = nc ~= nil,
    }, nil
end

function M.list_stages(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local pipeline_id, pid_err = url_guard.opt_positive_int(a.pipeline_id, "pipeline_id")
    if pid_err then return nil, pid_err end
    local limit, l_err = opt_limit(a.limit, MAX_V2_LIMIT)
    if l_err then return nil, l_err end
    local cursor, cur_err = opt_cursor(a.cursor)
    if cur_err then return nil, cur_err end

    local params: { [string]: string? } = {}
    if pipeline_id then params.pipeline_id = tostring(pipeline_id) end
    if limit then params.limit = tostring(limit) end
    if cursor then params.cursor = cursor end
    local sort_err = opt_sort_params(a, params)
    if sort_err then return nil, sort_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/v2/stages", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.data ~= nil and not is_json_array(res.data) then
        return invalid_response(res.status_code, "Pipedrive stages response returned non-array data"), nil
    end
    local stages: { any } = {}
    for _, row in ipairs(type(res.data) == "table" and (res.data :: { any }) or {}) do
        stages[#stages + 1] = normalize_stage(row)
    end
    local nc = next_cursor_of(res :: { [string]: any })
    return {
        success = true,
        domain = conn.domain_key,
        stages = stages,
        count = #stages,
        next_cursor = nc,
        has_more = nc ~= nil,
    }, nil
end

local function list_deals_at(path: string, connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local pipeline_id, pid_err = url_guard.opt_positive_int(a.pipeline_id, "pipeline_id")
    if pid_err then return nil, pid_err end
    local stage_id, sid_err = url_guard.opt_positive_int(a.stage_id, "stage_id")
    if sid_err then return nil, sid_err end
    local owner_id, oid_err = url_guard.opt_positive_int(a.owner_id, "owner_id")
    if oid_err then return nil, oid_err end
    local person_id, per_err = url_guard.opt_positive_int(a.person_id, "person_id")
    if per_err then return nil, per_err end
    local org_id, org_err = url_guard.opt_positive_int(a.org_id, "org_id")
    if org_err then return nil, org_err end
    local status, st_err = url_guard.opt_string(a.status, "status", 32)
    if st_err then return nil, st_err end
    if status then
        status = status:lower()
        if not VALID_DEAL_STATUSES[status] then
            return nil, invalid("status must be open, won, lost, or deleted")
        end
    end
    local updated_since, us_err = opt_updated_since(a.updated_since)
    if us_err then return nil, us_err end
    local limit, l_err = opt_limit(a.limit, MAX_V2_LIMIT)
    if l_err then return nil, l_err end
    local cursor, cur_err = opt_cursor(a.cursor)
    if cur_err then return nil, cur_err end

    local params: { [string]: string? } = {}
    if pipeline_id then params.pipeline_id = tostring(pipeline_id) end
    if stage_id then params.stage_id = tostring(stage_id) end
    if owner_id then params.owner_id = tostring(owner_id) end
    if person_id then params.person_id = tostring(person_id) end
    if org_id then params.org_id = tostring(org_id) end
    if status then params.status = status end
    if updated_since then params.updated_since = updated_since end
    if limit then params.limit = tostring(limit) end
    if cursor then params.cursor = cursor end
    local sort_err = opt_sort_params(a, params)
    if sort_err then return nil, sort_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, path, params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.data ~= nil and not is_json_array(res.data) then
        return invalid_response(res.status_code, "Pipedrive deals response returned non-array data"), nil
    end
    local deals: { any } = {}
    for _, row in ipairs(type(res.data) == "table" and (res.data :: { any }) or {}) do
        deals[#deals + 1] = normalize_deal(row)
    end
    local nc = next_cursor_of(res :: { [string]: any })
    return {
        success = true,
        domain = conn.domain_key,
        deals = deals,
        count = #deals,
        next_cursor = nc,
        has_more = nc ~= nil,
    }, nil
end

function M.list_deals(connection_id: string, args: any?, deadline: string?): (any?, error?)
    return list_deals_at("/api/v2/deals", connection_id, args, deadline)
end

function M.list_archived_deals(connection_id: string, args: any?, deadline: string?): (any?, error?)
    return list_deals_at("/api/v2/deals/archived", connection_id, args, deadline)
end

function M.get_deal(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local deal_id, id_err = url_guard.validate_positive_int(a.deal_id, "deal_id")
    if id_err or not deal_id then return nil, id_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/v2/deals/" .. tostring(deal_id), nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "Pipedrive get_deal response missing deal object"), nil
    end
    return {
        success = true,
        domain = conn.domain_key,
        deal = normalize_deal(res.data),
    }, nil
end

function M.list_persons(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local org_id, org_err = url_guard.opt_positive_int(a.org_id, "org_id")
    if org_err then return nil, org_err end
    local owner_id, oid_err = url_guard.opt_positive_int(a.owner_id, "owner_id")
    if oid_err then return nil, oid_err end
    local updated_since, us_err = opt_updated_since(a.updated_since)
    if us_err then return nil, us_err end
    local limit, l_err = opt_limit(a.limit, MAX_V2_LIMIT)
    if l_err then return nil, l_err end
    local cursor, cur_err = opt_cursor(a.cursor)
    if cur_err then return nil, cur_err end

    local params: { [string]: string? } = {}
    if org_id then params.org_id = tostring(org_id) end
    if owner_id then params.owner_id = tostring(owner_id) end
    if updated_since then params.updated_since = updated_since end
    if limit then params.limit = tostring(limit) end
    if cursor then params.cursor = cursor end
    local sort_err = opt_sort_params(a, params)
    if sort_err then return nil, sort_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/v2/persons", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.data ~= nil and not is_json_array(res.data) then
        return invalid_response(res.status_code, "Pipedrive persons response returned non-array data"), nil
    end
    local persons: { any } = {}
    for _, row in ipairs(type(res.data) == "table" and (res.data :: { any }) or {}) do
        persons[#persons + 1] = normalize_person(row)
    end
    local nc = next_cursor_of(res :: { [string]: any })
    return {
        success = true,
        domain = conn.domain_key,
        persons = persons,
        count = #persons,
        next_cursor = nc,
        has_more = nc ~= nil,
    }, nil
end

function M.get_person(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local person_id, id_err = url_guard.validate_positive_int(a.person_id, "person_id")
    if id_err or not person_id then return nil, id_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/v2/persons/" .. tostring(person_id), nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "Pipedrive get_person response missing person object"), nil
    end
    return {
        success = true,
        domain = conn.domain_key,
        person = normalize_person(res.data),
    }, nil
end

function M.list_organizations(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local owner_id, oid_err = url_guard.opt_positive_int(a.owner_id, "owner_id")
    if oid_err then return nil, oid_err end
    local updated_since, us_err = opt_updated_since(a.updated_since)
    if us_err then return nil, us_err end
    local limit, l_err = opt_limit(a.limit, MAX_V2_LIMIT)
    if l_err then return nil, l_err end
    local cursor, cur_err = opt_cursor(a.cursor)
    if cur_err then return nil, cur_err end

    local params: { [string]: string? } = {}
    if owner_id then params.owner_id = tostring(owner_id) end
    if updated_since then params.updated_since = updated_since end
    if limit then params.limit = tostring(limit) end
    if cursor then params.cursor = cursor end
    local sort_err = opt_sort_params(a, params)
    if sort_err then return nil, sort_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/v2/organizations", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.data ~= nil and not is_json_array(res.data) then
        return invalid_response(res.status_code, "Pipedrive organizations response returned non-array data"), nil
    end
    local organizations: { any } = {}
    for _, row in ipairs(type(res.data) == "table" and (res.data :: { any }) or {}) do
        organizations[#organizations + 1] = normalize_organization(row)
    end
    local nc = next_cursor_of(res :: { [string]: any })
    return {
        success = true,
        domain = conn.domain_key,
        organizations = organizations,
        count = #organizations,
        next_cursor = nc,
        has_more = nc ~= nil,
    }, nil
end

function M.list_activities(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local deal_id, did_err = url_guard.opt_positive_int(a.deal_id, "deal_id")
    if did_err then return nil, did_err end
    local person_id, per_err = url_guard.opt_positive_int(a.person_id, "person_id")
    if per_err then return nil, per_err end
    local org_id, org_err = url_guard.opt_positive_int(a.org_id, "org_id")
    if org_err then return nil, org_err end
    local owner_id, oid_err = url_guard.opt_positive_int(a.owner_id, "owner_id")
    if oid_err then return nil, oid_err end
    local done, dn_err = opt_bool(a.done, "done")
    if dn_err then return nil, dn_err end
    local updated_since, us_err = opt_updated_since(a.updated_since)
    if us_err then return nil, us_err end
    local limit, l_err = opt_limit(a.limit, MAX_V2_LIMIT)
    if l_err then return nil, l_err end
    local cursor, cur_err = opt_cursor(a.cursor)
    if cur_err then return nil, cur_err end

    local params: { [string]: string? } = {}
    if deal_id then params.deal_id = tostring(deal_id) end
    if person_id then params.person_id = tostring(person_id) end
    if org_id then params.org_id = tostring(org_id) end
    if owner_id then params.owner_id = tostring(owner_id) end
    if done ~= nil then params.done = tostring(done) end
    if updated_since then params.updated_since = updated_since end
    if limit then params.limit = tostring(limit) end
    if cursor then params.cursor = cursor end
    local sort_err = opt_sort_params(a, params)
    if sort_err then return nil, sort_err end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/v2/activities", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.data ~= nil and not is_json_array(res.data) then
        return invalid_response(res.status_code, "Pipedrive activities response returned non-array data"), nil
    end
    local activities: { any } = {}
    for _, row in ipairs(type(res.data) == "table" and (res.data :: { any }) or {}) do
        activities[#activities + 1] = normalize_activity(row)
    end
    local nc = next_cursor_of(res :: { [string]: any })
    return {
        success = true,
        domain = conn.domain_key,
        activities = activities,
        count = #activities,
        next_cursor = nc,
        has_more = nc ~= nil,
    }, nil
end

function M.search_items(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local term, t_err = url_guard.req_string(a.term, "term", 100)
    if t_err or not term then return nil, t_err end
    local item_types_str: string? = nil
    if a.item_types ~= nil then
        local raw_types, it_err = url_guard.req_string(a.item_types, "item_types", 200)
        if it_err or not raw_types then return nil, it_err end
        local validated: { string } = {}
        for seg in ((raw_types :: string) .. ","):gmatch("([^,]*),") do
            local item = trim(seg):lower()
            if item == "" or not VALID_SEARCH_ITEM_TYPES[item] then
                return nil, invalid("item_types contains unsupported type: " .. item)
            end
            validated[#validated + 1] = item
        end
        item_types_str = table.concat(validated, ",")
    end
    local fields_str, f_err = url_guard.opt_string(a.fields, "fields", 200)
    if f_err then return nil, f_err end
    local exact_match, em_err = opt_bool(a.exact_match, "exact_match")
    if em_err then return nil, em_err end
    if exact_match ~= true and #(term :: string) < 2 then
        return nil, invalid("term must be at least 2 characters unless exact_match is true")
    end
    local limit, l_err = opt_limit(a.limit, MAX_SEARCH_LIMIT)
    if l_err then return nil, l_err end
    local cursor, cur_err = opt_cursor(a.cursor)
    if cur_err then return nil, cur_err end

    local params: { [string]: string? } = { term = term }
    if item_types_str then params.item_types = item_types_str end
    if fields_str then params.fields = fields_str end
    if exact_match ~= nil then params.exact_match = tostring(exact_match) end
    if limit then params.limit = tostring(limit) end
    if cursor then params.cursor = cursor end

    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/v2/itemSearch", params, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    local items_raw = type(res.data) == "table" and (res.data :: { [string]: any }).items or nil
    if items_raw ~= nil and not is_json_array(items_raw) then
        return invalid_response(res.status_code, "Pipedrive itemSearch response returned non-array items"), nil
    end
    local items: { any } = {}
    for _, entry in ipairs(type(items_raw) == "table" and (items_raw :: { any }) or {}) do
        if type(entry) == "table" then
            local e = entry :: { [string]: any }
            local item = type(e.item) == "table" and (e.item :: { [string]: any }) or {}
            items[#items + 1] = {
                result_score = tonumber(e.result_score),
                id = tonumber(item.id),
                type = type(item.type) == "string" and item.type or nil,
                title = type(item.title) == "string" and item.title or (type(item.name) == "string" and item.name or nil),
                status = type(item.status) == "string" and item.status or nil,
                value = tonumber(item.value),
                currency = type(item.currency) == "string" and item.currency or nil,
                primary_email = type(item.primary_email) == "string" and item.primary_email or nil,
            }
        end
    end
    local nc = next_cursor_of(res :: { [string]: any })
    return {
        success = true,
        domain = conn.domain_key,
        items = items,
        count = #items,
        next_cursor = nc,
        has_more = nc ~= nil,
    }, nil
end

function M.list_users(connection_id: string, _args: any?, deadline: string?): (any?, error?)
    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end

    local res, req_err = M._api.get(conn, "/api/v1/users", nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.data ~= nil and not is_json_array(res.data) then
        return invalid_response(res.status_code, "Pipedrive users response returned non-array data"), nil
    end
    local users: { any } = {}
    for _, row in ipairs(type(res.data) == "table" and (res.data :: { any }) or {}) do
        users[#users + 1] = normalize_user(row)
    end
    return {
        success = true,
        domain = conn.domain_key,
        users = users,
        count = #users,
    }, nil
end

-- ─── 5 Approval-Gated Write Operations ───────────────────────────────────

local function build_deal_payload(a: { [string]: any }, is_create: boolean): ({ [string]: any }?, integer?, number?, error?)
    local payload: { [string]: any } = {}
    if is_create then
        local title, t_err = url_guard.req_string(a.title, "title", 255)
        if t_err then return nil, nil, nil, t_err end
        payload.title = title
    elseif a.title ~= nil then
        local title, t_err = url_guard.opt_string(a.title, "title", 255)
        if t_err then return nil, nil, nil, t_err end
        payload.title = title
    end

    local value: number? = nil
    if a.value ~= nil then
        local v, v_err = url_guard.validate_nonneg_amount(a.value, "value")
        if v_err then return nil, nil, nil, v_err end
        value = v
        payload.value = v
    end

    if a.currency ~= nil then
        local cur, c_err = url_guard.validate_currency_code(a.currency, "currency")
        if c_err then return nil, nil, nil, c_err end
        payload.currency = cur
    end

    local pipeline_id, pid_err = url_guard.opt_positive_int(a.pipeline_id, "pipeline_id")
    if pid_err then return nil, nil, nil, pid_err end
    if pipeline_id then payload.pipeline_id = pipeline_id end

    local stage_id, sid_err = url_guard.opt_positive_int(a.stage_id, "stage_id")
    if sid_err then return nil, nil, nil, sid_err end
    if stage_id then payload.stage_id = stage_id end

    local person_id, per_err = url_guard.opt_positive_int(a.person_id, "person_id")
    if per_err then return nil, nil, nil, per_err end
    if person_id then payload.person_id = person_id end

    local org_id, org_err = url_guard.opt_positive_int(a.org_id, "org_id")
    if org_err then return nil, nil, nil, org_err end
    if org_id then payload.org_id = org_id end

    local owner_id, oid_err = url_guard.opt_positive_int(a.owner_id, "owner_id")
    if oid_err then return nil, nil, nil, oid_err end
    if owner_id then payload.owner_id = owner_id end

    local status, st_err = url_guard.opt_string(a.status, "status", 16)
    if st_err then return nil, nil, nil, st_err end
    if status then
        status = status:lower()
        if not VALID_WRITE_DEAL_STATUSES[status] then
            return nil, nil, nil, invalid("status must be open, won, or lost")
        end
        payload.status = status
    end

    if a.expected_close_date ~= nil then
        local dt, d_err = url_guard.validate_iso_date(a.expected_close_date, "expected_close_date")
        if d_err then return nil, nil, nil, d_err end
        payload.expected_close_date = dt
    end

    local lost_reason, lr_err = url_guard.opt_string(a.lost_reason, "lost_reason", 255)
    if lr_err then return nil, nil, nil, lr_err end
    if lost_reason then
        if status ~= "lost" then
            return nil, nil, nil, invalid("lost_reason may only be set when status is 'lost'")
        end
        payload.lost_reason = lost_reason
    end

    if next(payload) == nil then
        return nil, nil, nil, invalid("At least one deal field must be provided")
    end
    return payload, pipeline_id, value, nil
end

-- Resolves a stage_id's authoritative pipeline_id via GET /api/v2/stages/{stage_id}
-- so setting stage_id in create_deal or update_deal can NEVER move a deal into a
-- disallowed pipeline even when pipeline_id is omitted.
local function verify_stage_pipeline(conn: any, stage_id: integer, explicit_pipeline_id: integer?, deadline: string?): (integer?, any?, error?)
    local stage_res, s_err = M._api.get(conn, "/api/v2/stages/" .. tostring(stage_id), nil, deadline)
    if s_err then return nil, nil, s_err end
    if type(stage_res) ~= "table" or stage_res.success ~= true then
        return nil, stage_res, nil
    end
    if type(stage_res.data) ~= "table" then
        return nil, invalid_response(stage_res.status_code, "Pipedrive stage lookup missing stage object", false), nil
    end
    local stage_pid_num = tonumber((stage_res.data :: { [string]: any }).pipeline_id)
    if not stage_pid_num or stage_pid_num < 1 or stage_pid_num ~= math.floor(stage_pid_num) then
        return nil, invalid_response(stage_res.status_code, "Pipedrive stage lookup missing valid pipeline_id", false), nil
    end
    local stage_pid = math.floor(stage_pid_num) :: integer
    if not conn.allowed_pipeline_ids[stage_pid] then
        return nil, nil, denied(
            "stage_id " .. tostring(stage_id) .. " belongs to pipeline_id " .. tostring(stage_pid) .. " which is not permitted by allowed_pipeline_ids"
        )
    end
    if explicit_pipeline_id ~= nil and stage_pid ~= explicit_pipeline_id then
        return nil, nil, denied(
            "stage_id " .. tostring(stage_id) .. " belongs to pipeline_id " .. tostring(stage_pid) .. " which does not match pipeline_id " .. tostring(explicit_pipeline_id)
        )
    end
    return stage_pid, nil, nil
end

function M.create_deal_with_conn(conn: any, args: { [string]: any }, deadline: string?): (any?, error?)
    local payload, pipeline_id, value, p_err = build_deal_payload(args, true)
    if p_err or not payload then return nil, p_err end
    local stage_id = type(payload.stage_id) == "number" and (math.floor(payload.stage_id) :: integer) or nil

    -- Check empty allowlist intersection, max_deal_value, and explicit pipeline_id BEFORE any HTTP call.
    local pre_err = M.enforce_deal_guardrails(conn, pipeline_id, value, stage_id == nil)
    if pre_err then return nil, pre_err end

    -- When allowed_pipeline_ids is active and stage_id is supplied, verify the stage's
    -- authoritative pipeline_id is permitted (and matches pipeline_id if both are supplied).
    if conn.allowed_pipeline_ids ~= nil and stage_id ~= nil then
        local _, fail_res, st_err = verify_stage_pipeline(conn, stage_id, pipeline_id, deadline)
        if st_err then return nil, st_err end
        if fail_res then return fail_res, nil end
    end

    local res, req_err = M._api.post(conn, "/api/v2/deals", payload, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "Pipedrive create_deal response missing deal object", true), nil
    end
    local deal = normalize_deal(res.data)
    if not deal.id or deal.id < 1 then
        return invalid_response(res.status_code, "Pipedrive create_deal response missing valid deal id", true), nil
    end
    return {
        success = true,
        domain = conn.domain_key,
        deal = deal,
    }, nil
end

local function verify_existing_deal_pipeline(conn: any, deal_id: integer, action: string, deadline: string?): (any?, error?)
    if conn.pipeline_allowlist_empty == true then
        return nil, denied("Workspace and connection allowed_pipeline_ids have no overlap; " .. action .. " mutations are blocked")
    end
    if conn.allowed_pipeline_ids == nil then
        return nil, nil
    end
    local existing, ex_err = M._api.get(conn, "/api/v2/deals/" .. tostring(deal_id), nil, deadline)
    if ex_err then return nil, ex_err end
    if type(existing) ~= "table" or existing.success ~= true then return existing, nil end
    if type(existing.data) ~= "table" then
        return invalid_response(existing.status_code, "Pipedrive deal lookup missing deal object", false), nil
    end
    local cur_pid = tonumber((existing.data :: { [string]: any }).pipeline_id)
    if not cur_pid or cur_pid ~= math.floor(cur_pid) or not conn.allowed_pipeline_ids[math.floor(cur_pid) :: integer] then
        return nil, denied("Target deal pipeline_id (" .. tostring(cur_pid) .. ") is not permitted by allowed_pipeline_ids")
    end
    return nil, nil
end

function M.update_deal_with_conn(conn: any, deal_id: integer, args: { [string]: any }, deadline: string?): (any?, error?)
    local payload, new_pipeline_id, new_value, p_err = build_deal_payload(args, false)
    if p_err or not payload then return nil, p_err end
    local new_stage_id = type(payload.stage_id) == "number" and (math.floor(payload.stage_id) :: integer) or nil

    -- Pre-send check on empty intersection, max_deal_value, and explicit target pipeline_id.
    local g_err = M.enforce_deal_guardrails(conn, new_pipeline_id, new_value, false)
    if g_err then return nil, g_err end

    -- If allowed_pipeline_ids is active, verify BOTH any target stage_id's pipeline_id
    -- AND the existing deal's current pipeline_id before patching.
    if conn.allowed_pipeline_ids ~= nil then
        if new_stage_id ~= nil then
            local _, st_fail, st_err = verify_stage_pipeline(conn, new_stage_id, new_pipeline_id, deadline)
            if st_err then return nil, st_err end
            if st_fail then return st_fail, nil end
        end

        local ex_fail, ex_err = verify_existing_deal_pipeline(conn, deal_id, "deal update", deadline)
        if ex_err then return nil, ex_err end
        if ex_fail then return ex_fail, nil end
    end

    local res, req_err = M._api.patch(conn, "/api/v2/deals/" .. tostring(deal_id), payload, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "Pipedrive update_deal response missing deal object", true), nil
    end
    local deal = normalize_deal(res.data)
    if not deal.id or deal.id < 1 then
        return invalid_response(res.status_code, "Pipedrive update_deal response missing valid deal id", true), nil
    end
    return {
        success = true,
        domain = conn.domain_key,
        deal = deal,
    }, nil
end

function M.create_deal(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "create_deal")
    if c_err then return nil, c_err end

    local conn, l_err = M._config.load_connection(connection_id, true)
    if l_err or not conn then return nil, l_err end
    return M.create_deal_with_conn(conn, a, deadline)
end

function M.update_deal(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "update_deal")
    if c_err then return nil, c_err end
    local deal_id, id_err = url_guard.validate_positive_int(a.deal_id, "deal_id")
    if id_err or not deal_id then return nil, id_err end

    local conn, l_err = M._config.load_connection(connection_id, true)
    if l_err or not conn then return nil, l_err end
    return M.update_deal_with_conn(conn, deal_id, a, deadline)
end

local function normalize_contact_entries_input(raw: any, single: any, label: string): ({ any }?, error?)
    if raw ~= nil and single ~= nil then
        return nil, invalid("Provide either " .. label .. " or singular form, not both")
    end
    if single ~= nil then
        local v, v_err = url_guard.req_string(single, label, 255)
        if v_err then return nil, v_err end
        return { { value = v, primary = true, label = "work" } }, nil
    end
    if raw == nil then return nil, nil end
    if not is_json_array(raw) then
        return nil, invalid(label .. " must be an array of { value, primary?, label? } objects")
    end
    local arr = raw :: { any }
    if #arr == 0 or #arr > 20 then
        return nil, invalid(label .. " must contain between 1 and 20 entries")
    end
    local out: { any } = {}
    for i, item in ipairs(arr) do
        if type(item) ~= "table" then
            return nil, invalid(label .. "[" .. tostring(i) .. "] must be an object")
        end
        local t = item :: { [string]: any }
        local val, v_err = url_guard.req_string(t.value, label .. "[" .. tostring(i) .. "].value", 255)
        if v_err then return nil, v_err end
        local primary, p_err = opt_bool(t.primary, label .. "[" .. tostring(i) .. "].primary")
        if p_err then return nil, p_err end
        local lbl, l_err = url_guard.opt_string(t.label, label .. "[" .. tostring(i) .. "].label", 64)
        if l_err then return nil, l_err end
        local rec: { [string]: any } = { value = val }
        if primary ~= nil then rec.primary = primary end
        if lbl then rec.label = lbl end
        out[#out + 1] = rec
    end
    return out, nil
end

function M.create_person(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "create_person")
    if c_err then return nil, c_err end

    local name, n_err = url_guard.req_string(a.name, "name", 255)
    if n_err or not name then return nil, n_err end
    local org_id, org_err = url_guard.opt_positive_int(a.org_id, "org_id")
    if org_err then return nil, org_err end
    local owner_id, oid_err = url_guard.opt_positive_int(a.owner_id, "owner_id")
    if oid_err then return nil, oid_err end
    local emails, em_err = normalize_contact_entries_input(a.emails, a.email, "emails")
    if em_err then return nil, em_err end
    local phones, ph_err = normalize_contact_entries_input(a.phones, a.phone, "phones")
    if ph_err then return nil, ph_err end
    local visible_to, vis_err = url_guard.opt_positive_int(a.visible_to, "visible_to", 7)
    if vis_err then return nil, vis_err end
    if visible_to and not VALID_VISIBLE_TO[visible_to] then
        return nil, invalid("visible_to must be 1, 3, 5, or 7")
    end

    local conn, l_err = M._config.load_connection(connection_id, true)
    if l_err or not conn then return nil, l_err end

    local payload: { [string]: any } = { name = name }
    if org_id then payload.org_id = org_id end
    if owner_id then payload.owner_id = owner_id end
    if emails then payload.emails = emails end
    if phones then payload.phones = phones end
    if visible_to then payload.visible_to = visible_to end

    local res, req_err = M._api.post(conn, "/api/v2/persons", payload, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "Pipedrive create_person response missing person object", true), nil
    end
    local person = normalize_person(res.data)
    if not person.id or person.id < 1 then
        return invalid_response(res.status_code, "Pipedrive create_person response missing valid person id", true), nil
    end
    return {
        success = true,
        domain = conn.domain_key,
        person = person,
    }, nil
end

function M.create_activity(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "create_activity")
    if c_err then return nil, c_err end

    local subject, s_err = url_guard.req_string(a.subject, "subject", 255)
    if s_err or not subject then return nil, s_err end
    local act_type, t_err = url_guard.opt_string(a.type, "type", 64)
    if t_err then return nil, t_err end
    local due_date: string? = nil
    if a.due_date ~= nil then
        local dd, dd_err = url_guard.validate_iso_date(a.due_date, "due_date")
        if dd_err then return nil, dd_err end
        due_date = dd
    end
    local due_time: string? = nil
    if a.due_time ~= nil then
        local dt, dt_err = url_guard.validate_hhmm(a.due_time, "due_time")
        if dt_err then return nil, dt_err end
        due_time = dt
    end
    local duration: string? = nil
    if a.duration ~= nil then
        local dur, dur_err = url_guard.validate_hhmm(a.duration, "duration")
        if dur_err then return nil, dur_err end
        duration = dur
    end
    local deal_id, did_err = url_guard.opt_positive_int(a.deal_id, "deal_id")
    if did_err then return nil, did_err end
    local person_id, per_err = url_guard.opt_positive_int(a.person_id, "person_id")
    if per_err then return nil, per_err end
    local org_id, org_err = url_guard.opt_positive_int(a.org_id, "org_id")
    if org_err then return nil, org_err end
    local owner_id, oid_err = url_guard.opt_positive_int(a.owner_id, "owner_id")
    if oid_err then return nil, oid_err end
    local done, dn_err = opt_bool(a.done, "done")
    if dn_err then return nil, dn_err end
    local note, nt_err = url_guard.opt_multiline_string(a.note, "note", 65536)
    if nt_err then return nil, nt_err end

    local conn, l_err = M._config.load_connection(connection_id, true)
    if l_err or not conn then return nil, l_err end

    if deal_id then
        local ex_fail, ex_err = verify_existing_deal_pipeline(conn, deal_id, "deal activity", deadline)
        if ex_err then return nil, ex_err end
        if ex_fail then return ex_fail, nil end
    end

    local payload: { [string]: any } = { subject = subject }
    if act_type then payload.type = act_type end
    if due_date then payload.due_date = due_date end
    if due_time then payload.due_time = due_time end
    if duration then payload.duration = duration end
    if deal_id then payload.deal_id = deal_id end
    -- Pipedrive API v2 links persons on POST /api/v2/activities via participants[]
    -- rather than a top-level person_id field.
    if person_id then payload.participants = { { person_id = person_id, primary = true } } end
    if org_id then payload.org_id = org_id end
    if owner_id then payload.owner_id = owner_id end
    if done ~= nil then payload.done = done end
    if note then payload.note = note end

    local res, req_err = M._api.post(conn, "/api/v2/activities", payload, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "Pipedrive create_activity response missing activity object", true), nil
    end
    local activity = normalize_activity(res.data)
    if not activity.id or activity.id < 1 then
        return invalid_response(res.status_code, "Pipedrive create_activity response missing valid activity id", true), nil
    end
    return {
        success = true,
        domain = conn.domain_key,
        activity = activity,
    }, nil
end

function M.add_note(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "add_note")
    if c_err then return nil, c_err end

    local content, ct_err = url_guard.req_multiline_string(a.content, "content", 65536)
    if ct_err or not content then return nil, ct_err end
    local deal_id, did_err = url_guard.opt_positive_int(a.deal_id, "deal_id")
    if did_err then return nil, did_err end
    local person_id, per_err = url_guard.opt_positive_int(a.person_id, "person_id")
    if per_err then return nil, per_err end
    local org_id, org_err = url_guard.opt_positive_int(a.org_id, "org_id")
    if org_err then return nil, org_err end
    if not deal_id and not person_id and not org_id then
        return nil, invalid("add_note requires at least one of deal_id, person_id, or org_id")
    end
    local user_id, uid_err = url_guard.opt_positive_int(a.user_id, "user_id")
    if uid_err then return nil, uid_err end
    local pin_deal, pd_err = opt_bool(a.pinned_to_deal_flag, "pinned_to_deal_flag")
    if pd_err then return nil, pd_err end
    local pin_person, pp_err = opt_bool(a.pinned_to_person_flag, "pinned_to_person_flag")
    if pp_err then return nil, pp_err end
    local pin_org, po_err = opt_bool(a.pinned_to_organization_flag, "pinned_to_organization_flag")
    if po_err then return nil, po_err end

    local conn, l_err = M._config.load_connection(connection_id, true)
    if l_err or not conn then return nil, l_err end

    if deal_id then
        local ex_fail, ex_err = verify_existing_deal_pipeline(conn, deal_id, "deal note", deadline)
        if ex_err then return nil, ex_err end
        if ex_fail then return ex_fail, nil end
    end

    local payload: { [string]: any } = { content = content }
    if deal_id then payload.deal_id = deal_id end
    if person_id then payload.person_id = person_id end
    if org_id then payload.org_id = org_id end
    if user_id then payload.user_id = user_id end
    if pin_deal ~= nil then payload.pinned_to_deal_flag = pin_deal and 1 or 0 end
    if pin_person ~= nil then payload.pinned_to_person_flag = pin_person and 1 or 0 end
    if pin_org ~= nil then payload.pinned_to_organization_flag = pin_org and 1 or 0 end

    local res, req_err = M._api.post(conn, "/api/v1/notes", payload, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_response(res.status_code, "Pipedrive add_note response missing note object", true), nil
    end
    local note = normalize_note(res.data)
    if not note.id or note.id < 1 then
        return invalid_response(res.status_code, "Pipedrive add_note response missing valid note id", true), nil
    end
    return {
        success = true,
        domain = conn.domain_key,
        note = note,
    }, nil
end

return M

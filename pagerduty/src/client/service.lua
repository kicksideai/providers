-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped PagerDuty REST API v2 service enforcing caller actor,
-- component READ/WRITE ACLs, strict NOT_FOUND hiding, server-side read_only
-- refusal, allowed_service_ids enforcement across reads & writes, From: email
-- requirement on writes, lossless paginated resource discovery, fail-closed
-- JSON shape checks, and Webhooks v3 HMAC-SHA256 verification.

local security = require("security")
local time = require("time")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")
local webhook = require("webhook")

local M = {}
M._component = component
M._api = api
M._webhook = webhook

local DEFAULT_TIMEOUT_SECONDS = 15
local MAX_DISCOVERY_PAGES = 10
local MAX_PAGINATION_WINDOW = 10000
M.MAX_PAGINATION_WINDOW = MAX_PAGINATION_WINDOW

local VALID_STATUSES: { [string]: boolean } = {
    triggered = true,
    acknowledged = true,
    resolved = true,
}

local VALID_URGENCIES: { [string]: boolean } = {
    high = true,
    low = true,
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

local function invalid_shape(status: any, expected: string, written: boolean?): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "PagerDuty API returned unexpected response shape (expected " .. expected .. ")",
        retryable = written ~= true,
    }
end

local function parse_rfc3339_time(raw: any, label: string): (any?, string?, error?)
    if type(raw) ~= "string" then
        return nil, nil, invalid(label .. " must be an RFC3339 timestamp string")
    end
    local s = trim(raw)
    if s == "" then return nil, nil, invalid(label .. " is required") end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if err or not parsed then
        return nil, nil, invalid(label .. " must be a valid RFC3339 timestamp")
    end
    return parsed, s, nil
end

local function parse_pagination(args: { [string]: any }, default_limit: number): (number?, number?, error?)
    local limit = clamp_number(args.limit, default_limit, 1, 100)
    local offset = 0
    if args.offset ~= nil then
        local n = tonumber(args.offset)
        if not n or n ~= n or n < 0 or n ~= math.floor(n) then
            return nil, nil, invalid("offset must be a non-negative integer")
        end
        offset = n
    end
    if offset + limit > MAX_PAGINATION_WINDOW then
        return nil, nil, invalid("PagerDuty pagination_limit_exceeded: offset + limit must be <= 10000")
    end
    return limit, offset, nil
end

local function parse_allowed_service_ids(raw: any): ({ [string]: boolean }, { string }, error?)
    if raw == nil then return {}, {}, nil end
    if type(raw) ~= "string" then
        return {}, {}, invalid("allowed_service_ids must be a comma-separated string of PagerDuty service IDs")
    end
    local set: { [string]: boolean } = {}
    local list: { string } = {}
    local text = trim(raw)
    if text == "" then return set, list, nil end
    for part in text:gmatch("[^,]+") do
        local cleaned = trim(part)
        if cleaned ~= "" then
            local sid, err = url_guard.validate_id(cleaned, "allowed_service_ids entry")
            if not sid then return {}, {}, err end
            local id_str = sid :: string
            if not set[id_str] then
                set[id_str] = true
                list[#list + 1] = id_str
            end
        end
    end
    return set, list, nil
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "PagerDuty requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("PagerDuty connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "PagerDuty connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "PagerDuty connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local api_token = type(cfg.api_token) == "string" and trim(cfg.api_token) or ""
    if api_token == "" then
        return nil, invalid("PagerDuty connection is missing an api_token")
    end

    local from_email = ""
    if type(cfg.from_email) == "string" and trim(cfg.from_email) ~= "" then
        local valid_email, e_err = url_guard.validate_email(cfg.from_email, "connection from_email")
        if not valid_email then return nil, e_err end
        from_email = valid_email :: string
    end

    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Connection is configured in read-only mode" })
    end

    local region, _, reg_err = url_guard.validate_region(cfg.region)
    if not region then return nil, reg_err end

    local svc_set, svc_list, svc_err = parse_allowed_service_ids(cfg.allowed_service_ids)
    if svc_err then return nil, svc_err end

    return {
        component_id = connection_id,
        connection_id = connection_id,
        api_token = api_token,
        from_email = from_email,
        webhook_secret = type(cfg.webhook_secret) == "string" and cfg.webhook_secret or "",
        region = region,
        access_mode = access_mode,
        allowed_service_ids = svc_list,
        allowed_service_ids_set = svc_set,
        has_service_allowlist = #svc_list > 0,
        timeout_seconds = clamp_number(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

local function service_is_allowed(conn: any, service_id: any): boolean
    if not conn.has_service_allowlist then return true end
    if type(service_id) ~= "string" or service_id == "" then return false end
    return conn.allowed_service_ids_set[service_id] == true
end

local function require_service_allowed(conn: any, service_id: any): error?
    if not conn.has_service_allowlist then return nil end
    if not service_is_allowed(conn, service_id) then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "PagerDuty service '" .. tostring(service_id or "unknown") .. "' is not in connection allowed_service_ids",
        })
    end
    return nil
end

local function resolve_from_email(conn: any, arg_from: any): (string?, error?)
    local supplied = trim(arg_from)
    if supplied ~= "" then
        return url_guard.validate_email(supplied, "from_email")
    end
    if type(conn.from_email) == "string" and conn.from_email ~= "" then
        return conn.from_email, nil
    end
    return nil, invalid("PagerDuty write operations require from_email (either configured on the connection or passed per call)")
end

local function parse_id_list(raw: any, label: string): ({ string }?, error?)
    if raw == nil then return nil, nil end
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    if type(raw) == "string" then
        for part in (raw :: string):gmatch("[^,]+") do
            local cleaned = trim(part)
            if cleaned ~= "" then
                local id, err = url_guard.validate_id(cleaned, label)
                if not id then return nil, err end
                if not seen[id :: string] then
                    seen[id :: string] = true
                    out[#out + 1] = id :: string
                end
            end
        end
        return out, nil
    elseif type(raw) == "table" then
        if not is_json_array(raw) then
            return nil, invalid(label .. " must be an array of IDs")
        end
        for _, item in ipairs(raw :: { any }) do
            local id, err = url_guard.validate_id(item, label)
            if not id then return nil, err end
            if not seen[id :: string] then
                seen[id :: string] = true
                out[#out + 1] = id :: string
            end
        end
        return out, nil
    end
    return nil, invalid(label .. " must be an array of IDs")
end

local function parse_enum_list(raw: any, allowed: { [string]: boolean }, label: string): ({ string }?, error?)
    if raw == nil then return nil, nil end
    local items: { any } = {}
    if type(raw) == "string" then
        for part in (raw :: string):gmatch("[^,]+") do
            local c = trim(part)
            if c ~= "" then items[#items + 1] = c end
        end
    elseif type(raw) == "table" then
        if not is_json_array(raw) then
            return nil, invalid(label .. " must be an array of strings")
        end
        items = raw :: { any }
    else
        return nil, invalid(label .. " must be an array of strings")
    end
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    for _, item in ipairs(items) do
        if type(item) ~= "string" then
            return nil, invalid(label .. " entries must be strings")
        end
        local v = string.lower(trim(item))
        if not allowed[v] then
            return nil, invalid("Invalid " .. label .. " value: " .. tostring(item))
        end
        if not seen[v] then
            seen[v] = true
            out[#out + 1] = v
        end
    end
    return out, nil
end

local function normalize_ref(raw: any): any
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.id) == "string" and r.id or ""
    if id == "" and type(r.summary) ~= "string" then return nil end
    return {
        id = id,
        type = type(r.type) == "string" and r.type or nil,
        summary = type(r.summary) == "string" and r.summary or nil,
        html_url = type(r.html_url) == "string" and r.html_url or nil,
    }
end

local function normalize_incident(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local svc = type(r.service) == "table" and (r.service :: { [string]: any }) or {}
    local ep = type(r.escalation_policy) == "table" and (r.escalation_policy :: { [string]: any }) or nil
    local pri = type(r.priority) == "table" and (r.priority :: { [string]: any }) or nil
    local assignments: { any } = {}
    if type(r.assignments) == "table" then
        for _, item in ipairs(r.assignments :: { any }) do
            if type(item) == "table" then
                local it = item :: { [string]: any }
                local assignee = normalize_ref(it.assignee)
                if assignee then
                    assignments[#assignments + 1] = {
                        at = type(it.at) == "string" and it.at or nil,
                        assignee = assignee,
                    }
                end
            end
        end
    end
    local body_details: string? = nil
    if type(r.body) == "table" and type((r.body :: { [string]: any }).details) == "string" then
        body_details = (r.body :: { [string]: any }).details
    end
    return {
        id = tostring(r.id or ""),
        incident_number = tonumber(r.incident_number),
        title = tostring(r.title or r.summary or ""),
        description = type(r.description) == "string" and r.description or nil,
        body = body_details,
        status = type(r.status) == "string" and r.status or "triggered",
        urgency = type(r.urgency) == "string" and r.urgency or "high",
        incident_key = type(r.incident_key) == "string" and r.incident_key or nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
        last_status_change_at = type(r.last_status_change_at) == "string" and r.last_status_change_at or nil,
        resolved_at = type(r.resolved_at) == "string" and r.resolved_at or nil,
        html_url = type(r.html_url) == "string" and r.html_url or nil,
        service = {
            id = type(svc.id) == "string" and svc.id or "",
            summary = type(svc.summary) == "string" and svc.summary or "",
            html_url = type(svc.html_url) == "string" and svc.html_url or nil,
        },
        escalation_policy = ep and normalize_ref(ep) or nil,
        priority = pri and {
            id = type(pri.id) == "string" and pri.id or "",
            name = type(pri.name) == "string" and pri.name or (type(pri.summary) == "string" and pri.summary or nil),
        } or nil,
        assignments = assignments,
    }
end

local function normalize_note(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(r.id or ""),
        content = type(r.content) == "string" and r.content or "",
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        user = normalize_ref(r.user),
    }
end

local function normalize_log_entry(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(r.id or ""),
        type = type(r.type) == "string" and r.type or "",
        summary = type(r.summary) == "string" and r.summary or "",
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        agent = normalize_ref(r.agent),
    }
end

local function normalize_oncall(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        escalation_level = tonumber(r.escalation_level) or 1,
        start_time = type(r.start) == "string" and r.start or nil,
        end_time = type(r["end"]) == "string" and r["end"] or nil,
        user = normalize_ref(r.user),
        schedule = normalize_ref(r.schedule),
        escalation_policy = normalize_ref(r.escalation_policy),
    }
end

local function normalize_service(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(r.id or ""),
        name = tostring(r.name or r.summary or ""),
        description = type(r.description) == "string" and r.description or nil,
        status = type(r.status) == "string" and r.status or nil,
        html_url = type(r.html_url) == "string" and r.html_url or nil,
        escalation_policy = normalize_ref(r.escalation_policy),
    }
end

local function normalize_escalation_policy(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local services: { any } = {}
    if type(r.services) == "table" then
        for _, s in ipairs(r.services :: { any }) do
            local ref = normalize_ref(s)
            if ref then services[#services + 1] = ref end
        end
    end
    return {
        id = tostring(r.id or ""),
        name = tostring(r.name or r.summary or ""),
        description = type(r.description) == "string" and r.description or nil,
        num_loops = tonumber(r.num_loops),
        html_url = type(r.html_url) == "string" and r.html_url or nil,
        services = services,
    }
end

local function normalize_schedule(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(r.id or ""),
        name = tostring(r.name or r.summary or ""),
        description = type(r.description) == "string" and r.description or nil,
        time_zone = type(r.time_zone) == "string" and r.time_zone or nil,
        html_url = type(r.html_url) == "string" and r.html_url or nil,
    }
end

local function normalize_user(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tostring(r.id or ""),
        name = tostring(r.name or r.summary or ""),
        email = type(r.email) == "string" and r.email or nil,
        role = type(r.role) == "string" and r.role or nil,
        time_zone = type(r.time_zone) == "string" and r.time_zone or nil,
        job_title = type(r.job_title) == "string" and r.job_title or nil,
        html_url = type(r.html_url) == "string" and r.html_url or nil,
    }
end

local function normalize_maintenance_window(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local services: { any } = {}
    if type(r.services) == "table" then
        for _, s in ipairs(r.services :: { any }) do
            local ref = normalize_ref(s)
            if ref then services[#services + 1] = ref end
        end
    end
    return {
        id = tostring(r.id or ""),
        description = type(r.description) == "string" and r.description or "",
        start_time = type(r.start_time) == "string" and r.start_time or nil,
        end_time = type(r.end_time) == "string" and r.end_time or nil,
        html_url = type(r.html_url) == "string" and r.html_url or nil,
        services = services,
        created_by = normalize_ref(r.created_by),
    }
end

-- Verifies that an incident belongs to an allowed service before exposing notes or mutating.
local function verify_incident_service_allowed(conn: any, incident_id: string, deadline: string?): (any?, error?)
    if not conn.has_service_allowlist then return nil, nil end
    local res, err = M._api.get_incident(conn, incident_id, deadline)
    if not res then return nil, err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_object((res.data :: { [string]: any }).incident) then
        return invalid_shape(res.status_code, "incident object"), nil
    end
    local inc = normalize_incident((res.data :: { [string]: any }).incident)
    local allow_err = require_service_allowed(conn, inc.service.id)
    if allow_err then return nil, allow_err end
    return { success = true, incident = inc }, nil
end

-- Uses GET /abilities which works for BOTH account-level REST API keys and user-level tokens.
function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_abilities(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then
        return {
            success = false,
            error = tostring(res.error or "PagerDuty test_connection failed"),
        }, nil
    end
    if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any }).abilities) then
        return {
            success = false,
            error = "PagerDuty API returned unexpected response shape for /abilities",
        }, nil
    end
    local abilities = (res.data :: { [string]: any }).abilities :: { any }
    local resolved_origin = url_guard.resolve_origin(conn.region) or url_guard.DEFAULT_ORIGIN
    local out: { [string]: any } = {
        success = true,
        details = {
            api_origin = resolved_origin,
            region = conn.region,
            abilities_count = #abilities,
            access_mode = conn.access_mode,
            has_from_email = conn.from_email ~= "",
            allowed_service_ids = conn.allowed_service_ids,
        },
    }
    if conn.access_mode == "read_write" and conn.from_email == "" then
        out.warnings = {
            {
                reason = "missing_default_from_email",
                message = "Connection is in read_write mode without a default from_email; write calls must pass from_email explicitly.",
            },
        }
    end
    return out, nil
end

local DISCOVERY_KINDS: { { type_name: string, api_key: string, fetcher: string } } = {
    { type_name = "pagerduty_service", api_key = "services", fetcher = "list_services" },
    { type_name = "pagerduty_escalation_policy", api_key = "escalation_policies", fetcher = "list_escalation_policies" },
    { type_name = "pagerduty_schedule", api_key = "schedules", fetcher = "list_schedules" },
}

local function normalize_discovery_type(raw: string): string?
    local t = string.lower(raw)
    if t == "pagerduty_service" or t == "service" or t == "services" then
        return "pagerduty_service"
    elseif t == "pagerduty_escalation_policy" or t == "escalation_policy" or t == "escalation_policies" then
        return "pagerduty_escalation_policy"
    elseif t == "pagerduty_schedule" or t == "schedule" or t == "schedules" then
        return "pagerduty_schedule"
    end
    return nil
end

local function parse_discovery_cursor(raw: string): (number?, number?, number?)
    local k_s, o_s, s_s = raw:match("^k=(%d+):o=(%d+):s=(%d+)$")
    if not k_s or not o_s or not s_s then return nil, nil, nil end
    local k, o, s = tonumber(k_s), tonumber(o_s), tonumber(s_s)
    if not k or not o or not s or k < 1 or o < 0 or s < 0 then return nil, nil, nil end
    return math.floor(k), math.floor(o), math.floor(s)
end

local function format_discovery_cursor(k: number, o: number, s: number): string
    return string.format("k=%d:o=%d:s=%d", k, o, s)
end

local function discovery_row_from_raw(type_name: string, raw: any, caps: { string }): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    if type_name == "pagerduty_service" then
        local s = normalize_service(raw)
        if s.id == "" then return nil end
        return {
            type = "pagerduty_service",
            id = s.id,
            key = s.id,
            name = s.name ~= "" and s.name or s.id,
            description = s.description,
            url = s.html_url,
            selectable = true,
            capabilities = caps,
            metadata = {
                status = s.status,
                escalation_policy_id = s.escalation_policy and s.escalation_policy.id or nil,
            },
        }
    elseif type_name == "pagerduty_escalation_policy" then
        local ep = normalize_escalation_policy(raw)
        if ep.id == "" then return nil end
        return {
            type = "pagerduty_escalation_policy",
            id = ep.id,
            key = ep.id,
            name = ep.name ~= "" and ep.name or ep.id,
            description = ep.description,
            url = ep.html_url,
            selectable = true,
            capabilities = { "read" },
            metadata = {
                num_loops = ep.num_loops,
            },
        }
    else
        local sc = normalize_schedule(raw)
        if sc.id == "" then return nil end
        return {
            type = "pagerduty_schedule",
            id = sc.id,
            key = sc.id,
            name = sc.name ~= "" and sc.name or sc.id,
            description = sc.description,
            url = sc.html_url,
            selectable = true,
            capabilities = { "read", "source" },
            metadata = {
                time_zone = sc.time_zone,
            },
        }
    end
end

local function resource_matches_query(row: { [string]: any }, q_lower: string): boolean
    if q_lower == "" then return true end
    if string.lower(tostring(row.id or "")):find(q_lower, 1, true) ~= nil then return true end
    if string.lower(tostring(row.name or "")):find(q_lower, 1, true) ~= nil then return true end
    if type(row.description) == "string" and string.lower(row.description):find(q_lower, 1, true) ~= nil then
        return true
    end
    return false
end

-- Conforms strictly to kickside.connection:connection.discover_resources schema
-- (additionalProperties: false -> ONLY { success, resources?, next_cursor?, error? }).
-- Single connection load, lossless pagination across services, escalation_policies,
-- and schedules with in-page skip offset when q or allowed_service_ids hits limit mid-page.
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local selected_kinds: { { type_name: string, api_key: string, fetcher: string } } = {}
    local filter_type_raw = trim(a.type)
    local explicit_type = false
    if filter_type_raw ~= "" then
        local canonical = normalize_discovery_type(filter_type_raw)
        if not canonical then
            return { success = true, resources = {} }, nil
        end
        explicit_type = true
        for _, spec in ipairs(DISCOVERY_KINDS) do
            if spec.type_name == canonical then
                selected_kinds[#selected_kinds + 1] = spec
            end
        end
    else
        for _, spec in ipairs(DISCOVERY_KINDS) do
            selected_kinds[#selected_kinds + 1] = spec
        end
    end

    local q_raw = trim(a.q)
    local q_lower = string.lower(q_raw)
    local limit = clamp_number(a.limit, 100, 1, 1000)

    local kind_idx = 1
    local api_offset = 0
    local skip = 0
    local cursor_str = trim(a.cursor)
    if cursor_str ~= "" then
        local ck, co, cs = parse_discovery_cursor(cursor_str)
        if not ck or ck > #selected_kinds then
            return { success = false, error = "Invalid PagerDuty discovery cursor" }, nil
        end
        if (co :: number) >= MAX_PAGINATION_WINDOW then
            return { success = false, error = "PagerDuty discovery pagination_limit_exceeded: offset must be < 10000" }, nil
        end
        kind_idx = ck :: number
        api_offset = co :: number
        skip = cs :: number
    end

    local svc_caps: { string } = conn.access_mode == "read_write"
        and { "read", "write", "source" }
        or { "read", "source" }

    local resources: { any } = {}
    local pages_fetched = 0
    local succeeded = 0
    local forbidden_count = 0
    local last_403_err: string? = nil

    while kind_idx <= #selected_kinds do
        if pages_fetched >= MAX_DISCOVERY_PAGES then
            return {
                success = true,
                resources = resources,
                next_cursor = format_discovery_cursor(kind_idx, api_offset, skip),
            }, nil
        end

        if api_offset >= MAX_PAGINATION_WINDOW then
            return {
                success = false,
                error = "PagerDuty discovery pagination_limit_exceeded: offset reached 10000 limit",
            }, nil
        end

        local spec = selected_kinds[kind_idx]
        local fetcher_fn = (M._api :: { [string]: any })[spec.fetcher]
        local fetch_limit = math.min(100, MAX_PAGINATION_WINDOW - api_offset)
        local res, f_err = fetcher_fn(conn, {
            query = q_raw ~= "" and q_raw or nil,
            limit = fetch_limit,
            offset = api_offset,
        }, deadline)
        if not res then return nil, f_err end
        pages_fetched = pages_fetched + 1

        if not res.success then
            if res.status_code == 403 and not explicit_type then
                forbidden_count = forbidden_count + 1
                last_403_err = tostring(res.error or ("Forbidden discovering " .. spec.api_key))
                kind_idx = kind_idx + 1
                api_offset = 0
                skip = 0
            else
                return {
                    success = false,
                    error = tostring(res.error or ("Failed to discover PagerDuty " .. spec.api_key)),
                }, nil
            end
        else
            if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any })[spec.api_key]) then
                return {
                    success = false,
                    error = "PagerDuty API returned unexpected response shape while discovering " .. spec.api_key,
                }, nil
            end
            succeeded = succeeded + 1
            local dt = res.data :: { [string]: any }
            local rows = dt[spec.api_key] :: { any }
            local more = dt.more == true

            for i = skip + 1, #rows do
                local raw_row = rows[i]
                local item = discovery_row_from_raw(spec.type_name, raw_row, svc_caps)
                if item then
                    local allowed = spec.type_name ~= "pagerduty_service" or service_is_allowed(conn, item.id)
                    if allowed and resource_matches_query(item, q_lower) then
                        if #resources >= limit then
                            return {
                                success = true,
                                resources = resources,
                                next_cursor = format_discovery_cursor(kind_idx, api_offset, i - 1),
                            }, nil
                        end
                        resources[#resources + 1] = item
                    end
                end
            end

            -- Finished all rows in this API page.
            if more and #rows > 0 then
                api_offset = api_offset + #rows
                skip = 0
                if api_offset >= MAX_PAGINATION_WINDOW then
                    return {
                        success = false,
                        error = "PagerDuty discovery pagination_limit_exceeded: result set exceeds 10000 items",
                    }, nil
                end
                if #resources >= limit then
                    return {
                        success = true,
                        resources = resources,
                        next_cursor = format_discovery_cursor(kind_idx, api_offset, 0),
                    }, nil
                end
            else
                kind_idx = kind_idx + 1
                api_offset = 0
                skip = 0
                if #resources >= limit and kind_idx <= #selected_kinds then
                    return {
                        success = true,
                        resources = resources,
                        next_cursor = format_discovery_cursor(kind_idx, 0, 0),
                    }, nil
                end
            end
        end
    end

    if succeeded == 0 and forbidden_count > 0 then
        return {
            success = false,
            error = last_403_err or "PagerDuty API token lacks read permissions to discover resources (HTTP 403)",
        }, nil
    end

    return {
        success = true,
        resources = resources,
    }, nil
end

function M.list_incidents(
    connection_id: any,
    args: any?,
    deadline: string?,
    internal_opts: { include_cursor_meta?: boolean }?
): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local statuses, st_err = parse_enum_list(a.statuses, VALID_STATUSES, "statuses")
    if st_err then return nil, st_err end
    local urgencies, ur_err = parse_enum_list(a.urgencies, VALID_URGENCIES, "urgencies")
    if ur_err then return nil, ur_err end

    local requested_sids, sid_err = parse_id_list(a.service_ids, "service_ids")
    if sid_err then return nil, sid_err end

    local effective_sids: { string }? = requested_sids
    if conn.has_service_allowlist then
        if requested_sids and #requested_sids > 0 then
            for _, sid in ipairs(requested_sids) do
                local allow_err = require_service_allowed(conn, sid)
                if allow_err then return nil, allow_err end
            end
        else
            effective_sids = conn.allowed_service_ids
        end
    end

    local date_range: string? = nil
    if a.date_range ~= nil and trim(a.date_range) ~= "" then
        local dr = string.lower(trim(a.date_range))
        if dr ~= "all" then
            return nil, invalid("date_range only supports 'all'")
        end
        date_range = "all"
    end

    local since_str: string? = nil
    if a.since ~= nil and trim(a.since) ~= "" then
        local _, s, s_err = parse_rfc3339_time(a.since, "since")
        if s_err then return nil, s_err end
        since_str = s
    end
    local until_str: string? = nil
    if a["until"] ~= nil and trim(a["until"]) ~= "" then
        local _, u, u_err = parse_rfc3339_time(a["until"], "until")
        if u_err then return nil, u_err end
        until_str = u
    end
    if date_range == "all" and (since_str ~= nil or until_str ~= nil) then
        return nil, invalid("date_range='all' cannot be combined with since or until")
    end

    local limit, offset, pg_err = parse_pagination(a, 25)
    if pg_err then return nil, pg_err end
    local sort_by = trim(a.sort_by)

    local res, r_err = M._api.list_incidents(conn, {
        statuses = statuses,
        urgencies = urgencies,
        service_ids = effective_sids,
        date_range = date_range,
        since = since_str,
        ["until"] = until_str,
        sort_by = sort_by ~= "" and sort_by or nil,
        limit = limit,
        offset = offset,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any }).incidents) then
        return invalid_shape(res.status_code, "incidents array"), nil
    end

    local dt = res.data :: { [string]: any }
    local rows = dt.incidents :: { any }
    local out: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local inc = normalize_incident(row)
            if service_is_allowed(conn, inc.service.id) then
                out[#out + 1] = inc
            end
        end
    end

    local result: { [string]: any } = {
        success = true,
        incidents = out,
        limit = tonumber(dt.limit) or limit,
        offset = tonumber(dt.offset) or offset,
        more = dt.more == true,
        total = tonumber(dt.total),
    }
    if type(internal_opts) == "table" and (internal_opts :: { include_cursor_meta?: boolean }).include_cursor_meta == true then
        result.raw_count = #rows
    end
    return result, nil
end

function M.get_incident(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local incident_id, id_err = url_guard.validate_id(a.incident_id, "incident_id")
    if not incident_id then return nil, id_err end

    local res, r_err = M._api.get_incident(conn, incident_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_object((res.data :: { [string]: any }).incident) then
        return invalid_shape(res.status_code, "incident object"), nil
    end

    local inc = normalize_incident((res.data :: { [string]: any }).incident)
    local allow_err = require_service_allowed(conn, inc.service.id)
    if allow_err then return nil, allow_err end

    local notes_out: { any } = {}
    local log_entries_out: { any } = {}
    local warnings: { string } = {}

    local n_res, n_err = M._api.list_incident_notes(conn, incident_id :: string, deadline)
    if n_err then return nil, n_err end
    if type(n_res) == "table" and n_res.success == true then
        if not is_json_object(n_res.data) or not is_json_array((n_res.data :: { [string]: any }).notes) then
            return invalid_shape(n_res.status_code, "notes array"), nil
        end
        for _, row in ipairs((n_res.data :: { [string]: any }).notes :: { any }) do
            if type(row) == "table" then
                notes_out[#notes_out + 1] = normalize_note(row)
            end
        end
    elseif type(n_res) == "table" and (n_res.status_code == 403 or n_res.status_code == 404) then
        warnings[#warnings + 1] = "notes_unavailable (HTTP " .. tostring(n_res.status_code) .. ")"
    else
        return n_res, nil
    end

    local l_res, l_err = M._api.list_incident_log_entries(conn, incident_id :: string, 10, deadline)
    if l_err then return nil, l_err end
    if type(l_res) == "table" and l_res.success == true then
        if not is_json_object(l_res.data) or not is_json_array((l_res.data :: { [string]: any }).log_entries) then
            return invalid_shape(l_res.status_code, "log_entries array"), nil
        end
        for _, row in ipairs((l_res.data :: { [string]: any }).log_entries :: { any }) do
            if type(row) == "table" then
                log_entries_out[#log_entries_out + 1] = normalize_log_entry(row)
            end
        end
    elseif type(l_res) == "table" and (l_res.status_code == 403 or l_res.status_code == 404) then
        warnings[#warnings + 1] = "log_entries_unavailable (HTTP " .. tostring(l_res.status_code) .. ")"
    else
        return l_res, nil
    end

    local result: { [string]: any } = {
        success = true,
        incident = inc,
        notes = notes_out,
        log_entries = log_entries_out,
    }
    if #warnings > 0 then
        result.warnings = warnings
    end
    return result, nil
end

function M.list_incident_notes(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local incident_id, id_err = url_guard.validate_id(a.incident_id, "incident_id")
    if not incident_id then return nil, id_err end

    local check, c_err = verify_incident_service_allowed(conn, incident_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local res, r_err = M._api.list_incident_notes(conn, incident_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any }).notes) then
        return invalid_shape(res.status_code, "notes array"), nil
    end
    local out: { any } = {}
    for _, row in ipairs((res.data :: { [string]: any }).notes :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_note(row)
        end
    end
    return {
        success = true,
        incident_id = incident_id,
        notes = out,
    }, nil
end

function M.list_log_entries(
    connection_id: any,
    args: any?,
    deadline: string?,
    internal_opts: { include_cursor_meta?: boolean }?
): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local requested_sids, sid_err = parse_id_list(a.service_ids, "service_ids")
    if sid_err then return nil, sid_err end
    local req_sid_set: { [string]: boolean }? = nil
    if requested_sids and #requested_sids > 0 then
        req_sid_set = {}
        for _, sid in ipairs(requested_sids) do
            local allow_err = require_service_allowed(conn, sid)
            if allow_err then return nil, allow_err end
            (req_sid_set :: { [string]: boolean })[sid] = true
        end
    end

    local since_str: string? = nil
    if a.since ~= nil and trim(a.since) ~= "" then
        local _, s, s_err = parse_rfc3339_time(a.since, "since")
        if s_err then return nil, s_err end
        since_str = s
    end
    local until_str: string? = nil
    if a["until"] ~= nil and trim(a["until"]) ~= "" then
        local _, u, u_err = parse_rfc3339_time(a["until"], "until")
        if u_err then return nil, u_err end
        until_str = u
    end

    local limit, offset, pg_err = parse_pagination(a, 25)
    if pg_err then return nil, pg_err end

    local include_list = type(a.include) == "table" and (a.include :: { string }) or { "incidents" }
    local res, r_err = M._api.list_log_entries(conn, {
        since = since_str,
        ["until"] = until_str,
        is_overview = a.is_overview ~= false,
        include = include_list,
        limit = limit,
        offset = offset,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any }).log_entries) then
        return invalid_shape(res.status_code, "log_entries array"), nil
    end

    local dt = res.data :: { [string]: any }
    local rows = dt.log_entries :: { any }
    local out: { any } = {}
    local raw_max_created_at: string? = nil
    local raw_max_norm = ""
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local rt = row :: { [string]: any }
            -- Track pre-filter raw max_created_at across ALL rows before allowlist/stub
            -- filtering (timestamps leak zero disallowed incident data).
            if type(rt.created_at) == "string" and trim(rt.created_at) ~= "" then
                local parsed_ts = parse_rfc3339_time(rt.created_at, "created_at")
                if parsed_ts then
                    local norm = (parsed_ts :: any):utc():format("2006-01-02T15:04:05.000000000Z")
                    if norm > raw_max_norm then
                        raw_max_norm = norm
                        raw_max_created_at = norm
                    end
                end
            end
            local entry = normalize_log_entry(rt)
            local raw_inc = type(rt.incident) == "table" and (rt.incident :: { [string]: any }) or nil
            -- Detect expanded incident objects (from include[]=incidents) vs minimal reference stubs.
            local expanded_inc: { [string]: any }? = nil
            if raw_inc and type(raw_inc.id) == "string" and raw_inc.id ~= ""
                and type(raw_inc.status) == "string" and raw_inc.status ~= ""
                and type(raw_inc.service) == "table" then
                expanded_inc = normalize_incident(raw_inc)
            end

            local keep = true
            if expanded_inc then
                local sid = (expanded_inc.service :: { [string]: any }).id
                if not service_is_allowed(conn, sid) then
                    keep = false
                elseif req_sid_set and not (req_sid_set :: { [string]: boolean })[sid] then
                    keep = false
                end
            elseif conn.has_service_allowlist or req_sid_set then
                -- Fail closed: do not expose entries whose service cannot be verified against allowlist/filter.
                keep = false
            end

            if keep then
                if expanded_inc then
                    entry.incident = expanded_inc
                end
                out[#out + 1] = entry
            end
        end
    end

    local result: { [string]: any } = {
        success = true,
        log_entries = out,
        limit = tonumber(dt.limit) or limit,
        offset = tonumber(dt.offset) or offset,
        more = dt.more == true,
    }
    if type(internal_opts) == "table" and (internal_opts :: { include_cursor_meta?: boolean }).include_cursor_meta == true then
        result.raw_count = #rows
        if raw_max_created_at ~= nil then
            result.max_created_at = raw_max_created_at
        end
    end
    return result, nil
end

function M.list_oncalls(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local sched_ids, sc_err = parse_id_list(a.schedule_ids, "schedule_ids")
    if sc_err then return nil, sc_err end
    local ep_ids, ep_err = parse_id_list(a.escalation_policy_ids, "escalation_policy_ids")
    if ep_err then return nil, ep_err end

    local since_str: string? = nil
    if a.since ~= nil and trim(a.since) ~= "" then
        local _, s, s_err = parse_rfc3339_time(a.since, "since")
        if s_err then return nil, s_err end
        since_str = s
    end
    local until_str: string? = nil
    if a["until"] ~= nil and trim(a["until"]) ~= "" then
        local _, u, u_err = parse_rfc3339_time(a["until"], "until")
        if u_err then return nil, u_err end
        until_str = u
    end

    local limit, offset, pg_err = parse_pagination(a, 25)
    if pg_err then return nil, pg_err end

    local res, r_err = M._api.list_oncalls(conn, {
        schedule_ids = sched_ids,
        escalation_policy_ids = ep_ids,
        since = since_str,
        ["until"] = until_str,
        earliest = a.earliest == true,
        limit = limit,
        offset = offset,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any }).oncalls) then
        return invalid_shape(res.status_code, "oncalls array"), nil
    end
    local dt = res.data :: { [string]: any }
    local out: { any } = {}
    for _, row in ipairs(dt.oncalls :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_oncall(row)
        end
    end
    return {
        success = true,
        oncalls = out,
        limit = tonumber(dt.limit) or limit,
        offset = tonumber(dt.offset) or offset,
        more = dt.more == true,
    }, nil
end

function M.list_services(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit, offset, pg_err = parse_pagination(a, 25)
    if pg_err then return nil, pg_err end
    local query = trim(a.query)

    local res, r_err = M._api.list_services(conn, {
        query = query ~= "" and query or nil,
        limit = limit,
        offset = offset,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any }).services) then
        return invalid_shape(res.status_code, "services array"), nil
    end
    local dt = res.data :: { [string]: any }
    local out: { any } = {}
    for _, row in ipairs(dt.services :: { any }) do
        if type(row) == "table" then
            local svc = normalize_service(row)
            if service_is_allowed(conn, svc.id) then
                out[#out + 1] = svc
            end
        end
    end
    return {
        success = true,
        services = out,
        limit = tonumber(dt.limit) or limit,
        offset = tonumber(dt.offset) or offset,
        more = dt.more == true,
    }, nil
end

function M.list_escalation_policies(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit, offset, pg_err = parse_pagination(a, 25)
    if pg_err then return nil, pg_err end
    local query = trim(a.query)

    local res, r_err = M._api.list_escalation_policies(conn, {
        query = query ~= "" and query or nil,
        limit = limit,
        offset = offset,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any }).escalation_policies) then
        return invalid_shape(res.status_code, "escalation_policies array"), nil
    end
    local dt = res.data :: { [string]: any }
    local out: { any } = {}
    for _, row in ipairs(dt.escalation_policies :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_escalation_policy(row)
        end
    end
    return {
        success = true,
        escalation_policies = out,
        limit = tonumber(dt.limit) or limit,
        offset = tonumber(dt.offset) or offset,
        more = dt.more == true,
    }, nil
end

function M.list_schedules(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit, offset, pg_err = parse_pagination(a, 25)
    if pg_err then return nil, pg_err end
    local query = trim(a.query)

    local res, r_err = M._api.list_schedules(conn, {
        query = query ~= "" and query or nil,
        limit = limit,
        offset = offset,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any }).schedules) then
        return invalid_shape(res.status_code, "schedules array"), nil
    end
    local dt = res.data :: { [string]: any }
    local out: { any } = {}
    for _, row in ipairs(dt.schedules :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_schedule(row)
        end
    end
    return {
        success = true,
        schedules = out,
        limit = tonumber(dt.limit) or limit,
        offset = tonumber(dt.offset) or offset,
        more = dt.more == true,
    }, nil
end

function M.list_users(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local limit, offset, pg_err = parse_pagination(a, 25)
    if pg_err then return nil, pg_err end
    local query = trim(a.query)

    local res, r_err = M._api.list_users(conn, {
        query = query ~= "" and query or nil,
        limit = limit,
        offset = offset,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_array((res.data :: { [string]: any }).users) then
        return invalid_shape(res.status_code, "users array"), nil
    end
    local dt = res.data :: { [string]: any }
    local out: { any } = {}
    for _, row in ipairs(dt.users :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_user(row)
        end
    end
    return {
        success = true,
        users = out,
        limit = tonumber(dt.limit) or limit,
        offset = tonumber(dt.offset) or offset,
        more = dt.more == true,
    }, nil
end

-- ─── Write operations (ACCESS.WRITE + read_write + From: email + allowlist) ───

function M.trigger_incident(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local service_id, s_err = url_guard.validate_id(a.service_id, "service_id")
    if not service_id then return nil, s_err end
    local allow_err = require_service_allowed(conn, service_id)
    if allow_err then return nil, allow_err end

    local title = trim(a.title)
    if title == "" or #title > 1024 then
        return nil, invalid("title is required and must be at most 1024 characters")
    end

    local from_email, f_err = resolve_from_email(conn, a.from_email)
    if not from_email then return nil, f_err end

    local inc_payload: { [string]: any } = {
        type = "incident",
        title = title,
        service = {
            id = service_id,
            type = "service_reference",
        },
    }

    if a.urgency ~= nil and trim(a.urgency) ~= "" then
        local u = string.lower(trim(a.urgency))
        if not VALID_URGENCIES[u] then
            return nil, invalid("urgency must be 'high' or 'low'")
        end
        inc_payload.urgency = u
    end

    if a.body ~= nil and trim(a.body) ~= "" then
        local body_text = trim(a.body)
        if #body_text > 16384 then
            return nil, invalid("body must be at most 16384 characters")
        end
        inc_payload.body = {
            type = "incident_body",
            details = body_text,
        }
    end

    if a.incident_key ~= nil and trim(a.incident_key) ~= "" then
        local ik = trim(a.incident_key)
        if #ik > 255 or ik:find("[%c]") then
            return nil, invalid("incident_key must be at most 255 printable characters")
        end
        inc_payload.incident_key = ik
    end

    if a.escalation_policy_id ~= nil and trim(a.escalation_policy_id) ~= "" then
        local ep_id, ep_err = url_guard.validate_id(a.escalation_policy_id, "escalation_policy_id")
        if not ep_id then return nil, ep_err end
        inc_payload.escalation_policy = {
            id = ep_id,
            type = "escalation_policy_reference",
        }
    end

    if a.priority_id ~= nil and trim(a.priority_id) ~= "" then
        local pri_id, p_err = url_guard.validate_id(a.priority_id, "priority_id")
        if not pri_id then return nil, p_err end
        inc_payload.priority = {
            id = pri_id,
            type = "priority_reference",
        }
    end

    local res, r_err = M._api.trigger_incident(conn, { incident = inc_payload }, from_email :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_object((res.data :: { [string]: any }).incident) then
        return invalid_shape(res.status_code, "incident object", true), nil
    end
    return {
        success = true,
        incident = normalize_incident((res.data :: { [string]: any }).incident),
    }, nil
end

function M.acknowledge_incident(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local incident_id, id_err = url_guard.validate_id(a.incident_id, "incident_id")
    if not incident_id then return nil, id_err end
    local from_email, f_err = resolve_from_email(conn, a.from_email)
    if not from_email then return nil, f_err end

    local check, c_err = verify_incident_service_allowed(conn, incident_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local res, r_err = M._api.update_incident(conn, incident_id :: string, {
        incident = {
            type = "incident_reference",
            status = "acknowledged",
        },
    }, from_email :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_object((res.data :: { [string]: any }).incident) then
        return invalid_shape(res.status_code, "incident object", true), nil
    end
    return {
        success = true,
        incident = normalize_incident((res.data :: { [string]: any }).incident),
    }, nil
end

function M.resolve_incident(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to resolve a PagerDuty incident")
    end
    local incident_id, id_err = url_guard.validate_id(a.incident_id, "incident_id")
    if not incident_id then return nil, id_err end
    local from_email, f_err = resolve_from_email(conn, a.from_email)
    if not from_email then return nil, f_err end

    local resolution = trim(a.resolution)
    if #resolution > 4096 then
        return nil, invalid("resolution note must be at most 4096 characters")
    end

    local check, c_err = verify_incident_service_allowed(conn, incident_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local inc_body: { [string]: any } = {
        type = "incident_reference",
        status = "resolved",
    }
    if resolution ~= "" then
        inc_body.resolution = resolution
    end

    local res, r_err = M._api.update_incident(conn, incident_id :: string, { incident = inc_body }, from_email :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_object((res.data :: { [string]: any }).incident) then
        return invalid_shape(res.status_code, "incident object", true), nil
    end
    return {
        success = true,
        incident = normalize_incident((res.data :: { [string]: any }).incident),
    }, nil
end

function M.reassign_incident(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to reassign a PagerDuty incident")
    end
    local incident_id, id_err = url_guard.validate_id(a.incident_id, "incident_id")
    if not incident_id then return nil, id_err end
    local from_email, f_err = resolve_from_email(conn, a.from_email)
    if not from_email then return nil, f_err end

    local assignee_ids, a_err = parse_id_list(a.assignee_ids, "assignee_ids")
    if a_err then return nil, a_err end
    local has_assignees = assignee_ids ~= nil and #(assignee_ids :: { string }) > 0

    local ep_id: string? = nil
    if a.escalation_policy_id ~= nil and trim(a.escalation_policy_id) ~= "" then
        local valid_ep, ep_err = url_guard.validate_id(a.escalation_policy_id, "escalation_policy_id")
        if not valid_ep then return nil, ep_err end
        ep_id = valid_ep
    end

    local esc_level: number? = nil
    if a.escalation_level ~= nil then
        local lv = tonumber(a.escalation_level)
        if not lv or lv ~= math.floor(lv) or lv < 1 or lv > 100 then
            return nil, invalid("escalation_level must be a positive integer between 1 and 100")
        end
        esc_level = lv
    end

    if not has_assignees and not ep_id and not esc_level then
        return nil, invalid("reassign_incident requires assignee_ids, escalation_policy_id, or escalation_level")
    end
    if has_assignees and (ep_id ~= nil or esc_level ~= nil) then
        return nil, invalid("Specify either assignee_ids or escalation_policy_id/escalation_level, not both")
    end

    local check, c_err = verify_incident_service_allowed(conn, incident_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local inc_body: { [string]: any } = {
        type = "incident_reference",
    }
    if has_assignees then
        local assignments: { any } = {}
        for _, uid in ipairs(assignee_ids :: { string }) do
            assignments[#assignments + 1] = {
                assignee = {
                    id = uid,
                    type = "user_reference",
                },
            }
        end
        inc_body.assignments = assignments
    else
        if ep_id then
            inc_body.escalation_policy = {
                id = ep_id,
                type = "escalation_policy_reference",
            }
        end
        if esc_level then
            inc_body.escalation_level = esc_level
        end
    end

    local res, r_err = M._api.update_incident(conn, incident_id :: string, { incident = inc_body }, from_email :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_object((res.data :: { [string]: any }).incident) then
        return invalid_shape(res.status_code, "incident object", true), nil
    end
    return {
        success = true,
        incident = normalize_incident((res.data :: { [string]: any }).incident),
    }, nil
end

function M.add_incident_note(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local incident_id, id_err = url_guard.validate_id(a.incident_id, "incident_id")
    if not incident_id then return nil, id_err end
    local content = trim(a.content)
    if content == "" or #content > 8192 then
        return nil, invalid("content is required and must be between 1 and 8192 characters")
    end
    local from_email, f_err = resolve_from_email(conn, a.from_email)
    if not from_email then return nil, f_err end

    local check, c_err = verify_incident_service_allowed(conn, incident_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local res, r_err = M._api.add_incident_note(conn, incident_id :: string, content, from_email :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_object((res.data :: { [string]: any }).note) then
        return invalid_shape(res.status_code, "note object", true), nil
    end
    return {
        success = true,
        incident_id = incident_id,
        note = normalize_note((res.data :: { [string]: any }).note),
    }, nil
end

function M.create_maintenance_window(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to create a PagerDuty maintenance window")
    end

    local service_ids, s_err = parse_id_list(a.service_ids, "service_ids")
    if s_err then return nil, s_err end
    if not service_ids or #(service_ids :: { string }) == 0 then
        return nil, invalid("service_ids must be a non-empty array of PagerDuty service IDs")
    end
    for _, sid in ipairs(service_ids :: { string }) do
        local allow_err = require_service_allowed(conn, sid)
        if allow_err then return nil, allow_err end
    end

    local start_t, start_str, st_err = parse_rfc3339_time(a.start_time, "start_time")
    if st_err then return nil, st_err end
    local end_t, end_str, et_err = parse_rfc3339_time(a.end_time, "end_time")
    if et_err then return nil, et_err end
    if (end_t :: any):sub(start_t):seconds() <= 0 then
        return nil, invalid("end_time must be strictly after start_time")
    end

    local description = trim(a.description)
    if description == "" or #description > 2048 then
        return nil, invalid("description is required and must be at most 2048 characters")
    end

    local from_email, f_err = resolve_from_email(conn, a.from_email)
    if not from_email then return nil, f_err end

    local services_refs: { any } = {}
    for _, sid in ipairs(service_ids :: { string }) do
        services_refs[#services_refs + 1] = {
            id = sid,
            type = "service_reference",
        }
    end

    local res, r_err = M._api.create_maintenance_window(conn, {
        maintenance_window = {
            type = "maintenance_window",
            start_time = start_str,
            end_time = end_str,
            description = description,
            services = services_refs,
        },
    }, from_email :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) or not is_json_object((res.data :: { [string]: any }).maintenance_window) then
        return invalid_shape(res.status_code, "maintenance_window object", true), nil
    end
    return {
        success = true,
        maintenance_window = normalize_maintenance_window((res.data :: { [string]: any }).maintenance_window),
    }, nil
end

function M.verify_webhook_signature(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local sig = a.signature_header ~= nil and a.signature_header or a.signature
    local verified, v_err = M._webhook.verify_signature(a.raw_body, sig, conn.webhook_secret)
    if v_err then return nil, v_err end
    return {
        success = true,
        verified = verified,
    }, nil
end

return M

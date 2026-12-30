-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Datadog service enforcing caller actor, component READ/WRITE
-- ACLs, strict NOT_FOUND hiding (preserving transient UNAVAILABLE/INTERNAL),
-- read_only refusal, allowed_tags enforcement across reads & writes, exact 64-bit
-- integer ID preservation, fail-closed 2xx shape checks, two-step test_connection,
-- and lossless paginated multi-type discover_resources.

local security = require("security")
local time = require("time")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api

local DEFAULT_TIMEOUT_SECONDS = 15
local MAX_METRIC_SPAN_SECONDS = 31 * 24 * 3600
local MAX_EVENT_SPAN_SECONDS = 31 * 24 * 3600
local DEFAULT_METRIC_SPAN_SECONDS = 3600
local DEFAULT_EVENT_SPAN_SECONDS = 24 * 3600
local DEFAULT_SLO_HISTORY_SPAN_SECONDS = 7 * 24 * 3600
local MAX_SLO_HISTORY_FETCHES = 10

local VALID_PRIORITIES: { [string]: boolean } = {
    normal = true,
    low = true,
}

local VALID_ALERT_TYPES: { [string]: boolean } = {
    error = true,
    warning = true,
    info = true,
    success = true,
    user_update = true,
    recommendation = true,
    snapshot = true,
}

local VALID_LOG_SORTS: { [string]: boolean } = {
    timestamp = true,
    ["-timestamp"] = true,
}

local VALID_DISCOVERY_TYPES: { [string]: boolean } = {
    datadog_monitor = true,
    datadog_dashboard = true,
    datadog_slo = true,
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
    if not n or n ~= n or n >= math.huge or n <= -math.huge then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return math.floor(n)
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
    if type(v) ~= "number" or v ~= v or v >= math.huge or v <= -math.huge or v ~= math.floor(v) then
        return nil, invalid(key .. " must be an integer")
    end
    if v < min_v or v > max_v then
        return nil, invalid(key .. " must be between " .. tostring(min_v) .. " and " .. tostring(max_v))
    end
    return v, nil
end

-- Exact 64-bit integer ID extraction via math.tointeger -> tostring (never float64 format).
local function exact_id_str(v: any): string
    if v == nil then return "" end
    if type(v) == "number" then
        if v ~= v or v >= math.huge or v <= -math.huge then return "" end
        local i = math.tointeger(v)
        if i ~= nil then return tostring(i) end
        return ""
    end
    return trim(v)
end

local function is_json_array(v: any): boolean
    if type(v) ~= "table" then return false end
    local tbl = v :: { [any]: any }
    local count = 0
    for k, _ in pairs(tbl) do
        if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    return count == #tbl
end

local function is_json_object(v: any): boolean
    if type(v) ~= "table" then return false end
    for k, _ in pairs(v :: { [any]: any }) do
        if type(k) ~= "string" then return false end
    end
    return true
end

local function invalid_shape(status: any, expected: string, written: boolean?): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "Datadog API returned unexpected response shape (expected " .. expected .. ")",
        retryable = written ~= true,
    }
end

local function normalize_tags_list(raw: any): { string }
    local out: { string } = {}
    if type(raw) ~= "table" then return out end
    for _, item in ipairs(raw :: { any }) do
        if type(item) == "string" then
            local t = trim(item)
            if t ~= "" then
                out[#out + 1] = t
            end
        end
    end
    return out
end

local function tags_match_allowed(conn: any, tags: any): boolean
    if not conn.has_tag_allowlist then return true end
    if type(tags) ~= "table" then return false end
    for _, item in ipairs(tags :: { any }) do
        if type(item) == "string" then
            local t = string.lower(trim(item))
            if t ~= "" and conn.allowed_tags_set[t] == true then
                return true
            end
        end
    end
    return false
end

-- Verifies a Datadog scope string (e.g. "env:prod", "env:prod,service:api",
-- "env:prod AND service:api") is strictly bounded within conn.allowed_tags.
-- Rejects wildcards (*), OR/NOT broadening, negations (! / -), grouping parens,
-- disallowed punctuation (| & ; ^ < > = \ ' " `), and any non-tag token.
local function scope_matches_allowed(conn: any, scope: any): boolean
    if not conn.has_tag_allowlist then return true end
    if type(scope) ~= "string" then return false end
    local s = trim(scope)
    if s == "" or s == "*" then return false end
    if s:find("[%*%(%)!~|&;%^<>=\\%'\"`]") then return false end
    local normalized = s:gsub(",", " ")
    local matched = false
    for tok in normalized:gmatch("%S+") do
        local low = string.lower(tok)
        if low == "or" or low == "not" then
            return false
        end
        if low:sub(1, 1) == "-" then
            return false
        end
        if low ~= "and" then
            local valid_tag = url_guard.validate_tag(tok, "scope tag")
            if not valid_tag then
                return false
            end
            if conn.allowed_tags_set[valid_tag] == true then
                matched = true
            end
        end
    end
    return matched
end

-- Splits a Datadog metric query into top-level comma-separated segments
-- (at paren_depth == 0 and brace_depth == 0, outside quotes) while verifying
-- balanced {}, (), and terminated single/double quotes.
local function split_metric_segments(query: string): { string }?
    local segments: { string } = {}
    local start_idx = 1
    local paren_depth = 0
    local brace_depth = 0
    local quote_char: string? = nil
    local i = 1
    local len = #query
    while i <= len do
        local ch = query:sub(i, i)
        if quote_char then
            if ch == "\\" then
                if i == len then return nil end
                i = i + 2
            elseif ch == quote_char then
                quote_char = nil
                i = i + 1
            else
                i = i + 1
            end
        else
            if ch == "'" or ch == '"' then
                quote_char = ch
            elseif ch == "(" then
                paren_depth = paren_depth + 1
            elseif ch == ")" then
                paren_depth = paren_depth - 1
                if paren_depth < 0 then return nil end
            elseif ch == "{" then
                brace_depth = brace_depth + 1
                if brace_depth > 1 then return nil end
            elseif ch == "}" then
                brace_depth = brace_depth - 1
                if brace_depth < 0 then return nil end
            elseif ch == "," and paren_depth == 0 and brace_depth == 0 then
                local seg = trim(query:sub(start_idx, i - 1))
                if seg == "" then return nil end
                segments[#segments + 1] = seg
                start_idx = i + 1
            end
            i = i + 1
        end
    end
    if quote_char or paren_depth ~= 0 or brace_depth ~= 0 then
        return nil
    end
    local tail = trim(query:sub(start_idx))
    if tail == "" then return nil end
    segments[#segments + 1] = tail
    return segments
end

local function strip_quoted_literals(s: string): string
    local out: { string } = {}
    local quote_char: string? = nil
    local i = 1
    local len = #s
    while i <= len do
        local ch = s:sub(i, i)
        if quote_char then
            if ch == "\\" then
                i = i + 2
            elseif ch == quote_char then
                quote_char = nil
                i = i + 1
            else
                i = i + 1
            end
        else
            if ch == "'" or ch == '"' then
                quote_char = ch
                out[#out + 1] = " "
            else
                out[#out + 1] = ch
            end
            i = i + 1
        end
    end
    return table.concat(out)
end

local function strip_safe_postfix_modifier(residual: string, name: string): string
    return (residual:gsub("%." .. name .. "%s*%(([^%)]*)%)", function(inner: string): string
        if inner:find(":", 1, true) or inner:find("[A-Za-z_][A-Za-z0-9_]*%.[A-Za-z_]") then
            return "." .. name .. "(" .. inner .. ")"
        end
        return ""
    end))
end

local function metric_segment_matches_allowed(conn: any, seg: string): boolean
    local bad_by = false
    local stripped = seg:gsub("([%s%)%}])[Bb][Yy]%s*{([^}]*)}", function(prefix: string, inner: string): string
        local trimmed = trim(inner)
        if trimmed == "" or not trimmed:match("^[A-Za-z0-9_%-%.,%s]+$") then
            bad_by = true
        end
        return prefix
    end)
    if bad_by then return false end

    local selector_count = 0
    for inner in stripped:gmatch("{([^}]*)}") do
        selector_count = selector_count + 1
        if not scope_matches_allowed(conn, inner) then
            return false
        end
    end
    if selector_count == 0 then return false end

    -- Replace validated `<metric_ref>{<valid_scope>}` terms with a benign placeholder
    -- and reject any stray braces or remaining unscoped metric references.
    local residual = stripped:gsub("[A-Za-z0-9_%.:%-]+%s*{[^}]*}", "METRIC_OK")
    if residual:find("[{}]") then return false end

    residual = strip_quoted_literals(residual)
    residual = strip_safe_postfix_modifier(residual, "as_count")
    residual = strip_safe_postfix_modifier(residual, "as_rate")
    residual = strip_safe_postfix_modifier(residual, "rollup")
    residual = strip_safe_postfix_modifier(residual, "fill")

    if residual:find(":", 1, true) then return false end
    if residual:find("[A-Za-z_][A-Za-z0-9_]*%.[A-Za-z_]") then return false end
    return true
end

-- Verifies every top-level query segment and every metric term inside it is
-- strictly scoped within allowed_tags while permitting Datadog grouping clauses
-- (`by {host,region}`), wrappers (`top(...)`), and postfix modifiers (`.as_count()`,
-- `.as_rate()`, `.rollup(...)`, `.fill(...)`). Rejects any unscoped metric term.
local function metric_query_matches_allowed(conn: any, query: string): boolean
    if not conn.has_tag_allowlist then return true end
    local segments = split_metric_segments(query)
    if not segments or #segments == 0 then return false end
    for _, seg in ipairs(segments) do
        if not metric_segment_matches_allowed(conn, seg) then
            return false
        end
    end
    return true
end

-- Verifies balanced parentheses and terminated double-quoted strings so a
-- caller query cannot break out of the allowed_tags wrapper `(...) AND (<q>)`.
local function has_balanced_log_query_parens(q: string): boolean
    local depth = 0
    local in_quote = false
    local i = 1
    local len = #q
    while i <= len do
        local ch = q:sub(i, i)
        if in_quote then
            if ch == "\\" then
                if i == len then return false end
                i = i + 2
            elseif ch == '"' then
                in_quote = false
                i = i + 1
            else
                i = i + 1
            end
        else
            if ch == '"' then
                in_quote = true
            elseif ch == "(" then
                depth = depth + 1
            elseif ch == ")" then
                depth = depth - 1
                if depth < 0 then return false end
            end
            i = i + 1
        end
    end
    return not in_quote and depth == 0
end

local function scope_log_query(conn: any, raw_query: string?): (string?, error?)
    local q = trim(raw_query)
    if not conn.has_tag_allowlist then
        return (q ~= "" and q or "*"), nil
    end
    local clause = "(" .. table.concat(conn.allowed_tags_list, " OR ") .. ")"
    if q == "" or q == "*" then
        return clause, nil
    end
    if not has_balanced_log_query_parens(q) then
        return nil, invalid("Log search query contains unbalanced parentheses or unterminated quotes")
    end
    return clause .. " AND (" .. q .. ")", nil
end

function M.load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Datadog requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("Datadog connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Datadog connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Datadog connection not found or inaccessible" })
    end

    local cfg = rctx :: { [string]: any }
    local site, api_origin, s_err = url_guard.validate_site(cfg.site)
    if not site or not api_origin then return nil, s_err end

    local api_key = type(cfg.api_key) == "string" and trim(cfg.api_key) or ""
    if api_key == "" then
        return nil, invalid("Datadog connection is missing an api_key")
    end
    local app_key = type(cfg.app_key) == "string" and trim(cfg.app_key) or ""
    if app_key == "" then
        return nil, invalid("Datadog connection is missing an app_key")
    end

    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Connection is configured in read-only mode" })
    end

    local parsed_tags, t_err = url_guard.parse_allowed_tags(cfg.allowed_tags)
    if not parsed_tags then return nil, t_err end
    local pt = parsed_tags :: { set: { [string]: boolean }, list: { string }, has_allowlist: boolean }

    return {
        component_id = connection_id,
        connection_id = connection_id,
        site = site :: string,
        api_origin = api_origin :: string,
        api_key = api_key,
        app_key = app_key,
        access_mode = access_mode,
        allowed_tags_set = pt.set,
        allowed_tags_list = pt.list,
        has_tag_allowlist = pt.has_allowlist,
        timeout_seconds = clamp_number(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

-- ─── Normalizers ────────────────────────────────────────────────────────

local function normalize_monitor(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local creator = type(r.creator) == "table" and (r.creator :: { [string]: any }) or nil
    local opts = type(r.options) == "table" and (r.options :: { [string]: any }) or nil
    local silenced = opts and type(opts.silenced) == "table" and opts.silenced or nil
    return {
        id = exact_id_str(r.id),
        name = type(r.name) == "string" and r.name or "",
        type = type(r.type) == "string" and r.type or "",
        query = type(r.query) == "string" and r.query or "",
        message = type(r.message) == "string" and r.message or "",
        overall_state = type(r.overall_state) == "string" and r.overall_state or "Unknown",
        overall_state_modified = type(r.overall_state_modified) == "string" and r.overall_state_modified or nil,
        priority = tonumber(r.priority),
        tags = normalize_tags_list(r.tags),
        multi = r.multi == true,
        silenced = silenced,
        creator = creator and {
            email = type(creator.email) == "string" and creator.email or nil,
            handle = type(creator.handle) == "string" and creator.handle or nil,
            name = type(creator.name) == "string" and creator.name or nil,
        } or nil,
        created = type(r.created) == "string" and r.created or nil,
        modified = type(r.modified) == "string" and r.modified or nil,
    }
end

local function normalize_event(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = exact_id_str(r.id or r.id_str),
        title = type(r.title) == "string" and r.title or "",
        text = type(r.text) == "string" and r.text or "",
        date_happened = tonumber(r.date_happened),
        alert_type = type(r.alert_type) == "string" and r.alert_type or nil,
        priority = type(r.priority) == "string" and r.priority or nil,
        source = type(r.source) == "string" and r.source or (type(r.source_type_name) == "string" and r.source_type_name or nil),
        host = type(r.host) == "string" and r.host or nil,
        device_name = type(r.device_name) == "string" and r.device_name or nil,
        monitor_id = exact_id_str(r.monitor_id) ~= "" and exact_id_str(r.monitor_id) or nil,
        tags = normalize_tags_list(r.tags),
        url = type(r.url) == "string" and r.url or nil,
        is_aggregate = r.is_aggregate == true,
    }
end

local function normalize_log(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local attr = type(r.attributes) == "table" and (r.attributes :: { [string]: any }) or {}
    return {
        id = type(r.id) == "string" and r.id or exact_id_str(r.id),
        timestamp = type(attr.timestamp) == "string" and attr.timestamp or nil,
        status = type(attr.status) == "string" and attr.status or nil,
        service = type(attr.service) == "string" and attr.service or nil,
        host = type(attr.host) == "string" and attr.host or nil,
        message = type(attr.message) == "string" and attr.message or "",
        tags = normalize_tags_list(attr.tags),
        attributes = type(attr.attributes) == "table" and attr.attributes or nil,
    }
end

local function normalize_downtime(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local attr = type(r.attributes) == "table" and (r.attributes :: { [string]: any }) or {}
    return {
        id = type(r.id) == "string" and r.id or exact_id_str(r.id),
        scope = type(attr.scope) == "string" and attr.scope or "",
        status = type(attr.status) == "string" and attr.status or nil,
        message = type(attr.message) == "string" and attr.message or nil,
        display_timezone = type(attr.display_timezone) == "string" and attr.display_timezone or nil,
        monitor_identifier = type(attr.monitor_identifier) == "table" and attr.monitor_identifier or nil,
        schedule = type(attr.schedule) == "table" and attr.schedule or nil,
        mute_first_recovery_notification = attr.mute_first_recovery_notification == true,
        created = type(attr.created) == "string" and attr.created or nil,
        modified = type(attr.modified) == "string" and attr.modified or nil,
        canceled = type(attr.canceled) == "string" and attr.canceled or nil,
    }
end

local function normalize_slo(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = type(r.id) == "string" and r.id or exact_id_str(r.id),
        name = type(r.name) == "string" and r.name or "",
        description = type(r.description) == "string" and r.description or nil,
        type = type(r.type) == "string" and r.type or nil,
        tags = normalize_tags_list(r.tags),
        thresholds = type(r.thresholds) == "table" and r.thresholds or {},
        target_threshold = tonumber(r.target_threshold),
        warning_threshold = tonumber(r.warning_threshold),
        timeframe = type(r.timeframe) == "string" and r.timeframe or nil,
        created_at = tonumber(r.created_at),
        modified_at = tonumber(r.modified_at),
    }
end

local function normalize_dashboard(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = type(r.id) == "string" and r.id or exact_id_str(r.id),
        title = type(r.title) == "string" and r.title or "",
        description = type(r.description) == "string" and r.description or nil,
        layout_type = type(r.layout_type) == "string" and r.layout_type or nil,
        url = type(r.url) == "string" and r.url or nil,
        author_handle = type(r.author_handle) == "string" and r.author_handle or nil,
        is_read_only = r.is_read_only == true,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        modified_at = type(r.modified_at) == "string" and r.modified_at or nil,
    }
end

local function normalize_incident(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local attr = type(r.attributes) == "table" and (r.attributes :: { [string]: any }) or {}
    return {
        id = type(r.id) == "string" and r.id or exact_id_str(r.id),
        public_id = tonumber(attr.public_id),
        title = type(attr.title) == "string" and attr.title or "",
        severity = type(attr.severity) == "string" and attr.severity or nil,
        state = type(attr.state) == "string" and attr.state or nil,
        customer_impacted = attr.customer_impacted == true,
        customer_impact_scope = type(attr.customer_impact_scope) == "string" and attr.customer_impact_scope or nil,
        created = type(attr.created) == "string" and attr.created or nil,
        modified = type(attr.modified) == "string" and attr.modified or nil,
        resolved = type(attr.resolved) == "string" and attr.resolved or nil,
    }
end

-- ─── Connection lifecycle: test_connection & discover_resources ─────────

local function is_specific_missing_scope_403(err_msg: string): boolean
    local low = string.lower(err_msg)
    if low:find("invalid application key", 1, true)
        or low:find("invalid api key", 1, true)
        or low:find("forbidden", 1, true) and not low:find("scope", 1, true) and not low:find("monitors_read", 1, true) and not low:find("permission", 1, true)
    then
        return false
    end
    if low:find("monitors_read", 1, true) then
        return true
    end
    if (low:find("missing", 1, true) or low:find("requires", 1, true))
        and (low:find("scope", 1, true) or low:find("permission", 1, true))
    then
        return true
    end
    return false
end

-- Two-step verification:
--   1. GET /api/v1/validate -> verifies api_key ({ valid = true })
--   2. GET /api/v1/monitor?page_size=1 -> verifies app_key works
-- Fails closed on 401, generic 403 / invalid app_key, or any non-2xx/malformed payload;
-- warns ONLY when 403 explicitly reports a missing granular scope (e.g. monitors_read).
function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local v_res, v_err = M._api.validate_api_key(conn, deadline)
    if not v_res then return nil, v_err end
    if v_res.success ~= true then
        return {
            success = false,
            error = tostring(v_res.error or "Datadog API key validation failed"),
        }, nil
    end
    if type(v_res.data) ~= "table" or (v_res.data :: { [string]: any }).valid ~= true then
        return {
            success = false,
            error = "Datadog /api/v1/validate did not return valid=true",
        }, nil
    end

    local m_res, m_err = M._api.list_monitors(conn, { page = 0, page_size = 1 }, deadline)
    if not m_res then return nil, m_err end

    local details: { [string]: any } = {
        site = conn.site,
        api_origin = conn.api_origin,
        valid = true,
        access_mode = conn.access_mode,
        allowed_tags = conn.allowed_tags_list,
    }

    if m_res.success == true then
        if not is_json_array(m_res.data) then
            return {
                success = false,
                error = "Datadog /api/v1/monitor returned unexpected non-array payload",
            }, nil
        end
        return {
            success = true,
            details = details,
        }, nil
    end

    local status = tonumber(m_res.status_code) or 0
    local m_err_str = tostring(m_res.error or "Datadog application key check failed")
    if status == 403 and is_specific_missing_scope_403(m_err_str) then
        return {
            success = true,
            details = details,
            warnings = {
                {
                    reason = "missing_scope",
                    message = "API key is valid, but application key is missing monitor read scope: " .. m_err_str,
                },
            },
        }, nil
    end

    return {
        success = false,
        error = m_err_str,
    }, nil
end

-- Single load_connection, lossless paginated discovery across datadog_monitor,
-- datadog_dashboard, and datadog_slo with in-page skip offset, strict
-- { success, resources?, next_cursor?, error? } envelope, and fail-closed
-- behavior on non-403 errors and malformed 2xx payloads.
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    local filter_type, t_err = opt_string(a_tbl, "type", 64)
    if t_err then return nil, t_err end
    if filter_type and not VALID_DISCOVERY_TYPES[filter_type] then
        return nil, invalid("type must be one of: datadog_monitor, datadog_dashboard, datadog_slo")
    end
    local q, q_err = opt_string(a_tbl, "q", 256)
    if q_err then return nil, q_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 1000)
    if l_err then return nil, l_err end
    local raw_cursor, c_err = opt_string(a_tbl, "cursor", 256)
    if c_err then return nil, c_err end

    local start_phase = "m"
    if filter_type == "datadog_dashboard" then
        start_phase = "d"
    elseif filter_type == "datadog_slo" then
        start_phase = "s"
    end
    local phase_skip = 0
    local phase_page = 0

    if raw_cursor then
        local p, skip_str, page_str = (raw_cursor :: string):match("^([mds]):(%d+):(%d+)$")
        if not p then
            return nil, invalid("cursor has invalid format")
        end
        local sk = tonumber(skip_str)
        local pg = tonumber(page_str)
        if not sk or sk < 0 or sk ~= math.floor(sk) or not pg or pg < 0 or pg ~= math.floor(pg) then
            return nil, invalid("cursor has invalid offset or page")
        end
        if filter_type == "datadog_monitor" and p ~= "m" then
            return nil, invalid("cursor does not match type=datadog_monitor")
        end
        if filter_type == "datadog_dashboard" and p ~= "d" then
            return nil, invalid("cursor does not match type=datadog_dashboard")
        end
        if filter_type == "datadog_slo" and p ~= "s" then
            return nil, invalid("cursor does not match type=datadog_slo")
        end
        start_phase = p :: string
        phase_skip = sk
        phase_page = pg
    end

    local function fmt_cursor(phase: string, skip: number, page: number): string
        return phase .. ":" .. tostring(skip) .. ":" .. tostring(page)
    end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local max_items = limit or 100
    local needle = q and string.lower(q) or nil
    local resources: { any } = {}
    local succeeded = 0
    local first_err: string? = nil
    local next_cursor: string? = nil

    local function matches_q(id: string, name: string): boolean
        if not needle then return true end
        return string.lower(name):find(needle, 1, true) ~= nil
            or string.lower(id):find(needle, 1, true) ~= nil
    end

    local mon_caps: { string } = conn.access_mode == "read_write"
        and { "read", "write", "source" }
        or { "read", "source" }

    -- Phase 1: Monitors (GET /api/v1/monitor?page=<p>&page_size=100)
    local want_monitors = (not filter_type or filter_type == "datadog_monitor") and start_phase == "m"
    local want_dashboards = (not filter_type or filter_type == "datadog_dashboard") and (start_phase == "m" or start_phase == "d")
    local want_slos = (not filter_type or filter_type == "datadog_slo")

    if want_monitors then
        local page = phase_page
        local skip = phase_skip
        local done = false
        for step = 1, 10 do
            if #resources >= max_items then break end
            local page_sz = 100
            local m_res, m_err = M._api.list_monitors(conn, { page = page, page_size = page_sz }, deadline)
            if m_err then return nil, m_err end
            if m_res and m_res.success == true then
                if not is_json_array(m_res.data) then
                    return { success = false, error = "Datadog /api/v1/monitor returned non-array payload during discovery" }, nil
                end
                succeeded = succeeded + 1
                local rows = m_res.data :: { any }
                local matched_on_page = 0
                local consumed_on_page = skip
                local has_unemitted = false
                for _, row in ipairs(rows) do
                    if type(row) == "table" then
                        local mon = normalize_monitor(row)
                        if mon.id ~= "" and tags_match_allowed(conn, mon.tags) and matches_q(mon.id, mon.name) then
                            matched_on_page = matched_on_page + 1
                            if matched_on_page > skip then
                                if #resources < max_items then
                                    resources[#resources + 1] = {
                                        type = "datadog_monitor",
                                        id = mon.id,
                                        name = mon.name ~= "" and mon.name or ("Monitor " .. mon.id),
                                        selectable = true,
                                        capabilities = mon_caps,
                                        metadata = {
                                            monitor_type = mon.type,
                                            overall_state = mon.overall_state,
                                            tags = mon.tags,
                                            site = conn.site,
                                        },
                                    }
                                    consumed_on_page = matched_on_page
                                else
                                    has_unemitted = true
                                end
                            end
                        end
                    end
                end
                if has_unemitted then
                    next_cursor = fmt_cursor("m", consumed_on_page, page)
                    break
                end
                skip = 0
                if #rows < page_sz then
                    done = true
                    break
                end
                page = page + 1
                if #resources >= max_items then
                    next_cursor = fmt_cursor("m", 0, page)
                    break
                end
            else
                local status = m_res and tonumber(m_res.status_code) or 0
                local err_msg = m_res and tostring(m_res.error or "Failed to discover Datadog monitors") or "Failed to discover Datadog monitors"
                if step > 1 or page > 0 or skip > 0 or status ~= 403 or filter_type == "datadog_monitor" then
                    return { success = false, error = err_msg }, nil
                end
                first_err = first_err or err_msg
                done = true
                break
            end
        end
        if not done and not next_cursor then
            next_cursor = fmt_cursor("m", 0, page)
        end
        if done and #resources >= max_items then
            if want_dashboards then
                next_cursor = fmt_cursor("d", 0, 0)
            elseif want_slos then
                next_cursor = fmt_cursor("s", 0, 0)
            end
        end
        if next_cursor then
            want_dashboards = false
            want_slos = false
        end
    end

    -- Phase 2: Dashboards (GET /api/v1/dashboard?count=100&start=<offset>)
    if want_dashboards then
        local start_off = start_phase == "d" and phase_page or 0
        local skip = start_phase == "d" and phase_skip or 0
        local done = false
        for step = 1, 10 do
            if #resources >= max_items then break end
            local page_sz = 100
            local d_res, d_err = M._api.list_dashboards(conn, { count = page_sz, start = start_off }, deadline)
            if d_err then return nil, d_err end
            if d_res and d_res.success == true then
                local data = type(d_res.data) == "table" and (d_res.data :: { [string]: any }) or nil
                if not data or not is_json_array(data.dashboards) then
                    return { success = false, error = "Datadog /api/v1/dashboard returned invalid dashboards payload during discovery" }, nil
                end
                succeeded = succeeded + 1
                local rows = data.dashboards :: { any }
                local matched_on_page = 0
                local consumed_on_page = skip
                local has_unemitted = false
                for _, row in ipairs(rows) do
                    if type(row) == "table" then
                        local dash = normalize_dashboard(row)
                        if dash.id ~= "" and matches_q(dash.id, dash.title) then
                            matched_on_page = matched_on_page + 1
                            if matched_on_page > skip then
                                if #resources < max_items then
                                    resources[#resources + 1] = {
                                        type = "datadog_dashboard",
                                        id = dash.id,
                                        name = dash.title ~= "" and dash.title or ("Dashboard " .. dash.id),
                                        description = dash.description,
                                        selectable = true,
                                        capabilities = { "read" },
                                        metadata = {
                                            layout_type = dash.layout_type,
                                            author_handle = dash.author_handle,
                                            site = conn.site,
                                        },
                                    }
                                    consumed_on_page = matched_on_page
                                else
                                    has_unemitted = true
                                end
                            end
                        end
                    end
                end
                if has_unemitted then
                    next_cursor = fmt_cursor("d", consumed_on_page, start_off)
                    break
                end
                skip = 0
                if #rows < page_sz then
                    done = true
                    break
                end
                start_off = start_off + #rows
                if #resources >= max_items then
                    next_cursor = fmt_cursor("d", 0, start_off)
                    break
                end
            else
                local status = d_res and tonumber(d_res.status_code) or 0
                local err_msg = d_res and tostring(d_res.error or "Failed to discover Datadog dashboards") or "Failed to discover Datadog dashboards"
                if step > 1 or start_off > 0 or skip > 0 or status ~= 403 or filter_type == "datadog_dashboard" then
                    return { success = false, error = err_msg }, nil
                end
                first_err = first_err or err_msg
                done = true
                break
            end
        end
        if not done and not next_cursor then
            next_cursor = fmt_cursor("d", 0, start_off)
        end
        if done and want_slos and #resources >= max_items then
            next_cursor = fmt_cursor("s", 0, 0)
        end
        if next_cursor then
            want_slos = false
        end
    end

    -- Phase 3: SLOs (GET /api/v1/slo?limit=100&offset=<offset>)
    if want_slos then
        local off = start_phase == "s" and phase_page or 0
        local skip = start_phase == "s" and phase_skip or 0
        local done = false
        for step = 1, 10 do
            if #resources >= max_items then break end
            local page_sz = 100
            local s_res, s_err = M._api.list_slos(conn, { limit = page_sz, offset = off }, deadline)
            if s_err then return nil, s_err end
            if s_res and s_res.success == true then
                local data = type(s_res.data) == "table" and (s_res.data :: { [string]: any }) or nil
                if not data or not is_json_array(data.data) then
                    return { success = false, error = "Datadog /api/v1/slo returned invalid SLO payload during discovery" }, nil
                end
                succeeded = succeeded + 1
                local rows = data.data :: { any }
                local matched_on_page = 0
                local consumed_on_page = skip
                local has_unemitted = false
                for _, row in ipairs(rows) do
                    if type(row) == "table" then
                        local slo = normalize_slo(row)
                        if slo.id ~= "" and tags_match_allowed(conn, slo.tags) and matches_q(slo.id, slo.name) then
                            matched_on_page = matched_on_page + 1
                            if matched_on_page > skip then
                                if #resources < max_items then
                                    resources[#resources + 1] = {
                                        type = "datadog_slo",
                                        id = slo.id,
                                        name = slo.name ~= "" and slo.name or ("SLO " .. slo.id),
                                        description = slo.description,
                                        selectable = true,
                                        capabilities = { "read" },
                                        metadata = {
                                            slo_type = slo.type,
                                            tags = slo.tags,
                                            target_threshold = slo.target_threshold,
                                            timeframe = slo.timeframe,
                                            site = conn.site,
                                        },
                                    }
                                    consumed_on_page = matched_on_page
                                else
                                    has_unemitted = true
                                end
                            end
                        end
                    end
                end
                if has_unemitted then
                    next_cursor = fmt_cursor("s", consumed_on_page, off)
                    break
                end
                skip = 0
                if #rows < page_sz then
                    done = true
                    break
                end
                off = off + #rows
                if #resources >= max_items then
                    next_cursor = fmt_cursor("s", 0, off)
                    break
                end
            else
                local status = s_res and tonumber(s_res.status_code) or 0
                local err_msg = s_res and tostring(s_res.error or "Failed to discover Datadog SLOs") or "Failed to discover Datadog SLOs"
                if step > 1 or off > 0 or skip > 0 or status ~= 403 or filter_type == "datadog_slo" then
                    return { success = false, error = err_msg }, nil
                end
                first_err = first_err or err_msg
                done = true
                break
            end
        end
        if not done and not next_cursor then
            next_cursor = fmt_cursor("s", 0, off)
        end
    end

    if succeeded == 0 then
        return {
            success = false,
            error = first_err or "Failed to discover Datadog resources",
        }, nil
    end

    local out: { [string]: any } = {
        success = true,
        resources = resources,
    }
    if next_cursor then
        out.next_cursor = next_cursor
    end
    return out, nil
end

-- ─── Read operations (9) ────────────────────────────────────────────────

function M.list_monitors(
    connection_id: any,
    args: any?,
    deadline: string?,
    internal_opts: { include_raw_count?: boolean }?
): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    local group_states, gs_err = opt_string(a_tbl, "group_states", 128)
    if gs_err then return nil, gs_err end
    local name, n_err = opt_string(a_tbl, "name", 256)
    if n_err then return nil, n_err end
    local tags, tg_err = opt_string(a_tbl, "tags", 512)
    if tg_err then return nil, tg_err end
    local monitor_tags, mt_err = opt_string(a_tbl, "monitor_tags", 512)
    if mt_err then return nil, mt_err end
    local page, p_err = opt_int(a_tbl, "page", 0, 10000)
    if p_err then return nil, p_err end
    local page_size, ps_err = opt_int(a_tbl, "page_size", 1, 100)
    if ps_err then return nil, ps_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local eff_monitor_tags = monitor_tags
    if conn.has_tag_allowlist and #conn.allowed_tags_list == 1 and not eff_monitor_tags then
        eff_monitor_tags = conn.allowed_tags_list[1]
    end

    local res, r_err = M._api.list_monitors(conn, {
        group_states = group_states,
        name = name,
        tags = tags,
        monitor_tags = eff_monitor_tags,
        page = page or 0,
        page_size = page_size or 50,
    }, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    if not is_json_array(res.data) then return invalid_shape(res.status_code, "monitors array"), nil end

    local rows = res.data :: { any }
    local monitors: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local mon = normalize_monitor(row)
            if tags_match_allowed(conn, mon.tags) then
                monitors[#monitors + 1] = mon
            end
        end
    end

    local result: { [string]: any } = {
        success = true,
        site = conn.site,
        page = page or 0,
        page_size = page_size or 50,
        monitors = monitors,
    }
    if type(internal_opts) == "table" and (internal_opts :: { include_raw_count?: boolean }).include_raw_count == true then
        result.raw_count = #rows
    end
    return result, nil
end

function M.get_monitor(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local monitor_id, id_err = url_guard.validate_int64_id((a :: { [string]: any }).monitor_id, "monitor_id")
    if not monitor_id then return nil, id_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.get_monitor(conn, monitor_id :: string, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then return invalid_shape(res.status_code, "monitor object"), nil end

    local mon = normalize_monitor(res.data)
    if mon.id == "" then return invalid_shape(res.status_code, "monitor object with id"), nil end
    if not tags_match_allowed(conn, mon.tags) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Datadog monitor " .. (monitor_id :: string) .. " does not match connection allowed_tags",
        })
    end
    return {
        success = true,
        site = conn.site,
        monitor = mon,
    }, nil
end

function M.query_metrics(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    local query, q_err = opt_string(a_tbl, "query", 4096)
    if q_err then return nil, q_err end
    if not query then return nil, invalid("query is required") end

    local now_unix = math.floor(time.now():unix())
    local to_ts, to_err = opt_int(a_tbl, "to", 1, now_unix + 3600)
    if to_err then return nil, to_err end
    local eff_to = to_ts or now_unix
    local from_ts, fr_err = opt_int(a_tbl, "from", 0, eff_to - 1)
    if fr_err then return nil, fr_err end
    local eff_from = from_ts or math.max(0, eff_to - DEFAULT_METRIC_SPAN_SECONDS)
    if eff_to <= eff_from then
        return nil, invalid("to must be strictly greater than from")
    end
    if (eff_to - eff_from) > MAX_METRIC_SPAN_SECONDS then
        return nil, invalid("Metric query time window cannot exceed 31 days")
    end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    if not metric_query_matches_allowed(conn, query :: string) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Metric query tag scopes must be bounded within connection allowed_tags",
        })
    end

    local res, r_err = M._api.query_metrics(conn, eff_from, eff_to, query :: string, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then return invalid_shape(res.status_code, "metrics query object"), nil end

    local data = res.data :: { [string]: any }
    if data.series ~= nil and not is_json_array(data.series) then
        return invalid_shape(res.status_code, "metrics query with series array"), nil
    end
    local raw_series = type(data.series) == "table" and (data.series :: { any }) or {}
    local series: { any } = {}
    for _, s in ipairs(raw_series) do
        if type(s) == "table" then
            local st = s :: { [string]: any }
            local scope_str = type(st.scope) == "string" and trim(st.scope) or ""
            local tag_set = normalize_tags_list(st.tag_set)
            local allowed = true
            if conn.has_tag_allowlist then
                if scope_str ~= "" then
                    allowed = scope_matches_allowed(conn, scope_str)
                    if allowed and #tag_set > 0 then
                        allowed = tags_match_allowed(conn, tag_set)
                    end
                else
                    allowed = tags_match_allowed(conn, tag_set)
                end
            end
            if allowed then
                series[#series + 1] = {
                    metric = type(st.metric) == "string" and st.metric or "",
                    display_name = type(st.display_name) == "string" and st.display_name or nil,
                    scope = scope_str,
                    tag_set = tag_set,
                    expression = type(st.expression) == "string" and st.expression or nil,
                    interval = tonumber(st.interval),
                    length = tonumber(st.length),
                    pointlist = type(st.pointlist) == "table" and st.pointlist or {},
                }
            end
        end
    end

    return {
        success = true,
        site = conn.site,
        status = type(data.status) == "string" and data.status or "ok",
        query = query,
        from_date = eff_from,
        to_date = eff_to,
        series = series,
    }, nil
end

function M.search_logs(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    local query, q_err = opt_string(a_tbl, "query", 4096)
    if q_err then return nil, q_err end
    local from_str, fr_err = opt_string(a_tbl, "from", 64)
    if fr_err then return nil, fr_err end
    local to_str, to_err = opt_string(a_tbl, "to", 64)
    if to_err then return nil, to_err end
    local sort, s_err = opt_string(a_tbl, "sort", 32)
    if s_err then return nil, s_err end
    if sort and not VALID_LOG_SORTS[sort] then
        return nil, invalid("sort must be 'timestamp' or '-timestamp'")
    end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 100)
    if l_err then return nil, l_err end
    local cursor, c_err = opt_string(a_tbl, "cursor", 1024)
    if c_err then return nil, c_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local eff_query, sq_err = scope_log_query(conn, query)
    if not eff_query then return nil, sq_err end
    local page_obj: { [string]: any } = { limit = limit or 25 }
    if cursor then page_obj.cursor = cursor end

    local payload: { [string]: any } = {
        filter = {
            query = eff_query,
            from = from_str or "now-15m",
            to = to_str or "now",
        },
        sort = sort or "-timestamp",
        page = page_obj,
    }

    local res, r_err = M._api.search_logs(conn, payload, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.data) then
        return invalid_shape(res.status_code, "logs search response with data array"), nil
    end

    local logs: { any } = {}
    for _, row in ipairs(data.data :: { any }) do
        if type(row) == "table" then
            local entry = normalize_log(row)
            if tags_match_allowed(conn, entry.tags) then
                logs[#logs + 1] = entry
            end
        end
    end

    local meta = type(data.meta) == "table" and (data.meta :: { [string]: any }) or nil
    local page_meta = meta and type(meta.page) == "table" and (meta.page :: { [string]: any }) or nil
    local next_cursor = page_meta and type(page_meta.after) == "string" and page_meta.after ~= "" and page_meta.after or nil

    return {
        success = true,
        site = conn.site,
        query = eff_query,
        logs = logs,
        next_cursor = next_cursor,
    }, nil
end

function M.list_events(
    connection_id: any,
    args: any?,
    deadline: string?,
    internal_opts: { include_raw_count?: boolean }?
): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    local now_unix = math.floor(time.now():unix())
    local end_ts, end_err = opt_int(a_tbl, "end", 1, now_unix + 3600)
    if end_err then return nil, end_err end
    local eff_end = end_ts or now_unix
    local start_ts, st_err = opt_int(a_tbl, "start", 0, eff_end - 1)
    if st_err then return nil, st_err end
    local eff_start = start_ts or math.max(0, eff_end - DEFAULT_EVENT_SPAN_SECONDS)
    if eff_end <= eff_start then
        return nil, invalid("end must be strictly greater than start")
    end
    if (eff_end - eff_start) > MAX_EVENT_SPAN_SECONDS then
        return nil, invalid("Events query time window cannot exceed 31 days")
    end

    local priority, pr_err = opt_string(a_tbl, "priority", 32)
    if pr_err then return nil, pr_err end
    if priority and not VALID_PRIORITIES[priority] then
        return nil, invalid("priority must be 'normal' or 'low'")
    end
    local sources, src_err = opt_string(a_tbl, "sources", 256)
    if src_err then return nil, src_err end
    local tags, tg_err = opt_string(a_tbl, "tags", 512)
    if tg_err then return nil, tg_err end
    local page, p_err = opt_int(a_tbl, "page", 0, 10000)
    if p_err then return nil, p_err end
    if a_tbl.unaggregated ~= nil and type(a_tbl.unaggregated) ~= "boolean" then
        return nil, invalid("unaggregated must be a boolean")
    end
    if page ~= nil and page > 0 and a_tbl.unaggregated ~= true then
        return nil, invalid("page > 0 requires unaggregated = true on Datadog GET /api/v1/events")
    end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local eff_tags = tags
    if conn.has_tag_allowlist and #conn.allowed_tags_list == 1 and not eff_tags then
        eff_tags = conn.allowed_tags_list[1]
    end

    local res, r_err = M._api.list_events(conn, {
        start = eff_start,
        ["end"] = eff_end,
        priority = priority,
        sources = sources,
        tags = eff_tags,
        unaggregated = a_tbl.unaggregated == true,
        page = page,
    }, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.events) then
        return invalid_shape(res.status_code, "events response with events array"), nil
    end

    local rows = data.events :: { any }
    local events: { any } = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local ev = normalize_event(row)
            if tags_match_allowed(conn, ev.tags) then
                events[#events + 1] = ev
            end
        end
    end

    local result: { [string]: any } = {
        success = true,
        site = conn.site,
        start = eff_start,
        ["end"] = eff_end,
        events = events,
    }
    if type(internal_opts) == "table" and (internal_opts :: { include_raw_count?: boolean }).include_raw_count == true then
        result.raw_count = #rows
    end
    return result, nil
end

function M.list_downtimes(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    if a_tbl.current_only ~= nil and type(a_tbl.current_only) ~= "boolean" then
        return nil, invalid("current_only must be a boolean")
    end
    local page_limit, pl_err = opt_int(a_tbl, "page_limit", 1, 100)
    if pl_err then return nil, pl_err end
    local page_offset, po_err = opt_int(a_tbl, "page_offset", 0, 100000)
    if po_err then return nil, po_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.list_downtimes(conn, {
        current_only = a_tbl.current_only == true,
        page_limit = page_limit or 50,
        page_offset = page_offset or 0,
    }, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.data) then
        return invalid_shape(res.status_code, "downtimes response with data array"), nil
    end

    local downtimes: { any } = {}
    for _, row in ipairs(data.data :: { any }) do
        if type(row) == "table" then
            local dt = normalize_downtime(row)
            if scope_matches_allowed(conn, dt.scope) then
                downtimes[#downtimes + 1] = dt
            end
        end
    end

    return {
        success = true,
        site = conn.site,
        downtimes = downtimes,
    }, nil
end

function M.list_slos(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    local ids, ids_err = opt_string(a_tbl, "ids", 1024)
    if ids_err then return nil, ids_err end
    local query, q_err = opt_string(a_tbl, "query", 256)
    if q_err then return nil, q_err end
    local tags_query, tq_err = opt_string(a_tbl, "tags_query", 512)
    if tq_err then return nil, tq_err end
    local limit, l_err = opt_int(a_tbl, "limit", 1, 100)
    if l_err then return nil, l_err end
    local offset, o_err = opt_int(a_tbl, "offset", 0, 100000)
    if o_err then return nil, o_err end
    if a_tbl.include_history ~= nil and type(a_tbl.include_history) ~= "boolean" then
        return nil, invalid("include_history must be a boolean")
    end

    local now_unix = math.floor(time.now():unix())
    local hist_to, ht_err = opt_int(a_tbl, "history_to", 1, now_unix + 3600)
    if ht_err then return nil, ht_err end
    local eff_ht = hist_to or now_unix
    local hist_from, hf_err = opt_int(a_tbl, "history_from", 0, eff_ht - 1)
    if hf_err then return nil, hf_err end
    local eff_hf = hist_from or math.max(0, eff_ht - DEFAULT_SLO_HISTORY_SPAN_SECONDS)

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.list_slos(conn, {
        ids = ids,
        query = query,
        tags_query = tags_query,
        limit = limit or 50,
        offset = offset or 0,
    }, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.data) then
        return invalid_shape(res.status_code, "SLOs response with data array"), nil
    end

    local slos: { any } = {}
    local warnings: { string } = {}
    local fetched_history = 0

    for _, row in ipairs(data.data :: { any }) do
        if type(row) == "table" then
            local slo = normalize_slo(row)
            if tags_match_allowed(conn, slo.tags) then
                if a_tbl.include_history == true and slo.id ~= "" and fetched_history < MAX_SLO_HISTORY_FETCHES then
                    fetched_history = fetched_history + 1
                    local h_res, h_err = M._api.get_slo_history(conn, slo.id, eff_hf, eff_ht, deadline)
                    if h_err then return nil, h_err end
                    if h_res and h_res.success == true and type(h_res.data) == "table" then
                        local hdata = (h_res.data :: { [string]: any }).data
                        if type(hdata) == "table" then
                            local hd = hdata :: { [string]: any }
                            local overall = type(hd.overall) == "table" and (hd.overall :: { [string]: any }) or nil
                            slo.history = {
                                from_ts = tonumber(hd.from_ts) or eff_hf,
                                to_ts = tonumber(hd.to_ts) or eff_ht,
                                sli_value = overall and tonumber(overall.sli_value) or nil,
                                uptime = overall and tonumber(overall.uptime) or nil,
                                error_budget_remaining = overall and type(overall.error_budget_remaining) == "table" and overall.error_budget_remaining or nil,
                            }
                        end
                    elseif h_res and (tonumber(h_res.status_code) == 403 or tonumber(h_res.status_code) == 404) then
                        warnings[#warnings + 1] = "SLO " .. slo.id .. " history unavailable: " .. tostring(h_res.error)
                    else
                        return h_res, nil
                    end
                end
                slos[#slos + 1] = slo
            end
        end
    end

    local result: { [string]: any } = {
        success = true,
        site = conn.site,
        slos = slos,
    }
    if #warnings > 0 then
        result.warnings = warnings
    end
    return result, nil
end

function M.list_dashboards(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    if a_tbl.filter_shared ~= nil and type(a_tbl.filter_shared) ~= "boolean" then
        return nil, invalid("filter_shared must be a boolean")
    end
    local count, c_err = opt_int(a_tbl, "count", 1, 100)
    if c_err then return nil, c_err end
    local start_off, s_err = opt_int(a_tbl, "start", 0, 100000)
    if s_err then return nil, s_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.list_dashboards(conn, {
        filter_shared = a_tbl.filter_shared == true,
        count = count or 50,
        start = start_off or 0,
    }, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.dashboards) then
        return invalid_shape(res.status_code, "dashboards response with dashboards array"), nil
    end

    local dashboards: { any } = {}
    for _, row in ipairs(data.dashboards :: { any }) do
        if type(row) == "table" then
            dashboards[#dashboards + 1] = normalize_dashboard(row)
        end
    end

    return {
        success = true,
        site = conn.site,
        dashboards = dashboards,
    }, nil
end

function M.list_incidents(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    local page_size, ps_err = opt_int(a_tbl, "page_size", 1, 100)
    if ps_err then return nil, ps_err end
    local page_offset, po_err = opt_int(a_tbl, "page_offset", 0, 100000)
    if po_err then return nil, po_err end

    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.list_incidents(conn, {
        page_size = page_size or 25,
        page_offset = page_offset or 0,
    }, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or not is_json_array(data.data) then
        return invalid_shape(res.status_code, "incidents response with data array"), nil
    end

    local incidents: { any } = {}
    for _, row in ipairs(data.data :: { any }) do
        if type(row) == "table" then
            incidents[#incidents + 1] = normalize_incident(row)
        end
    end

    return {
        success = true,
        site = conn.site,
        incidents = incidents,
    }, nil
end

-- ─── Write operations (5, all require WRITE + read_write + allowed_tags) ─

local function verify_monitor_allowed(conn: any, monitor_id: string, deadline: string?): (any?, error?)
    if not conn.has_tag_allowlist then return nil, nil end
    local res, err = M._api.get_monitor(conn, monitor_id, deadline)
    if not res then return nil, err end
    if res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then return invalid_shape(res.status_code, "monitor object"), nil end
    local mon = normalize_monitor(res.data)
    if not tags_match_allowed(conn, mon.tags) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Datadog monitor " .. monitor_id .. " does not match connection allowed_tags",
        })
    end
    return { success = true, monitor = mon }, nil
end

function M.mute_monitor(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    if a_tbl.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to mute a Datadog monitor")
    end
    local monitor_id, id_err = url_guard.validate_int64_id(a_tbl.monitor_id, "monitor_id")
    if not monitor_id then return nil, id_err end
    local scope, sc_err = opt_string(a_tbl, "scope", 512)
    if sc_err then return nil, sc_err end
    local end_ts: string? = nil
    if a_tbl["end"] ~= nil then
        local valid_end, e_err = url_guard.validate_int64_id(a_tbl["end"], "end")
        if not valid_end then return nil, e_err end
        end_ts = valid_end
    end

    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end

    if scope and not scope_matches_allowed(conn, scope) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Mute scope '" .. (scope :: string) .. "' is not permitted by connection allowed_tags",
        })
    end

    local check, c_err = verify_monitor_allowed(conn, monitor_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local payload: { [string]: any } = {}
    if scope then payload.scope = scope end
    if end_ts then payload["end"] = M._api.int64(end_ts) end

    local res, r_err = M._api.mute_monitor(conn, monitor_id :: string, payload, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then return invalid_shape(res.status_code, "muted monitor object", true), nil end

    return {
        success = true,
        site = conn.site,
        monitor = normalize_monitor(res.data),
    }, nil
end

function M.unmute_monitor(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    local monitor_id, id_err = url_guard.validate_int64_id(a_tbl.monitor_id, "monitor_id")
    if not monitor_id then return nil, id_err end
    local scope, sc_err = opt_string(a_tbl, "scope", 512)
    if sc_err then return nil, sc_err end
    if a_tbl.all_scopes ~= nil and type(a_tbl.all_scopes) ~= "boolean" then
        return nil, invalid("all_scopes must be a boolean")
    end

    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end

    if scope and not scope_matches_allowed(conn, scope) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Unmute scope '" .. (scope :: string) .. "' is not permitted by connection allowed_tags",
        })
    end

    local check, c_err = verify_monitor_allowed(conn, monitor_id :: string, deadline)
    if c_err then return nil, c_err end
    if check and check.success == false then return check, nil end

    local payload: { [string]: any } = {}
    if scope then payload.scope = scope end
    if a_tbl.all_scopes == true then payload.all_scopes = true end

    local res, r_err = M._api.unmute_monitor(conn, monitor_id :: string, payload, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    if type(res.data) ~= "table" then return invalid_shape(res.status_code, "unmuted monitor object", true), nil end

    return {
        success = true,
        site = conn.site,
        monitor = normalize_monitor(res.data),
    }, nil
end

function M.create_downtime(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    if a_tbl.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to create a Datadog downtime")
    end
    local scope, sc_err = opt_string(a_tbl, "scope", 512)
    if sc_err then return nil, sc_err end
    if not scope then return nil, invalid("scope is required") end

    if type(a_tbl.monitor_identifier) ~= "table" then
        return nil, invalid("monitor_identifier object is required (specify monitor_id or monitor_tags)")
    end
    local raw_mi = a_tbl.monitor_identifier :: { [string]: any }
    local mi_out: { [string]: any } = {}
    local target_monitor_id: string? = nil
    local target_monitor_tags: { string }? = nil

    if raw_mi.monitor_id ~= nil and raw_mi.monitor_tags ~= nil then
        return nil, invalid("monitor_identifier must specify exactly one of monitor_id or monitor_tags, not both")
    end

    if raw_mi.monitor_id ~= nil then
        local valid_mid, m_err = url_guard.validate_int64_id(raw_mi.monitor_id, "monitor_identifier.monitor_id")
        if not valid_mid then return nil, m_err end
        target_monitor_id = valid_mid
        mi_out.monitor_id = M._api.int64(valid_mid :: string)
    elseif raw_mi.monitor_tags ~= nil then
        if not is_json_array(raw_mi.monitor_tags) or #(raw_mi.monitor_tags :: { any }) == 0 then
            return nil, invalid("monitor_identifier.monitor_tags must be a non-empty array of tags")
        end
        local mt_list: { string } = {}
        for _, raw_tag in ipairs(raw_mi.monitor_tags :: { any }) do
            local tag_s, vt_err = url_guard.validate_tag(raw_tag, "monitor_identifier.monitor_tags entry")
            if not tag_s then return nil, vt_err end
            mt_list[#mt_list + 1] = tag_s :: string
        end
        target_monitor_tags = mt_list
        mi_out.monitor_tags = mt_list
    else
        return nil, invalid("monitor_identifier must specify either monitor_id or monitor_tags")
    end

    local message, msg_err = opt_string(a_tbl, "message", 4000)
    if msg_err then return nil, msg_err end
    local display_tz, tz_err = opt_string(a_tbl, "display_timezone", 64)
    if tz_err then return nil, tz_err end

    local schedule: { [string]: any }? = nil
    if a_tbl.schedule ~= nil then
        if not is_json_object(a_tbl.schedule) then
            return nil, invalid("schedule must be an object")
        end
        schedule = a_tbl.schedule :: { [string]: any }
    end

    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end

    if not scope_matches_allowed(conn, scope) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Downtime scope '" .. (scope :: string) .. "' is not permitted by connection allowed_tags",
        })
    end

    if target_monitor_id then
        local check, c_err = verify_monitor_allowed(conn, target_monitor_id, deadline)
        if c_err then return nil, c_err end
        if check and check.success == false then return check, nil end
    elseif target_monitor_tags and conn.has_tag_allowlist then
        if not tags_match_allowed(conn, target_monitor_tags) then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "monitor_identifier.monitor_tags must match connection allowed_tags",
            })
        end
    end

    local attributes: { [string]: any } = {
        scope = scope,
        monitor_identifier = mi_out,
    }
    if message then attributes.message = message end
    if display_tz then attributes.display_timezone = display_tz end
    if schedule then attributes.schedule = schedule end

    local payload = {
        data = {
            type = "downtime",
            attributes = attributes,
        },
    }

    local res, r_err = M._api.create_downtime(conn, payload, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }).data or nil
    if type(data) ~= "table" then return invalid_shape(res.status_code, "downtime response with data object", true), nil end

    return {
        success = true,
        site = conn.site,
        downtime = normalize_downtime(data),
    }, nil
end

function M.cancel_downtime(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    if a_tbl.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to cancel a Datadog downtime")
    end
    local downtime_id, id_err = url_guard.validate_resource_id(a_tbl.downtime_id, "downtime_id")
    if not downtime_id then return nil, id_err end

    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end

    if conn.has_tag_allowlist then
        local get_res, g_err = M._api.get_downtime(conn, downtime_id :: string, deadline)
        if not get_res then return nil, g_err end
        if get_res.success ~= true then return get_res, nil end
        local d_obj = type(get_res.data) == "table" and (get_res.data :: { [string]: any }).data or nil
        if type(d_obj) ~= "table" then return invalid_shape(get_res.status_code, "downtime object"), nil end
        local dt = normalize_downtime(d_obj)
        if not scope_matches_allowed(conn, dt.scope) then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Datadog downtime " .. (downtime_id :: string) .. " scope is not permitted by connection allowed_tags",
            })
        end
    end

    local res, r_err = M._api.cancel_downtime(conn, downtime_id :: string, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end

    return {
        success = true,
        site = conn.site,
        downtime_id = downtime_id,
        canceled = true,
    }, nil
end

function M.create_event(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a, a_err = as_args_table(args)
    if not a then return nil, a_err end
    local a_tbl = a :: { [string]: any }

    local title, t_err = opt_string(a_tbl, "title", 500)
    if t_err then return nil, t_err end
    if not title then return nil, invalid("title is required") end

    local text, tx_err = opt_string(a_tbl, "text", 4000)
    if tx_err then return nil, tx_err end
    if not text then return nil, invalid("text is required") end

    local alert_type, at_err = opt_string(a_tbl, "alert_type", 32)
    if at_err then return nil, at_err end
    if alert_type and not VALID_ALERT_TYPES[alert_type] then
        return nil, invalid("alert_type must be one of: error, warning, info, success, user_update, recommendation, snapshot")
    end

    local priority, pr_err = opt_string(a_tbl, "priority", 32)
    if pr_err then return nil, pr_err end
    if priority and not VALID_PRIORITIES[priority] then
        return nil, invalid("priority must be 'normal' or 'low'")
    end

    local agg_key, ak_err = opt_string(a_tbl, "aggregation_key", 100)
    if ak_err then return nil, ak_err end
    local host, h_err = opt_string(a_tbl, "host", 256)
    if h_err then return nil, h_err end
    local source_type, st_err = opt_string(a_tbl, "source_type_name", 100)
    if st_err then return nil, st_err end

    local tags_out: { string }? = nil
    if a_tbl.tags ~= nil then
        if not is_json_array(a_tbl.tags) then
            return nil, invalid("tags must be an array of Datadog tag strings")
        end
        local validated: { string } = {}
        for _, raw_tag in ipairs(a_tbl.tags :: { any }) do
            local vt, v_err = url_guard.validate_tag(raw_tag, "tags entry")
            if not vt then return nil, v_err end
            validated[#validated + 1] = vt :: string
        end
        tags_out = validated
    end

    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end

    if conn.has_tag_allowlist then
        if not tags_out or not tags_match_allowed(conn, tags_out) then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "Event tags must include at least one tag permitted by connection allowed_tags",
            })
        end
    end

    local payload: { [string]: any } = {
        title = title,
        text = text,
    }
    if alert_type then payload.alert_type = alert_type end
    if priority then payload.priority = priority end
    if agg_key then payload.aggregation_key = agg_key end
    if host then payload.host = host end
    if source_type then payload.source_type_name = source_type end
    if tags_out then
        payload.tags = #tags_out > 0 and tags_out or M._api.empty_array()
    end

    local res, r_err = M._api.create_event(conn, payload, deadline)
    if not res then return nil, r_err end
    if res.success ~= true then return res, nil end
    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or nil
    if not data or type(data.event) ~= "table" then
        return invalid_shape(res.status_code, "event creation response with event object", true), nil
    end

    return {
        success = true,
        site = conn.site,
        status = type(data.status) == "string" and data.status or "ok",
        event = normalize_event(data.event),
    }, nil
end

return M

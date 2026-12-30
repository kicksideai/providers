-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Grafana HTTP API v11/v12 service enforcing authenticated
-- actor, admin-only private_context + workspace guardrails, datasource/folder
-- allowlists, bounded PromQL time windows & step counts, bounded Alertmanager
-- silence durations, read_only refusal, and confirm=true write gates.

local time = require("time")
local config = require("config")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._config = config
M._api = api

local MAX_SEARCH_LIMIT = 500
local MAX_ANNOTATIONS_LIMIT = 500
local MAX_PROMQL_CHARS = 4096
local MAX_PROMQL_POINTS = 11000
local MAX_PROMQL_DATA_POINTS = 2000
local MAX_ANNOTATION_TEXT = 4096
local MAX_SILENCE_COMMENT = 1024
local MAX_TAGS = 20
local MAX_MATCHERS = 20
local MAX_FILTERS = 20
local DEFAULT_RANGE_SECONDS = 900 -- 15m default for range queries
local DEFAULT_INSTANT_LOOKBACK_SECONDS = 300

local VALID_SEARCH_TYPES: { [string]: boolean } = {
    ["dash-db"] = true,
    ["dash-folder"] = true,
}

local VALID_QUERY_TYPES: { [string]: boolean } = {
    instant = true,
    range = true,
}

local VALID_RULE_STATES: { [string]: boolean } = {
    firing = true,
    pending = true,
    inactive = true,
}

local VALID_ANNOTATION_TYPES: { [string]: boolean } = {
    annotation = true,
    alert = true,
}

local VALID_SILENCE_STATES: { [string]: boolean } = {
    active = true,
    pending = true,
    expired = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function forbidden(msg: string): error
    return errors.new({ kind = errors.PERMISSION_DENIED, message = msg })
end

local MAX_EPOCH_MS = 9999999999999

local function invalid_response(status_code: any, msg: string, post_2xx_ambiguous: boolean?): { [string]: any }
    local ambiguous = post_2xx_ambiguous == true
    return {
        success = false,
        status_code = tonumber(status_code) or 200,
        error_code = "invalid_response",
        error_kind = "invalid_response",
        error = msg,
        message = msg,
        retryable = not ambiguous,
        post_2xx_ambiguous = ambiguous,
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

local function str_or_nil(v: any): string?
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

local function id_str(v: any): string
    if type(v) == "string" then return v end
    if type(v) == "number" and v == math.floor(v) then return tostring(math.floor(v)) end
    return ""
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

local function opt_bool(raw: any, label: string): (boolean?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "boolean" then
        return nil, invalid(label .. " must be a boolean")
    end
    return raw, nil
end

local function opt_string_array(raw: any, label: string, max_items: number, max_len: number): ({ string }?, error?)
    if raw == nil then return nil, nil end
    if type(raw) == "string" then
        local s, s_err = url_guard.opt_string(raw, label, max_len)
        if s_err then return nil, s_err end
        return s and { s :: string } or nil, nil
    end
    if type(raw) ~= "table" or not is_json_array(raw) then
        return nil, invalid(label .. " must be an array of strings")
    end
    local out: { string } = {}
    for _, item in ipairs(raw :: { any }) do
        local s, s_err = url_guard.req_string(item, label .. " entry", max_len)
        if not s then return nil, s_err end
        out[#out + 1] = s :: string
        if #out > max_items then
            return nil, invalid(label .. " may contain at most " .. tostring(max_items) .. " entries")
        end
    end
    if #out == 0 then return nil, nil end
    return out, nil
end

-- Parses an RFC3339 string, Unix seconds, or Unix milliseconds into epoch ms.
local function parse_timestamp_ms(raw: any, label: string): (number?, error?)
    if raw == nil then return nil, nil end
    if type(raw) == "number" then
        if raw ~= raw or raw < 0 or raw == math.huge then
            return nil, invalid(label .. " must be a non-negative Unix timestamp")
        end
        local v = math.floor(raw)
        -- Heuristic: values below 1e11 are Unix seconds; >= 1e11 are Unix milliseconds.
        if v < 100000000000 then
            return v * 1000, nil
        end
        return v, nil
    end
    if type(raw) == "string" then
        local s = trim(raw)
        if s == "" then return nil, invalid(label .. " must not be empty") end
        if s:match("^%d+$") then
            local n = tonumber(s)
            if not n or n ~= n or n < 0 or n == math.huge then
                return nil, invalid(label .. " is not a valid timestamp")
            end
            local v = math.floor(n)
            if v < 100000000000 then
                return v * 1000, nil
            end
            return v, nil
        end
        local parsed, p_err = time.parse(time.RFC3339, s)
        if p_err or not parsed then
            return nil, invalid(label .. " must be RFC3339 or Unix seconds/milliseconds")
        end
        return math.floor(parsed:unix_nano() / 1000000), nil
    end
    return nil, invalid(label .. " must be RFC3339 string or Unix timestamp")
end

local function parse_rfc3339_sec(raw: any, label: string): (number?, string?, error?)
    if raw == nil then return nil, nil, nil end
    if type(raw) ~= "string" then
        return nil, nil, invalid(label .. " must be an RFC3339 timestamp string")
    end
    local s = trim(raw)
    if s == "" then
        return nil, nil, invalid(label .. " must not be empty")
    end
    local parsed, p_err = time.parse(time.RFC3339, s)
    if p_err or not parsed then
        return nil, nil, invalid(label .. " must be a valid RFC3339 timestamp")
    end
    return parsed:unix(), parsed:utc():format(time.RFC3339), nil
end

local function require_confirm(args: { [string]: any }, action_label: string): error?
    if args.confirm ~= true then
        return invalid(action_label .. " requires confirm=true")
    end
    return nil
end

local function is_folder_allowed(conn: any, folder_uid: string?): boolean
    local allow_set = conn.allowed_folder_set
    if allow_set == nil then return true end
    if type(folder_uid) ~= "string" or folder_uid == "" then
        return false
    end
    return allow_set[folder_uid] == true
end

local function is_datasource_allowed(conn: any, ds_uid: string?): boolean
    local allow_set = conn.allowed_datasource_set
    if allow_set == nil then return true end
    if type(ds_uid) ~= "string" or ds_uid == "" then
        return false
    end
    return allow_set[ds_uid] == true
end

local function check_datasource_allowed(conn: any, ds_uid: string): error?
    if not is_datasource_allowed(conn, ds_uid) then
        return forbidden("Datasource UID '" .. ds_uid .. "' is not permitted by allowed_datasource_uids")
    end
    return nil
end

local function check_folder_allowed(conn: any, folder_uid: string): error?
    if not is_folder_allowed(conn, folder_uid) then
        return forbidden("Folder UID '" .. folder_uid .. "' is not permitted by allowed_folder_uids")
    end
    return nil
end

function M.load_connection(connection_id: any, write: boolean): (any?, error?)
    return M._config.load_connection(connection_id, write)
end

local function normalize_search_hit(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local tags: { string } = {}
    if type(rt.tags) == "table" then
        for _, t in ipairs(rt.tags :: { any }) do
            if type(t) == "string" and t ~= "" then
                tags[#tags + 1] = t
            end
        end
    end
    return {
        id = tonumber(rt.id),
        uid = str_or_nil(rt.uid) or "",
        title = str_or_nil(rt.title),
        type = str_or_nil(rt.type),
        url = str_or_nil(rt.url),
        folder_id = tonumber(rt.folderId),
        folder_uid = str_or_nil(rt.folderUid) or str_or_nil(rt.folderUID),
        folder_title = str_or_nil(rt.folderTitle),
        is_starred = rt.isStarred == true,
        tags = tags,
    }
end

local function normalize_datasource(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        id = tonumber(rt.id),
        uid = str_or_nil(rt.uid) or "",
        name = str_or_nil(rt.name),
        type = str_or_nil(rt.type),
        type_name = str_or_nil(rt.typeName),
        access = str_or_nil(rt.access),
        is_default = rt.isDefault == true,
        read_only = rt.readOnly == true,
        database = str_or_nil(rt.database),
    }
end

local function normalize_alert(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local status_obj = type(rt.status) == "table" and (rt.status :: { [string]: any }) or {}
    local receivers: { string } = {}
    if type(rt.receivers) == "table" then
        for _, r in ipairs(rt.receivers :: { any }) do
            if type(r) == "table" then
                local name = str_or_nil((r :: { [string]: any }).name)
                if name then receivers[#receivers + 1] = name end
            end
        end
    end
    return {
        fingerprint = str_or_nil(rt.fingerprint) or "",
        state = str_or_nil(status_obj.state),
        silenced_by = type(status_obj.silencedBy) == "table" and status_obj.silencedBy or {},
        inhibited_by = type(status_obj.inhibitedBy) == "table" and status_obj.inhibitedBy or {},
        starts_at = str_or_nil(rt.startsAt),
        ends_at = str_or_nil(rt.endsAt),
        updated_at = str_or_nil(rt.updatedAt),
        generator_url = str_or_nil(rt.generatorURL),
        labels = type(rt.labels) == "table" and rt.labels or {},
        annotations = type(rt.annotations) == "table" and rt.annotations or {},
        receivers = receivers,
    }
end

local function normalize_annotation(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local tags: { string } = {}
    if type(rt.tags) == "table" then
        for _, t in ipairs(rt.tags :: { any }) do
            if type(t) == "string" and t ~= "" then
                tags[#tags + 1] = t
            end
        end
    end
    return {
        id = id_str(rt.id),
        dashboard_id = tonumber(rt.dashboardId),
        dashboard_uid = str_or_nil(rt.dashboardUID) or str_or_nil(rt.dashboardUid),
        panel_id = tonumber(rt.panelId),
        alert_id = tonumber(rt.alertId),
        alert_name = str_or_nil(rt.alertName),
        time_ms = tonumber(rt.time),
        time_end_ms = tonumber(rt.timeEnd),
        text = str_or_nil(rt.text),
        type = str_or_nil(rt.type),
        new_state = str_or_nil(rt.newState),
        prev_state = str_or_nil(rt.prevState),
        login = str_or_nil(rt.login),
        email = str_or_nil(rt.email),
        tags = tags,
    }
end

local function normalize_silence(row: any): { [string]: any }
    local rt = type(row) == "table" and (row :: { [string]: any }) or {}
    local status_obj = type(rt.status) == "table" and (rt.status :: { [string]: any }) or {}
    local matchers: { any } = {}
    if type(rt.matchers) == "table" then
        for _, m in ipairs(rt.matchers :: { any }) do
            if type(m) == "table" then
                local mt = m :: { [string]: any }
                matchers[#matchers + 1] = {
                    name = str_or_nil(mt.name) or "",
                    value = str_or_nil(mt.value) or "",
                    is_regex = mt.isRegex == true,
                    is_equal = mt.isEqual ~= false,
                }
            end
        end
    end
    return {
        id = str_or_nil(rt.id) or "",
        state = str_or_nil(status_obj.state),
        starts_at = str_or_nil(rt.startsAt),
        ends_at = str_or_nil(rt.endsAt),
        updated_at = str_or_nil(rt.updatedAt),
        created_by = str_or_nil(rt.createdBy),
        comment = str_or_nil(rt.comment),
        matchers = matchers,
    }
end

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_org(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local d = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    if d.id == nil and str_or_nil(d.name) == nil then
        return invalid_response(res.status_code, "Grafana GET /api/org returned unexpected response shape"), nil
    end
    return {
        success = true,
        org = {
            id = tonumber(d.id),
            name = str_or_nil(d.name),
        },
        base_url = conn.base_url,
        org_id = conn.org_id,
        access_mode = conn.access_mode,
        max_query_range_seconds = conn.max_query_range_seconds,
        max_silence_duration_seconds = conn.max_silence_duration_seconds,
    }, nil
end

local DISCOVERY_PAGE_SIZE = 500

-- Reads every page of a search. Answers the rows, or the failed response.
local function search_all(conn: any, params: { [string]: any }, label: string, deadline: string?): ({ any }?, any?, error?)
    local rows: { any } = {}
    local page = 1
    params.limit = DISCOVERY_PAGE_SIZE
    while true do
        params.page = page
        local res, err = M._api.search(conn, params, deadline)
        if not res then return nil, nil, err end
        if not res.success then return nil, res, nil end
        if not is_json_array(res.data) then
            return nil, invalid_response(res.status_code, "Grafana search " .. label .. " returned unexpected response shape"), nil
        end
        local batch = res.data :: { any }
        for _, row in ipairs(batch) do
            rows[#rows + 1] = row
        end
        if #batch < DISCOVERY_PAGE_SIZE then return rows, nil, nil end
        page = page + 1
    end
end

function M.discover_resources(connection_id: any, _args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end

    local resources: { any } = {}

    -- 1. Datasources (subject to allowed_datasource_uids; short-circuit empty intersection)
    if conn.allowed_datasource_uids == nil or #conn.allowed_datasource_uids > 0 then
        local ds_res, ds_err = M._api.list_datasources(conn, deadline)
        if not ds_res then return nil, ds_err end
        if not ds_res.success then return ds_res, nil end
        if not is_json_array(ds_res.data) then
            return invalid_response(ds_res.status_code, "Grafana list_datasources returned unexpected response shape"), nil
        end
        for _, row in ipairs(ds_res.data :: { any }) do
            if type(row) == "table" then
                local ds = normalize_datasource(row)
                if ds.uid ~= "" and is_datasource_allowed(conn, ds.uid) then
                    resources[#resources + 1] = {
                        type = "grafana_datasource",
                        id = ds.uid,
                        name = ds.name or ds.uid,
                        datasource_type = ds.type,
                        icon = "tabler:database",
                        selectable = true,
                    }
                end
            end
        end
    end

    -- 2 & 3. Folders and Dashboards (subject to allowed_folder_uids; short-circuit empty intersection)
    if conn.allowed_folder_uids == nil or #conn.allowed_folder_uids > 0 then
        local folders, fl_fail, fl_err = search_all(conn, { type = "dash-folder" }, "folders", deadline)
        if not folders then return fl_fail, fl_err end
        for _, row in ipairs(folders) do
            if type(row) == "table" then
                local hit = normalize_search_hit(row)
                if hit.uid ~= "" and is_folder_allowed(conn, hit.uid) then
                    resources[#resources + 1] = {
                        type = "grafana_folder",
                        id = hit.uid,
                        name = hit.title or hit.uid,
                        icon = "tabler:folder",
                        selectable = true,
                    }
                end
            end
        end

        local db_params: { [string]: any } = { type = "dash-db" }
        if conn.allowed_folder_uids ~= nil and #conn.allowed_folder_uids > 0 then
            db_params.folderUIDs = conn.allowed_folder_uids
        end
        local dashboards, db_fail, db_err = search_all(conn, db_params, "dashboards", deadline)
        if not dashboards then return db_fail, db_err end
        for _, row in ipairs(dashboards) do
            if type(row) == "table" then
                local hit = normalize_search_hit(row)
                if hit.uid ~= "" and is_folder_allowed(conn, hit.folder_uid) then
                    resources[#resources + 1] = {
                        type = "grafana_dashboard",
                        id = hit.uid,
                        name = hit.title or hit.uid,
                        folder_uid = hit.folder_uid,
                        icon = "tabler:chart-line",
                        selectable = true,
                    }
                end
            end
        end
    end

    return {
        success = true,
        resources = resources,
        next_cursor = nil,
    }, nil
end

function M.list_dashboards(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local query_str, q_err = url_guard.opt_string(a.query, "query", 256)
    if q_err then return nil, q_err end

    local search_type, st_err = url_guard.opt_string(a.type, "type", 32)
    if st_err then return nil, st_err end
    if search_type then
        if not VALID_SEARCH_TYPES[search_type :: string] then
            return nil, invalid("type must be 'dash-db' or 'dash-folder'")
        end
    else
        search_type = "dash-db"
    end

    local folder_uid, fl_err = url_guard.opt_uid(a.folder_uid, "folder_uid")
    if fl_err then return nil, fl_err end
    if folder_uid then
        local allow_err = check_folder_allowed(conn, folder_uid :: string)
        if allow_err then return nil, allow_err end
    end

    local tags, tag_err = opt_string_array(a.tags or a.tag, "tags", MAX_TAGS, 128)
    if tag_err then return nil, tag_err end

    local starred, star_err = opt_bool(a.starred, "starred")
    if star_err then return nil, star_err end

    local page, p_err = opt_int(a.page, "page", 1, 2147483647)
    if p_err then return nil, p_err end
    local limit, l_err = opt_int(a.limit, "limit", 1, MAX_SEARCH_LIMIT)
    if l_err then return nil, l_err end

    -- If folder allowlist is configured and empty (disjoint workspace + connection),
    -- return empty list without exposing any folders/dashboards.
    if conn.allowed_folder_uids ~= nil and #conn.allowed_folder_uids == 0 then
        return {
            success = true,
            dashboards = {},
            page = page or 1,
            limit = limit or 50,
            has_more = false,
        }, nil
    end

    local params: { [string]: any } = {
        type = search_type,
        page = page or 1,
        limit = limit or 50,
    }
    if query_str then params.query = query_str end
    if tags then params.tag = tags end
    if starred ~= nil then params.starred = starred end
    if folder_uid then
        params.folderUIDs = { folder_uid :: string }
    elseif conn.allowed_folder_uids ~= nil and #conn.allowed_folder_uids > 0 and search_type == "dash-db" then
        params.folderUIDs = conn.allowed_folder_uids
    end

    local res, r_err = M._api.search(conn, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_response(res.status_code, "Grafana GET /api/search returned unexpected response shape"), nil
    end

    local raw_rows = res.data :: { any }
    local out: { any } = {}
    for _, row in ipairs(raw_rows) do
        if type(row) == "table" then
            local hit = normalize_search_hit(row)
            local check_uid = hit.type == "dash-folder" and hit.uid or hit.folder_uid
            if hit.uid ~= "" and is_folder_allowed(conn, check_uid) then
                out[#out + 1] = hit
            end
        end
    end

    local eff_limit = limit or 50
    return {
        success = true,
        dashboards = out,
        page = page or 1,
        limit = eff_limit,
        has_more = #raw_rows >= eff_limit,
    }, nil
end

function M.get_dashboard(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local uid, u_err = url_guard.validate_uid(a.uid, "uid")
    if not uid then return nil, u_err end

    local res, r_err = M._api.get_dashboard_by_uid(conn, uid :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    local meta = type(data.meta) == "table" and (data.meta :: { [string]: any }) or {}
    local dash = type(data.dashboard) == "table" and (data.dashboard :: { [string]: any }) or {}

    local dash_uid = str_or_nil(dash.uid) or ""
    if dash_uid == "" then
        return invalid_response(res.status_code, "Grafana GET /api/dashboards/uid returned unexpected response shape"), nil
    end

    local folder_uid = str_or_nil(meta.folderUid) or str_or_nil(meta.folderUID)
    if conn.allowed_folder_set ~= nil and not is_folder_allowed(conn, folder_uid) then
        return nil, forbidden("Dashboard '" .. dash_uid .. "' resides in a folder outside allowed_folder_uids")
    end

    local panels_out: { any } = {}
    if type(dash.panels) == "table" then
        for _, p in ipairs(dash.panels :: { any }) do
            if type(p) == "table" then
                local pt = p :: { [string]: any }
                local ds_obj = type(pt.datasource) == "table" and (pt.datasource :: { [string]: any }) or nil
                local targets_out: { any } = {}
                if type(pt.targets) == "table" then
                    for _, tgt in ipairs(pt.targets :: { any }) do
                        if type(tgt) == "table" then
                            local tt = tgt :: { [string]: any }
                            local tds = type(tt.datasource) == "table" and (tt.datasource :: { [string]: any }) or nil
                            targets_out[#targets_out + 1] = {
                                ref_id = str_or_nil(tt.refId),
                                expr = str_or_nil(tt.expr),
                                datasource_uid = tds and str_or_nil(tds.uid) or nil,
                                datasource_type = tds and str_or_nil(tds.type) or nil,
                            }
                        end
                    end
                end
                panels_out[#panels_out + 1] = {
                    id = tonumber(pt.id),
                    title = str_or_nil(pt.title),
                    type = str_or_nil(pt.type),
                    datasource_uid = ds_obj and str_or_nil(ds_obj.uid) or nil,
                    datasource_type = ds_obj and str_or_nil(ds_obj.type) or nil,
                    targets = targets_out,
                }
            end
        end
    end

    local tags: { string } = {}
    if type(dash.tags) == "table" then
        for _, t in ipairs(dash.tags :: { any }) do
            if type(t) == "string" and t ~= "" then
                tags[#tags + 1] = t
            end
        end
    end

    return {
        success = true,
        dashboard = {
            id = tonumber(dash.id),
            uid = dash_uid,
            title = str_or_nil(dash.title),
            description = str_or_nil(dash.description),
            version = tonumber(dash.version),
            schema_version = tonumber(dash.schemaVersion),
            timezone = str_or_nil(dash.timezone),
            refresh = str_or_nil(dash.refresh),
            tags = tags,
            panels = panels_out,
        },
        meta = {
            url = str_or_nil(meta.url),
            slug = str_or_nil(meta.slug),
            folder_id = tonumber(meta.folderId),
            folder_uid = folder_uid,
            folder_title = str_or_nil(meta.folderTitle),
            created = str_or_nil(meta.created),
            updated = str_or_nil(meta.updated),
            updated_by = str_or_nil(meta.updatedBy),
            is_starred = meta.isStarred == true,
            provisioned = meta.provisioned == true,
        },
    }, nil
end

function M.list_datasources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local type_filter, tf_err = url_guard.opt_string(a.type, "type", 64)
    if tf_err then return nil, tf_err end
    local lower_type = type_filter and (type_filter :: string):lower() or nil

    if conn.allowed_datasource_uids ~= nil and #conn.allowed_datasource_uids == 0 then
        return {
            success = true,
            datasources = {},
        }, nil
    end

    local res, r_err = M._api.list_datasources(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_response(res.status_code, "Grafana GET /api/datasources returned unexpected response shape"), nil
    end

    local out: { any } = {}
    for _, row in ipairs(res.data :: { any }) do
        if type(row) == "table" then
            local ds = normalize_datasource(row)
            local ok_type = (not lower_type) or (type(ds.type) == "string" and (ds.type :: string):lower() == lower_type)
            if ds.uid ~= "" and is_datasource_allowed(conn, ds.uid) and ok_type then
                out[#out + 1] = ds
            end
        end
    end

    return {
        success = true,
        datasources = out,
    }, nil
end

-- Normalizes Grafana Data Frames returned by POST /api/ds/query for refId "A".
local function normalize_prometheus_frames(frames: { any }): { any }
    local series: { any } = {}
    for _, frame in ipairs(frames) do
        if type(frame) == "table" then
            local ft = frame :: { [string]: any }
            local schema = type(ft.schema) == "table" and (ft.schema :: { [string]: any }) or {}
            local fields = type(schema.fields) == "table" and (schema.fields :: { any }) or {}
            local data_obj = type(ft.data) == "table" and (ft.data :: { [string]: any }) or {}
            local values = type(data_obj.values) == "table" and (data_obj.values :: { any }) or {}

            local time_idx: number? = nil
            local value_indices: { number } = {}
            for idx, f in ipairs(fields) do
                if type(f) == "table" then
                    local field_t = f :: { [string]: any }
                    if field_t.type == "time" and not time_idx then
                        time_idx = idx
                    elseif field_t.type == "number" then
                        value_indices[#value_indices + 1] = idx
                    end
                end
            end

            local ts_col = time_idx and type(values[time_idx :: number]) == "table"
                and (values[time_idx :: number] :: { any }) or {}

            for _, v_idx in ipairs(value_indices) do
                local v_field = fields[v_idx] :: { [string]: any }
                local v_col = type(values[v_idx]) == "table" and (values[v_idx] :: { any }) or {}
                local points: { any } = {}
                local n = math.max(#ts_col, #v_col)
                for i = 1, n do
                    points[#points + 1] = {
                        timestamp_ms = ts_col[i],
                        value = v_col[i],
                    }
                end
                series[#series + 1] = {
                    name = str_or_nil(v_field.name) or str_or_nil(schema.name) or str_or_nil(ft.name),
                    labels = type(v_field.labels) == "table" and v_field.labels or {},
                    sample_count = #points,
                    points = points,
                }
            end
        end
    end
    return series
end

function M.query_prometheus(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local ds_uid, ds_err = url_guard.validate_uid(a.datasource_uid, "datasource_uid")
    if not ds_uid then return nil, ds_err end
    local allow_err = check_datasource_allowed(conn, ds_uid :: string)
    if allow_err then return nil, allow_err end

    local expr, expr_err = url_guard.req_string(a.expr, "expr", MAX_PROMQL_CHARS)
    if not expr then return nil, expr_err end

    local qtype, qt_err = url_guard.opt_string(a.query_type, "query_type", 16)
    if qt_err then return nil, qt_err end
    local query_type = qtype and (qtype :: string):lower() or "instant"
    if not VALID_QUERY_TYPES[query_type] then
        return nil, invalid("query_type must be 'instant' or 'range'")
    end

    local now_ms = math.floor(time.now():unix_nano() / 1000000)
    local end_ms, em_err = parse_timestamp_ms(a.end_time, "end_time")
    if em_err then return nil, em_err end
    if not end_ms then end_ms = now_ms end

    local start_ms, sm_err = parse_timestamp_ms(a.start_time, "start_time")
    if sm_err then return nil, sm_err end
    if not start_ms then
        local lookback = query_type == "range" and DEFAULT_RANGE_SECONDS or DEFAULT_INSTANT_LOOKBACK_SECONDS
        lookback = math.min(lookback, conn.max_query_range_seconds)
        start_ms = math.max(0, (end_ms :: number) - (lookback * 1000))
    end

    if (end_ms :: number) < (start_ms :: number) then
        return nil, invalid("end_time must be greater than or equal to start_time")
    end
    local range_seconds = ((end_ms :: number) - (start_ms :: number)) / 1000
    if range_seconds > conn.max_query_range_seconds then
        return nil, invalid(
            "Requested query range (" .. tostring(math.ceil(range_seconds))
                .. "s) exceeds connection max_query_range_seconds ("
                .. tostring(conn.max_query_range_seconds) .. "s)"
        )
    end

    local step_seconds, step_err = opt_int(a.step_seconds, "step_seconds", 1, 86400)
    if step_err then return nil, step_err end
    if query_type == "range" and step_seconds ~= nil then
        local est_points = math.floor(range_seconds / (step_seconds :: number)) + 1
        if est_points > MAX_PROMQL_POINTS then
            return nil, invalid(
                "Requested range and step_seconds would produce " .. tostring(est_points)
                    .. " samples (maximum " .. tostring(MAX_PROMQL_POINTS) .. ")"
            )
        end
    end

    local max_dp, dp_err = opt_int(a.max_data_points, "max_data_points", 1, MAX_PROMQL_DATA_POINTS)
    if dp_err then return nil, dp_err end

    -- Verify the target datasource exists and is a Prometheus datasource before querying.
    local ds_meta_res, ds_meta_err = M._api.get_datasource_by_uid(conn, ds_uid :: string, deadline)
    if not ds_meta_res then return nil, ds_meta_err end
    if not ds_meta_res.success then return ds_meta_res, nil end
    local ds_obj = type(ds_meta_res.data) == "table" and (ds_meta_res.data :: { [string]: any }) or {}
    local ds_type = str_or_nil(ds_obj.type)
    if not ds_type or (ds_type :: string):lower() ~= "prometheus" then
        return nil, invalid("Datasource '" .. (ds_uid :: string) .. "' has type '" .. tostring(ds_type or "unknown") .. "', expected 'prometheus'")
    end

    local query_entry: { [string]: any } = {
        refId = "A",
        datasource = {
            type = "prometheus",
            uid = ds_uid,
        },
        expr = expr,
        instant = query_type == "instant",
        range = query_type == "range",
        maxDataPoints = max_dp or 500,
    }
    if step_seconds ~= nil then
        query_entry.intervalMs = (step_seconds :: number) * 1000
    end

    local payload: { [string]: any } = {
        from = tostring(start_ms),
        to = tostring(end_ms),
        queries = { query_entry },
    }

    local res, r_err = M._api.query_datasource(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local data = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    local results = type(data.results) == "table" and (data.results :: { [string]: any }) or nil
    local ref_a = results and type(results.A) == "table" and (results.A :: { [string]: any }) or nil
    if not ref_a then
        return invalid_response(res.status_code, "Grafana POST /api/ds/query response missing results.A"), nil
    end

    if type(ref_a.error) == "string" and ref_a.error ~= "" then
        local q_status = tonumber(ref_a.status) or 400
        return {
            success = false,
            status_code = q_status,
            error_kind = q_status >= 500 and "server_error" or "request_failed",
            error = "Grafana PromQL query error: " .. url_guard.redact(ref_a.error, { conn.service_account_token }),
            retryable = q_status >= 500,
        }, nil
    end

    local frames = type(ref_a.frames) == "table" and (ref_a.frames :: { any }) or {}
    local series = normalize_prometheus_frames(frames)

    return {
        success = true,
        datasource_uid = ds_uid,
        query_type = query_type,
        expr = expr,
        from_ms = start_ms,
        to_ms = end_ms,
        series_count = #series,
        series = series,
    }, nil
end

local function list_alerts_impl(connection_id: any, args: any?, deadline: string?, max_cap: number, default_cap: number): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local active, ac_err = opt_bool(a.active, "active")
    if ac_err then return nil, ac_err end
    local silenced, si_err = opt_bool(a.silenced, "silenced")
    if si_err then return nil, si_err end
    local inhibited, in_err = opt_bool(a.inhibited, "inhibited")
    if in_err then return nil, in_err end
    local unprocessed, un_err = opt_bool(a.unprocessed, "unprocessed")
    if un_err then return nil, un_err end
    local receiver, rc_err = url_guard.opt_string(a.receiver, "receiver", 256)
    if rc_err then return nil, rc_err end
    local filters, fl_err = opt_string_array(a.filter, "filter", MAX_FILTERS, 256)
    if fl_err then return nil, fl_err end
    local limit, l_err = opt_int(a.limit, "limit", 1, max_cap)
    if l_err then return nil, l_err end

    local params: { [string]: any } = {}
    if active ~= nil then params.active = active end
    if silenced ~= nil then params.silenced = silenced end
    if inhibited ~= nil then params.inhibited = inhibited end
    if unprocessed ~= nil then params.unprocessed = unprocessed end
    if receiver then params.receiver = receiver end
    if filters then params.filter = filters end

    local res, r_err = M._api.list_alerts(conn, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_response(res.status_code, "Grafana Alertmanager list_alerts returned unexpected response shape"), nil
    end

    local cap = limit or default_cap
    local out: { any } = {}
    local total = 0
    for _, row in ipairs(res.data :: { any }) do
        if type(row) == "table" then
            total = total + 1
            if #out < cap then
                out[#out + 1] = normalize_alert(row)
            end
        end
    end

    return {
        success = true,
        alerts = out,
        total_count = total,
        truncated = total > #out,
    }, nil
end

function M.list_alerts(connection_id: any, args: any?, deadline: string?): (any?, error?)
    return list_alerts_impl(connection_id, args, deadline, 500, 200)
end

-- Dedicated source helper allowing full Alertmanager snapshot retrieval up to
-- 5,000 alerts so pull_alerts can stream deterministic slices without silently
-- truncating at the 500-alert tool cap.
function M.list_alerts_for_source(connection_id: any, args: any?, deadline: string?): (any?, error?)
    return list_alerts_impl(connection_id, args, deadline, 5000, 5000)
end

function M.list_alert_rules(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local folder_filter, ff_err = url_guard.opt_string(a.folder, "folder", 256)
    if ff_err then return nil, ff_err end
    local state_filter, sf_err = url_guard.opt_string(a.state, "state", 32)
    if sf_err then return nil, sf_err end
    if state_filter then
        local lower = (state_filter :: string):lower()
        if not VALID_RULE_STATES[lower] then
            return nil, invalid("state must be 'firing', 'pending', or 'inactive'")
        end
        state_filter = lower
    end
    local name_contains, nc_err = url_guard.opt_string(a.name_contains, "name_contains", 256)
    if nc_err then return nil, nc_err end
    local limit, l_err = opt_int(a.limit, "limit", 1, 500)
    if l_err then return nil, l_err end

    -- Enforce allowed_folder_uids strictly by verifiable group.folderUid
    -- (never fall back to mutable/colliding folder titles). Short-circuit empty
    -- allowlist intersections with 0 HTTP calls.
    if conn.allowed_folder_uids ~= nil and #conn.allowed_folder_uids == 0 then
        return {
            success = true,
            rules = {},
            total_count = 0,
            truncated = false,
        }, nil
    end

    local res, r_err = M._api.list_alert_rules(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local body = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    local data_obj = type(body.data) == "table" and (body.data :: { [string]: any }) or nil
    if not data_obj or not is_json_array(data_obj.groups) then
        return invalid_response(res.status_code, "Grafana list_alert_rules returned unexpected response shape"), nil
    end

    local cap = limit or 200
    local needle = name_contains and (name_contains :: string):lower() or nil
    local folder_lower = folder_filter and (folder_filter :: string):lower() or nil
    local out: { any } = {}
    local total = 0

    for _, grp in ipairs(data_obj.groups :: { any }) do
        if type(grp) == "table" then
            local gt = grp :: { [string]: any }
            local group_name = str_or_nil(gt.name)
            local file_name = str_or_nil(gt.file)
            local group_folder_uid = str_or_nil(gt.folderUid) or str_or_nil(gt.folderUID)
            local interval = gt.interval

            -- Fail-closed folder allowlist enforcement: require a verifiable
            -- allowed folderUid; groups omitting folderUid are ALWAYS excluded
            -- even if their folder/file title matches an allowed folder name.
            local folder_permitted = true
            if conn.allowed_folder_set ~= nil then
                folder_permitted = group_folder_uid ~= nil and is_folder_allowed(conn, group_folder_uid)
            end

            local ok_folder = folder_permitted and ((not folder_lower) or (file_name ~= nil and (file_name :: string):lower() == folder_lower))
            if ok_folder and type(gt.rules) == "table" then
                for _, rule in ipairs(gt.rules :: { any }) do
                    if type(rule) == "table" then
                        local rt = rule :: { [string]: any }
                        local r_name = str_or_nil(rt.name) or ""
                        local r_state = str_or_nil(rt.state)
                        local ok_state = (not state_filter) or (r_state ~= nil and (r_state :: string):lower() == state_filter)
                        local ok_name = (not needle) or (r_name:lower():find(needle :: string, 1, true) ~= nil)
                        if ok_state and ok_name then
                            total = total + 1
                            if #out < cap then
                                local alerts_list = type(rt.alerts) == "table" and (rt.alerts :: { any }) or {}
                                out[#out + 1] = {
                                    group = group_name,
                                    file = file_name,
                                    folder_uid = group_folder_uid,
                                    interval = interval,
                                    name = r_name,
                                    type = str_or_nil(rt.type),
                                    state = r_state,
                                    health = str_or_nil(rt.health),
                                    query = str_or_nil(rt.query),
                                    duration = tonumber(rt.duration),
                                    evaluation_time = tonumber(rt.evaluationTime),
                                    last_evaluation = str_or_nil(rt.lastEvaluation),
                                    labels = type(rt.labels) == "table" and rt.labels or {},
                                    annotations = type(rt.annotations) == "table" and rt.annotations or {},
                                    active_alerts_count = #alerts_list,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    return {
        success = true,
        rules = out,
        total_count = total,
        truncated = total > #out,
    }, nil
end

-- Verifies that a target dashboard belongs to an allowed folder whenever
-- allowed_folder_uids is configured. Short-circuits empty allowlist intersections
-- with zero HTTP calls.
local function verify_dashboard_folder_allowed(
    conn: any,
    dashboard_uid: string,
    deadline: string?
): (any?, error?)
    if conn.allowed_folder_set == nil then
        return nil, nil
    end
    if conn.allowed_folder_uids ~= nil and #conn.allowed_folder_uids == 0 then
        return nil, forbidden("Target dashboard '" .. dashboard_uid .. "' resides outside allowed_folder_uids")
    end
    local d_res, d_err = M._api.get_dashboard_by_uid(conn, dashboard_uid, deadline)
    if not d_res then return nil, d_err end
    if not d_res.success then return d_res, nil end
    local d_data = type(d_res.data) == "table" and (d_res.data :: { [string]: any }) or {}
    local d_meta = type(d_data.meta) == "table" and (d_data.meta :: { [string]: any }) or {}
    local folder_uid = str_or_nil(d_meta.folderUid) or str_or_nil(d_meta.folderUID)
    if not is_folder_allowed(conn, folder_uid) then
        return nil, forbidden("Target dashboard '" .. dashboard_uid .. "' resides outside allowed_folder_uids")
    end
    return nil, nil
end

function M.list_annotations(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local from_ms, fm_err = parse_timestamp_ms(a.from_ms ~= nil and a.from_ms or a.from, "from")
    if fm_err then return nil, fm_err end
    local to_ms, tm_err = parse_timestamp_ms(a.to_ms ~= nil and a.to_ms or a.to, "to")
    if tm_err then return nil, tm_err end
    if from_ms and to_ms and (to_ms :: number) < (from_ms :: number) then
        return nil, invalid("to must be greater than or equal to from")
    end

    local dashboard_uid, du_err = url_guard.opt_uid(a.dashboard_uid, "dashboard_uid")
    if du_err then return nil, du_err end
    local panel_id, pid_err = opt_int(a.panel_id, "panel_id", 1, 2147483647)
    if pid_err then return nil, pid_err end
    local tags, tag_err = opt_string_array(a.tags, "tags", MAX_TAGS, 128)
    if tag_err then return nil, tag_err end
    local ann_type, at_err = url_guard.opt_string(a.type, "type", 32)
    if at_err then return nil, at_err end
    if ann_type then
        local lower = (ann_type :: string):lower()
        if not VALID_ANNOTATION_TYPES[lower] then
            return nil, invalid("type must be 'annotation' or 'alert'")
        end
        ann_type = lower
    end
    local limit, l_err = opt_int(a.limit, "limit", 1, MAX_ANNOTATIONS_LIMIT)
    if l_err then return nil, l_err end

    -- Enforce allowed_folder_uids: when active, unscoped annotation listing is
    -- refused (fail closed) so restricted-folder annotations are never leaked,
    -- and dashboard-scoped listing verifies the target dashboard's folder first.
    if conn.allowed_folder_set ~= nil then
        if not dashboard_uid then
            return nil, forbidden("dashboard_uid is required for list_annotations when allowed_folder_uids is configured")
        end
        local fold_res, fold_err = verify_dashboard_folder_allowed(conn, dashboard_uid :: string, deadline)
        if fold_err then return nil, fold_err end
        if fold_res ~= nil then return fold_res, nil end
    end

    local params: { [string]: any } = {
        limit = limit or 100,
    }
    -- Grafana applies the time range only when both bounds are positive.
    if from_ms or to_ms then
        params.from = tostring(math.max(1, math.floor(from_ms or 1)))
        params.to = tostring(math.floor(to_ms or MAX_EPOCH_MS))
    end
    if dashboard_uid then params.dashboardUID = dashboard_uid end
    if panel_id then params.panelId = tostring(panel_id) end
    if tags then params.tags = tags end
    if ann_type then params.type = ann_type end

    local res, r_err = M._api.list_annotations(conn, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_response(res.status_code, "Grafana GET /api/annotations returned unexpected response shape"), nil
    end

    local out: { any } = {}
    for _, row in ipairs(res.data :: { any }) do
        if type(row) == "table" then
            out[#out + 1] = normalize_annotation(row)
        end
    end

    return {
        success = true,
        annotations = out,
    }, nil
end

function M.list_silences(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = M.load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local state_filter, sf_err = url_guard.opt_string(a.state, "state", 32)
    if sf_err then return nil, sf_err end
    if state_filter then
        local lower = (state_filter :: string):lower()
        if not VALID_SILENCE_STATES[lower] then
            return nil, invalid("state must be 'active', 'pending', or 'expired'")
        end
        state_filter = lower
    end
    local filters, fl_err = opt_string_array(a.filter, "filter", MAX_FILTERS, 256)
    if fl_err then return nil, fl_err end
    local limit, l_err = opt_int(a.limit, "limit", 1, 500)
    if l_err then return nil, l_err end

    local params: { [string]: any } = {}
    if filters then params.filter = filters end

    local res, r_err = M._api.list_silences(conn, params, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_response(res.status_code, "Grafana Alertmanager list_silences returned unexpected response shape"), nil
    end

    local cap = limit or 200
    local out: { any } = {}
    local total = 0
    for _, row in ipairs(res.data :: { any }) do
        if type(row) == "table" then
            local sil = normalize_silence(row)
            local ok_state = (not state_filter) or (type(sil.state) == "string" and (sil.state :: string):lower() == state_filter)
            if sil.id ~= "" and ok_state then
                total = total + 1
                if #out < cap then
                    out[#out + 1] = sil
                end
            end
        end
    end

    return {
        success = true,
        silences = out,
        total_count = total,
        truncated = total > #out,
    }, nil
end

local function create_annotation_impl(
    conn: any,
    a: { [string]: any },
    deadline: string?
): (any?, error?)
    local text, txt_err = url_guard.req_string(a.text, "text", MAX_ANNOTATION_TEXT)
    if not text then return nil, txt_err end

    local dashboard_uid, du_err = url_guard.opt_uid(a.dashboard_uid, "dashboard_uid")
    if du_err then return nil, du_err end

    local panel_id, pid_err = opt_int(a.panel_id, "panel_id", 1, 2147483647)
    if pid_err then return nil, pid_err end
    if panel_id ~= nil and not dashboard_uid then
        return nil, invalid("panel_id requires dashboard_uid")
    end

    local time_ms, tm_err = parse_timestamp_ms(a.time_ms ~= nil and a.time_ms or a.time, "time_ms")
    if tm_err then return nil, tm_err end
    local time_end_ms, tem_err = parse_timestamp_ms(a.time_end_ms ~= nil and a.time_end_ms or a.time_end, "time_end_ms")
    if tem_err then return nil, tem_err end
    if time_end_ms ~= nil then
        local start_ref = time_ms or math.floor(time.now():unix_nano() / 1000000)
        if (time_end_ms :: number) < start_ref then
            return nil, invalid("time_end_ms must be greater than or equal to time_ms")
        end
        time_ms = start_ref
    end

    local tags, tag_err = opt_string_array(a.tags, "tags", MAX_TAGS, 128)
    if tag_err then return nil, tag_err end

    -- Defense-in-depth: if allowed_folder_uids is configured and dashboard_uid
    -- is specified, verify the dashboard belongs to an allowed folder BEFORE writing.
    if dashboard_uid and conn.allowed_folder_set ~= nil then
        local fold_res, fold_err = verify_dashboard_folder_allowed(conn, dashboard_uid :: string, deadline)
        if fold_err then return nil, fold_err end
        if fold_res ~= nil then return fold_res, nil end
    end

    local payload: { [string]: any } = {
        text = text,
    }
    if dashboard_uid then payload.dashboardUID = dashboard_uid end
    if panel_id then payload.panelId = panel_id end
    if time_ms then payload.time = time_ms end
    if time_end_ms then payload.timeEnd = time_end_ms end
    if tags then payload.tags = tags end

    local res, r_err = M._api.create_annotation(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local d = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    local ann_id = id_str(d.id)
    if ann_id == "" then
        return invalid_response(res.status_code, "Grafana POST /api/annotations returned no annotation id", true), nil
    end

    return {
        success = true,
        id = ann_id,
        end_id = d.endId ~= nil and id_str(d.endId) or nil,
        message = str_or_nil(d.message) or "Annotation added",
        dashboard_uid = dashboard_uid,
        panel_id = panel_id,
        time_ms = time_ms,
        time_end_ms = time_end_ms,
        tags = tags or {},
    }, nil
end

function M.create_annotation(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local conf_err = require_confirm(a, "create_annotation")
    if conf_err then return nil, conf_err end
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end
    return create_annotation_impl(conn, a, deadline)
end

-- Dedicated sink write helper: reuses an already-loaded connection table when
-- supplied (avoiding redundant settings + runtime-context reads per write).
function M.write_annotation_for_sink(
    conn_or_id: any,
    payload_args: { [string]: any },
    deadline: string?
): (any?, error?)
    local conn = conn_or_id
    if type(conn_or_id) ~= "table" then
        local loaded, err = M.load_connection(conn_or_id, true)
        if not loaded then return nil, err end
        conn = loaded
    end
    return create_annotation_impl(conn, payload_args, deadline)
end

function M.create_silence(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local conf_err = require_confirm(a, "create_silence")
    if conf_err then return nil, conf_err end
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end

    if type(a.matchers) ~= "table" or not is_json_array(a.matchers) or #(a.matchers :: { any }) == 0 then
        return nil, invalid("matchers must be a non-empty array of matcher objects")
    end
    if #(a.matchers :: { any }) > MAX_MATCHERS then
        return nil, invalid("matchers may contain at most " .. tostring(MAX_MATCHERS) .. " entries")
    end

    local wire_matchers: { any } = {}
    for idx, m in ipairs(a.matchers :: { any }) do
        if type(m) ~= "table" then
            return nil, invalid("matchers[" .. tostring(idx) .. "] must be an object")
        end
        local mt = m :: { [string]: any }
        local m_name, mn_err = url_guard.req_string(mt.name, "matchers[" .. tostring(idx) .. "].name", 128)
        if not m_name then return nil, mn_err end
        local m_val, mv_err = url_guard.req_string(mt.value, "matchers[" .. tostring(idx) .. "].value", 512)
        if not m_val then return nil, mv_err end
        local is_regex, ir_err = opt_bool(mt.is_regex, "matchers[" .. tostring(idx) .. "].is_regex")
        if ir_err then return nil, ir_err end
        local is_equal, ie_err = opt_bool(mt.is_equal, "matchers[" .. tostring(idx) .. "].is_equal")
        if ie_err then return nil, ie_err end
        wire_matchers[#wire_matchers + 1] = {
            name = m_name,
            value = m_val,
            isRegex = is_regex == true,
            isEqual = is_equal ~= false,
        }
    end

    local comment, cm_err = url_guard.req_string(a.comment, "comment", MAX_SILENCE_COMMENT)
    if not comment then return nil, cm_err end

    local created_by, cb_err = url_guard.opt_string(a.created_by, "created_by", 128)
    if cb_err then return nil, cb_err end

    local now_sec = time.now():unix()
    local starts_sec, starts_iso, st_err = parse_rfc3339_sec(a.starts_at, "starts_at")
    if st_err then return nil, st_err end
    if not starts_sec then
        starts_sec = now_sec
        starts_iso = time.unix(now_sec, 0):utc():format(time.RFC3339)
    end

    local ends_sec, ends_iso, en_err = parse_rfc3339_sec(a.ends_at, "ends_at")
    if en_err then return nil, en_err end

    local duration_sec, dur_err = opt_int(a.duration_seconds, "duration_seconds", 60, url_guard.MAX_SILENCE_DURATION_SECONDS_CAP)
    if dur_err then return nil, dur_err end

    if ends_sec and duration_sec then
        return nil, invalid("Specify either ends_at or duration_seconds, not both")
    end
    if not ends_sec then
        if not duration_sec then
            return nil, invalid("Either ends_at or duration_seconds is required")
        end
        ends_sec = (starts_sec :: number) + (duration_sec :: number)
        ends_iso = time.unix(ends_sec :: number, 0):utc():format(time.RFC3339)
    end

    local effective_duration = (ends_sec :: number) - (starts_sec :: number)
    if effective_duration < 60 then
        return nil, invalid("Silence duration must be at least 60 seconds")
    end
    if effective_duration > conn.max_silence_duration_seconds then
        return nil, invalid(
            "Requested silence duration (" .. tostring(effective_duration)
                .. "s) exceeds connection max_silence_duration_seconds ("
                .. tostring(conn.max_silence_duration_seconds) .. "s)"
        )
    end

    local payload: { [string]: any } = {
        matchers = wire_matchers,
        startsAt = starts_iso,
        endsAt = ends_iso,
        createdBy = created_by or "kickside-grafana",
        comment = comment,
    }

    local res, r_err = M._api.create_silence(conn, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    local d = type(res.data) == "table" and (res.data :: { [string]: any }) or {}
    local silence_id = str_or_nil(d.silenceID) or str_or_nil(d.silenceId) or ""
    if silence_id == "" then
        return invalid_response(res.status_code, "Grafana POST /api/alertmanager/grafana/api/v2/silences returned no silenceID", true), nil
    end

    return {
        success = true,
        silence_id = silence_id,
        starts_at = starts_iso,
        ends_at = ends_iso,
        duration_seconds = effective_duration,
        created_by = payload.createdBy,
        comment = comment,
    }, nil
end

function M.expire_silence(connection_id: any, args: any, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local conf_err = require_confirm(a, "expire_silence")
    if conf_err then return nil, conf_err end
    local conn, err = M.load_connection(connection_id, true)
    if not conn then return nil, err end

    local silence_id, sid_err = url_guard.validate_id(a.silence_id, "silence_id")
    if not silence_id then return nil, sid_err end

    local res, r_err = M._api.expire_silence(conn, silence_id :: string, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    return {
        success = true,
        silence_id = silence_id,
        expired = true,
    }, nil
end

return M

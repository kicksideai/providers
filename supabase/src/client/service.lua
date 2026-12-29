-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Supabase service enforcing caller actor, component READ/WRITE
-- ACLs, strict NOT_FOUND hiding, server-side read_only refusal, allowed_tables and
-- allowed_buckets allowlists across all PostgREST/RPC/Storage operations, mandatory
-- non-empty filters + confirm=true on row updates/deletes, Auth Admin sensitive
-- field stripping, lossless paginated resource discovery, and fail-closed shape checks.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api

local DEFAULT_TIMEOUT_SECONDS = 15
local MAX_SELECT_LIMIT = 200
local MAX_INSERT_ROWS = 100
local MAX_DELETE_OBJECTS = 100
local MAX_SIGNED_URL_SECONDS = 86400

local BLOCKED_EDGE_HEADERS: { [string]: boolean } = {
    ["authorization"] = true,
    ["apikey"] = true,
    ["host"] = true,
    ["cookie"] = true,
    ["set-cookie"] = true,
    ["content-length"] = true,
    ["transfer-encoding"] = true,
    ["connection"] = true,
    ["proxy-authorization"] = true,
    ["x-forwarded-for"] = true,
    ["x-forwarded-host"] = true,
    ["x-forwarded-proto"] = true,
    ["x-forwarded-port"] = true,
    ["forwarded"] = true,
    ["x-real-ip"] = true,
    ["via"] = true,
    ["upgrade"] = true,
    ["keep-alive"] = true,
    ["trailer"] = true,
    ["te"] = true,
}

local RESERVED_POSTGREST_QUERY_PARAMS: { [string]: boolean } = {
    select = true,
    order = true,
    limit = true,
    offset = true,
    ["or"] = true,
    ["and"] = true,
    ["not"] = true,
    columns = true,
    on_conflict = true,
}

local SENSITIVE_METADATA_PATTERNS: { string } = {
    "password",
    "token",
    "secret",
    "apikey",
    "api_key",
    "credential",
    "private_key",
    "cookie",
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

local function is_json_object(v: any): boolean
    if type(v) ~= "table" then return false end
    local t = v :: { [any]: any }
    if next(t) == nil then return false end
    for k, _ in pairs(t) do
        if type(k) ~= "string" then return false end
    end
    return true
end

local function is_json_object_or_empty(v: any): boolean
    if type(v) ~= "table" then return false end
    for k, _ in pairs(v :: { [any]: any }) do
        if type(k) ~= "string" then return false end
    end
    return true
end

local function invalid_shape(status: any, expected: string): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "Supabase API returned unexpected response shape (expected " .. expected .. ")",
        retryable = true,
    }
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Supabase requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("Supabase connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "Supabase connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Supabase connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local project_ref, pref_err = url_guard.validate_project_ref(cfg.project_ref)
    if not project_ref then return nil, pref_err end

    local api_key = type(cfg.api_key) == "string" and trim(cfg.api_key) or ""
    if api_key == "" then
        return nil, invalid("Supabase connection is missing an api_key")
    end

    local default_schema = "public"
    if cfg.default_schema ~= nil and trim(cfg.default_schema) ~= "" then
        local valid_schema, sch_err = url_guard.validate_identifier(cfg.default_schema, "default_schema")
        if not valid_schema then return nil, sch_err end
        default_schema = valid_schema :: string
    elseif cfg.default_schema ~= nil and type(cfg.default_schema) ~= "string" then
        return nil, invalid("default_schema must be a string")
    end

    local access_mode = cfg.access_mode == "read_write" and "read_write" or "read_only"
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Connection is configured in read-only mode" })
    end

    local _raw_tbl_set, tbl_list, tbl_err = url_guard.parse_allowlist(cfg.allowed_tables, url_guard.validate_table_allowlist_entry, "allowed_tables")
    if tbl_err then return nil, tbl_err end
    local tbl_qualified_set: { [string]: boolean } = {}
    for _, entry in ipairs(tbl_list) do
        if entry:find(".", 1, true) then
            tbl_qualified_set[entry] = true
        else
            tbl_qualified_set[default_schema .. "." .. entry] = true
        end
    end

    local bkt_set, bkt_list, bkt_err = url_guard.parse_allowlist(cfg.allowed_buckets, url_guard.validate_bucket, "allowed_buckets")
    if bkt_err then return nil, bkt_err end

    return {
        component_id = connection_id,
        connection_id = connection_id,
        project_ref = project_ref,
        api_key = api_key,
        default_schema = default_schema,
        access_mode = access_mode,
        allowed_tables = tbl_list,
        allowed_tables_qualified_set = tbl_qualified_set,
        has_table_allowlist = #tbl_list > 0,
        allowed_buckets = bkt_list,
        allowed_buckets_set = bkt_set,
        has_bucket_allowlist = #bkt_list > 0,
        timeout_seconds = clamp_number(cfg.timeout_seconds, DEFAULT_TIMEOUT_SECONDS, 5, 120),
    }, nil
end

-- Validates connection credentials, access_mode, and resolved origin before
-- item-level work (used by writable sink to classify broken connection/endpoint
-- config as invalid_config scope=connection instead of poisoning items).
function M.validate_connection(connection_id: any, write: boolean): (boolean, error?)
    local conn, err = load_connection(connection_id, write)
    if not conn then return false, err end
    local origin, o_err = url_guard.resolve_origin(conn.project_ref)
    if not origin then return false, o_err end
    return true, nil
end

local function table_is_allowed(conn: any, name: string, effective_schema: string?): boolean
    if not conn.has_table_allowlist then return true end
    local sch = (type(effective_schema) == "string" and effective_schema ~= "") and effective_schema or conn.default_schema
    return conn.allowed_tables_qualified_set[sch .. "." .. name] == true
end

local function require_table_allowed(conn: any, name: string, kind_label: string?, effective_schema: string?): error?
    if not conn.has_table_allowlist then return nil end
    local sch = (type(effective_schema) == "string" and effective_schema ~= "") and effective_schema or conn.default_schema
    if not table_is_allowed(conn, name, sch) then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Supabase " .. (kind_label or "table") .. " '" .. sch .. "." .. name .. "' is not in connection allowed_tables",
        })
    end
    return nil
end

local function bucket_is_allowed(conn: any, bucket: string): boolean
    if not conn.has_bucket_allowlist then return true end
    return conn.allowed_buckets_set[bucket] == true
end

local function require_bucket_allowed(conn: any, bucket: string): error?
    if not conn.has_bucket_allowlist then return nil end
    if not bucket_is_allowed(conn, bucket) then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "Supabase Storage bucket '" .. bucket .. "' is not in connection allowed_buckets",
        })
    end
    return nil
end

local function resolve_schema(conn: any, raw_schema: any): (string?, boolean, error?)
    if raw_schema == nil or (type(raw_schema) == "string" and trim(raw_schema) == "") then
        return conn.default_schema, false, nil
    end
    local valid, err = url_guard.validate_identifier(raw_schema, "schema")
    if not valid then return nil, false, err end
    return valid, true, nil
end

local function api_schema_arg(schema: string, is_explicit: boolean): string?
    if is_explicit or schema ~= "public" then
        return schema
    end
    return nil
end

local function validate_filters_map(raw: any, required_non_empty: boolean): ({ [string]: string }?, error?)
    if raw == nil then
        if required_non_empty then
            return nil, invalid("non-empty filters map is required to prevent accidental full-table mutation")
        end
        return nil, nil
    end
    if not is_json_object_or_empty(raw) then
        return nil, invalid("filters must be an object mapping column names to PostgREST filter strings")
    end
    local out: { [string]: string } = {}
    local count = 0
    for k, v in pairs(raw :: { [string]: any }) do
        local col, c_err = url_guard.validate_identifier(k, "filter column")
        if not col then return nil, c_err end
        if RESERVED_POSTGREST_QUERY_PARAMS[string.lower(col :: string)] then
            return nil, invalid("filter column '" .. (col :: string) .. "' is a reserved PostgREST query modifier and cannot be used as a filter key")
        end
        local val, v_err = url_guard.validate_postgrest_filter_value(v, col :: string)
        if not val then return nil, v_err end
        out[col :: string] = val :: string
        count = count + 1
    end
    if required_non_empty and count == 0 then
        return nil, invalid("non-empty filters map is required to prevent accidental full-table mutation")
    end
    if count == 0 then return nil, nil end
    return out, nil
end

local function validate_on_conflict(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid("on_conflict must be a comma-separated string of column names")
    end
    local text = trim(raw)
    if text == "" then return nil, nil end
    local cols: { string } = {}
    for part in (text .. ","):gmatch("([^,]*),") do
        local c, c_err = url_guard.validate_identifier(trim(part), "on_conflict column")
        if not c then return nil, c_err end
        cols[#cols + 1] = c :: string
    end
    return table.concat(cols, ","), nil
end

-- Parses PostgREST Swagger/OpenAPI spec (`GET /rest/v1/`) into sorted tables and RPCs.
local function parse_openapi_spec(spec: { [string]: any }): ({ { [string]: any } }, { { [string]: any } })
    local paths = type(spec.paths) == "table" and (spec.paths :: { [string]: any }) or {}
    local defs = type(spec.definitions) == "table" and (spec.definitions :: { [string]: any })
        or (type(spec.components) == "table" and type((spec.components :: { [string]: any }).schemas) == "table"
            and ((spec.components :: { [string]: any }).schemas :: { [string]: any }) or {})

    local tables: { { [string]: any } } = {}
    local rpcs: { { [string]: any } } = {}

    for path_key, path_item in pairs(paths) do
        if type(path_key) == "string" and type(path_item) == "table" and path_key ~= "/" then
            local pt = path_item :: { [string]: any }
            local methods: { string } = {}
            for _, m in ipairs({ "get", "post", "patch", "delete" }) do
                if type(pt[m]) == "table" then
                    methods[#methods + 1] = string.upper(m)
                end
            end

            local rpc_name = path_key:match("^/rpc/([^/]+)$")
            if rpc_name then
                local valid_fn = url_guard.validate_identifier(rpc_name, "rpc")
                if valid_fn then
                    local summary = (type(pt.post) == "table" and (pt.post :: { [string]: any }).summary)
                        or (type(pt.get) == "table" and (pt.get :: { [string]: any }).summary)
                        or nil
                    rpcs[#rpcs + 1] = {
                        name = valid_fn,
                        methods = methods,
                        summary = type(summary) == "string" and summary or nil,
                    }
                end
            else
                local tbl_name = path_key:match("^/([^/]+)$")
                if tbl_name then
                    local valid_tbl = url_guard.validate_identifier(tbl_name, "table")
                    if valid_tbl then
                        local def = type(defs[valid_tbl :: string]) == "table" and (defs[valid_tbl :: string] :: { [string]: any }) or nil
                        local req_set: { [string]: boolean } = {}
                        if def and type(def.required) == "table" then
                            for _, rname in ipairs(def.required :: { any }) do
                                if type(rname) == "string" then req_set[rname] = true end
                            end
                        end
                        local columns: { { [string]: any } } = {}
                        if def and type(def.properties) == "table" then
                            local col_names: { string } = {}
                            for cname, _ in pairs(def.properties :: { [string]: any }) do
                                if type(cname) == "string" then col_names[#col_names + 1] = cname end
                            end
                            table.sort(col_names)
                            for _, cname in ipairs(col_names) do
                                local cdef = (def.properties :: { [string]: any })[cname]
                                if type(cdef) == "table" then
                                    local cd = cdef :: { [string]: any }
                                    columns[#columns + 1] = {
                                        name = cname,
                                        type = type(cd.type) == "string" and cd.type or nil,
                                        format = type(cd.format) == "string" and cd.format or nil,
                                        description = type(cd.description) == "string" and cd.description or nil,
                                        required = req_set[cname] == true,
                                    }
                                end
                            end
                        end
                        tables[#tables + 1] = {
                            name = valid_tbl,
                            methods = methods,
                            description = def and type(def.description) == "string" and def.description or nil,
                            columns = columns,
                        }
                    end
                end
            end
        end
    end

    table.sort(tables, function(a, b) return tostring(a.name) < tostring(b.name) end)
    table.sort(rpcs, function(a, b) return tostring(a.name) < tostring(b.name) end)
    return tables, rpcs
end

local function is_sensitive_key(k: string): boolean
    local lowered = string.lower(k)
    for _, pat in ipairs(SENSITIVE_METADATA_PATTERNS) do
        if lowered:find(pat, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function sanitize_metadata(v: any, depth: number): any
    if type(v) ~= "table" then
        return v
    end
    if depth > 8 then
        return "[REDACTED_DEPTH]"
    end
    if is_json_array(v) then
        local arr: { any } = {}
        for i, item in ipairs(v :: { any }) do
            arr[i] = sanitize_metadata(item, depth + 1)
        end
        return arr
    end
    local out: { [string]: any } = {}
    for k, val in pairs(v :: { [string]: any }) do
        if type(k) == "string" and not is_sensitive_key(k) then
            out[k] = sanitize_metadata(val, depth + 1)
        end
    end
    return out
end

-- Strict allowlist projection for Supabase Auth Admin user records so password
-- hashes, confirmation/recovery/email-change tokens, and identity secrets are
-- NEVER leaked to callers.
local function sanitize_auth_user(raw: any): { [string]: any }
    local r = type(raw) == "table" and (raw :: { [string]: any }) or {}
    local out: { [string]: any } = {
        id = api.id_to_string(r.id),
        aud = type(r.aud) == "string" and r.aud or nil,
        role = type(r.role) == "string" and r.role or nil,
        email = type(r.email) == "string" and r.email or nil,
        phone = type(r.phone) == "string" and r.phone or nil,
        email_confirmed_at = type(r.email_confirmed_at) == "string" and r.email_confirmed_at or nil,
        phone_confirmed_at = type(r.phone_confirmed_at) == "string" and r.phone_confirmed_at or nil,
        confirmed_at = type(r.confirmed_at) == "string" and r.confirmed_at or nil,
        last_sign_in_at = type(r.last_sign_in_at) == "string" and r.last_sign_in_at or nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
        is_anonymous = type(r.is_anonymous) == "boolean" and r.is_anonymous or nil,
        banned_until = type(r.banned_until) == "string" and r.banned_until or nil,
    }
    if type(r.app_metadata) == "table" then
        out.app_metadata = sanitize_metadata(r.app_metadata, 0)
    end
    if type(r.user_metadata) == "table" then
        out.user_metadata = sanitize_metadata(r.user_metadata, 0)
    end
    return out
end

local function normalize_bucket(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.id) == "string" and trim(r.id) or ""
    local name = type(r.name) == "string" and trim(r.name) or id
    if id == "" then id = name end
    if id == "" then return nil end
    return {
        id = id,
        name = name,
        public = r.public == true,
        file_size_limit = tonumber(r.file_size_limit),
        allowed_mime_types = is_json_array(r.allowed_mime_types) and r.allowed_mime_types or nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
    }
end

local function normalize_object(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local name = type(r.name) == "string" and r.name or ""
    if name == "" then return nil end
    local meta = type(r.metadata) == "table" and (r.metadata :: { [string]: any }) or nil
    return {
        id = type(r.id) == "string" and r.id or nil,
        name = name,
        is_folder = r.id == nil,
        created_at = type(r.created_at) == "string" and r.created_at or nil,
        updated_at = type(r.updated_at) == "string" and r.updated_at or nil,
        last_accessed_at = type(r.last_accessed_at) == "string" and r.last_accessed_at or nil,
        size = meta and tonumber(meta.size) or nil,
        mimetype = meta and type(meta.mimetype) == "string" and meta.mimetype or nil,
        etag = meta and type(meta.eTag) == "string" and meta.eTag or nil,
    }
end

-- Validates project_ref + api_key against GET /rest/v1/ (PostgREST OpenAPI root spec).
function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local origin, o_err = url_guard.resolve_origin(conn.project_ref)
    if not origin then return nil, o_err end

    local res, r_err = M._api.get_openapi_spec(conn, conn.default_schema, deadline)
    if not res then return nil, r_err end
    if not res.success then
        return {
            success = false,
            error = tostring(res.error or "Supabase test_connection failed"),
        }, nil
    end
    if not is_json_object_or_empty(res.data) or (type((res.data :: { [string]: any }).paths) ~= "table" and type((res.data :: { [string]: any }).swagger) ~= "string" and type((res.data :: { [string]: any }).openapi) ~= "string") then
        return {
            success = false,
            error = "Supabase API returned unexpected response shape for /rest/v1/ OpenAPI spec",
        }, nil
    end
    local tables, rpcs = parse_openapi_spec(res.data :: { [string]: any })
    return {
        success = true,
        details = {
            project_ref = conn.project_ref,
            api_origin = origin,
            schema = conn.default_schema,
            tables_count = #tables,
            rpcs_count = #rpcs,
            access_mode = conn.access_mode,
        },
    }, nil
end

local function normalize_discovery_type(raw: string): string?
    local t = string.lower(raw)
    if t == "supabase_table" or t == "table" or t == "tables" then
        return "supabase_table"
    elseif t == "supabase_bucket" or t == "bucket" or t == "buckets" then
        return "supabase_bucket"
    end
    return nil
end

local function parse_discovery_cursor(raw: string): number?
    local n_str = raw:match("^o=(%d+)$")
    if not n_str then return nil end
    local n = tonumber(n_str)
    if not n or n < 0 or n ~= math.floor(n) then return nil end
    return n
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

-- Conforms strictly to kickside.connection:connection.discover_resources
-- (additionalProperties: false -> ONLY { success, resources?, next_cursor?, error? }).
-- Single load_connection, discovers PostgREST tables/views and Storage buckets
-- (gracefully degrading ONLY on HTTP 403 for buckets when type is unspecified),
-- enforcing allowed_tables and allowed_buckets with lossless cursor pagination.
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filter_type_raw = trim(a.type)
    local want_tables = true
    local want_buckets = true
    local explicit_type = false
    if filter_type_raw ~= "" then
        local canonical = normalize_discovery_type(filter_type_raw)
        if not canonical then
            return { success = true, resources = {} }, nil
        end
        explicit_type = true
        want_tables = canonical == "supabase_table"
        want_buckets = canonical == "supabase_bucket"
    end

    local q_lower = string.lower(trim(a.q))
    local limit = clamp_number(a.limit, 100, 1, 1000)
    local offset = 0
    local cursor_str = trim(a.cursor)
    if cursor_str ~= "" then
        local parsed_off = parse_discovery_cursor(cursor_str)
        if not parsed_off then
            return { success = false, error = "Invalid Supabase discovery cursor" }, nil
        end
        offset = parsed_off :: number
    end

    local table_caps: { string } = conn.access_mode == "read_write"
        and { "read", "write", "source", "sink" }
        or { "read", "source" }
    local bucket_caps: { string } = conn.access_mode == "read_write"
        and { "read", "write" }
        or { "read" }

    local all_items: { { [string]: any } } = {}
    local succeeded = 0
    local forbidden_err: string? = nil

    if want_tables then
        local res, r_err = M._api.get_openapi_spec(conn, conn.default_schema, deadline)
        if not res then return nil, r_err end
        if not res.success then
            if res.status_code == 403 and not explicit_type then
                forbidden_err = tostring(res.error or "Forbidden discovering Supabase tables")
            else
                return {
                    success = false,
                    error = tostring(res.error or "Failed to discover Supabase tables"),
                }, nil
            end
        else
            if not is_json_object_or_empty(res.data) or type((res.data :: { [string]: any }).paths) ~= "table" then
                return {
                    success = false,
                    error = "Supabase API returned unexpected response shape while discovering tables",
                }, nil
            end
            succeeded = succeeded + 1
            local tables = parse_openapi_spec(res.data :: { [string]: any })
            for _, tbl in ipairs(tables) do
                local name = tostring(tbl.name)
                if table_is_allowed(conn, name, conn.default_schema) then
                    local row: { [string]: any } = {
                        type = "supabase_table",
                        id = conn.default_schema .. "." .. name,
                        key = name,
                        name = name,
                        description = tbl.description,
                        selectable = true,
                        capabilities = table_caps,
                        metadata = {
                            schema = conn.default_schema,
                            columns_count = type(tbl.columns) == "table" and #(tbl.columns :: { any }) or 0,
                            methods = tbl.methods,
                        },
                    }
                    if resource_matches_query(row, q_lower) then
                        all_items[#all_items + 1] = row
                    end
                end
            end
        end
    end

    if want_buckets then
        local res, r_err = M._api.list_buckets(conn, deadline)
        if not res then return nil, r_err end
        if not res.success then
            if res.status_code == 403 and not explicit_type then
                forbidden_err = forbidden_err or tostring(res.error or "Forbidden discovering Supabase Storage buckets")
            else
                return {
                    success = false,
                    error = tostring(res.error or "Failed to discover Supabase Storage buckets"),
                }, nil
            end
        else
            if not is_json_array(res.data) then
                return {
                    success = false,
                    error = "Supabase API returned unexpected response shape while discovering Storage buckets",
                }, nil
            end
            succeeded = succeeded + 1
            local buckets: { { [string]: any } } = {}
            for _, raw_b in ipairs(res.data :: { any }) do
                local b = normalize_bucket(raw_b)
                if b and bucket_is_allowed(conn, tostring(b.id)) then
                    buckets[#buckets + 1] = b
                end
            end
            table.sort(buckets, function(x, y) return tostring(x.id) < tostring(y.id) end)
            for _, b in ipairs(buckets) do
                local row: { [string]: any } = {
                    type = "supabase_bucket",
                    id = tostring(b.id),
                    key = tostring(b.id),
                    name = tostring(b.name),
                    selectable = true,
                    capabilities = bucket_caps,
                    metadata = {
                        public = b.public == true,
                        file_size_limit = b.file_size_limit,
                    },
                }
                if resource_matches_query(row, q_lower) then
                    all_items[#all_items + 1] = row
                end
            end
        end
    end

    if succeeded == 0 and forbidden_err ~= nil then
        return {
            success = false,
            error = forbidden_err,
        }, nil
    end

    local page: { any } = {}
    local start_idx = offset + 1
    local end_idx = math.min(#all_items, offset + limit)
    for i = start_idx, end_idx do
        page[#page + 1] = all_items[i]
    end

    local out: { [string]: any } = {
        success = true,
        resources = page,
    }
    if end_idx < #all_items then
        out.next_cursor = "o=" .. tostring(end_idx)
    end
    return out, nil
end

-- ─── Read operations (ACCESS.READ) ──────────────────────────────────────

function M.list_tables(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local schema, schema_explicit, s_err = resolve_schema(conn, a.schema)
    if not schema then return nil, s_err end

    local include_rpcs = a.include_rpcs ~= false
    local q_lower = string.lower(trim(a.query))
    local limit = clamp_number(a.limit, 100, 1, 500)

    local res, r_err = M._api.get_openapi_spec(conn, api_schema_arg(schema :: string, schema_explicit), deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object_or_empty(res.data) or type((res.data :: { [string]: any }).paths) ~= "table" then
        return invalid_shape(res.status_code, "PostgREST OpenAPI spec object with paths"), nil
    end

    local raw_tables, raw_rpcs = parse_openapi_spec(res.data :: { [string]: any })
    local tables: { any } = {}
    for _, tbl in ipairs(raw_tables) do
        local name = tostring(tbl.name)
        if table_is_allowed(conn, name, schema) and (q_lower == "" or string.lower(name):find(q_lower, 1, true) ~= nil) then
            if #tables < limit then
                tables[#tables + 1] = tbl
            end
        end
    end

    local rpcs: { any } = {}
    if include_rpcs then
        for _, rpc in ipairs(raw_rpcs) do
            local name = tostring(rpc.name)
            if table_is_allowed(conn, name, schema) and (q_lower == "" or string.lower(name):find(q_lower, 1, true) ~= nil) then
                if #rpcs < limit then
                    rpcs[#rpcs + 1] = rpc
                end
            end
        end
    end

    return {
        success = true,
        schema = schema,
        tables = tables,
        rpcs = rpcs,
        tables_count = #tables,
        rpcs_count = #rpcs,
    }, nil
end

function M.select_rows(
    connection_id: any,
    args: any,
    deadline: string?,
    internal_opts: { allow_or_clause?: boolean, max_limit?: number, skip_count?: boolean }?
): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local iopts = internal_opts or {}

    local tbl, t_err = url_guard.validate_identifier(a.table, "table")
    if not tbl then return nil, t_err end

    local schema, schema_explicit, s_err = resolve_schema(conn, a.schema)
    if not schema then return nil, s_err end

    local allow_err = require_table_allowed(conn, tbl :: string, "table", schema)
    if allow_err then return nil, allow_err end

    local select_expr, sel_err = url_guard.validate_select_expr(a.select)
    if not select_expr then return nil, sel_err end

    local embedded_rels, rel_err = url_guard.extract_select_relations(select_expr)
    if not embedded_rels then return nil, rel_err end
    for _, rel_name in ipairs(embedded_rels :: { string }) do
        local rel_allow_err = require_table_allowed(conn, rel_name, "embedded table", schema)
        if rel_allow_err then return nil, rel_allow_err end
    end

    local filters, f_err = validate_filters_map(a.filters, false)
    if f_err then return nil, f_err end

    local order_expr, ord_err = url_guard.validate_order_expr(a.order)
    if ord_err then return nil, ord_err end

    local max_lim = iopts.max_limit or MAX_SELECT_LIMIT
    local limit = clamp_number(a.limit, 50, 1, max_lim)
    local offset = 0
    if a.offset ~= nil then
        local n = tonumber(a.offset)
        if not n or n ~= n or n < 0 or n ~= math.floor(n) then
            return nil, invalid("offset must be a non-negative integer")
        end
        offset = n
    end

    local or_clause: string? = nil
    if iopts.allow_or_clause and type(a.or_clause) == "string" and a.or_clause ~= "" then
        or_clause = a.or_clause
    end

    local res, r_err = M._api.select_rows(conn, tbl :: string, {
        schema = api_schema_arg(schema :: string, schema_explicit),
        select = select_expr,
        filters = filters,
        or_clause = or_clause,
        order = order_expr,
        limit = limit,
        offset = offset,
        skip_count = iopts.skip_count == true,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_shape(res.status_code, "JSON array of rows"), nil
    end

    local rows = res.data :: { any }
    return {
        success = true,
        table = tbl,
        schema = schema,
        rows = rows,
        count = #rows,
        total_count = res.total_count,
    }, nil
end

function M.call_rpc_readonly(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local fn, f_err = url_guard.validate_identifier(a.function_name, "function_name")
    if not fn then return nil, f_err end

    local schema, schema_explicit, s_err = resolve_schema(conn, a.schema)
    if not schema then return nil, s_err end

    local allow_err = require_table_allowed(conn, fn :: string, "RPC", schema)
    if allow_err then return nil, allow_err end

    local clean_params: { [string]: string } = {}
    if a.params ~= nil then
        if not is_json_object_or_empty(a.params) then
            return nil, invalid("params must be an object of scalar key-value pairs")
        end
        for k, v in pairs(a.params :: { [string]: any }) do
            local pk, pk_err = url_guard.validate_identifier(k, "RPC parameter")
            if not pk then return nil, pk_err end
            if RESERVED_POSTGREST_QUERY_PARAMS[string.lower(pk :: string)] then
                return nil, invalid("RPC parameter '" .. (pk :: string) .. "' is a reserved PostgREST query modifier and cannot be passed via GET RPC")
            end
            local tv = type(v)
            if tv == "string" then
                if (v :: string):find("[%c]") then
                    return nil, invalid("RPC parameter '" .. (pk :: string) .. "' must not contain control characters")
                end
                clean_params[pk :: string] = v :: string
            elseif tv == "number" then
                clean_params[pk :: string] = api.id_to_string(v)
            elseif tv == "boolean" then
                clean_params[pk :: string] = v and "true" or "false"
            else
                return nil, invalid("GET read-only RPC parameter '" .. (pk :: string) .. "' must be a string, number, or boolean")
            end
        end
    end

    local res, r_err = M._api.call_rpc_readonly(conn, fn :: string, clean_params, { schema = api_schema_arg(schema :: string, schema_explicit) }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    return {
        success = true,
        function_name = fn,
        schema = schema,
        result = res.data,
    }, nil
end

function M.list_buckets(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local q_lower = string.lower(trim(a.query))
    local limit = clamp_number(a.limit, 100, 1, 200)

    local res, r_err = M._api.list_buckets(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_shape(res.status_code, "JSON array of Storage buckets"), nil
    end

    local buckets: { any } = {}
    for _, raw_b in ipairs(res.data :: { any }) do
        local b = normalize_bucket(raw_b)
        if b and bucket_is_allowed(conn, tostring(b.id)) then
            local matches = q_lower == ""
                or string.lower(tostring(b.id)):find(q_lower, 1, true) ~= nil
                or string.lower(tostring(b.name)):find(q_lower, 1, true) ~= nil
            if matches and #buckets < limit then
                buckets[#buckets + 1] = b
            end
        end
    end
    table.sort(buckets, function(x, y) return tostring(x.id) < tostring(y.id) end)

    return {
        success = true,
        buckets = buckets,
        count = #buckets,
    }, nil
end

function M.list_objects(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local bucket, b_err = url_guard.validate_bucket(a.bucket, "bucket")
    if not bucket then return nil, b_err end
    local allow_err = require_bucket_allowed(conn, bucket :: string)
    if allow_err then return nil, allow_err end

    local prefix, p_err = url_guard.validate_object_path(a.prefix, "prefix", true)
    if prefix == nil then return nil, p_err end

    local limit = clamp_number(a.limit, 50, 1, 200)
    local offset = 0
    if a.offset ~= nil then
        local n = tonumber(a.offset)
        if not n or n ~= n or n < 0 or n ~= math.floor(n) then
            return nil, invalid("offset must be a non-negative integer")
        end
        offset = n
    end

    local payload: { [string]: any } = {
        prefix = prefix :: string,
        limit = limit,
        offset = offset,
    }
    if a.search ~= nil then
        if type(a.search) ~= "string" then
            return nil, invalid("search must be a string")
        end
        local s = trim(a.search)
        if s ~= "" then
            if #s > 256 or s:find("[%c]") then
                return nil, invalid("search contains disallowed characters")
            end
            payload.search = s
        end
    end

    local res, r_err = M._api.list_objects(conn, bucket :: string, payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_shape(res.status_code, "JSON array of Storage objects"), nil
    end

    local objects: { any } = {}
    for _, raw_o in ipairs(res.data :: { any }) do
        local obj = normalize_object(raw_o)
        if obj then
            objects[#objects + 1] = obj
        end
    end

    return {
        success = true,
        bucket = bucket,
        prefix = prefix,
        objects = objects,
        count = #objects,
    }, nil
end

function M.create_signed_url(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local bucket, b_err = url_guard.validate_bucket(a.bucket, "bucket")
    if not bucket then return nil, b_err end
    local allow_err = require_bucket_allowed(conn, bucket :: string)
    if allow_err then return nil, allow_err end

    local path, p_err = url_guard.validate_object_path(a.path, "path", false)
    if not path then return nil, p_err end

    local expires_in = 3600
    if a.expires_in ~= nil then
        local n = tonumber(a.expires_in)
        if not n or n ~= n or n ~= math.floor(n) or n < 1 or n > MAX_SIGNED_URL_SECONDS then
            return nil, invalid("expires_in must be an integer between 1 and 86400 seconds")
        end
        expires_in = n
    end

    local res, r_err = M._api.create_signed_url(conn, bucket :: string, path :: string, expires_in, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object(res.data) then
        return invalid_shape(res.status_code, "signed URL object"), nil
    end
    local dt = res.data :: { [string]: any }
    local raw_signed = type(dt.signedURL) == "string" and trim(dt.signedURL)
        or (type(dt.signedUrl) == "string" and trim(dt.signedUrl) or "")
    if raw_signed == "" or raw_signed:sub(1, 2) == "//" then
        return invalid_shape(res.status_code, "same-origin signedURL"), nil
    end

    local origin, o_err = url_guard.resolve_origin(conn.project_ref)
    if not origin then return nil, o_err end

    local candidate_url: string
    if raw_signed:sub(1, 12) == "/storage/v1/" then
        candidate_url = (origin :: string) .. raw_signed
    elseif raw_signed:sub(1, 1) == "/" then
        candidate_url = (origin :: string) .. "/storage/v1" .. raw_signed
    else
        candidate_url = raw_signed
    end

    local validated, _v_err = url_guard.validate_url(candidate_url, conn.project_ref)
    local expected_sign_prefix = (origin :: string):gsub("/+$", "")
        .. "/storage/v1/object/sign/"
        .. url_guard.encode_component(bucket :: string)
        .. "/"
    if not validated or (validated :: string):sub(1, #expected_sign_prefix) ~= expected_sign_prefix then
        return invalid_shape(res.status_code, "same-origin signedURL for bucket " .. (bucket :: string)), nil
    end

    return {
        success = true,
        bucket = bucket,
        path = path,
        expires_in = expires_in,
        signed_url = validated,
    }, nil
end

function M.list_auth_users(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local page = 1
    if a.page ~= nil then
        local n = tonumber(a.page)
        if not n or n ~= n or n < 1 or n ~= math.floor(n) then
            return nil, invalid("page must be a positive integer")
        end
        page = n
    end
    local per_page = clamp_number(a.per_page, 50, 1, 100)

    local res, r_err = M._api.list_auth_users(conn, { page = page, per_page = per_page }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_object_or_empty(res.data) or not is_json_array((res.data :: { [string]: any }).users) then
        return invalid_shape(res.status_code, "Auth Admin users object with users array"), nil
    end
    local dt = res.data :: { [string]: any }
    local users: { any } = {}
    for _, raw_u in ipairs(dt.users :: { any }) do
        users[#users + 1] = sanitize_auth_user(raw_u)
    end

    return {
        success = true,
        users = users,
        count = #users,
        page = page,
        per_page = per_page,
        total = tonumber(dt.total),
        next_page = tonumber(dt.nextPage),
    }, nil
end

-- ─── Write operations (ACCESS.WRITE + read_write) ───────────────────────

local function validate_row_object(row: any, label: string): ({ [string]: any }?, error?)
    if not is_json_object(row) then
        return nil, invalid(label .. " must be a non-empty JSON object")
    end
    local out: { [string]: any } = {}
    for k, v in pairs(row :: { [string]: any }) do
        local col, c_err = url_guard.validate_identifier(k, label .. " column")
        if not col then return nil, c_err end
        out[col :: string] = v
    end
    return out, nil
end

function M.insert_rows(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local tbl, t_err = url_guard.validate_identifier(a.table, "table")
    if not tbl then return nil, t_err end

    local schema, schema_explicit, s_err = resolve_schema(conn, a.schema)
    if not schema then return nil, s_err end

    local allow_err = require_table_allowed(conn, tbl :: string, "table", schema)
    if allow_err then return nil, allow_err end

    local raw_rows: { any }
    if a.rows ~= nil then
        if not is_json_array(a.rows) then
            return nil, invalid("rows must be a non-empty array of row objects")
        end
        raw_rows = a.rows :: { any }
    elseif a.row ~= nil then
        raw_rows = { a.row }
    else
        return nil, invalid("rows is required and must be a non-empty array of row objects")
    end
    if #raw_rows < 1 or #raw_rows > MAX_INSERT_ROWS then
        return nil, invalid("rows must contain between 1 and " .. tostring(MAX_INSERT_ROWS) .. " objects")
    end

    local clean_rows: { any } = {}
    for i, raw_row in ipairs(raw_rows) do
        local valid_row, r_err = validate_row_object(raw_row, "rows[" .. tostring(i) .. "]")
        if not valid_row then return nil, r_err end
        clean_rows[i] = valid_row
    end

    local upsert = a.upsert == true
    local on_conflict, oc_err = validate_on_conflict(a.on_conflict)
    if oc_err then return nil, oc_err end
    if on_conflict then
        if a.upsert == false then
            return nil, invalid("on_conflict cannot be specified when upsert is false")
        end
        upsert = true
    end

    local res, r_err = M._api.insert_rows(conn, tbl :: string, clean_rows, {
        schema = api_schema_arg(schema :: string, schema_explicit),
        upsert = upsert,
        on_conflict = on_conflict,
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_shape(res.status_code, "JSON array of inserted rows"), nil
    end

    local returned = res.data :: { any }
    return {
        success = true,
        table = tbl,
        schema = schema,
        upsert = upsert,
        rows = returned,
        count = #returned,
    }, nil
end

function M.update_rows(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to update rows")
    end

    local tbl, t_err = url_guard.validate_identifier(a.table, "table")
    if not tbl then return nil, t_err end

    local schema, schema_explicit, s_err = resolve_schema(conn, a.schema)
    if not schema then return nil, s_err end

    local allow_err = require_table_allowed(conn, tbl :: string, "table", schema)
    if allow_err then return nil, allow_err end

    local filters, f_err = validate_filters_map(a.filters, true)
    if not filters then return nil, f_err end

    local values, v_err = validate_row_object(a.values, "values")
    if not values then return nil, v_err end

    local res, r_err = M._api.update_rows(conn, tbl :: string, values :: { [string]: any }, filters :: { [string]: string }, {
        schema = api_schema_arg(schema :: string, schema_explicit),
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_shape(res.status_code, "JSON array of updated rows"), nil
    end

    local returned = res.data :: { any }
    return {
        success = true,
        table = tbl,
        schema = schema,
        rows = returned,
        count = #returned,
    }, nil
end

function M.delete_rows(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to delete rows")
    end

    local tbl, t_err = url_guard.validate_identifier(a.table, "table")
    if not tbl then return nil, t_err end

    local schema, schema_explicit, s_err = resolve_schema(conn, a.schema)
    if not schema then return nil, s_err end

    local allow_err = require_table_allowed(conn, tbl :: string, "table", schema)
    if allow_err then return nil, allow_err end

    local filters, f_err = validate_filters_map(a.filters, true)
    if not filters then return nil, f_err end

    local res, r_err = M._api.delete_rows(conn, tbl :: string, filters :: { [string]: string }, {
        schema = api_schema_arg(schema :: string, schema_explicit),
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_shape(res.status_code, "JSON array of deleted rows"), nil
    end

    local returned = res.data :: { any }
    return {
        success = true,
        table = tbl,
        schema = schema,
        rows = returned,
        count = #returned,
    }, nil
end

function M.call_rpc(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to invoke a mutating RPC")
    end

    local fn, f_err = url_guard.validate_identifier(a.function_name, "function_name")
    if not fn then return nil, f_err end

    local schema, schema_explicit, s_err = resolve_schema(conn, a.schema)
    if not schema then return nil, s_err end

    local allow_err = require_table_allowed(conn, fn :: string, "RPC", schema)
    if allow_err then return nil, allow_err end

    local params: { [string]: any } = {}
    if a.params ~= nil then
        if not is_json_object_or_empty(a.params) then
            return nil, invalid("params must be a JSON object")
        end
        for k, v in pairs(a.params :: { [string]: any }) do
            local pk, pk_err = url_guard.validate_identifier(k, "RPC parameter")
            if not pk then return nil, pk_err end
            params[pk :: string] = v
        end
    end

    local res, r_err = M._api.call_rpc(conn, fn :: string, params, { schema = api_schema_arg(schema :: string, schema_explicit) }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    return {
        success = true,
        function_name = fn,
        schema = schema,
        result = res.data,
    }, nil
end

function M.invoke_edge_function(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to invoke an Edge Function")
    end

    local fn, f_err = url_guard.validate_function_name(a.function_name, "function_name")
    if not fn then return nil, f_err end

    local safe_headers: { [string]: string }? = nil
    if a.headers ~= nil then
        if not is_json_object_or_empty(a.headers) then
            return nil, invalid("headers must be a string-to-string object")
        end
        local h_out: { [string]: string } = {}
        local h_count = 0
        for k, v in pairs(a.headers :: { [string]: any }) do
            if type(k) ~= "string" or type(v) ~= "string" then
                return nil, invalid("Edge Function header names and values must be strings")
            end
            local hk = trim(k)
            if hk == "" or #hk > 64 or not hk:match("^[A-Za-z0-9%-]+$") then
                return nil, invalid("Invalid Edge Function header name: " .. tostring(k))
            end
            if BLOCKED_EDGE_HEADERS[string.lower(hk)] then
                return nil, invalid("Edge Function header '" .. hk .. "' cannot be overridden")
            end
            if #v > 1024 or v:find("[%c]") then
                return nil, invalid("Edge Function header '" .. hk .. "' contains disallowed characters")
            end
            h_out[hk] = v
            h_count = h_count + 1
        end
        if h_count > 16 then
            return nil, invalid("Edge Function headers cannot exceed 16 entries")
        end
        if h_count > 0 then safe_headers = h_out end
    end

    local res, r_err = M._api.invoke_edge_function(conn, fn :: string, a.body, safe_headers, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end

    return {
        success = true,
        function_name = fn,
        status_code = res.status_code,
        content_type = res.content_type,
        data = res.data,
        body_text = res.body_text,
        truncated = res.truncated == true,
    }, nil
end

function M.delete_objects(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to delete Storage objects")
    end

    local bucket, b_err = url_guard.validate_bucket(a.bucket, "bucket")
    if not bucket then return nil, b_err end
    local allow_err = require_bucket_allowed(conn, bucket :: string)
    if allow_err then return nil, allow_err end

    if not is_json_array(a.paths) then
        return nil, invalid("paths must be a non-empty array of Storage object paths")
    end
    local raw_paths = a.paths :: { any }
    if #raw_paths < 1 or #raw_paths > MAX_DELETE_OBJECTS then
        return nil, invalid("paths must contain between 1 and " .. tostring(MAX_DELETE_OBJECTS) .. " object paths")
    end

    local clean_paths: { string } = {}
    for i, raw_p in ipairs(raw_paths) do
        local p, p_err = url_guard.validate_object_path(raw_p, "paths[" .. tostring(i) .. "]", false)
        if not p then return nil, p_err end
        clean_paths[i] = p :: string
    end

    local res, r_err = M._api.delete_objects(conn, bucket :: string, clean_paths, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if not is_json_array(res.data) then
        return invalid_shape(res.status_code, "JSON array of deleted objects"), nil
    end

    local deleted = res.data :: { any }
    return {
        success = true,
        bucket = bucket,
        deleted = deleted,
        count = #deleted,
    }, nil
end

return M

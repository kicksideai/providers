-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for supabase_table_rows.
-- Uses composite (updated_at, id) keyset pagination on pull_table_rows so
-- concurrent updates never shift pages and timestamp ties are never dropped,
-- exact 64-bit integer ID preservation via api.id_to_string, strict RFC3339
-- backfill_since validation, ambient component_id precedence & mismatch checks,
-- and immutable id_column ascending keyset pagination for reconcile.pull_keys.

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 200
local EMPTY_PAGE_RETRY_MS = 250
local FIXED_RFC3339_UTC = "2006-01-02T15:04:05.000000000Z"

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function parse_rfc3339_strict(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return "" end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed:utc():format(FIXED_RFC3339_UTC)
    end
    return nil
end

local function normalize_version(raw: any): string
    if type(raw) == "string" then
        local norm = parse_rfc3339_strict(raw)
        if norm and norm ~= "" then return norm end
        return trim(raw)
    elseif type(raw) == "number" then
        return api.id_to_string(raw)
    end
    return ""
end

local function quote_postgrest_logic_val(s: string): string
    if s == "" or s:find("[,%(%)\"\\%s:]") then
        local esc = s:gsub("\\", "\\\\"):gsub("\"", "\\\"")
        return "\"" .. esc .. "\""
    end
    return s
end

local function data_failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then err_obj.auth_expired = true end
    if retry_after_ms ~= nil then
        err_obj.retry_after_ms = math.max(0, math.floor(retry_after_ms))
    end
    return { success = false, error = err_obj }
end

local function failure_from_api(res: any, action: string): { [string]: any }
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    if r.error_kind == "invalid_response" then
        return data_failure("provider_error", msg, true, "provider")
    end
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "provider", tonumber(r.retry_after_ms))
    end
    if status == 400 or status == 422 then return data_failure("invalid_request", msg, false, "flow") end
    if status == 401 then return data_failure("auth_expired", msg, false, "connection") end
    if status == 403 then return data_failure("permission_denied", msg, false, "flow") end
    if status == 404 then return data_failure("not_found", msg, false, "flow") end
    if status >= 500 or status == 0 then return data_failure("provider_unavailable", msg, true, "provider") end
    return data_failure("provider_error", msg, true, "provider")
end

local function map_service_error(err: error): (any?, error?)
    if errors.is(err, errors.PERMISSION_DENIED) then return nil, err end
    if errors.is(err, errors.RATE_LIMITED) then
        local det = err:details()
        local retry_ms = type(det) == "table" and tonumber((det :: { [string]: any }).retry_after_ms) or nil
        return data_failure("rate_limited", tostring(err), true, "capacity", retry_ms), nil
    end
    if errors.is(err, errors.NOT_FOUND) then return data_failure("not_found", tostring(err), false, "connection"), nil end
    if errors.is(err, errors.INVALID) then
        return data_failure("invalid_config", tostring(err), false, "flow"), nil
    end
    return data_failure("provider_unavailable", tostring(err), true, "provider"), nil
end

local function resolve_connection_id(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): (string?, { [string]: any }?)
    local deps_cid = trim(deps.component_id)
    local ctx_cid = trim(M._ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(req.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return nil, data_failure("permission_denied", "config.connection_id does not match the bound component_id", false, "flow")
        end
    end

    local cid = ambient_cid
    if cid == "" then cid = req_cid end
    if cid == "" then cid = cfg_cid end
    if cid == "" then
        return nil, data_failure("invalid_config", "config.connection_id is required", false, "flow")
    end
    return cid, nil
end

local function resolve_deadline(req: { [string]: any }): string?
    local from_ctx = trim(M._ctx.get("deadline"))
    if from_ctx ~= "" then return from_ctx end
    local from_req = trim(req.deadline)
    if from_req ~= "" then return from_req end
    return nil
end

local function clamp_limit(raw: any): number
    local n = tonumber(raw) or DEFAULT_LIMIT
    if n < 1 then return 1 end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return math.floor(n)
end

type TableConfig = {
    table_name: string,
    schema: string?,
    id_column: string,
    updated_at_column: string,
    select_expr: string,
    backfill_since: string,
}

local function parse_table_config(config: { [string]: any }): (TableConfig?, string?)
    local tbl, t_err = url_guard.validate_identifier(config.table, "config.table")
    if not tbl then return nil, tostring(t_err) end

    local schema: string? = nil
    if config.schema ~= nil and trim(config.schema) ~= "" then
        local s, s_err = url_guard.validate_identifier(config.schema, "config.schema")
        if not s then return nil, tostring(s_err) end
        schema = s
    elseif config.schema ~= nil and type(config.schema) ~= "string" then
        return nil, "config.schema must be a string"
    end

    local id_col = "id"
    if config.id_column ~= nil and trim(config.id_column) ~= "" then
        local c, c_err = url_guard.validate_identifier(config.id_column, "config.id_column")
        if not c then return nil, tostring(c_err) end
        id_col = c :: string
    elseif config.id_column ~= nil and type(config.id_column) ~= "string" then
        return nil, "config.id_column must be a string"
    end

    local upd_col = "updated_at"
    if config.updated_at_column ~= nil and trim(config.updated_at_column) ~= "" then
        local c, c_err = url_guard.validate_identifier(config.updated_at_column, "config.updated_at_column")
        if not c then return nil, tostring(c_err) end
        upd_col = c :: string
    elseif config.updated_at_column ~= nil and type(config.updated_at_column) ~= "string" then
        return nil, "config.updated_at_column must be a string"
    end

    if id_col == upd_col then
        return nil, "config.id_column and config.updated_at_column must be different columns"
    end

    local sel, sel_err = url_guard.validate_select_expr(config.select)
    if not sel then return nil, tostring(sel_err) end
    local _, rel_err = url_guard.extract_select_relations(sel)
    if rel_err then return nil, tostring(rel_err) end

    -- Ensure both id_column and updated_at_column are present in top-level select
    -- so pull_table_rows cursor advancement and dedup_key stay 100% consistent
    -- with pull_table_rows_keys even when config.select lists a subset of columns.
    local top_parts: { string } = {}
    local depth = 0
    local start_i = 1
    local sel_str = sel :: string
    for i = 1, #sel_str do
        local ch = sel_str:sub(i, i)
        if ch == "(" then
            depth = depth + 1
        elseif ch == ")" then
            depth = depth - 1
        elseif ch == "," and depth == 0 then
            top_parts[#top_parts + 1] = trim(sel_str:sub(start_i, i - 1))
            start_i = i + 1
        end
    end
    top_parts[#top_parts + 1] = trim(sel_str:sub(start_i))

    local has_star = false
    local top_set: { [string]: boolean } = {}
    for _, p in ipairs(top_parts) do
        if p == "*" then has_star = true end
        top_set[p] = true
    end
    if not has_star then
        local appended = false
        if not top_set[id_col] then
            sel_str = sel_str .. "," .. id_col
            appended = true
        end
        if not top_set[upd_col] then
            sel_str = sel_str .. "," .. upd_col
            appended = true
        end
        if appended then
            local re_sel, re_err = url_guard.validate_select_expr(sel_str)
            if not re_sel then return nil, tostring(re_err) end
            sel_str = re_sel :: string
        end
    end
    sel = sel_str

    local backfill_since = ""
    if config.backfill_since ~= nil then
        if type(config.backfill_since) ~= "string" then
            return nil, "config.backfill_since must be a valid RFC3339 timestamp"
        end
        local trimmed = trim(config.backfill_since)
        if trimmed ~= "" then
            local norm = parse_rfc3339_strict(trimmed)
            if not norm then
                return nil, "config.backfill_since must be a valid RFC3339 timestamp"
            end
            backfill_since = norm :: string
        end
    end

    return {
        table_name = tbl :: string,
        schema = schema,
        id_column = id_col,
        updated_at_column = upd_col,
        select_expr = sel :: string,
        backfill_since = backfill_since,
    }, nil
end

local function row_to_item(row: any, cfg: TableConfig, eff_schema: string): ({ [string]: any }?, string?, string?)
    if type(row) ~= "table" then return nil, nil, nil end
    local rt = row :: { [string]: any }
    local id_str = api.id_to_string(rt[cfg.id_column])
    if id_str == "" then return nil, nil, nil end

    local raw_upd = rt[cfg.updated_at_column]
    local raw_upd_str = type(raw_upd) == "string" and trim(raw_upd) or (type(raw_upd) == "number" and api.id_to_string(raw_upd) or "")
    local version = normalize_version(raw_upd)
    if version == "" then version = id_str end

    local key = "supabase:" .. eff_schema .. ":" .. cfg.table_name .. ":" .. id_str
    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. version,
        op = "upsert",
        source_version = version,
        payload = {
            provider = "supabase",
            schema = eff_schema,
            table = cfg.table_name,
            id_column = cfg.id_column,
            updated_at_column = cfg.updated_at_column,
            id = id_str,
            updated_at = raw_upd_str ~= "" and raw_upd_str or nil,
            record = rt,
        },
    }
    if type(raw_upd) == "string" and parse_rfc3339_strict(raw_upd) ~= nil and raw_upd_str ~= "" then
        item.occurred_at = raw_upd_str
    end
    return item, id_str, raw_upd_str
end

local function sort_keys(keys: { { item_key: string, dedup_key: string } })
    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)
end

-- Incremental keyset-paginated pull ordered by (updated_at_column ASC, id_column ASC).
function M.pull_table_rows(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cfg, cfg_err = parse_table_config(config)
    if not cfg then
        return data_failure("invalid_config", cfg_err :: string, false, "flow"), nil
    end
    local tc = cfg :: TableConfig

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local cur_upd = cursor.updated_at ~= nil and trim(cursor.updated_at) or ""
    local cur_id = cursor.id ~= nil and api.id_to_string(cursor.id) or ""

    if cursor.updated_at ~= nil and type(cursor.updated_at) ~= "string" then
        return data_failure("invalid_config", "cursor.updated_at must be a string", false, "flow"), nil
    end
    if cur_upd ~= "" and cur_upd:find("[%c]") then
        return data_failure("invalid_config", "cursor.updated_at contains control characters", false, "flow"), nil
    end
    if cur_id ~= "" and cur_id:find("[%c]") then
        return data_failure("invalid_config", "cursor.id contains control characters", false, "flow"), nil
    end
    if (cur_upd ~= "" and cur_id == "") or (cur_upd == "" and cur_id ~= "") then
        return data_failure("invalid_config", "cursor must supply both updated_at and id together", false, "flow"), nil
    end

    local limit = clamp_limit(r.limit)
    local filters: { [string]: string }? = nil
    local or_clause: string? = nil

    if cur_upd ~= "" and cur_id ~= "" then
        local q_upd = quote_postgrest_logic_val(cur_upd)
        local q_id = quote_postgrest_logic_val(cur_id)
        or_clause = "("
            .. tc.updated_at_column .. ".gt." .. q_upd
            .. ",and(" .. tc.updated_at_column .. ".eq." .. q_upd
            .. "," .. tc.id_column .. ".gt." .. q_id .. "))"
    elseif tc.backfill_since ~= "" then
        filters = { [tc.updated_at_column] = "gte." .. tc.backfill_since }
    end

    local svc = d.service or M._service
    local res, err = svc.select_rows(conn_id, {
        table = tc.table_name,
        schema = tc.schema,
        select = tc.select_expr,
        filters = filters,
        or_clause = or_clause,
        order = tc.updated_at_column .. ".asc," .. tc.id_column .. ".asc",
        limit = limit + 1,
        offset = 0,
    }, resolve_deadline(r), { allow_or_clause = true, max_limit = MAX_LIMIT + 1, skip_count = true })
    if err then
        return map_service_error(err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "pull Supabase table rows"), nil
    end

    local eff_schema = type(res.schema) == "string" and res.schema or (tc.schema or "public")
    local raw_rows = type(res.rows) == "table" and (res.rows :: { any }) or {}
    local has_more = #raw_rows > limit
    local take = has_more and limit or #raw_rows

    local items: { any } = {}
    local last_upd = cur_upd
    local last_id = cur_id

    for i = 1, take do
        local item, row_id, row_upd = row_to_item(raw_rows[i], tc, eff_schema)
        if item and row_id then
            items[#items + 1] = item
            if row_upd and row_upd ~= "" then
                last_upd = row_upd
                last_id = row_id
            end
        end
    end

    local next_cursor: { [string]: any } = {}
    if last_upd ~= "" and last_id ~= "" then
        next_cursor = { updated_at = last_upd, id = last_id }
    end

    if has_more and (last_upd == cur_upd and last_id == cur_id) then
        return data_failure(
            "provider_error",
            "Supabase pull page returned rows without advancing (" .. tc.updated_at_column .. ", " .. tc.id_column .. ") cursor",
            false,
            "flow"
        ), nil
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

-- Reconcile enumeration ordered strictly by immutable id_column ascending with keyset cursor.
function M.pull_table_rows_keys(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cfg, cfg_err = parse_table_config(config)
    if not cfg then
        return data_failure("invalid_config", cfg_err :: string, false, "flow"), nil
    end
    local tc = cfg :: TableConfig

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local last_id = cursor.last_id ~= nil and api.id_to_string(cursor.last_id) or ""
    if last_id ~= "" and last_id:find("[%c]") then
        return data_failure("invalid_config", "cursor.last_id contains control characters", false, "flow"), nil
    end

    local limit = clamp_limit(r.limit)
    local filters: { [string]: string } = {}
    local has_filter = false
    if last_id ~= "" then
        filters[tc.id_column] = "gt." .. last_id
        has_filter = true
    end
    if tc.backfill_since ~= "" then
        filters[tc.updated_at_column] = "gte." .. tc.backfill_since
        has_filter = true
    end

    local key_select = tc.id_column == tc.updated_at_column
        and tc.id_column
        or (tc.id_column .. "," .. tc.updated_at_column)

    local svc = d.service or M._service
    local res, err = svc.select_rows(conn_id, {
        table = tc.table_name,
        schema = tc.schema,
        select = key_select,
        filters = has_filter and filters or nil,
        order = tc.id_column .. ".asc",
        limit = limit + 1,
        offset = 0,
    }, resolve_deadline(r), { max_limit = MAX_LIMIT + 1, skip_count = true })
    if err then
        return map_service_error(err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_api(res, "list Supabase table row keys"), nil
    end

    local eff_schema = type(res.schema) == "string" and res.schema or (tc.schema or "public")
    local raw_rows = type(res.rows) == "table" and (res.rows :: { any }) or {}
    local has_more = #raw_rows > limit
    local take = has_more and limit or #raw_rows

    local keys: { { item_key: string, dedup_key: string } } = {}
    local next_last_id = last_id
    for i = 1, take do
        local item, row_id = row_to_item(raw_rows[i], tc, eff_schema)
        if item and row_id then
            keys[#keys + 1] = {
                item_key = tostring(item.item_key),
                dedup_key = tostring(item.dedup_key),
            }
            next_last_id = row_id
        end
    end
    sort_keys(keys)

    if has_more then
        if next_last_id == last_id then
            return data_failure(
                "provider_error",
                "Supabase reconcile key page returned rows without advancing " .. tc.id_column .. " cursor",
                false,
                "flow"
            ), nil
        end
        local out: { [string]: any } = {
            success = true,
            keys = keys,
            next_cursor = next_last_id ~= "" and { last_id = next_last_id } or {},
            has_more = true,
            coverage = { mode = "delta" },
        }
        if #keys == 0 then
            out.retry_after_ms = EMPTY_PAGE_RETRY_MS
        end
        return out, nil
    end

    return {
        success = true,
        keys = keys,
        next_cursor = {},
        has_more = false,
        coverage = { mode = "delta" },
    }, nil
end

return M

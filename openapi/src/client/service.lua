-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped OpenAPI service: enforces live caller actor and component
-- READ / WRITE ACLs, validates SSRF-guarded base_url, loads OpenAPI spec, and
-- dispatches strictly separated read vs write operations.

local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local spec = require("spec")
local http = require("http")

local M = {}
M._component = component
M._http = http

local function require_actor(): error?
    if not security.actor() then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = "OpenAPI requires an authenticated caller" })
    end
    return nil
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    local actor_err = require_actor()
    if actor_err then return nil, actor_err end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "OpenAPI connection_id is required" })
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err or type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "OpenAPI connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local base, base_err = url_guard.normalize_base_url(cfg.base_url)
    if not base then return nil, base_err end

    local auth_mode = type(cfg.auth_mode) == "string" and (cfg.auth_mode :: string) or "none"
    local auth = {
        mode = auth_mode,
        secret = type(cfg.auth_secret) == "string" and (cfg.auth_secret :: string) or nil,
        username = type(cfg.auth_username) == "string" and (cfg.auth_username :: string) or nil,
        api_key_name = type(cfg.api_key_name) == "string" and (cfg.api_key_name :: string) or nil,
    }
    return {
        connection_id = connection_id,
        base = base,
        auth = auth,
        spec_json = type(cfg.spec_json) == "string" and (cfg.spec_json :: string) or nil,
        spec_url = type(cfg.spec_url) == "string" and (cfg.spec_url :: string) or nil,
    }, nil
end

local function load_catalog(conn: any, deadline: string?): (any?, error?)
    local raw_spec: string? = conn.spec_json
    if (not raw_spec or raw_spec == "") and conn.spec_url and conn.spec_url ~= "" then
        local parsed_spec, spec_url_err = url_guard.parse_https_url(conn.spec_url, true)
        if not parsed_spec then return nil, spec_url_err end
        local spec_auth = parsed_spec.origin == conn.base.origin and conn.auth or { mode = "none" }
        local fetched, fetch_err = M._http.fetch_spec(conn.spec_url, spec_auth, deadline, conn.base.origin)
        if not fetched then return nil, fetch_err end
        raw_spec = fetched
    end
    if not raw_spec or raw_spec == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "OpenAPI connection must configure spec_json or spec_url" })
    end
    return spec.parse(raw_spec)
end

function M.list_operations(connection_id: any, filters: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local catalog, spec_err = load_catalog(conn, deadline)
    if not catalog then return nil, spec_err end
    local page = spec.list_operations(catalog, filters)
    return {
        success = true,
        api_title = catalog.title,
        api_version = catalog.version,
        spec_version = catalog.spec_version,
        total = page.total,
        offset = page.offset,
        limit = page.limit,
        has_more = page.has_more,
        operations = page.operations,
    }, nil
end

function M.describe_operation(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local catalog, spec_err = load_catalog(conn, deadline)
    if not catalog then return nil, spec_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local op, op_err = spec.find_operation(catalog, a.operation_id, a.method, a.path)
    if not op then return nil, op_err end
    return {
        success = true,
        api_title = catalog.title,
        operation = op,
    }, nil
end

local function execute_operation(connection_id: any, args: any, allow_write: boolean, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, allow_write)
    if not conn then return nil, err end
    local catalog, spec_err = load_catalog(conn, deadline)
    if not catalog then return nil, spec_err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local op, op_err = spec.find_operation(catalog, a.operation_id, a.method, a.path)
    if not op then return nil, op_err end

    if not allow_write and not spec.is_read_method(op.method) then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "OpenAPIRead only permits GET and HEAD operations; use OpenAPIWrite for " .. op.method,
        })
    end
    if allow_write and not spec.is_write_method(op.method) then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "OpenAPIWrite is for POST, PUT, PATCH, and DELETE operations; use OpenAPIRead for " .. op.method,
        })
    end

    local rel_path, path_err = spec.substitute_path(op.path, a.path_params, url_guard.encode_component)
    if not rel_path then return nil, path_err end

    local res, req_err = M._http.execute({
        base = conn.base,
        method = op.method,
        rel_path = rel_path,
        query = a.query,
        headers = a.headers,
        body = allow_write and a.body or nil,
        auth = conn.auth,
        deadline = deadline,
    })
    if not res then return nil, req_err end
    res.operation_id = op.operation_id
    res.method = op.method
    res.path = rel_path
    return res, nil
end

function M.read(connection_id: any, args: any, deadline: string?): (any?, error?)
    return execute_operation(connection_id, args, false, deadline)
end

function M.write(connection_id: any, args: any, deadline: string?): (any?, error?)
    return execute_operation(connection_id, args, true, deadline)
end

local function has_required_params(op: any): boolean
    if type(op.path) == "string" and op.path:find("{", 1, true) then return true end
    for _, p in ipairs(type(op.parameters) == "table" and op.parameters or {}) do
        if type(p) == "table" and p.required == true then return true end
    end
    return false
end

local function select_probe(catalog: any): (string, string, boolean)
    local first_get: any = nil
    for _, op in ipairs(type(catalog.operations) == "table" and catalog.operations or {}) do
        if not has_required_params(op) then
            if op.method == "HEAD" then
                return "HEAD", op.path, true
            elseif op.method == "GET" and first_get == nil then
                first_get = op
            end
        end
    end
    if first_get then
        return "GET", first_get.path, true
    end
    return "HEAD", "/", false
end

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local catalog, spec_err = load_catalog(conn, deadline)
    if not catalog then return nil, spec_err end

    local probe_method, probe_path, is_declared = select_probe(catalog)
    local res, req_err = M._http.execute({
        base = conn.base,
        method = probe_method,
        rel_path = probe_path,
        auth = conn.auth,
        deadline = deadline,
        max_bytes = 65536,
    })
    if not res then return nil, req_err end
    if res.status_code == 405 and probe_method == "HEAD" and not is_declared then
        res, req_err = M._http.execute({
            base = conn.base,
            method = "GET",
            rel_path = "/",
            auth = conn.auth,
            deadline = deadline,
            max_bytes = 65536,
        })
        if not res then return nil, req_err end
    end
    local code = tonumber(res.status_code) or 0
    if code == 401 or code == 403 then
        return nil, errors.new({
            kind = errors.PERMISSION_DENIED,
            message = "OpenAPI authentication failed (HTTP " .. tostring(code) .. ")",
        })
    end
    if code >= 500 then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "OpenAPI endpoint returned server error (HTTP " .. tostring(code) .. ")",
            retryable = true,
        })
    end
    if is_declared and code == 404 then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = "OpenAPI endpoint not found at configured base_url (HTTP 404)",
        })
    end

    return {
        success = true,
        api_title = catalog.title,
        api_version = catalog.version,
        operation_count = #catalog.operations,
        probe_status = code,
    }, nil
end

local function parse_cursor_offset(raw: any): (integer?, error?)
    if raw == nil or raw == "" then return 0, nil end
    local n = tonumber(raw)
    if type(n) ~= "number" or n ~= n or n == math.huge or n == -math.huge or n < 0 or math.floor(n) ~= n then
        return nil, errors.new({ kind = errors.INVALID, message = "OpenAPI discovery cursor must be a non-negative integer" })
    end
    return math.floor(n), nil
end

function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local offset, cursor_err = parse_cursor_offset(type(args) == "table" and args.cursor or nil)
    if cursor_err then return nil, cursor_err end
    local page, err = M.list_operations(connection_id, {
        limit = type(args) == "table" and args.limit or 50,
        offset = offset,
    }, deadline)
    if not page then return nil, err end
    local resources: { any } = {}
    for _, op in ipairs(page.operations) do
        local label = op.method .. " " .. op.path
        if op.summary and op.summary ~= "" then label = label .. " — " .. op.summary end
        resources[#resources + 1] = {
            type = "openapi_operation",
            id = op.operation_id,
            name = label,
            selectable = true,
        }
    end
    local next_cursor = page.has_more and tostring(page.offset + #page.operations) or nil
    return {
        success = true,
        resources = resources,
        has_more = page.has_more,
        next_cursor = next_cursor,
    }, nil
end

return M

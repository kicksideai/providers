-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Lightweight OpenAPI 3.0 / 3.1 (and Swagger 2.0) JSON parser, operation
-- indexer, local $ref resolver, and safe path-template substitution.

local json = require("json")

local M = {}

local READ_METHODS: { [string]: boolean } = {
    GET = true,
    HEAD = true,
}

local WRITE_METHODS: { [string]: boolean } = {
    POST = true,
    PUT = true,
    PATCH = true,
    DELETE = true,
}

local ALL_METHODS = { "get", "head", "post", "put", "patch", "delete" }
local MAX_SPEC_BYTES = 2 * 1024 * 1024
local MAX_REF_DEPTH = 4

M.MAX_SPEC_BYTES = MAX_SPEC_BYTES

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

function M.is_read_method(method: string): boolean
    return READ_METHODS[method:upper()] == true
end

function M.is_write_method(method: string): boolean
    return WRITE_METHODS[method:upper()] == true
end

local function resolve_ref(doc: { [string]: any }, ref: string): any?
    if type(ref) ~= "string" or ref:sub(1, 2) ~= "#/" then return nil end
    local cur: any = doc
    for seg in ref:sub(3):gmatch("[^/]+") do
        if type(cur) ~= "table" then return nil end
        local unesc = seg:gsub("~1", "/"):gsub("~0", "~")
        cur = (cur :: { [string]: any })[unesc]
    end
    return cur
end

local function expand_schema(doc: { [string]: any }, node: any, depth: integer, seen: { [string]: boolean }): any
    if type(node) ~= "table" or depth > MAX_REF_DEPTH then return node end
    local tbl = node :: { [string]: any }
    if type(tbl["$ref"]) == "string" then
        local ref = tbl["$ref"] :: string
        if seen[ref] then return { ["$ref"] = ref } end
        local target = resolve_ref(doc, ref)
        if type(target) == "table" then
            local next_seen: { [string]: boolean } = {}
            for k, v in pairs(seen) do next_seen[k] = v end
            next_seen[ref] = true
            return expand_schema(doc, target, depth + 1, next_seen)
        end
        return node
    end
    local out: { [string]: any } = {}
    for k, v in pairs(tbl) do
        if k == "properties" and type(v) == "table" then
            local props: { [string]: any } = {}
            for pk, pv in pairs(v :: { [string]: any }) do
                props[pk] = expand_schema(doc, pv, depth + 1, seen)
            end
            out[k] = props
        elseif k == "items" and type(v) == "table" then
            out[k] = expand_schema(doc, v, depth + 1, seen)
        else
            out[k] = v
        end
    end
    return out
end

local function synthesize_op_id(method: string, path: string): string
    local clean = path:gsub("{([^}]+)}", "by_%1"):gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
    if clean == "" then clean = "root" end
    return method:lower() .. "_" .. clean
end

local function merge_parameters(path_params: any, op_params: any): { any }
    local merged: { any } = {}
    local idx: { [string]: integer } = {}
    local function add_list(list: any)
        if type(list) ~= "table" then return end
        for _, p in ipairs(list :: { any }) do
            if type(p) == "table" then
                local pt = p :: { [string]: any }
                local name = tostring(pt.name or "")
                local loc = tostring(pt["in"] or "")
                local key = loc .. ":" .. name
                if name ~= "" and loc ~= "" then
                    if idx[key] then
                        merged[idx[key]] = pt
                    else
                        merged[#merged + 1] = pt
                        idx[key] = #merged
                    end
                elseif type(pt["$ref"]) == "string" then
                    merged[#merged + 1] = pt
                end
            end
        end
    end
    add_list(path_params)
    add_list(op_params)
    return merged
end

-- Parses an OpenAPI 3.0 / 3.1 or Swagger 2.0 JSON string into an indexed catalog.
function M.parse(raw_json: any): ({ title: string, version: string, spec_version: string, base_url_hint: string?, operations: { any }, by_id: { [string]: any }, by_method_path: { [string]: any } }?, error?)
    if type(raw_json) ~= "string" or trim(raw_json) == "" then
        return nil, invalid("OpenAPI spec JSON is required")
    end
    if #raw_json > MAX_SPEC_BYTES then
        return nil, invalid("OpenAPI spec exceeds maximum allowed size (2 MiB)")
    end
    local decoded, decode_err = json.decode(raw_json)
    if decode_err or type(decoded) ~= "table" then
        return nil, invalid("OpenAPI spec is not valid JSON")
    end
    local doc = decoded :: { [string]: any }
    local openapi_ver = type(doc.openapi) == "string" and (doc.openapi :: string) or nil
    local swagger_ver = type(doc.swagger) == "string" and (doc.swagger :: string) or nil
    if not openapi_ver and not swagger_ver then
        return nil, invalid("Spec must declare 'openapi' (3.x) or 'swagger' (2.0)")
    end
    if openapi_ver and openapi_ver:sub(1, 2) ~= "3." then
        return nil, invalid("Unsupported OpenAPI version: " .. openapi_ver)
    end
    if swagger_ver and swagger_ver ~= "2.0" then
        return nil, invalid("Unsupported Swagger version: " .. swagger_ver)
    end
    if type(doc.paths) ~= "table" then
        return nil, invalid("OpenAPI spec must declare a 'paths' object")
    end

    local info = type(doc.info) == "table" and (doc.info :: { [string]: any }) or {}
    local title = trim(info.title) ~= "" and trim(info.title) or "OpenAPI Service"
    local version = trim(info.version) ~= "" and trim(info.version) or "unknown"

    local base_url_hint: string? = nil
    if type(doc.servers) == "table" and #(doc.servers :: { any }) > 0 then
        local first = (doc.servers :: { any })[1]
        if type(first) == "table" and type((first :: { [string]: any }).url) == "string" then
            base_url_hint = (first :: { [string]: any }).url :: string
        end
    end

    local operations: { any } = {}
    local by_id: { [string]: any } = {}
    local by_method_path: { [string]: any } = {}

    local sorted_paths: { string } = {}
    for p in pairs(doc.paths :: { [string]: any }) do
        if type(p) == "string" and p:sub(1, 1) == "/" then
            sorted_paths[#sorted_paths + 1] = p
        end
    end
    table.sort(sorted_paths)

    for _, path_tpl in ipairs(sorted_paths) do
        local path_item = (doc.paths :: { [string]: any })[path_tpl]
        if type(path_item) == "table" then
            local pi = path_item :: { [string]: any }
            for _, m_lower in ipairs(ALL_METHODS :: { string }) do
                local op_raw = pi[m_lower]
                if type(op_raw) == "table" then
                    local op = op_raw :: { [string]: any }
                    local method = string.upper(m_lower)
                    local raw_id = trim(op.operationId)
                    local op_id = raw_id ~= "" and raw_id or synthesize_op_id(method, path_tpl)
                    if by_id[op_id] then
                        op_id = synthesize_op_id(method, path_tpl)
                    end
                    local raw_tags = type(op.tags) == "table" and (op.tags :: { any }) or {}
                    local tags: { string } = {}
                    for _, t in ipairs(raw_tags) do
                        if type(t) == "string" and t ~= "" then tags[#tags + 1] = t end
                    end
                    local raw_params = merge_parameters(pi.parameters, op.parameters)
                    local params: { any } = {}
                    for _, p in ipairs(raw_params) do
                        local resolved = expand_schema(doc, p, 0, {})
                        if type(resolved) == "table" then
                            local rp = resolved :: { [string]: any }
                            params[#params + 1] = {
                                name = rp.name,
                                location = rp["in"],
                                required = rp.required == true or rp["in"] == "path",
                                description = type(rp.description) == "string" and rp.description or nil,
                                schema = rp.schema and expand_schema(doc, rp.schema, 0, {}) or nil,
                                param_type = rp.type,
                            }
                        end
                    end

                    local req_body: any = nil
                    if type(op.requestBody) == "table" then
                        local rb = expand_schema(doc, op.requestBody, 0, {}) :: { [string]: any }
                        local content = type(rb.content) == "table" and (rb.content :: { [string]: any }) or {}
                        local json_ct = content["application/json"]
                        local schema = type(json_ct) == "table" and expand_schema(doc, (json_ct :: { [string]: any }).schema, 0, {}) or nil
                        req_body = {
                            required = rb.required == true,
                            description = type(rb.description) == "string" and rb.description or nil,
                            schema = schema,
                        }
                    elseif swagger_ver == "2.0" then
                        for _, p in ipairs(raw_params) do
                            local rp = expand_schema(doc, p, 0, {})
                            if type(rp) == "table" and (rp :: { [string]: any })["in"] == "body" then
                                req_body = {
                                    required = (rp :: { [string]: any }).required == true,
                                    description = (rp :: { [string]: any }).description,
                                    schema = expand_schema(doc, (rp :: { [string]: any }).schema, 0, {}),
                                }
                                break
                            end
                        end
                    end

                    local resp_codes: { string } = {}
                    if type(op.responses) == "table" then
                        for code in pairs(op.responses :: { [string]: any }) do
                            resp_codes[#resp_codes + 1] = tostring(code)
                        end
                        table.sort(resp_codes)
                    end

                    local entry = {
                        operation_id = op_id,
                        method = method,
                        path = path_tpl,
                        kind = READ_METHODS[method] and "read" or "write",
                        summary = trim(op.summary),
                        description = trim(op.description),
                        tags = tags,
                        deprecated = op.deprecated == true,
                        parameters = params,
                        request_body = req_body,
                        responses = resp_codes,
                    }
                    operations[#operations + 1] = entry
                    by_id[op_id] = entry
                    by_method_path[method .. " " .. path_tpl] = entry
                end
            end
        end
    end

    return {
        title = title,
        version = version,
        spec_version = openapi_ver or swagger_ver or "unknown",
        base_url_hint = base_url_hint,
        operations = operations,
        by_id = by_id,
        by_method_path = by_method_path,
    }, nil
end

function M.list_operations(catalog: any, filters: any?): { total: integer, offset: integer, limit: integer, has_more: boolean, operations: { any } }
    local f = type(filters) == "table" and (filters :: { [string]: any }) or {}
    local tag_filter = trim(f.tag):lower()
    local q_filter = trim(f.query):lower()
    local method_filter = trim(f.method):upper()
    local kind_filter = trim(f.kind):lower()
    local raw_limit = type(f.limit) == "number" and f.limit or 50
    local limit: integer = (raw_limit == raw_limit and raw_limit ~= math.huge and raw_limit ~= -math.huge) and math.floor(raw_limit) or 50
    if limit < 1 then limit = 1 elseif limit > 100 then limit = 100 end
    local raw_offset = type(f.offset) == "number" and f.offset or 0
    local offset: integer = (raw_offset == raw_offset and raw_offset ~= math.huge and raw_offset ~= -math.huge and raw_offset >= 0) and math.floor(raw_offset) or 0

    local matched: { any } = {}
    for _, op in ipairs(catalog.operations) do
        local keep = true
        if method_filter ~= "" and op.method ~= method_filter then keep = false end
        if kind_filter ~= "" and op.kind ~= kind_filter then keep = false end
        if keep and tag_filter ~= "" then
            local found_tag = false
            for _, t in ipairs(op.tags) do
                if t:lower() == tag_filter then found_tag = true; break end
            end
            keep = found_tag
        end
        if keep and q_filter ~= "" then
            local hay = (op.operation_id .. " " .. op.method .. " " .. op.path .. " " .. op.summary .. " " .. op.description):lower()
            if not hay:find(q_filter, 1, true) then keep = false end
        end
        if keep then matched[#matched + 1] = op end
    end

    local out: { any } = {}
    for i = offset + 1, math.min(#matched, offset + limit) do
        local op = matched[i]
        out[#out + 1] = {
            operation_id = op.operation_id,
            method = op.method,
            path = op.path,
            kind = op.kind,
            summary = op.summary,
            tags = op.tags,
            deprecated = op.deprecated,
        }
    end
    return {
        total = #matched,
        offset = offset,
        limit = limit,
        has_more = (offset + #out) < #matched,
        operations = out,
    }
end

function M.find_operation(catalog: any, operation_id: any, method: any?, path: any?): (any?, error?)
    local oid = trim(operation_id)
    if oid ~= "" then
        local found = catalog.by_id[oid]
        if found then return found, nil end
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Unknown OpenAPI operation_id: " .. oid })
    end
    local m = trim(method):upper()
    local p = trim(path)
    if m ~= "" and p ~= "" then
        local found = catalog.by_method_path[m .. " " .. p]
        if found then return found, nil end
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Unknown OpenAPI operation: " .. m .. " " .. p })
    end
    return nil, invalid("Provide operation_id, or both method and path")
end

-- Substitutes {param} placeholders safely, rejecting path separators or traversal.
function M.substitute_path(template: string, path_params: { [string]: any }?, encoder: (string) -> string): (string?, error?)
    local supplied = type(path_params) == "table" and path_params or {}
    local missing: string? = nil
    local bad: string? = nil
    local rendered = template:gsub("{([^}]+)}", function(name: string): string
        local raw = supplied[name]
        if raw == nil or tostring(raw) == "" then
            missing = name
            return ""
        end
        local val = tostring(raw)
        if val == "." or val == ".." or val:find("/", 1, true) or val:find("\\", 1, true) or val:find("%c") then
            bad = name
            return ""
        end
        local lowered = val:lower()
        if lowered:find("%2e", 1, true) or lowered:find("%2f", 1, true) or lowered:find("%5c", 1, true) then
            bad = name
            return ""
        end
        return encoder(val)
    end)
    if missing then
        return nil, invalid("Missing required path parameter: " .. (missing :: string))
    end
    if bad then
        return nil, invalid("Invalid path parameter value (traversal or separator rejected): " .. (bad :: string))
    end
    return rendered, nil
end

return M

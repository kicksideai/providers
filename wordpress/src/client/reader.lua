-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local types = require("types")
local account = require("account")
local api = require("api")
local ctx = require("ctx")
local output = require("output")
local transport = require("transport")
local result = require("result")
local version = require("version")

local M = {}
type Map = table
local FREEFORM_FIELDS = {rendered = true, raw = true}

local function sanitize(conn: types.Conn, value: unknown, depth: integer): unknown
    local kind = type(value)
    if kind == "string" then return output.visible(conn, value, 131072) end
    if kind == "number" or kind == "boolean" then return value end
    if kind ~= "table" or depth > 4 then return nil end
    local out = {}
    for key, child in pairs(value) do
        if type(key) == "number" and key <= 100 then
            out[key] = sanitize(conn, child, depth + 1)
        elseif FREEFORM_FIELDS[key] then
            out[key] = sanitize(conn, child, depth + 1)
        end
    end
    return out
end

function M.shape(conn: types.Conn, row: Map, fields: string): Map
    local out: Map = {}
    for field in fields:gmatch("[^,]+") do
        local value = row[field]
        if field == "link" or field == "source_url" or field == "url" then
            out[field] = api.link(conn, output.visible(conn, value, 2048))
        else
            out[field] = sanitize(conn, value, 0)
        end
    end
    out.version = version.of(row, fields)
    return out
end

function M.open(args: table): (types.Conn?, types.Account?, error?)
    local id = ctx.get("connection_id")
    if id ~= nil and args.connection_id ~= nil and args.connection_id ~= id then
        return nil, nil, errors.new({kind = errors.INVALID, message = "WordPress connection does not match its bound context"})
    end
    local conn, err = transport.connect(id or args.connection_id)
    if not conn then return nil, nil, err end
    local viewer, viewer_err = account.get(conn, args.deadline)
    if not viewer then return nil, nil, viewer_err end
    return conn, viewer
end

function M.get(conn: types.Conn, path: string, query: Map, fields: string, shape: ((types.Conn, table, string) -> table?)?)
    query._fields = fields
    local response, err = api.request_json(conn, "GET", path, query)
    if not response then return nil, err end
    if not response.success then
        return result.domain_error(response.error, {status_code = response.status_code, retry_after_ms = response.retry_after_ms})
    end
    if type(response.data) ~= "table" then return result.domain_error("Invalid WordPress read response") end
    local project = shape or M.shape
    if query.page then
        local rows = {}
        for _, row in ipairs(response.data) do
            if type(row) == "table" then
                local item = project(conn, row, fields)
                if item then rows[#rows + 1] = item end
            end
        end
        return result.ok({success = true, data = rows, next_page = api.next_page(response.headers, query.page)})
    end
    return result.ok({success = true, data = project(conn, response.data, fields)})
end

function M.query(args: table): Map
    return {page = output.id(args.page) or 1, per_page = math.min(output.id(args.limit) or 20, 100),
        search = output.bound(args.search, 256) ~= "" and output.bound(args.search, 256) or nil}
end

return M

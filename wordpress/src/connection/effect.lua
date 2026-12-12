-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local transport = require("transport")
local shapes = require("shapes")
local types = require("types")

local M = {}

function M.result(response: types.Result?, err: error?, project: shapes.Project): (shapes.MutationResult?, error?)
    if not response then return nil, err end
    if not response.success then return nil, api.response_error(response) end
    local data = type(response.data) == "table" and project(response.data) or nil
    if not data then
        return nil, errors.new({kind = errors.UNAVAILABLE, retryable = true,
            message = "WordPress answered the write but its result could not be confirmed"})
    end
    return {success = true, data = data}
end

function M.post(conn: types.Conn, args: shapes.BoundRequest, path: string, body: unknown, fields: string, project: shapes.Project): (shapes.MutationResult?, error?)
    local response, err = api.request_json(conn, "POST", path, {_fields = fields}, body, args.deadline)
    return M.result(response, err, project)
end

function M.change(conn: types.Conn, args: shapes.BoundRequest, mutation: shapes.Mutation, project: shapes.Project): (shapes.MutationResult?, error?)
    if type(args.version) ~= "string" or args.version == "" then
        return nil, errors.new({kind = errors.INVALID, message = "Provide the WordPress version from a fresh read"})
    end
    local current, err = api.request_json(conn, "GET", mutation.path,
        {context = "edit", _fields = mutation.check_fields or mutation.fields}, nil, args.deadline)
    if not current then return nil, err end
    if not current.success then return nil, api.response_error(current) end
    local row = current.data
    if type(row) ~= "table" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "WordPress returned an invalid current record"})
    end
    if mutation.version(row) ~= args.version then
        return nil, errors.new({kind = errors.CONFLICT, message = "WordPress record changed since it was read"})
    end
    local blocked = mutation.before_send and mutation.before_send(row)
    if blocked then return nil, blocked end
    local query = mutation.query or {}
    query._fields = mutation.fields
    local response, send_err = api.request_json(conn, mutation.method, mutation.path, query, mutation.body, args.deadline)
    return M.result(response, send_err, project)
end

M.open = function(args: shapes.BoundRequest): (types.Conn?, error?)
    return transport.bound(args.connection_id, true)
end

return M

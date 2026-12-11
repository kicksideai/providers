-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local output = require("output")
local types = require("types")

local M = {}

function M.slug(value: unknown): string?
    if type(value) == "string" and #value <= 100 and value:match("^[a-zA-Z0-9_%-]+$") then return value end
    return nil
end

function M.collection(conn: types.Conn, group: string, value: unknown, edit: boolean?, deadline: string?): (string?, types.Collection?, error?)
    local slug = M.slug(value)
    if not slug or output.contains_secret(conn, slug) then
        return nil, nil, errors.new({kind = errors.INVALID, message = "A valid WordPress type or taxonomy slug is required"})
    end
    local result, err = api.request_json(conn, "GET", group .. "/" .. slug, {
        context = edit and "edit" or "view", _fields = "slug,rest_base,rest_namespace,capabilities,types",
    }, nil, deadline)
    if not result then return nil, nil, err end
    if not result.success then return nil, nil, api.response_error(result) end
    local data = result.data
    local base = type(data) == "table" and M.slug(data.rest_base)
    if not base or output.contains_secret(conn, base) or data.slug ~= slug or (data.rest_namespace ~= nil and data.rest_namespace ~= "wp/v2") then
        return nil, nil, errors.new({kind = errors.INVALID, message = "The WordPress collection does not use a supported wp/v2 REST route"})
    end
    return "/" .. base, data :: types.Collection
end

return M

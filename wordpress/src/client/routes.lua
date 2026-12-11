-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")

local M = {}

function M.slug(value: any): string?
    if type(value) == "string" and #value <= 100 and value:match("^[a-zA-Z0-9_%-]+$") then return value end
    return nil
end

function M.collection(conn: any, group: string, value: any, edit: boolean?, deadline: string?): (string?, any)
    local slug = M.slug(value)
    if not slug then return nil, "A valid WordPress type or taxonomy slug is required" end
    local result, err = api.request_json(conn, "GET", group .. "/" .. slug, {
        context = edit and "edit" or "view", _fields = "slug,rest_base,rest_namespace,capabilities,types",
    }, nil, deadline)
    if not result or not result.success then return nil, result and result.error or tostring(err) end
    local data = result.data
    local base = type(data) == "table" and M.slug(data.rest_base)
    if not base or data.slug ~= slug or (data.rest_namespace ~= nil and data.rest_namespace ~= "wp/v2") then
        return nil, "The WordPress collection does not use a supported wp/v2 REST route"
    end
    return "/" .. base, data
end

return M

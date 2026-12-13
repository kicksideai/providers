-- SPDX-License-Identifier: MPL-2.0
local http = require("http")
local funcs = require("funcs")
local http_errors = require("http_errors")

local function reject(res: any, status: number, message: string)
    res:set_status(status)
    return res:write_json({success = false, error = message})
end

local function handler()
    local req, res = http.request(), http.response()
    if not req or not res then return nil, "no HTTP context" end
    res:set_content_type(http.CONTENT.JSON)
    res:set_header("Cache-Control", "no-store")

    local body, read_err = req:body_json()
    if read_err or type(body) ~= "table" then
        return reject(res, http.STATUS.BAD_REQUEST, "A Drive discovery request is required")
    end

    -- The provider opens the connection as this caller with READ access and
    -- checks the granted Drive scope. Forward only the discovery inputs.
    local resolve = body.action == "resolve"
    local target = resolve and "kickside.google.source:resolve_drive_item" or "kickside.google.source:browse_drive_folders"
    local input = resolve and {connection_id = body.connection_id, value = body.value} or {
        action = body.action, connection_id = body.connection_id, drive_id = body.drive_id,
        parent_id = body.parent_id, cursor = body.cursor,
    }
    local result, err = funcs.call(target, input)
    if err then return reject(res, http_errors.classify(err), tostring(err)) end
    if not result then return reject(res, http.STATUS.SERVICE_UNAVAILABLE, "Drive returned no result") end
    if resolve then return res:write_json({success = true, item = result}) end
    return res:write_json({success = true, items = result.items, parent = result.parent, next_cursor = result.next_cursor})
end

return { handler = handler }

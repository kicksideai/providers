-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local entry = require("entry")
local media = require("media")
local shapes = require("shapes")
local types = require("types")

local M = {}

function M.write(req: shapes.SinkRequest<shapes.MediaMutation>): types.WriteResult
    local conn, origin, failed = entry.open(req)
    if not conn then return failed :: types.WriteResult end
    if req.dest_ref then
        return {success = true, result = "noop", dest_ref = req.dest_ref, dest_version = req.dest_version}
    end
    local value, err = media.send(conn, req.input :: shapes.MediaMutation, req.deadline)
    if not value then return api.failure(nil, err) end
    local data = value.data
    return {success = true, result = "created", dest_version = data.version,
        dest_ref = {origin = origin, component_id = conn.component_id, site = conn.site_url, id = data.id, url = data.source_url}}
end

return M

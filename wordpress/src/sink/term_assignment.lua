-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local assignment = require("assignment")
local entry = require("entry")
local shapes = require("shapes")
local types = require("types")
local writable = require("writable")

local M = {}

function M.write(req: shapes.SinkRequest<shapes.TermMutation>): types.WriteResult
    local conn, origin, failed = entry.open(req)
    if not conn then return failed :: types.WriteResult end
    local input, ref = req.input, req.dest_ref
    local kind = input.post_type or "post"
    if ref and (ref.id ~= input.id or ref.post_type ~= kind or ref.taxonomy ~= input.taxonomy) then
        return writable.fail("WordPress term assignment target cannot change", "conflict")
    end
    local value, err = assignment.change(conn, {id = input.id, post_type = kind, taxonomy = input.taxonomy,
        terms = input.terms, version = ref and req.dest_version or input.version, deadline = req.deadline})
    if not value then return api.failure(nil, err) end
    return {success = true, result = "updated", dest_version = value.data.version,
        dest_ref = {id = input.id, post_type = kind, taxonomy = input.taxonomy, site = conn.site_url,
            origin = origin, component_id = conn.component_id}}
end

return M

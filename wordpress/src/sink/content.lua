-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local delivery = require("delivery")
local entry = require("entry")
local mutations = require("mutations")
local output = require("output")
local shapes = require("shapes")
local types = require("types")
local writable = require("writable")

local M = {}

local function write(req: shapes.SinkRequest<shapes.ContentInput>, draft_only: boolean): types.WriteResult
    local conn, origin, failed = entry.open(req)
    if not conn then return failed :: types.WriteResult end
    local input, ref = req.input, req.dest_ref
    local status = input.status or "draft"
    if (draft_only and status ~= "draft") or not delivery.NONPUBLIC[status] then
        return writable.fail("This WordPress sink only accepts its declared nonpublic statuses")
    end
    if ref then
        if not output.id(ref.id) or type(ref.post_type) ~= "string"
            or (input.post_type ~= nil and ref.post_type ~= input.post_type) then
            return writable.fail("The WordPress content type or identity of this destination cannot change", "conflict")
        end
        if draft_only then
            return {success = true, result = "noop", dest_ref = ref, dest_version = req.dest_version}
        end
        local updated, err = mutations.upsert(conn, {id = ref.id, post_type = ref.post_type,
            payload = input, version = req.dest_version, deadline = req.deadline})
        if not updated then return api.failure(nil, err) end
        ref.status = updated.data.status
        return {success = true, result = "updated", dest_ref = ref, dest_version = updated.data.version}
    end
    local value, err = delivery.create(conn, input, status, req.deadline)
    if not value then return api.failure(nil, err) end
    ref = value.data
    ref.site, ref.component_id, ref.origin = conn.site_url, conn.component_id, origin
    local version = ref.version
    ref.version = nil
    return {success = true, result = "created", dest_ref = ref, dest_version = version}
end

function M.draft(req: shapes.SinkRequest<shapes.ContentInput>) return write(req, true) end
function M.write(req: shapes.SinkRequest<shapes.ContentInput>) return write(req, false) end

return M

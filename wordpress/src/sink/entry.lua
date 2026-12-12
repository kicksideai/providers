-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local shapes = require("shapes")
local transport = require("transport")
local types = require("types")
local writable = require("writable")

local M = {}

function M.open(req: shapes.SinkRequest<unknown>): (types.Conn?, string?, types.WriteResult?)
    local origin, failed = writable.origin(req)
    if not origin then return nil, nil, failed end
    if req.sink_op ~= "upsert" or type(req.input) ~= "table" then
        return nil, nil, writable.fail("WordPress upsert requires a record input")
    end
    local config = type(req.config) == "table" and req.config or {}
    local conn, err = transport.bound(config.connection_id, true, "component_id")
    if not conn then return nil, nil, api.failure(nil, err) end
    local ref = req.dest_ref
    if ref ~= nil and (type(ref) ~= "table" or ref.site ~= conn.site_url
        or ref.component_id ~= conn.component_id or ref.origin ~= origin
        or type(req.dest_version) ~= "string" or req.dest_version == "") then
        return nil, nil, writable.fail("WordPress destination or version does not match this origin, site and connection", "conflict")
    end
    return conn, origin
end

return M

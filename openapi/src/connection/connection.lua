-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection contract implementation for kickside/openapi.

local base = require("base")
local dispatch = require("dispatch")
local ctx = require("ctx")

local M = {}

M.get_status = base.get_status
M.delete = base.delete

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return dispatch.call("test_connection", id, nil, deadline_str())
end

function M.discover_resources(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return dispatch.call("discover_resources", id, args, deadline_str())
end

return M

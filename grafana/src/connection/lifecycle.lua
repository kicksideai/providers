-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure component lifecycle handlers (get_status, delete) delegating to
-- base_connection with zero service import and zero secret or HTTP policies.

local base = require("base")

local M = {}

function M.get_status(args: any): (any?, error?)
    return base.get_status(args)
end

function M.delete(): (any?, error?)
    return base.delete()
end

return M

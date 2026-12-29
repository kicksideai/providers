-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure connection lifecycle handlers (get_status, delete) via base_connection.
-- Zero service import and zero secret or outbound HTTP policies.

local base = require("base")

local M = {}

M.delete = base.delete

function M.get_status(args: any): (any?, error?)
    return base.get_status(args)
end

return M

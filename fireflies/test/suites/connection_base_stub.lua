-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local M = {}
function M.component_id(): (string?, error?) return "fixture-conn", nil end
function M.get_status(): any return { success = true, status = "connected" } end
function M.delete(): any return { success = true } end
return M

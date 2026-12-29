-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Calls the upkeep as Core of KickSide does.
local funcs = require("funcs")

local M = {}

function M.retention(): any return assert(funcs.call("kickside.browser_sessions.upkeep:retention", {})) end

function M.forget_person(input: any): any return assert(funcs.call("kickside.browser_sessions.upkeep:forget_person", input)) end

return M

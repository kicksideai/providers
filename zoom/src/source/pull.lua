-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")

local M = {}

function M.meetings(args: any) return pull_core.pull("zoom_meetings", args) end
function M.recordings(args: any) return pull_core.pull("zoom_recordings", args) end
function M.users(args: any) return pull_core.pull("zoom_users", args) end

function M.meetings_keys(args: any) return pull_core.pull_keys("zoom_meetings", args) end
function M.recordings_keys(args: any) return pull_core.pull_keys("zoom_recordings", args) end
function M.users_keys(args: any) return pull_core.pull_keys("zoom_users", args) end

return M

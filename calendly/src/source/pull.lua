-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")

local M = {}

function M.scheduled_events(args: any) return pull_core.pull_scheduled_events(args) end
function M.event_types(args: any) return pull_core.pull_event_types(args) end
function M.invitees(args: any) return pull_core.pull_invitees(args) end

function M.scheduled_events_keys(args: any) return pull_core.pull_scheduled_events_keys(args) end
function M.event_types_keys(args: any) return pull_core.pull_event_types_keys(args) end
function M.invitees_keys(args: any) return pull_core.pull_invitees_keys(args) end

return M

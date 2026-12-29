-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")
return {
    messages = function(req: unknown) return pull_core.pull("messages", req) end,
    messages_keys = function(req: unknown) return pull_core.pull_keys("messages", req) end,
    events = function(req: unknown) return pull_core.pull("events", req) end,
    events_keys = function(req: unknown) return pull_core.pull_keys("events", req) end,
    drive_items = function(req: unknown) return pull_core.pull("drive_items", req) end,
    drive_items_keys = function(req: unknown) return pull_core.pull_keys("drive_items", req) end,
}

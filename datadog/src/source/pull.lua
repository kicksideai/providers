-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entrypoints for kickside.datadog.source pullable automation sources.

local pull_core = require("pull_core")

local M = {}

function M.pull_monitors(req: any): (any?, error?)
    return pull_core.pull_monitors(req)
end

function M.pull_monitors_keys(req: any): (any?, error?)
    return pull_core.pull_monitors_keys(req)
end

function M.pull_events(req: any): (any?, error?)
    return pull_core.pull_events(req)
end

return M

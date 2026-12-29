-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entrypoints for kickside.pagerduty.source pullable automation sources.

local pull_core = require("pull_core")

local M = {}

function M.pull_incidents(req: any): (any?, error?)
    return pull_core.pull_incidents(req)
end

function M.pull_incidents_keys(req: any): (any?, error?)
    return pull_core.pull_incidents_keys(req)
end

function M.pull_oncalls(req: any): (any?, error?)
    return pull_core.pull_oncalls(req)
end

function M.pull_oncalls_keys(req: any): (any?, error?)
    return pull_core.pull_oncalls_keys(req)
end

return M

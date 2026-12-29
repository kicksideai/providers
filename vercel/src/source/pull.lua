-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Entry-point wrapper for kickside.data:pullable Vercel deployments source.

local pull_core = require("pull_core")

local M = {}

function M.deployments(args: any): (any?, error?)
    return pull_core.pull(args)
end

function M.deployments_keys(args: any): (any?, error?)
    return pull_core.pull_keys(args)
end

return M

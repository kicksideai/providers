-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Entrypoint wrappers for the S3 kickside.data:pullable source and reconcile keys.

local pull_core = require("pull_core")

local M = {}

function M.objects(args: any): (any?, error?)
    return pull_core.pull_objects(args)
end

function M.objects_keys(args: any): (any?, error?)
    return pull_core.pull_objects_keys(args)
end

return M

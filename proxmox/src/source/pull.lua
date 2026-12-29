-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entrypoints for kickside.proxmox.source pullable automation sources.

local pull_core = require("pull_core")

local M = {}

function M.pull_guests(req: any): (any?, error?)
    return pull_core.pull_guests(req)
end

function M.pull_guests_keys(req: any): (any?, error?)
    return pull_core.pull_guests_keys(req)
end

function M.pull_tasks(req: any): (any?, error?)
    return pull_core.pull_tasks(req)
end

return M

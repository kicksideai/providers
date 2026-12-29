-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Thin kickside.data:pullable entrypoints for Pipedrive deals, persons, and organizations.

local pull_core = require("pull_core")

local M = {}

function M.deals(req: any): (any?, error?)
    return pull_core.pull("deals", req)
end

function M.deals_keys(req: any): (any?, error?)
    return pull_core.pull_keys("deals", req)
end

function M.persons(req: any): (any?, error?)
    return pull_core.pull("persons", req)
end

function M.persons_keys(req: any): (any?, error?)
    return pull_core.pull_keys("persons", req)
end

function M.organizations(req: any): (any?, error?)
    return pull_core.pull("organizations", req)
end

function M.organizations_keys(req: any): (any?, error?)
    return pull_core.pull_keys("organizations", req)
end

return M

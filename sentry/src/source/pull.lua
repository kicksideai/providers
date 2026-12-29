-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entrypoints for kickside.sentry.source pullable automation sources.

local pull_core = require("pull_core")

local M = {}

function M.pull_issues(req: any): (any?, error?)
    return pull_core.pull_issues(req)
end

function M.pull_issues_keys(req: any): (any?, error?)
    return pull_core.pull_issues_keys(req)
end

function M.pull_releases(req: any): (any?, error?)
    return pull_core.pull_releases(req)
end

function M.pull_releases_keys(req: any): (any?, error?)
    return pull_core.pull_releases_keys(req)
end

return M

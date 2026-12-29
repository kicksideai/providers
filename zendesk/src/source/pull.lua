-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entrypoints for kickside.zendesk.source pullable sources.

local pull_core = require("pull_core")

local M = {}

function M.tickets(req: any): (any?, error?)
    return pull_core.pull_tickets(req)
end

function M.tickets_keys(req: any): (any?, error?)
    return pull_core.pull_tickets_keys(req)
end

function M.help_center_articles(req: any): (any?, error?)
    return pull_core.pull_help_center_articles(req)
end

function M.help_center_articles_keys(req: any): (any?, error?)
    return pull_core.pull_help_center_articles_keys(req)
end

return M

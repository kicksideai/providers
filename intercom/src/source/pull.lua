-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Entry-point wrappers for Intercom kickside.data:pullable automation sources.

local pull_core = require("pull_core")

local M = {}

function M.conversations(args: any): (any?, error?)
    return pull_core.pull_conversations(args)
end

function M.conversations_keys(args: any): (any?, error?)
    return pull_core.pull_conversations_keys(args)
end

function M.contacts(args: any): (any?, error?)
    return pull_core.pull_contacts(args)
end

function M.contacts_keys(args: any): (any?, error?)
    return pull_core.pull_contacts_keys(args)
end

function M.articles(args: any): (any?, error?)
    return pull_core.pull_articles(args)
end

function M.articles_keys(args: any): (any?, error?)
    return pull_core.pull_articles_keys(args)
end

return M

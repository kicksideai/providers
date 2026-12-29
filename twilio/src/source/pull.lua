-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entrypoints for kickside.twilio.source pullable automation sources.

local pull_core = require("pull_core")

local M = {}

function M.pull_messages(req: any): (any?, error?)
    return pull_core.pull_messages(req)
end

function M.pull_calls(req: any): (any?, error?)
    return pull_core.pull_calls(req)
end

return M

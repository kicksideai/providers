-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entrypoints for kickside.whatsapp.source pullable automation source.

local pull_core = require("pull_core")

local M = {}

function M.pull_templates(req: any): (any?, error?)
    return pull_core.pull_templates(req)
end

function M.pull_templates_keys(req: any): (any?, error?)
    return pull_core.pull_templates_keys(req)
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Entry-point wrappers for kickside.data:pullable DocuSign sources.

local pull_core = require("pull_core")

local M = {}

function M.envelopes(args: any): (any?, error?)
    return pull_core.pull_envelopes(args)
end

function M.envelopes_keys(args: any): (any?, error?)
    return pull_core.pull_envelopes_keys(args)
end

function M.templates(args: any): (any?, error?)
    return pull_core.pull_templates(args)
end

function M.templates_keys(args: any): (any?, error?)
    return pull_core.pull_templates_keys(args)
end

return M

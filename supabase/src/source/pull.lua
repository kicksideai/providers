-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entrypoints for kickside.supabase.source pullable automation source.

local pull_core = require("pull_core")

local M = {}

function M.pull_table_rows(req: any): (any?, error?)
    return pull_core.pull_table_rows(req)
end

function M.pull_table_rows_keys(req: any): (any?, error?)
    return pull_core.pull_table_rows_keys(req)
end

return M

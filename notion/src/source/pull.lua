-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")
return {
    pages = function(req: unknown) return pull_core.pull("pages", req) end,
    pages_keys = function(req: unknown) return pull_core.pull_keys("pages", req) end,
    data_source_items = function(req: unknown) return pull_core.pull("data_source_items", req) end,
    data_source_items_keys = function(req: unknown) return pull_core.pull_keys("data_source_items", req) end,
}

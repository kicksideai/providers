-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")
return {
    pull = function(req: unknown) return pull_core.pull(req) end,
    pull_keys = function(req: unknown) return pull_core.pull_keys(req) end,
}

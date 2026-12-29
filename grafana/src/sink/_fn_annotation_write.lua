-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Thin kickside.data:writable entrypoint for the Grafana annotation sink.

local implementation = require("implementation")

local M = {}

function M.write(req: any): (any?, error?)
    return implementation.write(req)
end

return M

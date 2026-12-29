-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Entry-point wrapper for Intercom conversation-note writable sink.

local implementation = require("implementation")

local M = {}

function M.write(req: any): (any?, error?)
    return implementation.write(req)
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entrypoint for kickside.zendesk.sink:write_ticket_note.

local implementation = require("implementation")

local M = {}

function M.write(req: any): (any?, error?)
    return implementation.write(req)
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Entry-point wrapper for kickside.data:writable DocuSign envelope sink.

local envelope_sink = require("envelope_sink")

local M = {}

function M.write(req: any): (any?, error?)
    return envelope_sink.write(req)
end

return M

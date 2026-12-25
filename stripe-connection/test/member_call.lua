-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")

return { run = function(req: { target: string, args: unknown })
    return funcs.call(req.target, req.args)
end }

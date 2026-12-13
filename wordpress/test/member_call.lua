-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")

-- A nested call checks dispatch against the member frame rather than the
-- privileged test runner constructing the executor.
return {run = function(req: {target: string, args: unknown})
    return funcs.call(req.target, req.args)
end}

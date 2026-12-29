-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")

local function dispatch(input: any): (any?, error?)
    return funcs.call(input.target, input.args)
end

return { dispatch = dispatch }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Calls a function with the rights that a person has in the app.
local funcs = require("funcs")

local function run(input: any): (any?, error?)
    return funcs.call(input.fn, input.input)
end

return { run = run }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Test helper that invokes funcs.call under the caller-supplied narrow security scope.

local funcs = require("funcs")

local M = {}

function M.call_target(args: { target: string, payload: any }): (any?, error?)
    return funcs.call(args.target, args.payload)
end

return M

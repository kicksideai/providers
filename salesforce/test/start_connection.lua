-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local authorization = require("authorization")

local function handler(input: any): any
    return (authorization.start("salesforce", { name = input.name, scopes = {} }))
end

return { handler = handler }

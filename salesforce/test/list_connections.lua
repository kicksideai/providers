-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")

local function handler(): (any, error?)
    return component.query({ meta = { provider = "salesforce", class = "connection" }, include = { meta = true } })
end

return { handler = handler }

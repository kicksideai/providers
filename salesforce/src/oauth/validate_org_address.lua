-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local address = require("address")

local M = {}

function M.validate(input: any)
    local value = input and input.value
    if value == "" then return { valid = true } end
    local host, err = address.host(value)
    if not host or host ~= value then
        return { valid = false, error = err or "Enter the host name only, such as acme.my.salesforce.com." }
    end
    return { valid = true }
end

return M

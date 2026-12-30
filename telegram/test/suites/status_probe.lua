-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local connection = require("connection")
local transport = require("transport")

local function run()
    local connect, test_connection = transport.connect, transport.test_connection
    transport.connect = function() return { bot_token = "t" }, nil end
    transport.test_connection = function()
        return { success = true, data = { id = 10, username = "kickbot", is_bot = true } }, nil
    end
    local result, err = connection.get_status({})
    transport.connect, transport.test_connection = connect, test_connection
    return result, err
end

return { run = run }

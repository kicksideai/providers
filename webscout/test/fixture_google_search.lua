-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local http = require("http")
local json = require("json")

local function handler()
    local req = http.request()
    local response = http.response()
    local key = req:query("key")
    local cx = req:query("cx")
    local query = req:query("q")
    if key ~= "fixture-google-key" or cx ~= "fixture-engine-id" or not query or query == "" then
        response:set_status(http.STATUS.BAD_REQUEST)
        response:set_content_type("application/json")
        response:write(json.encode({ error = { message = "unexpected search parameters" } }))
        return
    end
    response:set_status(http.STATUS.OK)
    response:set_content_type("application/json")
    response:write(json.encode({
        searchInformation = { totalResults = "1" },
        items = {
            {
                title = "Result for " .. query,
                link = "https://example.invalid/orders",
                snippet = "Loopback match for " .. query,
                displayLink = "example.invalid",
            },
        },
    }))
end

return { handler = handler }

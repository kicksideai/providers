-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- A service on the loopback address of the test application.

local http = require("http")
local json = require("json")

local SPEC = {
    openapi = "3.0.3",
    info = { title = "Internal stock", version = "1.0" },
    paths = {
        ["/items"] = {
            get = { operationId = "listItems", responses = { ["200"] = {} } },
            post = { operationId = "createItem", responses = { ["201"] = {} } },
        },
        ["/moved"] = { get = { operationId = "moved", responses = { ["200"] = {} } } },
        ["/away"] = { get = { operationId = "away", responses = { ["200"] = {} } } },
    },
}

local function handler()
    local req = http.request()
    local res = http.response()
    local path = tostring(req:param("path"))
    if path == "moved" then
        res:set_header("Location", "/internal-api/items")
        res:set_status(302)
        return
    elseif path == "away" then
        res:set_header("Location", "http://localhost:19129/internal-api/items")
        res:set_status(302)
        return
    end
    res:set_header("Content-Type", "application/json")
    res:set_status(200)
    res:write(assert(json.encode(path == "openapi.json" and SPEC or { path = path, method = req:method() })))
end

return { handler = handler }

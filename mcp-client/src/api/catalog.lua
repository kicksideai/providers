-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local http = require("http")
local catalog = require("catalog_servers")

local function handler()
    local req, res = http.request(), http.response()
    if not req or not res then return nil, "no HTTP context" end
    res:set_content_type(http.CONTENT.JSON)
    local result = catalog.list({
        q = req:query("q"),
        category = req:query("category"),
        tag = req:query("tag"),
        auth_type = req:query("auth_type"),
        recommended = req:query("recommended"),
    })
    res:set_status(http.STATUS.OK)
    res:write_json({
        success = true,
        servers = result.servers,
        categories = result.categories,
        total = result.total,
    })
end

return { handler = handler }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local http = require("http")
local catalog = require("catalog_servers")

local function handler()
    local req, res = http.request(), http.response()
    if not req or not res then return nil, "no HTTP context" end
    res:set_content_type(http.CONTENT.JSON)
    local id = req:param("id")
    if type(id) ~= "string" or id == "" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "catalog server id is required" })
        return
    end
    local server = catalog.get(id)
    if not server then
        res:set_status(http.STATUS.NOT_FOUND)
        res:write_json({ success = false, error = "unknown catalog server: " .. id })
        return
    end
    res:set_status(http.STATUS.OK)
    res:write_json({ success = true, server = server })
end

return { handler = handler }

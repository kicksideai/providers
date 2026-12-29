-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Closes the open pages of a browser that goes away. An open page would stay signed in, and would hold the name of the browser and the place of
-- its person.
local contract = require("contract")
local pages = require("pages")

local M = {}

-- close ends the pages that the caller opened in a browser. The page of another person ends at its next use, when wippy/browser asks for its
-- sign-in. A page that does not close now is closed by wippy/browser later, so nothing here stops the caller.
function M.close(actor: string, browser_id: string)
    local ids = pages.of_browser(actor, browser_id)
    if #ids == 0 then return end
    local def = contract.get("wippy.browser:browser")
    local target: any = def ~= nil and def:open() or nil
    if target == nil then return end
    for _, id in ipairs(ids) do
        target:close({ page_id = id })
        pages.set(actor, id, nil)
    end
end

return M

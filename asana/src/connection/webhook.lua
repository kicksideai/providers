-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated webhook verification handler for kickside.asana:client.
-- Zero service or HTTP client imports; attaches secret/settings policies ONLY.

local base = require("base")
local webhook_lib = require("webhook_lib")

local M = {}

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return webhook_lib.verify_connection_webhook(id, args)
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated webhook verification handler for kickside.xero:client.
-- Zero service or HTTP client imports; attaches secret-only policies.

local base = require("base")
local webhook = require("webhook")

local M = {}

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return webhook.verify_connection_webhook(id, args)
end

return M

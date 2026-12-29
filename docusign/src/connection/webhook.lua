-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated DocuSign Connect HMAC-SHA256 webhook signature verification
-- (attaches secret-only policies and zero outbound HTTP egress policies).

local base = require("base")
local service = require("service")

local M = {}

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.verify_webhook_signature(id, args)
end

return M

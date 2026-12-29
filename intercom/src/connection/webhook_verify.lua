-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Secret-isolated Intercom X-Hub-Signature webhook verifier.
-- Attaches secret policies only and zero outbound HTTP egress policies.

local base = require("base")
local webhook_auth = require("webhook_auth")

local M = {}

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return webhook_auth.verify_for_connection(id, args)
end

return M

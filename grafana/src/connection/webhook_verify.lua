-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Zero-egress Grafana Alerting webhook verifier.
-- Attaches secret_context + settings_admin_read ONLY, zero HTTP egress policies,
-- and zero service import.

local base = require("base")
local webhook_auth = require("webhook_auth")

local M = {}

function M.verify_webhook_request(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return webhook_auth.verify_for_connection(id, args)
end

return M

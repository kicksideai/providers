-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Narrow-scope test probe attempting webhook verification WITHOUT settings_admin_read
-- (proves admin-only workspace webhook_secret fallback is unreadable without settings_admin_read).

local webhook_auth = require("webhook_auth")

local function run(args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    return webhook_auth.verify_for_connection(a.connection_id, a)
end

return { run = run }

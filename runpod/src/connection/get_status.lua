-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Config-only status adapter delegating directly to kickside.connection:base_connection.

local base = require("base")

return {
    get_status = base.get_status,
}

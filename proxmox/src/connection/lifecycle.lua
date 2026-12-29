-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared base connection lifecycle methods (zero live HTTP calls, zero secret access).

local base = require("base")

return {
    get_status = base.get_status,
    delete = base.delete,
}

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Non-HTTP lifecycle methods (get_status, delete) delegating directly to
-- kickside.connection:base_connection with zero secret or HTTP dependencies.

local base = require("base")

return {
    get_status = base.get_status,
    delete = base.delete,
}

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure component read-model status and deletable handlers for kickside/quickbooks
-- (zero live HTTP calls, zero service import, zero secret/HTTP policies).

local base = require("base")

return {
    get_status = base.get_status,
    delete = base.delete,
}

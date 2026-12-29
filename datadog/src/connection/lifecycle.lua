-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure component read-model status and deletable handlers for kickside/datadog
-- (zero secret access, zero outbound HTTP, zero service import).

local base = require("base")

return {
    get_status = base.get_status,
    delete = base.delete,
}

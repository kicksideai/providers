-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure metadata-only DocuSign Connect webhook payload normalization.
-- Imports zero connection/secret/HTTP libraries.

local webhook_lib = require("webhook_lib")

local M = {}

function M.normalize_webhook_payload(args: any): (any?, error?)
    return webhook_lib.normalize_payload(args)
end

return M

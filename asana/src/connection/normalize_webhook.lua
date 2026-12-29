-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure zero-policy Asana webhook payload normalization handler.
-- Zero service, secret, or HTTP imports.

local webhook_normalize_lib = require("webhook_normalize_lib")

local M = {}

function M.normalize_webhook_payload(args: any): (any?, error?)
    return webhook_normalize_lib.normalize_payload(args)
end

return M

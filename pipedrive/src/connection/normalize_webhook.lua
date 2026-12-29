-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure zero-policy Pipedrive Webhooks v2 payload normalizer.
-- Imports zero connection, secret, config, or HTTP libraries.

local webhook_normalize = require("webhook_normalize")

local M = {}

function M.normalize_webhook_payload(args: any): (any?, error?)
    return webhook_normalize.normalize_payload(args)
end

return M

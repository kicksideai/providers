-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Function entry wrapper for kickside.github.pr_review:review_external_pr.

local service = require("service")

local function run(args: any): (any?, error?)
    return service.review_pull_request(args)
end

return { run = run }

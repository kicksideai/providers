-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local write_access = require("write_access")

return {run = test.run_cases(function()
    write_access.define({
        title = "GitLab connections follow the sharing rights",
        impl_id = "kickside.gitlab.connection:gitlab_connection",
        provider = "gitlab",
        private_context = {token = "fixture-token"},
        reads = {
            {tool = "read", args = {action = "get_project", project = "7"}},
        },
        writes = {
            {tool = "write", args = {action = "create_issue", project = "7", payload = {title = "Issue"}}},
        },
    })
end)}

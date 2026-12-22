-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local write_access = require("write_access")

return {run = test.run_cases(function()
    write_access.define({
        title = "GitHub connections follow the sharing rights",
        impl_id = "kickside.github.connection:github_connection",
        provider = "github",
        private_context = {token = "fixture-token"},
        defaults = true,
        reads = {
            {tool = "read", args = {action = "get_repo", owner = "acme", repo = "core"}},
            {tool = "repository_read", args = {action = "get_repo", owner = "acme", repo = "core"}},
        },
        writes = {
            {tool = "write", args = {action = "create_issue", owner = "acme", repo = "core", title = "Issue"}},
            {tool = "repository_write", args = {action = "create_branch", owner = "acme", repo = "core", payload = {ref = "refs/heads/next", sha = "abc"}}},
        },
    })
end)}

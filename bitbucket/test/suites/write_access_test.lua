-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local write_access = require("write_access")

return {run = test.run_cases(function()
    write_access.define({
        title = "Bitbucket connections follow the sharing rights",
        impl_id = "kickside.bitbucket.connection:bitbucket_connection",
        provider = "bitbucket",
        private_context = {auth_type = "access_token", access_token = "fixture-token", workspace = "acme"},
        reads = {
            {tool = "read", args = {action = "get_repo", workspace = "acme", repo = "core"}},
        },
        writes = {
            {tool = "write", args = {action = "create_issue", workspace = "acme", repo = "core", payload = {title = "Issue"}}},
        },
    })
end)}

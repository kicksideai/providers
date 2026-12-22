-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local write_access = require("write_access")

return {run = test.run_cases(function()
    write_access.define({
        title = "PhantomBuster connections follow the sharing rights",
        impl_id = "kickside.phantombuster.connection:phantombuster_connection",
        provider = "phantombuster",
        private_context = {api_key = "fixture-token"},
        reads = {
            {tool = "read", args = {action = "get_org"}},
        },
        writes = {
            {tool = "write", args = {action = "launch_agent", agent_id = "1"}},
            {tool = "write", args = {action = "stop_agent", agent_id = "1"}},
        },
    })
end)}

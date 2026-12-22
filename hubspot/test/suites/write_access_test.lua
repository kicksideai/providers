-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local write_access = require("write_access")

return {run = test.run_cases(function()
    write_access.define({
        title = "HubSpot connections follow the sharing rights",
        impl_id = "kickside.hubspot.connection:hubspot_connection",
        provider = "hubspot",
        private_context = {api_key = "fixture-token"},
        defaults = true,
        reads = {
            {tool = "read", args = {action = "list_owners", object_type = "contacts"}},
        },
        writes = {
            {tool = "write", args = {action = "create_object", object_type = "contacts", properties = {firstname = "Ada"}}},
            {tool = "sink", sink = true, args = {sink_op = "delete", config = {object_type = "contacts"}, input = {object_id = "1"}}},
        },
    })
end)}

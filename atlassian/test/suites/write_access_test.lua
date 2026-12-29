-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local write_access = require("write_access")

return {run = test.run_cases(function()
    write_access.define({
        title = "Atlassian connections follow the sharing rights",
        impl_id = "kickside.atlassian.connection:atlassian_connection",
        provider = "atlassian",
        private_context = {site_url = "https://acme.atlassian.net", deployment = "cloud", email = "owner@example.test", api_token = "fixture-token"},
        reads = {
            {tool = "jira_read", args = {action = "get_issue", issue_key = "ABC-1"}},
            {tool = "confluence_read", args = {action = "get_page", page_id = "1"}},
        },
        writes = {
            {tool = "jira_write", args = {action = "add_comment", issue_key = "ABC-1", comment = "Done"}},
            {tool = "confluence_write", args = {action = "create_page", space_key = "DOC", title = "Page", body = "<p>Page</p>"}},
            {tool = "issue_sink", sink = true, args = {origin = "automation-1", sink_op = "delete", input = {issue_key = "ABC-1"}}},
            {tool = "content_sink", sink = true, args = {origin = "automation-1", sink_op = "delete", input = {content_id = "1"}}},
        },
    })
end)}

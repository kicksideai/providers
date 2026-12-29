-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local write_access = require("write_access")

return {run = test.run_cases(function()
    write_access.define({
        title = "Google connections follow the sharing rights",
        seed = {id = "app.search_console:seed", args = {scopes_granted = "https://www.googleapis.com/auth/drive"}},
        defaults = true,
        reads = {
            {tool = "calendar", args = {action = "get_event", event_id = "1"}},
            {tool = "drive", args = {action = "get_file", file_id = "1"}},
        },
        writes = {
            {tool = "gmail", args = {action = "create_draft", to = "ada@example.test", subject = "Plan", body = "Plan"}},
            {tool = "gmail", args = {action = "update_draft", draft_id = "1", to = "ada@example.test", subject = "Plan", body = "Plan"}},
            {tool = "gmail", args = {action = "delete_draft", draft_id = "1"}},
            {tool = "calendar", args = {action = "create_event", summary = "Plan", start_date = "2026-10-01", end_date = "2026-10-02"}},
            {tool = "calendar", args = {action = "update_event", event_id = "1", summary = "Plan"}},
            {tool = "calendar", args = {action = "delete_event", event_id = "1"}},
            {tool = "drive", args = {action = "create_folder", name = "Plans"}},
            {tool = "docs", args = {action = "create_document", title = "Plan"}},
            {tool = "sheets", args = {action = "append_values", spreadsheet_id = "1", range = "A1", values = {{"a"}}}},
            {tool = "sheets", args = {action = "update_values", spreadsheet_id = "1", range = "A1", values = {{"a"}}}},
            {tool = "sheets", args = {action = "create_spreadsheet", title = "Plan"}},
            {tool = "slides", args = {action = "create_presentation", title = "Plan"}},
            {tool = "draft_sink", sink = true, args = {origin = "write-access-test", sink_op = "delete", input = {draft_id = "1"}}},
        },
    })
end)}

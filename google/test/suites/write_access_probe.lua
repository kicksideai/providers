-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local write_access = require("write_access")
local transport = require("transport")
local gmail_tool = require("gmail_tool")
local calendar_tool = require("calendar_tool")
local drive_tool = require("drive_tool")
local docs_tool = require("docs_tool")
local sheets_tool = require("sheets_tool")
local slides_tool = require("slides_tool")
local gmail_draft = require("gmail_draft")

return {run = write_access.probe({{transport, {"request_json"}}}, {gmail = gmail_tool.handler, calendar = calendar_tool.handler, drive = drive_tool.handler,
    docs = docs_tool.handler, sheets = sheets_tool.handler, slides = slides_tool.handler, draft_sink = gmail_draft.write}, function(conn: any): any return conn:get_info({}).component_id end)}

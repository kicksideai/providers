-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local write_access = require("write_access")
local transport = require("transport")
local jira_get = require("jira_get")
local jira_write = require("jira_write")
local confluence_get = require("confluence_get")
local confluence_write = require("confluence_write")
local issue_sink = require("issue_sink")
local content_sink = require("content_sink")

return {run = write_access.probe({{transport, {"request_json"}}}, {jira_read = jira_get.handler, jira_write = jira_write.handler, confluence_read = confluence_get.handler,
    confluence_write = confluence_write.handler, issue_sink = issue_sink.write, content_sink = content_sink.write})}

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local write_access = require("write_access")
local transport = require("transport")
local read_tool = require("read_tool")
local write_tool = require("write_tool")
local repository = require("repository")

return {run = write_access.probe({{transport, {"request", "get_repo", "create_issue", "update_issue", "create_issue_comment"}}}, {read = read_tool.handler, write = write_tool.handler, repository_read = repository.read, repository_write = repository.write})}

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local write_access = require("write_access")
local transport = require("transport")
local read_tool = require("read_tool")
local write_tool = require("write_tool")
local object_sink = require("object_sink")

return {run = write_access.probe({{transport, {"list_owners", "create_object", "update_object", "archive_object", "create_association"}}}, {read = read_tool.handler, write = write_tool.handler, sink = object_sink.write})}

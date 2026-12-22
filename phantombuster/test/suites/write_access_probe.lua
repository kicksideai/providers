-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local write_access = require("write_access")
local transport = require("transport")
local get_tool = require("get_tool")
local write_tool = require("write_tool")

return {run = write_access.probe({{transport, {"get_org", "launch_agent", "launch_agent_soon", "stop_agent"}}}, {read = get_tool.handler, write = write_tool.handler})}

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local write_access = require("write_access")
local transport = require("transport")
local api = require("api")
local discord_get = require("discord_get")
local discord_write = require("discord_write")
local message_sink = require("message_sink")

return {run = write_access.probe({{api, {"get_channel", "send_channel_message", "add_reaction", "trigger_typing"}},
    {transport, {"delete_channel_message"}}}, {read = discord_get.handler, write = discord_write.handler, sink = message_sink.write})}

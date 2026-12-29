-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local write_access = require("write_access")

return {run = test.run_cases(function()
    write_access.define({
        title = "Discord connections follow the sharing rights",
        impl_id = "kickside.discord.connection:discord_connection",
        provider = "discord",
        private_context = {bot_token = "fixture-token"},
        reads = {
            {tool = "read", args = {action = "get_channel", channel_id = "1"}},
        },
        writes = {
            {tool = "write", args = {action = "send_message", channel_id = "1", content = "hello"}},
            {tool = "write", args = {action = "add_reaction", channel_id = "1", message_id = "2", emoji = "ok"}},
            {tool = "sink", sink = true, args = {origin = "auto-write-access", sink_op = "delete", config = {channel_id = "1"}, dest_ref = {message_id = "2"}}},
        },
    })
end)}

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local implementation = require("implementation")
return {
    list_channels = implementation.list_channels,
    get_channel = implementation.get_channel,
    get_messages = implementation.get_messages,
    get_message = implementation.get_message,
    list_users = implementation.list_users,
    get_user = implementation.get_user,
    post_message = implementation.post_message,
    add_reaction = implementation.add_reaction,
}

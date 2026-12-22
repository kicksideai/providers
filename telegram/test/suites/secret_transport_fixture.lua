-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local M = {}
function M.send_message(conn: any, destination: string, payload: any): any
    assert(conn.bot_token == "transport-secret-sentinel", "stored credential is unavailable")
    return {success = true, data = {id = "receipt", ts = "receipt", message_id = "receipt",
        connection = conn.component_id}}
end
function M.get_chat(conn: any, chat_id: string): any
    return {success = true, data = {id = chat_id, connection = conn.component_id}}
end
return M

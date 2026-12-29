-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Stands in for the live messages of KickSide: keeps for each person what they were told, under the authority of the caller.
local security = require("security")
local store = require("store")

local M = {}

function M.notify(input: any): any
    if not security.can("realtime.notify", "kickside.realtime:notify") then return { success = false, error = "access denied" } end
    local kept = assert(store.get("app:inbox_log"))
    local key = "live:" .. input.user_id
    local list = kept:get(key) or {}
    list[#list + 1] = { topic = input.topic, data = input.data }
    kept:set(key, list, 3600)
    kept:release()
    return { success = true }
end

function M.broadcast(): any return { success = false, error = "a browser tells only its people" } end

return M

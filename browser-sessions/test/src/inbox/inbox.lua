-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- A stand-in for the inbox of KickSide, with one list of open items for each person. As in the real one, an item with an aggregate key is
-- one item for its source and that key, and the status resolved closes it.
local store = require("store")
local security = require("security")

local function write(req: any): any
    local log = assert(store.get("app:inbox_log"))
    local actor = (assert(security.actor())):id()
    local state = log:get(actor) or { cards = {}, fail = false }
    if state.fail then
        log:release()
        return { success = false }
    end
    local input = req.input
    local key = input.aggregate_key ~= nil and tostring(input.source_id) .. ":" .. input.aggregate_key or req.identity_key
    local card: any = nil
    if req.sink_op == "upsert" and input.status ~= "resolved" then
        card = { idempotency_key = req.idempotency_key }
        for field, value in pairs(input) do card[field] = value end
    end
    state.cards[key] = card
    log:set(actor, state, 3600)
    log:release()
    return { success = true }
end

return { write = write }

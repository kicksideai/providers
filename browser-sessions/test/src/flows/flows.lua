-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local store = require("store")

local M = {}

local LOG = "app:inbox_log"
local KEY = "flows"

local function with(work: (any, { any }) -> any): any
    local kept = assert(store.get(LOG))
    local out = work(kept, kept:get(KEY) or {})
    kept:release()
    return out
end

function M.resume(input: any): any
    return with(function(kept: any, all: { any }): any
        all[#all + 1] = input
        assert(kept:set(KEY, all))
        return { ok = true }
    end)
end

function M.resumed(): any return with(function(_kept: any, all: { any }): any return all end) end

function M.authorize(input: any): (any?, error?)
    if input.dataflow_id == "other" then return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Flow belongs to another actor" }) end
    return { authorized = true }, nil
end

return M

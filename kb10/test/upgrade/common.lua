-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local contract = require("contract")
local funcs = require("funcs")
local security = require("security")
local time = require("time")

local M = {}

M.OWNER = "published-kb10-upgrade-owner"
M.READER = "published-kb10-upgrade-reader"
M.STRANGER = "published-kb10-upgrade-stranger"
M.MODEL = "published-kb10-upgrade-model"

function M.scope()
    return assert(security.named_scope("wippy.security:process"))
end

function M.actor(id: string?)
    return assert(security.new_actor(id or M.OWNER, { security_groups = { "app:user" } }))
end

function M.executor(id: string?, context: table?)
    local executor = funcs.new():with_actor(M.actor(id)):with_scope(M.scope())
    if context then executor = executor:with_context(context) end
    return executor
end

function M.open(contract_id: string, binding: string?, id: string?, user: string?)
    return assert(assert(contract.get(contract_id)):with_actor(M.actor(user)):with_scope(M.scope())
        :open(binding, id and { component_id = id } or nil))
end

function M.knowledge(method: string, args: table)
    return assert(M.executor():call("kickside.knowledge.registry:" .. method, args))
end

function M.wait_for(description: string, check, timeout: string?)
    local deadline = time.now():add(timeout or "45s")
    repeat
        local result = check()
        if result then return result end
        time.sleep("100ms")
    until time.now():after(deadline)
    error("Timed out waiting for " .. description)
end

return M

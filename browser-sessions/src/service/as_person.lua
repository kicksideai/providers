-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Calls a function of this module for a person that the browser module names. That module calls its bindings as itself when a page or a
-- request ends without anybody.
local funcs = require("funcs")
local security = require("security")
local registry = require("registry")
local problems = require("problems")

local M = {}

function M.call(actor: string, id: string, input: any): (any?, error?)
    local entry = registry.get("kickside.browser_sessions.history:member_scope")
    local scope, scope_err = security.named_scope(entry ~= nil and entry.data.scope or "")
    if scope == nil or scope_err ~= nil then return nil, problems.new(errors.INTERNAL, "internal", "The scope of the members is not there.", "scope") end
    return funcs.new():with_actor(security.new_actor(actor, {})):with_scope(scope):call(id, input)
end

return M

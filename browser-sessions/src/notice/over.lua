-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The end of a request that its person did not give: its time ran out, or its page ended. The browser module calls this as itself.
local as_person = require("as_person")
local problems = require("problems")

local M = {}

function M.over(input: any): (any?, error?)
    if type(input) ~= "table" or type(input.page_id) ~= "string" or type(input.handoff_id) ~= "string" or type(input.actor) ~= "string" then
        return nil, problems.invalid("page_id", "Give the page, its request and its person.")
    end
    return as_person.call(input.actor, "kickside.browser_sessions.notice:ended", { page_id = input.page_id, handoff_id = input.handoff_id, outcome = input.outcome })
end

return M

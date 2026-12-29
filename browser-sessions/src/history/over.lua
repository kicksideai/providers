-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The end of a page that nobody closed: it was idle, its time was over, or its browser failed. The browser module calls this as itself.
local as_person = require("as_person")
local problems = require("problems")

local M = {}

function M.ended(input: any): (any?, error?)
    if type(input) ~= "table" or type(input.page_id) ~= "string" or type(input.actor) ~= "string" then return nil, problems.invalid("page_id", "Give the page and its person.") end
    return as_person.call(input.actor, "kickside.browser_sessions.history:record", { page_id = input.page_id, kind = "close", name = input.reason, ok = true })
end

return M

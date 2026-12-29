-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The upkeep of the tables. Core of KickSide calls retention on its schedule and at the time that it returns, and forget_person when an
-- account is deleted.
local time = require("time")
local session_rows = require("session_rows")
local run_rows = require("run_rows")
local picture_rows = require("picture_rows")
local browser_rows = require("browser_rows")
local request_rows = require("request_rows")
local limits = require("limits")
local pages = require("pages")
local funcs = require("funcs")

local M = {}

local BATCH = 50
-- A page without a step for this long can be gone. The screen shows its run as over after the same time.
local QUIET = 600

local function failed(err: any): any return { success = false, error = err } end

local function unavailable(): error
    return errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "the database of the browser sessions did not answer" })
end

-- end_lost ends the runs whose pages went with an app that was killed: the module does not know these pages any more.
local function end_lost(now: integer): error?
    local after: any = nil
    repeat
        local list, err = run_rows.open(now - QUIET, after, BATCH)
        if list == nil or err ~= nil then return err or unavailable() end
        for _, run in ipairs(list) do
            if pages.known(run.page_id) == false then
                local _, end_err = funcs.call("kickside.browser_sessions.history:ended", { page_id = run.page_id, actor = run.actor, reason = "lost" })
                if end_err ~= nil then return end_err end
            end
        end
        after = list[BATCH]
    until after == nil
    return nil
end

-- end_requests ends the requests to a person whose pages went with the app. It returns whether a request is open.
local function end_requests(now: integer): (boolean?, error?)
    local after: any = nil
    local open = false
    repeat
        local list, err = request_rows.list(after, BATCH)
        if list == nil or err ~= nil then return nil, err or unavailable() end
        for _, one in ipairs(list) do
            open = true
            if pages.known(one.page_id) == false then
                funcs.call("kickside.browser_sessions.notice:over", { page_id = one.page_id, handoff_id = one.handoff_id, actor = one.actor, outcome = "page_ended" })
                if one.ends + limits.DAY < now and request_rows.delete(one.actor, one.handoff_id) ~= nil then return nil, unavailable() end
            end
        end
        after = list[BATCH]
    until after == nil
    return open, nil
end

function M.retention(): any
    local set, set_err = limits.read()
    if set == nil then return failed(set_err) end
    local days = set.history_days
    local now = time.now():unix()
    local sessions, sessions_err = session_rows.purge(now)
    if sessions == nil or sessions_err ~= nil then return failed(unavailable()) end
    local runs, runs_err = run_rows.purge(now - days * limits.DAY, BATCH)
    if runs == nil or runs_err ~= nil then return failed(unavailable()) end
    local over, over_err = run_rows.purge_over(now, BATCH)
    if over == nil or over_err ~= nil then return failed(unavailable()) end
    local asked, asked_err = end_requests(now)
    if asked == nil or asked_err ~= nil then return failed(unavailable()) end
    if end_lost(now) ~= nil then return failed(unavailable()) end
    local waits, waits_err = run_rows.has_open()
    if waits == nil or waits_err ~= nil then return failed(unavailable()) end
    local _, more, clear_err = picture_rows.clear()
    if clear_err ~= nil then return failed(unavailable()) end
    local next_due, due_err = picture_rows.next_due()
    if due_err ~= nil then return failed(unavailable()) end
    local next_end, end_err = session_rows.next_end()
    local next_over, next_err = run_rows.next_over()
    local first, first_err = run_rows.first_start()
    if end_err ~= nil or first_err ~= nil or next_err ~= nil then return failed(unavailable()) end
    -- A new row stays for a day or longer, so a look each day misses none.
    local at = now + limits.DAY
    if waits or asked then at = now + QUIET end
    if next_end then at = math.min(at, next_end) end
    if next_due then at = math.min(at, next_due) end
    if next_over then at = math.min(at, next_over) end
    if first then at = math.min(at, first + days * limits.DAY) end
    return { success = true, deleted = sessions + runs + over, needs_continue = runs >= BATCH or over >= BATCH or more, deadline_ms = math.max(at, now + 1) * 1000 }
end

function M.forget_person(input: any): any
    local id = type(input) == "table" and (input.principal_id or input.user_id) or nil
    if type(id) ~= "string" or id == "" then return failed(errors.new({ kind = errors.INVALID, message = "principal_id is required" })) end
    local sessions, err = session_rows.forget(id)
    if sessions == nil or err ~= nil then return failed(unavailable()) end
    local runs, runs_err = run_rows.forget(id)
    if runs == nil or runs_err ~= nil then return failed(unavailable()) end
    -- The browsers themselves are components of the account, and KickSide deletes them.
    if browser_rows.forget(id) ~= nil or request_rows.forget(id) ~= nil then return failed(unavailable()) end
    return { success = true, deleted = sessions + runs }
end

return M

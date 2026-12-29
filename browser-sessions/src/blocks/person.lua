-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The block "Wait for a person in the browser": the flow parks, the person gets the page, and the end of the request resumes the flow. The
-- page and its request live in memory, so a wait whose page has gone fails when the flow comes back after a restart.
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")
local time = require("time")
local calls = require("calls")
local pages = require("pages")
local request_rows = require("request_rows")
local types = require("types")

local M = {}

local CONTROL = "wippy.browser:control"
local RESUME = "kickside.blocks:resume"
local AUTHORIZE = "kickside.blocks:authorize_arm"
local LEAST_SECONDS, MOST_SECONDS = 10, 43200

local function seconds(value: any): (integer?, error?)
    local span, err = time.parse_duration(type(value) == "string" and value or "")
    local out = span ~= nil and err == nil and math.floor(span:seconds()) or 0
    if out < LEAST_SECONDS or out > MOST_SECONDS then return nil, calls.invalid("timeout", "Give a time from 10s to 12h, such as 1h.") end
    return out, nil
end

local function payload(wait: types.Wait, outcome: string, step: string?): any
    return { outcome = outcome, page_id = wait.page_id, handoff_id = wait.handoff_id, steps = wait.steps, step = step }
end

-- resume gives the end of a request to its flow. Without a yes the page has no more use, and an open page takes the place of another.
function M.resume(input: any): (any?, error?)
    if registry.get(RESUME) == nil then
        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = false, message = "The app has no flows.", details = { code = "not_ready", reason = "no_blocks" } })
    end
    -- The flow takes the answer as an agent does, so it also stands in the history. After a yes, the next visit takes it.
    local step = input.step
    if step == nil and not input.taken and (input.outcome == "cancelled" or input.outcome == "expired") then
        local event = calls.ended(input.wait.page_id, input.wait.handoff_id)
        step = event ~= nil and event.step or nil
    end
    local out, err = funcs.call(RESUME, { dataflow_id = input.wait.dataflow_id, signal_id = input.wait.signal_id, payload = payload(input.wait, input.outcome, step) })
    -- The end of the page is an end of the request, too, so it comes after the answer of the person.
    if input.outcome ~= "done" then calls.close(input.wait.page_id) end
    return out, err
end

-- request returns the open request of the page, or starts one.
local function request(input: any, config: any, most: integer): (string?, any?, error?)
    local given = calls.text(input.handoff_id)
    if given ~= nil then
        local open, err = calls.call("wippy.browser:handoff", "list", {})
        if open == nil then return nil, nil, err end
        for _, one in ipairs(open.handoffs) do
            if one.handoff_id == given then
                -- The request ends with the wait. A later yes would let a step go that no flow waits for.
                local _, time_err = calls.call("wippy.browser:handoff", "extend", { page_id = input.page_id, handoff_id = given, max_seconds = most, exact = true })
                if time_err ~= nil then return nil, nil, time_err end
                return given, nil, nil
            end
        end
        local event, end_err = calls.ended(input.page_id, given)
        if event == nil then return nil, nil, end_err end
        return given, event, nil
    end
    local started, err = calls.call(CONTROL, "handoff", { page_id = input.page_id, max_seconds = most,
        reason = calls.text(input.reason) or calls.text(config.reason) or "other", message = calls.text(config.message) or calls.text(input.message) })
    if started == nil then return nil, nil, err end
    return started.handoff_id, nil, nil
end

function M.arm(args: any): (any?, error?)
    local input, config = calls.map(args.input), calls.map(args.config)
    local page_id = calls.text(input.page_id)
    if page_id == nil then return nil, calls.invalid("page_id", "Give page_id, from the step that opened the page.") end
    local actor = security.actor()
    if actor == nil then return nil, errors.new({ kind = errors.PERMISSION_DENIED, retryable = false, message = "No security actor.", details = { code = "denied", reason = "actor" } }) end
    -- Anybody can name a flow, and only its own person may wait in it.
    local _, flow_err = funcs.call(AUTHORIZE, { dataflow_id = args.dataflow_id, signal_id = args.signal_id })
    if flow_err ~= nil then return nil, flow_err end
    local most, time_err = seconds(config.timeout)
    if most == nil then return nil, time_err end
    -- A flow that comes back asks again for the wait that it has.
    local known = pages.recall(actor:id(), page_id)
    local held = known ~= nil and known.wait or nil
    if held ~= nil and held.dataflow_id == args.dataflow_id and held.signal_id == args.signal_id then return { handoff_id = held.handoff_id }, nil end
    local handoff_id, event, err = request(input, config, most)
    if handoff_id == nil then
        calls.close(page_id)
        return nil, err
    end
    local wait: types.Wait = { dataflow_id = args.dataflow_id, signal_id = args.signal_id, page_id = page_id, handoff_id = handoff_id, steps = input.steps, ends = time.now():unix() + most }
    local ended = event ~= nil and event.outcome or nil
    if ended == nil then
        if pages.change(actor:id(), page_id, true, function(page: types.Page) page.wait = wait end) == nil then
            return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = false, message = "The wait was not kept.", details = { code = "not_ready", reason = "pages" } })
        end
        if request_rows.write({ actor = actor:id(), handoff_id = handoff_id, page_id = page_id, dataflow_id = wait.dataflow_id, signal_id = wait.signal_id, ends = wait.ends }) ~= nil then
            return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = false, message = "The wait was not kept.", details = { code = "not_ready", reason = "database" } })
        end
        -- The person can be faster than this step.
        ended = pages.over(actor:id(), handoff_id)
        if ended ~= nil then request_rows.delete(actor:id(), handoff_id) end
    end
    if ended ~= nil then
        local _, resume_err = funcs.call("kickside.browser_sessions.blocks:resume", { wait = wait, outcome = ended, step = event ~= nil and event.step or nil, taken = event ~= nil })
        if resume_err ~= nil then return nil, resume_err end
    end
    return { handoff_id = handoff_id }, nil
end

return M

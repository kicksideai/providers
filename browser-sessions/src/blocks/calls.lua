-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The contracts of wippy/browser for the blocks, with the access of the person of the flow.
local contract = require("contract")

local M = {}

function M.invalid(reason: string, message: string): error
    return errors.new({ kind = errors.INVALID, retryable = false, message = message, details = { code = "invalid_input", reason = reason } })
end

function M.call(id: string, method: string, input: any): (any?, error?)
    local def, err = contract.get(id)
    if err ~= nil or def == nil then return nil, err end
    local target, open_err = def:open()
    if open_err ~= nil or target == nil then return nil, open_err end
    return (target :: any)[method](target, input)
end

-- open opens a page. The history of the browser learns that a workflow did it.
function M.open(input: any): (any?, error?)
    local def, err = contract.get("wippy.browser:browser")
    if err ~= nil or def == nil then return nil, err end
    local told, told_err = def:with_context({ browser_run_source = "workflow" })
    if told_err ~= nil or told == nil then return nil, told_err end
    local target, open_err = told:open()
    if open_err ~= nil or target == nil then return nil, open_err end
    return (target :: any):open(input)
end

function M.text(value: any): string? return type(value) == "string" and value ~= "" and value or nil end

function M.map(value: any): { [string]: any } return type(value) == "table" and value or {} end

-- ended collects the end of a request to a person: its outcome, and what became of the step that waited.
function M.ended(page_id: string, handoff_id: string): (any?, error?)
    local got, err = M.call("wippy.browser:control", "await", { page_id = page_id, wait_id = handoff_id, max_seconds = 5 })
    if got == nil then return nil, err end
    return got.event, nil
end

function M.close(page_id: string): error?
    local _, err = M.call("wippy.browser:browser", "close", { page_id = page_id })
    return err
end

return M

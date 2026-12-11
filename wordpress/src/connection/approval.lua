-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local canonical = require("canonical")
local ctx = require("ctx")
local inbox = require("inbox")
local receipts = require("receipts")
local types = require("types")
local time = require("time")

local M = {}
M._read = inbox.get

local function decision(id: string)
    local item, err = M._read(id)
    if err or type(item) ~= "table" or item.status ~= "pending" then return item, err end
    -- The Inbox commits its resolution after resuming the workflow. A writer
    -- on the approval edge can start before that event becomes visible.
    local deadline = ctx.get("deadline")
    local ending = type(deadline) == "string" and time.parse(time.RFC3339, deadline) or nil
    for _, interval in ipairs({25, 75, 150}) do
        if deadline ~= nil and (not ending or ending:sub(time.now()):milliseconds() <= interval) then break end
        time.sleep(tostring(interval) .. "ms")
        item, err = M._read(id)
        if err or type(item) ~= "table" or item.status ~= "pending" then break end
    end
    return item, err
end

function M.check(conn: types.Conn, review_id: string?, operation: string, payload: unknown): error?
    local required = conn.review_required == true or ctx.get("review_required") == true
    if not required and review_id == nil then return nil end
    local denied = errors.new({kind = errors.PERMISSION_DENIED, retryable = false,
        message = "An approved Inbox decision for this WordPress actor, connection, operation and payload is required"})
    if type(review_id) ~= "string" or not review_id:match("^workflow%-decision:[%w_%-]+:[%w_.:%-]+$") then return denied end
    local actor = receipts.actor()
    local item, read_err = decision(review_id)
    if read_err then
        return errors.new({kind = errors.UNAVAILABLE, retryable = true, message = "Could not read the WordPress Inbox approval"})
    end
    if not actor or type(item) ~= "table" or item.id ~= review_id or item.source_id ~= review_id
        or item.item_type ~= "flow_decision" or item.status ~= "approved" or item.action ~= "approve"
        or item.resolved_by ~= actor or type(item.form) ~= "table" then
        return denied
    end
    local approved = item.form.wordpress
    local expected = canonical.hash({actor = actor, connection_id = conn.component_id, operation = operation, payload = payload})
    if not expected or canonical.hash(approved) ~= expected then return denied end
    return nil
end

return M

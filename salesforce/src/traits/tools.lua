-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local ctx = require("ctx")
local tool_result = require("tool_result")
local reader = require("reader")
local session = require("session")

local function refused(err: any): (unknown, error?)
    local details = err:details()
    local code = type(details) == "table" and details.code
    if code or errors.is(err, errors.INVALID) then
        return tool_result.domain_error(err:message(), { code = code })
    end
    return nil, err
end

local function run(action: string, args: any): (unknown, error?)
    local deadline = ctx.get("deadline")
    local opened, open_err = session.open(ctx.get("connection_id"), type(deadline) == "string" and deadline or nil)
    if not opened then return refused(open_err) end
    local result, err = reader[action](opened, args or {})
    if not result then return refused(err) end
    return tool_result.ok(result)
end

return {
    describe = function(args: any): (unknown, error?) return run("describe", args) end,
    search = function(args: any): (unknown, error?) return run("search", args) end,
    list = function(args: any): (unknown, error?) return run("list", args) end,
    get = function(args: any): (unknown, error?) return run("get", args) end,
}

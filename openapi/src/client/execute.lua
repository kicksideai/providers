-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Runs one connection operation under the outbound policies of the called function.

local service = require("service")

local M = {}

type Input = { operation: string, connection_id: string, args: any?, deadline: string? }

local function run(input: Input, internal: boolean): (any?, error?)
    local id, args, deadline = input.connection_id, input.args, input.deadline
    if input.operation == "list_operations" then return service.list_operations(id, args, deadline, internal) end
    if input.operation == "describe_operation" then return service.describe_operation(id, args, deadline, internal) end
    if input.operation == "read" then return service.read(id, args, deadline, internal) end
    if input.operation == "write" then return service.write(id, args, deadline, internal) end
    if input.operation == "test_connection" then return service.test_connection(id, deadline, internal) end
    if input.operation == "discover_resources" then return service.discover_resources(id, args, deadline, internal) end
    return nil, errors.new({ kind = errors.INVALID, message = "Unknown OpenAPI operation: " .. tostring(input.operation) })
end

function M.execute(input: Input): (any?, error?)
    return run(input, false)
end

function M.execute_internal(input: Input): (any?, error?)
    return run(input, true)
end

return M

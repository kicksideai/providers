-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and kickside.runpod:client contract methods for kickside/runpod.

local base = require("base")
local service = require("service")
local ctx = require("ctx")

local M = {}

M.delete = base.delete

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id, deadline_str())
end

function M.get_status(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local res, r_err = service.test_connection(id, deadline_str())
    if not res then return nil, r_err end
    return { success = true, status = "ok", details = res }
end

function M.discover_resources(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.discover_resources(id, deadline_str())
end

function M.list_pods(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_pods(id, args, deadline_str())
end

function M.get_pod(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_pod(id, args, deadline_str())
end

function M.list_gpu_types(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_gpu_types(id, args, deadline_str())
end

function M.list_endpoints(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_endpoints(id, args, deadline_str())
end

function M.list_templates(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_templates(id, args, deadline_str())
end

function M.list_network_volumes(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_network_volumes(id, args, deadline_str())
end

function M.create_pod(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_pod(id, args, deadline_str())
end

function M.start_pod(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.start_pod(id, args, deadline_str())
end

function M.stop_pod(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.stop_pod(id, args, deadline_str())
end

function M.terminate_pod(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.terminate_pod(id, args, deadline_str())
end

return M

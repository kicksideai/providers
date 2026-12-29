-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and kickside.proxmox:client contract method handlers for kickside/proxmox.

local base = require("base")
local service = require("service")
local ctx = require("ctx")

local M = {}

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id, deadline_str())
end

function M.discover_resources(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.discover_resources(id, args, deadline_str())
end

function M.get_version(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_version(id, deadline_str())
end

function M.get_cluster_status(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_cluster_status(id, args, deadline_str())
end

function M.list_nodes(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_nodes(id, args, deadline_str())
end

function M.get_node_status(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_node_status(id, args, deadline_str())
end

function M.list_guests(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_guests(id, args, deadline_str())
end

function M.get_guest(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_guest(id, args, deadline_str())
end

function M.list_snapshots(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_snapshots(id, args, deadline_str())
end

function M.list_storage(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_storage(id, args, deadline_str())
end

function M.list_tasks(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_tasks(id, args, deadline_str())
end

function M.get_task(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_task(id, args, deadline_str())
end

function M.guest_power(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.guest_power(id, args, deadline_str())
end

function M.manage_snapshot(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.manage_snapshot(id, args, deadline_str())
end

function M.clone_guest(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.clone_guest(id, args, deadline_str())
end

function M.trigger_backup(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.trigger_backup(id, args, deadline_str())
end

function M.stop_task(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.stop_task(id, args, deadline_str())
end

function M.api_read(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.api_read(id, args, deadline_str())
end

function M.api_mutate(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.api_mutate(id, args, deadline_str())
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.supabase:client contract methods for kickside/supabase.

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

function M.list_tables(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_tables(id, args, deadline_str())
end

function M.select_rows(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.select_rows(id, args, deadline_str())
end

function M.call_rpc_readonly(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.call_rpc_readonly(id, args, deadline_str())
end

function M.list_buckets(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_buckets(id, args, deadline_str())
end

function M.list_objects(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_objects(id, args, deadline_str())
end

function M.create_signed_url(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_signed_url(id, args, deadline_str())
end

function M.list_auth_users(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_auth_users(id, args, deadline_str())
end

function M.insert_rows(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.insert_rows(id, args, deadline_str())
end

function M.update_rows(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_rows(id, args, deadline_str())
end

function M.delete_rows(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.delete_rows(id, args, deadline_str())
end

function M.call_rpc(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.call_rpc(id, args, deadline_str())
end

function M.invoke_edge_function(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.invoke_edge_function(id, args, deadline_str())
end

function M.delete_objects(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.delete_objects(id, args, deadline_str())
end

return M

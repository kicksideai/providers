-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and kickside.s3:client contract methods for kickside/s3.

local base = require("base")
local service = require("service")
local ctx = require("ctx")

local M = {}

function M.delete(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    -- Propagate projection cleanup errors cleanly so credentials are never orphaned silently.
    local _, rem_err = service.remove_projection(id)
    if rem_err then return nil, rem_err end
    return base.delete(args)
end

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id, deadline_str())
end

function M.get_status(args: any): (any?, error?)
    return base.get_status(args)
end

function M.discover_resources(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.discover_resources(id, deadline_str())
end

function M.list_buckets(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_buckets(id, args, deadline_str())
end

function M.list_objects(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_objects(id, args, deadline_str())
end

function M.head_object(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.head_object(id, args, deadline_str())
end

function M.get_object_text(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_object_text(id, args, deadline_str())
end

function M.presign_get_url(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.presign_get_url(id, args, deadline_str())
end

function M.put_object_text(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.put_object_text(id, args, deadline_str())
end

function M.presign_put_url(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.presign_put_url(id, args, deadline_str())
end

function M.copy_object(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.copy_object(id, args, deadline_str())
end

function M.delete_object(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.delete_object(id, args, deadline_str())
end

function M.sync_projected_storage(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.sync_projected_storage(id, args)
end

function M.get_projected_entry(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_projected_entry(id, args)
end

return M

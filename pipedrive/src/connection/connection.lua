-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.pipedrive:client contract methods for kickside/pipedrive.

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

function M.list_pipelines(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_pipelines(id, args, deadline_str())
end

function M.list_stages(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_stages(id, args, deadline_str())
end

function M.list_deals(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_deals(id, args, deadline_str())
end

function M.get_deal(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_deal(id, args, deadline_str())
end

function M.list_persons(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_persons(id, args, deadline_str())
end

function M.get_person(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_person(id, args, deadline_str())
end

function M.list_organizations(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_organizations(id, args, deadline_str())
end

function M.list_activities(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_activities(id, args, deadline_str())
end

function M.search_items(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.search_items(id, args, deadline_str())
end

function M.list_users(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_users(id, args, deadline_str())
end

function M.create_deal(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_deal(id, args, deadline_str())
end

function M.update_deal(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_deal(id, args, deadline_str())
end

function M.create_person(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_person(id, args, deadline_str())
end

function M.create_activity(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_activity(id, args, deadline_str())
end

function M.add_note(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_note(id, args, deadline_str())
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.asana:client contract methods for kickside/asana.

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

function M.get_me(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_me(id, args, deadline_str())
end

function M.list_workspaces(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_workspaces(id, args, deadline_str())
end

function M.list_projects(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_projects(id, args, deadline_str())
end

function M.get_project(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_project(id, args, deadline_str())
end

function M.list_sections(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_sections(id, args, deadline_str())
end

function M.list_tasks(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_tasks(id, args, deadline_str())
end

function M.search_tasks(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.search_tasks(id, args, deadline_str())
end

function M.get_task(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_task(id, args, deadline_str())
end

function M.list_task_stories(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_task_stories(id, args, deadline_str())
end

function M.list_users(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_users(id, args, deadline_str())
end

function M.list_tags(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_tags(id, args, deadline_str())
end

function M.create_task(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_task(id, args, deadline_str())
end

function M.update_task(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_task(id, args, deadline_str())
end

function M.add_comment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_comment(id, args, deadline_str())
end

function M.add_task_to_project_section(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_task_to_project_section(id, args, deadline_str())
end

return M

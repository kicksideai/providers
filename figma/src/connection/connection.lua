-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.figma:client contract methods for kickside/figma.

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

function M.get_me(_args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_me(id, deadline_str())
end

function M.list_team_projects(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_team_projects(id, args, deadline_str())
end

function M.list_project_files(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_project_files(id, args, deadline_str())
end

function M.get_file(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_file(id, args, deadline_str())
end

function M.get_file_nodes(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_file_nodes(id, args, deadline_str())
end

function M.get_file_metadata(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_file_metadata(id, args, deadline_str())
end

function M.list_file_comments(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_file_comments(id, args, deadline_str())
end

function M.list_file_versions(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_file_versions(id, args, deadline_str())
end

function M.list_team_components(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_team_components(id, args, deadline_str())
end

function M.get_file_images(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_file_images(id, args, deadline_str())
end

function M.post_comment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.post_comment(id, args, deadline_str())
end

function M.delete_comment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.delete_comment(id, args, deadline_str())
end

function M.add_comment_reaction(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_comment_reaction(id, args, deadline_str())
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Outbound HTTP connection and kickside.zendesk:client contract methods for kickside/zendesk.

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

function M.get_me(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_me(id, deadline_str())
end

function M.list_tickets(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_tickets(id, args, deadline_str())
end

function M.get_ticket(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_ticket(id, args, deadline_str())
end

function M.list_ticket_comments(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_ticket_comments(id, args, deadline_str())
end

function M.search_tickets(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.search_tickets(id, args, deadline_str())
end

function M.list_users(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_users(id, args, deadline_str())
end

function M.list_organizations(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_organizations(id, args, deadline_str())
end

function M.list_groups(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_groups(id, args, deadline_str())
end

function M.list_help_center_articles(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_help_center_articles(id, args, deadline_str())
end

function M.get_ticket_metrics(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_ticket_metrics(id, args, deadline_str())
end

function M.create_ticket(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_ticket(id, args, deadline_str())
end

function M.add_internal_note(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_internal_note(id, args, deadline_str())
end

function M.post_public_reply(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.post_public_reply(id, args, deadline_str())
end

function M.update_ticket(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_ticket(id, args, deadline_str())
end

return M

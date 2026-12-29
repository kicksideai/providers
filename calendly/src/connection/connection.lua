-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.calendly:client contract methods for kickside/calendly.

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

function M.get_current_user(_args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_current_user(id, deadline_str())
end

function M.list_event_types(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_event_types(id, args, deadline_str())
end

function M.get_event_type(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_event_type(id, args, deadline_str())
end

function M.list_scheduled_events(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_scheduled_events(id, args, deadline_str())
end

function M.get_scheduled_event(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_scheduled_event(id, args, deadline_str())
end

function M.list_event_invitees(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_event_invitees(id, args, deadline_str())
end

function M.list_available_times(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_available_times(id, args, deadline_str())
end

function M.list_organization_memberships(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_organization_memberships(id, args, deadline_str())
end

function M.create_scheduling_link(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_scheduling_link(id, args, deadline_str())
end

function M.cancel_event(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.cancel_event(id, args, deadline_str())
end

function M.mark_invitee_no_show(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.mark_invitee_no_show(id, args, deadline_str())
end

return M

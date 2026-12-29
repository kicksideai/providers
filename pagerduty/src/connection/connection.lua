-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.pagerduty:client contract methods for kickside/pagerduty.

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

function M.list_incidents(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_incidents(id, args, deadline_str())
end

function M.get_incident(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_incident(id, args, deadline_str())
end

function M.list_incident_notes(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_incident_notes(id, args, deadline_str())
end

function M.list_oncalls(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_oncalls(id, args, deadline_str())
end

function M.list_services(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_services(id, args, deadline_str())
end

function M.list_escalation_policies(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_escalation_policies(id, args, deadline_str())
end

function M.list_schedules(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_schedules(id, args, deadline_str())
end

function M.list_users(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_users(id, args, deadline_str())
end

function M.trigger_incident(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.trigger_incident(id, args, deadline_str())
end

function M.acknowledge_incident(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.acknowledge_incident(id, args, deadline_str())
end

function M.resolve_incident(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.resolve_incident(id, args, deadline_str())
end

function M.reassign_incident(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.reassign_incident(id, args, deadline_str())
end

function M.add_incident_note(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_incident_note(id, args, deadline_str())
end

function M.create_maintenance_window(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_maintenance_window(id, args, deadline_str())
end

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.verify_webhook_signature(id, args)
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.datadog:client contract methods for kickside/datadog.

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

function M.list_monitors(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_monitors(id, args, deadline_str())
end

function M.get_monitor(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_monitor(id, args, deadline_str())
end

function M.query_metrics(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.query_metrics(id, args, deadline_str())
end

function M.search_logs(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.search_logs(id, args, deadline_str())
end

function M.list_events(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_events(id, args, deadline_str())
end

function M.list_downtimes(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_downtimes(id, args, deadline_str())
end

function M.list_slos(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_slos(id, args, deadline_str())
end

function M.list_dashboards(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_dashboards(id, args, deadline_str())
end

function M.list_incidents(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_incidents(id, args, deadline_str())
end

function M.mute_monitor(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.mute_monitor(id, args, deadline_str())
end

function M.unmute_monitor(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.unmute_monitor(id, args, deadline_str())
end

function M.create_downtime(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_downtime(id, args, deadline_str())
end

function M.cancel_downtime(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.cancel_downtime(id, args, deadline_str())
end

function M.create_event(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_event(id, args, deadline_str())
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and kickside.grafana:client contract methods for kickside/grafana.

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

function M.list_dashboards(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_dashboards(id, args, deadline_str())
end

function M.get_dashboard(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_dashboard(id, args, deadline_str())
end

function M.list_datasources(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_datasources(id, args, deadline_str())
end

function M.query_prometheus(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.query_prometheus(id, args, deadline_str())
end

function M.list_alerts(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_alerts(id, args, deadline_str())
end

function M.list_alert_rules(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_alert_rules(id, args, deadline_str())
end

function M.list_annotations(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_annotations(id, args, deadline_str())
end

function M.list_silences(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_silences(id, args, deadline_str())
end

function M.create_annotation(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_annotation(id, args, deadline_str())
end

function M.create_silence(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_silence(id, args, deadline_str())
end

function M.expire_silence(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.expire_silence(id, args, deadline_str())
end

return M

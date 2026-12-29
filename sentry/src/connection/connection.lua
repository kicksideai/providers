-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.sentry:client contract methods for kickside/sentry.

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

function M.get_organization(_args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_organization(id, deadline_str())
end

function M.list_projects(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_projects(id, args, deadline_str())
end

function M.list_issues(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_issues(id, args, deadline_str())
end

function M.get_issue(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_issue(id, args, deadline_str())
end

function M.get_latest_event(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_latest_event(id, args, deadline_str())
end

function M.list_releases(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_releases(id, args, deadline_str())
end

function M.get_release_health(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_release_health(id, args, deadline_str())
end

function M.list_alert_rules(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_alert_rules(id, args, deadline_str())
end

function M.update_issue_status(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_issue_status(id, args, deadline_str())
end

function M.assign_issue(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.assign_issue(id, args, deadline_str())
end

function M.add_issue_comment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.add_issue_comment(id, args, deadline_str())
end

function M.create_deploy(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_deploy(id, args, deadline_str())
end

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.verify_webhook_signature(id, args)
end

return M

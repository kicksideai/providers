-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and kickside.vercel:client contract methods for kickside/vercel.

local base = require("base")
local service = require("service")
local ctx = require("ctx")

local M = {}

M.delete = base.delete

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id, deadline_str())
end

function M.get_status(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local res, r_err = service.test_connection(id, deadline_str())
    if not res then return nil, r_err end
    if res.success == false then
        return { success = false, status = "error", error = res.error, details = res }, nil
    end
    return { success = true, status = "ok", details = res }, nil
end

function M.discover_resources(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.discover_resources(id, deadline_str())
end

function M.get_user(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_user(id, args, deadline_str())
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

function M.list_deployments(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_deployments(id, args, deadline_str())
end

function M.get_deployment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_deployment(id, args, deadline_str())
end

function M.get_deployment_events(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_deployment_events(id, args, deadline_str())
end

function M.list_domains(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_domains(id, args, deadline_str())
end

function M.list_env_vars(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_env_vars(id, args, deadline_str())
end

function M.redeploy(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.redeploy(id, args, deadline_str())
end

function M.promote_deployment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.promote_deployment(id, args, deadline_str())
end

function M.rollback_deployment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.rollback_deployment(id, args, deadline_str())
end

function M.cancel_deployment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.cancel_deployment(id, args, deadline_str())
end

function M.upsert_env_var(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.upsert_env_var(id, args, deadline_str())
end

function M.verify_webhook_signature(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.verify_webhook_signature(id, args)
end

return M

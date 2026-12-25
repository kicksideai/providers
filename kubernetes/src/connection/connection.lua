-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection contract methods for kickside/kubernetes.

local base = require("base")
local service = require("service")

local M = {}

M.delete = base.delete

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id)
end

function M.get_status(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local res, r_err = service.test_connection(id)
    if not res then return nil, r_err end
    return { success = true, status = "ok", details = res }
end

function M.discover_resources(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    local res, r_err = service.list_namespaces(id)
    if not res then return nil, r_err end
    local resources: { any } = {}
    for _, ns in ipairs(res.namespaces or {}) do
        resources[#resources + 1] = {
            type = "kubernetes_namespace",
            id = ns.name,
            name = ns.name,
            phase = ns.phase,
            selectable = true,
        }
    end
    return { success = true, resources = resources }
end

return M

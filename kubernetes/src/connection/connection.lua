-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection contract methods for kickside/kubernetes.

local base = require("base")
local service = require("service")

local M = {}

M.delete = base.delete
M.get_status = base.get_status

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id)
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
    return { success = true, resources = resources, truncated = res.truncated }
end

return M

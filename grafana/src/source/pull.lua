-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Thin kickside.data:pullable entrypoints for Grafana dashboards, alerts, and annotations.

local pull_core = require("pull_core")

local M = {}

function M.dashboards(req: any): (any?, error?)
    return pull_core.pull_dashboards(req)
end

function M.dashboards_keys(req: any): (any?, error?)
    return pull_core.pull_dashboards_keys(req)
end

function M.alerts(req: any): (any?, error?)
    return pull_core.pull_alerts(req)
end

function M.alerts_keys(req: any): (any?, error?)
    return pull_core.pull_alerts_keys(req)
end

function M.annotations(req: any): (any?, error?)
    return pull_core.pull_annotations(req)
end

function M.annotations_keys(req: any): (any?, error?)
    return pull_core.pull_annotations_keys(req)
end

return M

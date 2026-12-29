-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pullable entrypoint dispatchers for Asana projects, tasks, and users.

local pull_core = require("pull_core")

local M = {}

function M.projects(req: any): (any?, error?)
    return pull_core.pull("projects", req)
end

function M.projects_keys(req: any): (any?, error?)
    return pull_core.pull_keys("projects", req)
end

function M.tasks(req: any): (any?, error?)
    return pull_core.pull("tasks", req)
end

function M.tasks_keys(req: any): (any?, error?)
    return pull_core.pull_keys("tasks", req)
end

function M.users(req: any): (any?, error?)
    return pull_core.pull("users", req)
end

function M.users_keys(req: any): (any?, error?)
    return pull_core.pull_keys("users", req)
end

return M

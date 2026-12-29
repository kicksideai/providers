-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")

local M = {}

function M.project_files(args: any) return pull_core.pull("figma_project_files", args) end
function M.file_comments(args: any) return pull_core.pull("figma_file_comments", args) end
function M.team_components(args: any) return pull_core.pull("figma_team_components", args) end

function M.project_files_keys(args: any) return pull_core.pull_keys("figma_project_files", args) end
function M.file_comments_keys(args: any) return pull_core.pull_keys("figma_file_comments", args) end
function M.team_components_keys(args: any) return pull_core.pull_keys("figma_team_components", args) end

return M

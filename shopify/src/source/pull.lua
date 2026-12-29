-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")

local M = {}

function M.orders(args: any) return pull_core.pull("orders", args) end
function M.products(args: any) return pull_core.pull("products", args) end
function M.inventory_levels(args: any) return pull_core.pull("inventory_levels", args) end
function M.sales_summary(args: any) return pull_core.pull("sales_summary", args) end

function M.orders_keys(args: any) return pull_core.pull_keys("orders", args) end
function M.products_keys(args: any) return pull_core.pull_keys("products", args) end
function M.inventory_levels_keys(args: any) return pull_core.pull_keys("inventory_levels", args) end
function M.sales_summary_keys(args: any) return pull_core.pull_keys("sales_summary", args) end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")

local M = {}

function M.customers(args: any) return pull_core.pull("customers", args) end
function M.subscriptions(args: any) return pull_core.pull("subscriptions", args) end
function M.invoices(args: any) return pull_core.pull("invoices", args) end
function M.charges(args: any) return pull_core.pull("charges", args) end
function M.balance_transactions(args: any) return pull_core.pull("balance_transactions", args) end
function M.products(args: any) return pull_core.pull("products", args) end
function M.prices(args: any) return pull_core.pull("prices", args) end
function M.revenue_summary(args: any) return pull_core.pull("revenue_summary", args) end

function M.customers_keys(args: any) return pull_core.pull_keys("customers", args) end
function M.subscriptions_keys(args: any) return pull_core.pull_keys("subscriptions", args) end
function M.invoices_keys(args: any) return pull_core.pull_keys("invoices", args) end
function M.charges_keys(args: any) return pull_core.pull_keys("charges", args) end
function M.balance_transactions_keys(args: any) return pull_core.pull_keys("balance_transactions", args) end
function M.products_keys(args: any) return pull_core.pull_keys("products", args) end
function M.prices_keys(args: any) return pull_core.pull_keys("prices", args) end
function M.revenue_summary_keys(args: any) return pull_core.pull_keys("revenue_summary", args) end

return M

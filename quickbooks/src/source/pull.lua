-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local pull_core = require("pull_core")

local M = {}

function M.invoices(args: any) return pull_core.pull("qbo_invoices", args) end
function M.customers(args: any) return pull_core.pull("qbo_customers", args) end
function M.payments(args: any) return pull_core.pull("qbo_payments", args) end
function M.bills(args: any) return pull_core.pull("qbo_bills", args) end

function M.invoices_keys(args: any) return pull_core.pull_keys("qbo_invoices", args) end
function M.customers_keys(args: any) return pull_core.pull_keys("qbo_customers", args) end
function M.payments_keys(args: any) return pull_core.pull_keys("qbo_payments", args) end
function M.bills_keys(args: any) return pull_core.pull_keys("qbo_bills", args) end

return M

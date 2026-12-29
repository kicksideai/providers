-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pullable entrypoint dispatchers for Xero invoices, contacts, and payments.

local pull_core = require("pull_core")

local M = {}

function M.invoices(req: any): (any?, error?)
    return pull_core.pull("invoices", req)
end

function M.invoices_keys(req: any): (any?, error?)
    return pull_core.pull_keys("invoices", req)
end

function M.contacts(req: any): (any?, error?)
    return pull_core.pull("contacts", req)
end

function M.contacts_keys(req: any): (any?, error?)
    return pull_core.pull_keys("contacts", req)
end

function M.payments(req: any): (any?, error?)
    return pull_core.pull("payments", req)
end

function M.payments_keys(req: any): (any?, error?)
    return pull_core.pull_keys("payments", req)
end

return M

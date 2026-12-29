-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.quickbooks:client contract methods for kickside/quickbooks.

local base = require("base")
local service = require("service")
local ctx = require("ctx")

local M = {}

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id, deadline_str())
end

function M.discover_resources(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.discover_resources(id, args, deadline_str())
end

function M.get_company_info(_args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_company_info(id, deadline_str())
end

function M.list_customers(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_customers(id, args, deadline_str())
end

function M.get_customer(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_customer(id, args, deadline_str())
end

function M.list_invoices(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_invoices(id, args, deadline_str())
end

function M.get_invoice(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_invoice(id, args, deadline_str())
end

function M.list_payments(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_payments(id, args, deadline_str())
end

function M.list_bills(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_bills(id, args, deadline_str())
end

function M.list_accounts(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_accounts(id, args, deadline_str())
end

function M.list_items(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_items(id, args, deadline_str())
end

function M.get_report(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_report(id, args, deadline_str())
end

function M.create_customer(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_customer(id, args, deadline_str())
end

function M.update_customer(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_customer(id, args, deadline_str())
end

function M.create_invoice(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_invoice(id, args, deadline_str())
end

function M.send_invoice(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.send_invoice(id, args, deadline_str())
end

function M.record_payment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.record_payment(id, args, deadline_str())
end

function M.void_invoice(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.void_invoice(id, args, deadline_str())
end

return M

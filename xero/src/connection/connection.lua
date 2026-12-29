-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live connection and kickside.xero:client contract methods for kickside/xero.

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

function M.get_organisation(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_organisation(id, args, deadline_str())
end

function M.list_tenants(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_tenants(id, args, deadline_str())
end

function M.list_accounts(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_accounts(id, args, deadline_str())
end

function M.list_contacts(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_contacts(id, args, deadline_str())
end

function M.get_contact(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_contact(id, args, deadline_str())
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

function M.get_report(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_report(id, args, deadline_str())
end

function M.create_contact(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_contact(id, args, deadline_str())
end

function M.update_contact(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_contact(id, args, deadline_str())
end

function M.create_invoice(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_invoice(id, args, deadline_str())
end

function M.update_invoice_status(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_invoice_status(id, args, deadline_str())
end

function M.record_payment(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.record_payment(id, args, deadline_str())
end

return M

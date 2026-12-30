-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Xero Accounting API v2.0 service enforcing tenant resolution,
-- admin-only workspace guardrails, strict opt_string validation, read_only refusal,
-- confirm=true guards, pre-dispatch max_invoice_amount caps (including line-item
-- quantity*unit_amount vs line_amount parity), and zero silent error swallowing.

local json = require("json")
local base64 = require("base64")
local config = require("config")
local api = require("api")
local url_guard = require("url_guard")
local timestamp = require("timestamp")

local M = {}

M._config = config
M._api = api

local VALID_ACCOUNT_STATUSES: { [string]: boolean } = {
    ACTIVE = true,
    ARCHIVED = true,
}

local VALID_ACCOUNT_CLASSES: { [string]: boolean } = {
    ASSET = true,
    EQUITY = true,
    EXPENSE = true,
    LIABILITY = true,
    REVENUE = true,
}

local VALID_INVOICE_TYPES: { [string]: boolean } = {
    ACCREC = true,
    ACCPAY = true,
}

local VALID_INVOICE_STATUSES: { [string]: boolean } = {
    DRAFT = true,
    SUBMITTED = true,
    AUTHORISED = true,
    PAID = true,
    VOIDED = true,
    DELETED = true,
}

local VALID_CREATE_INVOICE_STATUSES: { [string]: boolean } = {
    DRAFT = true,
    SUBMITTED = true,
    AUTHORISED = true,
}

local VALID_UPDATE_INVOICE_STATUSES: { [string]: boolean } = {
    DRAFT = true,
    SUBMITTED = true,
    AUTHORISED = true,
    VOIDED = true,
    DELETED = true,
}

local VALID_LINE_AMOUNT_TYPES: { [string]: boolean } = {
    Exclusive = true,
    Inclusive = true,
    NoTax = true,
}

local VALID_PAYMENT_STATUSES: { [string]: boolean } = {
    AUTHORISED = true,
    DELETED = true,
}

local VALID_REPORTS: { [string]: boolean } = {
    ProfitAndLoss = true,
    BalanceSheet = true,
    TrialBalance = true,
}

local VALID_REPORT_TIMEFRAMES: { [string]: boolean } = {
    MONTH = true,
    QUARTER = true,
    YEAR = true,
}

local LINE_PARITY_TOLERANCE = 0.01

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function is_json_array(t: any): boolean
    if type(t) ~= "table" then return false end
    local count = 0
    local max_idx = 0
    for k, _ in pairs(t :: { [any]: any }) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            return false
        end
        count = count + 1
        if k > max_idx then max_idx = k end
    end
    return max_idx == count
end

local function invalid_response(status_code: any, msg: string, unrepeatable: boolean?): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status_code) or 200,
        error_code = "invalid_response",
        error_kind = "invalid_response",
        error = msg,
        message = msg,
        retryable = unrepeatable ~= true,
    }
end

local function escape_where_string(s: string): string
    return (s:gsub("\\", "\\\\"):gsub('"', '\\"'))
end

local function opt_page(raw: any): (integer?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "number" or raw ~= raw or raw ~= math.floor(raw) or raw < 1 or raw > 100000 then
        return nil, invalid("page must be a positive integer")
    end
    return math.floor(raw) :: integer, nil
end

local function opt_bool(raw: any, label: string): (boolean?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "boolean" then
        return nil, invalid(label .. " must be a boolean")
    end
    return raw :: boolean, nil
end

local function opt_modified_since_header(raw: any): ({ [string]: string }?, error?)
    local s, s_err = url_guard.opt_string(raw, "modified_since", 64)
    if s_err then return nil, s_err end
    if not s then return nil, nil end
    local parsed = timestamp.parse(s)
    if not parsed then
        return nil, invalid("modified_since must be an RFC3339/ISO-8601 or Xero /Date(...)/ timestamp")
    end
    return { ["If-Modified-Since"] = timestamp.format_if_modified_since(parsed.sec) }, nil
end

local function require_confirm(args: { [string]: any }, action: string): error?
    if args.confirm ~= true then
        return invalid(action .. " requires explicit confirm=true")
    end
    return nil
end

local function normalize_tenant(row: any, selected_id: string?): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local tid = tostring(r.tenantId or ""):lower()
    return {
        id = tostring(r.id or ""),
        tenant_id = tid,
        tenant_type = type(r.tenantType) == "string" and r.tenantType or nil,
        tenant_name = type(r.tenantName) == "string" and r.tenantName or nil,
        created_date_utc = type(r.createdDateUtc) == "string" and r.createdDateUtc or nil,
        updated_date_utc = type(r.updatedDateUtc) == "string" and r.updatedDateUtc or nil,
        is_selected = (selected_id ~= nil and tid ~= "" and tid == selected_id),
    }
end

local function normalize_organisation(row: any, tenant_id: string?): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    return {
        tenant_id = tenant_id,
        organisation_id = type(r.OrganisationID) == "string" and r.OrganisationID:lower() or nil,
        name = tostring(r.Name or ""),
        legal_name = type(r.LegalName) == "string" and r.LegalName or nil,
        short_code = type(r.ShortCode) == "string" and r.ShortCode or nil,
        base_currency = type(r.BaseCurrency) == "string" and r.BaseCurrency or nil,
        country_code = type(r.CountryCode) == "string" and r.CountryCode or nil,
        organisation_type = type(r.OrganisationType) == "string" and r.OrganisationType or nil,
        version = type(r.Version) == "string" and r.Version or nil,
        is_demo_company = r.IsDemoCompany == true,
        financial_year_end_day = tonumber(r.FinancialYearEndDay),
        financial_year_end_month = tonumber(r.FinancialYearEndMonth),
    }
end

local function normalize_account(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local updated = timestamp.parse(r.UpdatedDateUTC)
    return {
        account_id = type(r.AccountID) == "string" and r.AccountID:lower() or "",
        code = type(r.Code) == "string" and r.Code or nil,
        name = tostring(r.Name or ""),
        type = type(r.Type) == "string" and r.Type or nil,
        class = type(r.Class) == "string" and r.Class or nil,
        status = type(r.Status) == "string" and r.Status or nil,
        tax_type = type(r.TaxType) == "string" and r.TaxType or nil,
        currency_code = type(r.CurrencyCode) == "string" and r.CurrencyCode or nil,
        enable_payments_to_account = r.EnablePaymentsToAccount == true,
        updated_date_utc = updated and updated.rfc3339nano or (type(r.UpdatedDateUTC) == "string" and r.UpdatedDateUTC or nil),
    }
end

local function normalize_contact(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local updated = timestamp.parse(r.UpdatedDateUTC)
    return {
        contact_id = type(r.ContactID) == "string" and r.ContactID:lower() or "",
        contact_number = type(r.ContactNumber) == "string" and r.ContactNumber or nil,
        account_number = type(r.AccountNumber) == "string" and r.AccountNumber or nil,
        name = tostring(r.Name or ""),
        first_name = type(r.FirstName) == "string" and r.FirstName or nil,
        last_name = type(r.LastName) == "string" and r.LastName or nil,
        email_address = type(r.EmailAddress) == "string" and r.EmailAddress or nil,
        tax_number = type(r.TaxNumber) == "string" and r.TaxNumber or nil,
        contact_status = type(r.ContactStatus) == "string" and r.ContactStatus or nil,
        is_customer = r.IsCustomer == true,
        is_supplier = r.IsSupplier == true,
        default_currency = type(r.DefaultCurrency) == "string" and r.DefaultCurrency or nil,
        updated_date_utc = updated and updated.rfc3339nano or (type(r.UpdatedDateUTC) == "string" and r.UpdatedDateUTC or nil),
        updated_date_raw = type(r.UpdatedDateUTC) == "string" and r.UpdatedDateUTC or nil,
    }
end

local function normalize_invoice(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local contact = type(r.Contact) == "table" and (r.Contact :: { [string]: any }) or {}
    local updated = timestamp.parse(r.UpdatedDateUTC)
    local inv_date = timestamp.parse(r.DateString or r.Date)
    local due_date = timestamp.parse(r.DueDateString or r.DueDate)
    return {
        invoice_id = type(r.InvoiceID) == "string" and r.InvoiceID:lower() or "",
        invoice_number = type(r.InvoiceNumber) == "string" and r.InvoiceNumber or nil,
        type = type(r.Type) == "string" and r.Type or nil,
        status = type(r.Status) == "string" and r.Status or nil,
        reference = type(r.Reference) == "string" and r.Reference or nil,
        contact_id = type(contact.ContactID) == "string" and contact.ContactID:lower() or nil,
        contact_name = type(contact.Name) == "string" and contact.Name or nil,
        currency_code = type(r.CurrencyCode) == "string" and r.CurrencyCode or nil,
        sub_total = tonumber(r.SubTotal),
        total_tax = tonumber(r.TotalTax),
        total = tonumber(r.Total),
        amount_due = tonumber(r.AmountDue),
        amount_paid = tonumber(r.AmountPaid),
        amount_credited = tonumber(r.AmountCredited),
        date = inv_date and inv_date.rfc3339 or (type(r.DateString) == "string" and r.DateString or nil),
        due_date = due_date and due_date.rfc3339 or (type(r.DueDateString) == "string" and r.DueDateString or nil),
        line_amount_types = type(r.LineAmountTypes) == "string" and r.LineAmountTypes or nil,
        line_items = type(r.LineItems) == "table" and r.LineItems or nil,
        updated_date_utc = updated and updated.rfc3339nano or (type(r.UpdatedDateUTC) == "string" and r.UpdatedDateUTC or nil),
        updated_date_raw = type(r.UpdatedDateUTC) == "string" and r.UpdatedDateUTC or nil,
    }
end

local function normalize_payment(row: any): { [string]: any }
    local r = type(row) == "table" and (row :: { [string]: any }) or {}
    local inv = type(r.Invoice) == "table" and (r.Invoice :: { [string]: any }) or {}
    local acc = type(r.Account) == "table" and (r.Account :: { [string]: any }) or {}
    local updated = timestamp.parse(r.UpdatedDateUTC)
    local pay_date = timestamp.parse(r.Date)
    return {
        payment_id = type(r.PaymentID) == "string" and r.PaymentID:lower() or "",
        invoice_id = type(inv.InvoiceID) == "string" and inv.InvoiceID:lower() or nil,
        invoice_number = type(inv.InvoiceNumber) == "string" and inv.InvoiceNumber or nil,
        account_id = type(acc.AccountID) == "string" and acc.AccountID:lower() or nil,
        account_code = type(acc.Code) == "string" and acc.Code or nil,
        status = type(r.Status) == "string" and r.Status or nil,
        payment_type = type(r.PaymentType) == "string" and r.PaymentType or nil,
        amount = tonumber(r.Amount),
        currency_rate = tonumber(r.CurrencyRate),
        reference = type(r.Reference) == "string" and r.Reference or nil,
        date = pay_date and pay_date.rfc3339 or (type(r.Date) == "string" and r.Date or nil),
        is_reconciled = r.IsReconciled == true,
        updated_date_utc = updated and updated.rfc3339nano or (type(r.UpdatedDateUTC) == "string" and r.UpdatedDateUTC or nil),
        updated_date_raw = type(r.UpdatedDateUTC) == "string" and r.UpdatedDateUTC or nil,
    }
end

-- Resolves xero-tenant-id: uses explicit tenant_id from private_context or
-- admin workspace setting, otherwise discovers via GET /connections and fails
-- closed if 0 or >1 tenants are authorized.
function M.resolve_tenant(conn: any, deadline: string?): (string?, any?, error?)
    if type(conn.tenant_id) == "string" and conn.tenant_id ~= "" then
        return conn.tenant_id, nil, nil
    end

    local res, err = M._api.get_connections(conn, deadline)
    if err then return nil, nil, err end
    if type(res) ~= "table" or res.success ~= true then
        return nil, res, nil
    end
    if not is_json_array(res.data) then
        return nil, invalid_response(res.status_code, "Xero /connections returned non-array response"), nil
    end
    local rows = res.data :: { any }
    if #rows == 0 then
        return nil, nil, errors.new({
            kind = errors.NOT_FOUND,
            message = "No authorized Xero tenants found for this connection",
        })
    end
    if #rows > 1 then
        return nil, nil, invalid(
            "Multiple Xero tenants (" .. tostring(#rows) .. ") are authorized; configure tenant_id on the connection or default_tenant_id in Xero workspace settings"
        )
    end
    local first = type(rows[1]) == "table" and (rows[1] :: { [string]: any }) or {}
    local tid, tid_err = url_guard.validate_uuid(first.tenantId, "discovered tenantId")
    if tid_err or not tid then
        return nil, invalid_response(res.status_code, "Xero /connections returned an invalid tenantId"), nil
    end
    conn.tenant_id = tid
    return tid, nil, nil
end

function M.load_and_resolve(connection_id: string, write: boolean, deadline: string?): (any?, any?, error?)
    local conn, c_err = M._config.load_connection(connection_id, write)
    if c_err or not conn then return nil, nil, c_err end
    local tid, fail_res, t_err = M.resolve_tenant(conn, deadline)
    if t_err then return nil, nil, t_err end
    if fail_res then return nil, fail_res, nil end
    conn.tenant_id = tid
    return conn, nil, nil
end

function M.list_tenants(connection_id: string, _args: any?, deadline: string?): (any?, error?)
    local conn, c_err = M._config.load_connection(connection_id, false)
    if c_err or not conn then return nil, c_err end
    local res, err = M._api.get_connections(conn, deadline)
    if err then return nil, err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if not is_json_array(res.data) then
        return invalid_response(res.status_code, "Xero /connections returned non-array payload"), nil
    end
    local tenants: { any } = {}
    for _, row in ipairs(res.data :: { any }) do
        tenants[#tenants + 1] = normalize_tenant(row, conn.tenant_id)
    end
    return {
        success = true,
        tenants = tenants,
        count = #tenants,
        configured_tenant_id = conn.tenant_id,
    }, nil
end

function M.get_organisation(connection_id: string, _args: any?, deadline: string?): (any?, error?)
    local conn, fail_res, err = M.load_and_resolve(connection_id, false, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    local res, req_err = M._api.get(conn, "/api.xro/2.0/Organisation", nil, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local orgs = type(res.data) == "table" and (res.data :: { [string]: any }).Organisations or nil
    if not is_json_array(orgs) or #(orgs :: { any }) == 0 then
        return invalid_response(res.status_code, "Xero Organisation response missing Organisations array"), nil
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        organisation = normalize_organisation((orgs :: { any })[1], conn.tenant_id),
    }, nil
end

function M.test_connection(connection_id: string, deadline: string?): (any?, error?)
    local res, err = M.get_organisation(connection_id, nil, deadline)
    if err then
        return {
            success = false,
            error = tostring(err),
        }, nil
    end
    if type(res) ~= "table" or res.success ~= true then
        return {
            success = false,
            error = type(res) == "table" and tostring((res :: any).error or "Xero connection test failed") or "Xero connection test failed",
            status_code = type(res) == "table" and (res :: any).status_code or nil,
        }, nil
    end
    local org = (res :: { [string]: any }).organisation or {}
    return {
        success = true,
        message = "Connected to Xero organisation: " .. tostring((org :: any).name or "Unknown"),
        details = {
            tenant_id = (res :: any).tenant_id,
            organisation_id = (org :: any).organisation_id,
            name = (org :: any).name,
            short_code = (org :: any).short_code,
            base_currency = (org :: any).base_currency,
            country_code = (org :: any).country_code,
            is_demo_company = (org :: any).is_demo_company,
        },
    }, nil
end

function M.list_accounts(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local acc_type, at_err = url_guard.opt_string(a.account_type, "account_type", 64)
    if at_err then return nil, at_err end
    local status, st_err = url_guard.opt_string(a.status, "status", 32)
    if st_err then return nil, st_err end
    if status then
        status = status:upper()
        if not VALID_ACCOUNT_STATUSES[status] then
            return nil, invalid("status must be ACTIVE or ARCHIVED")
        end
    end
    local class_filter, cl_err = url_guard.opt_string(a.class_filter, "class_filter", 32)
    if cl_err then return nil, cl_err end
    if class_filter then
        class_filter = class_filter:upper()
        if not VALID_ACCOUNT_CLASSES[class_filter] then
            return nil, invalid("class_filter must be ASSET, EQUITY, EXPENSE, LIABILITY, or REVENUE")
        end
    end
    local code, cd_err = url_guard.opt_string(a.code, "code", 32)
    if cd_err then return nil, cd_err end
    if code then
        local valid_code, vc_err = url_guard.validate_account_code(code, "code")
        if vc_err then return nil, vc_err end
        code = valid_code
    end

    local conn, fail_res, err = M.load_and_resolve(connection_id, false, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    local clauses: { string } = {}
    if acc_type then clauses[#clauses + 1] = 'Type=="' .. escape_where_string(acc_type:upper()) .. '"' end
    if status then clauses[#clauses + 1] = 'Status=="' .. status .. '"' end
    if class_filter then clauses[#clauses + 1] = 'Class=="' .. class_filter .. '"' end
    if code then clauses[#clauses + 1] = 'Code=="' .. escape_where_string(code) .. '"' end

    local params: { [string]: string? } = {}
    if #clauses > 0 then
        params.where = table.concat(clauses, " AND ")
    end

    local res, req_err = M._api.get(conn, "/api.xro/2.0/Accounts", params, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Accounts or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Xero Accounts response missing Accounts array"), nil
    end
    local accounts: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        accounts[#accounts + 1] = normalize_account(row)
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        accounts = accounts,
        count = #accounts,
    }, nil
end

function M.list_contacts(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local page, p_err = opt_page(a.page)
    if p_err then return nil, p_err end
    local search_term, st_err = url_guard.opt_string(a.search_term, "search_term", 200)
    if st_err then return nil, st_err end
    local include_archived, ia_err = opt_bool(a.include_archived, "include_archived")
    if ia_err then return nil, ia_err end
    local is_customer, ic_err = opt_bool(a.is_customer, "is_customer")
    if ic_err then return nil, ic_err end
    local is_supplier, is_err = opt_bool(a.is_supplier, "is_supplier")
    if is_err then return nil, is_err end
    local extra_headers, ms_err = opt_modified_since_header(a.modified_since)
    if ms_err then return nil, ms_err end

    local conn, fail_res, err = M.load_and_resolve(connection_id, false, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    local params: { [string]: string? } = {}
    if page then
        params.page = tostring(page)
        params.pageSize = "100"
    end
    if search_term then params.searchTerm = search_term end
    if include_archived == true then params.includeArchived = "true" end
    local clauses: { string } = {}
    if is_customer ~= nil then clauses[#clauses + 1] = "IsCustomer==" .. tostring(is_customer) end
    if is_supplier ~= nil then clauses[#clauses + 1] = "IsSupplier==" .. tostring(is_supplier) end
    if #clauses > 0 then params.where = table.concat(clauses, " AND ") end

    if a.stable_order == true then params.order = "ContactID ASC" end

    local res, req_err = M._api.get(conn, "/api.xro/2.0/Contacts", params, extra_headers, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.not_modified == true then
        return {
            success = true,
            tenant_id = conn.tenant_id,
            contacts = {},
            count = 0,
            page = page or 1,
            has_more = false,
            not_modified = true,
        }, nil
    end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Contacts or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Xero Contacts response missing Contacts array"), nil
    end
    local contacts: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        contacts[#contacts + 1] = normalize_contact(row)
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        contacts = contacts,
        count = #contacts,
        page = page or 1,
        has_more = (#contacts >= 100),
    }, nil
end

function M.get_contact(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local contact_id, id_err = url_guard.validate_uuid(a.contact_id, "contact_id")
    if id_err or not contact_id then return nil, id_err end

    local conn, fail_res, err = M.load_and_resolve(connection_id, false, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    local res, req_err = M._api.get(conn, "/api.xro/2.0/Contacts/" .. contact_id, nil, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Contacts or nil
    if not is_json_array(raw_list) or #(raw_list :: { any }) == 0 then
        return invalid_response(res.status_code, "Xero Contact response missing Contacts record"), nil
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        contact = normalize_contact((raw_list :: { any })[1]),
    }, nil
end

function M.list_invoices(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local page, p_err = opt_page(a.page)
    if p_err then return nil, p_err end
    local status, st_err = url_guard.opt_string(a.status, "status", 32)
    if st_err then return nil, st_err end
    if status then
        status = status:upper()
        if not VALID_INVOICE_STATUSES[status] then
            return nil, invalid("status must be DRAFT, SUBMITTED, AUTHORISED, PAID, VOIDED, or DELETED")
        end
    end
    local inv_type, it_err = url_guard.opt_string(a.invoice_type, "invoice_type", 16)
    if it_err then return nil, it_err end
    if inv_type then
        inv_type = inv_type:upper()
        if not VALID_INVOICE_TYPES[inv_type] then
            return nil, invalid("invoice_type must be ACCREC or ACCPAY")
        end
    end
    local contact_id, cid_err = url_guard.opt_uuid(a.contact_id, "contact_id")
    if cid_err then return nil, cid_err end
    local invoice_number, in_err = url_guard.opt_string(a.invoice_number, "invoice_number", 100)
    if in_err then return nil, in_err end
    local extra_headers, ms_err = opt_modified_since_header(a.modified_since)
    if ms_err then return nil, ms_err end

    local conn, fail_res, err = M.load_and_resolve(connection_id, false, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    local params: { [string]: string? } = {}
    if page then
        params.page = tostring(page)
        params.pageSize = "100"
    end
    if status then params.Statuses = status end
    if contact_id then params.ContactIDs = contact_id end
    if invoice_number then params.InvoiceNumbers = invoice_number end
    if inv_type then params.where = 'Type=="' .. inv_type .. '"' end

    if a.stable_order == true then params.order = "InvoiceID ASC" end

    local res, req_err = M._api.get(conn, "/api.xro/2.0/Invoices", params, extra_headers, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.not_modified == true then
        return {
            success = true,
            tenant_id = conn.tenant_id,
            invoices = {},
            count = 0,
            page = page or 1,
            has_more = false,
            not_modified = true,
        }, nil
    end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Invoices or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Xero Invoices response missing Invoices array"), nil
    end
    local invoices: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        invoices[#invoices + 1] = normalize_invoice(row)
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        invoices = invoices,
        count = #invoices,
        page = page or 1,
        has_more = (#invoices >= 100),
    }, nil
end

function M.get_invoice(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local invoice_id, id_err = url_guard.validate_uuid(a.invoice_id, "invoice_id")
    if id_err or not invoice_id then return nil, id_err end

    local conn, fail_res, err = M.load_and_resolve(connection_id, false, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    local res, req_err = M._api.get(conn, "/api.xro/2.0/Invoices/" .. invoice_id, nil, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Invoices or nil
    if not is_json_array(raw_list) or #(raw_list :: { any }) == 0 then
        return invalid_response(res.status_code, "Xero Invoice response missing Invoices record"), nil
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        invoice = normalize_invoice((raw_list :: { any })[1]),
    }, nil
end

function M.list_payments(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local page, p_err = opt_page(a.page)
    if p_err then return nil, p_err end
    local invoice_id, iid_err = url_guard.opt_uuid(a.invoice_id, "invoice_id")
    if iid_err then return nil, iid_err end
    local status, st_err = url_guard.opt_string(a.status, "status", 32)
    if st_err then return nil, st_err end
    if status then
        status = status:upper()
        if not VALID_PAYMENT_STATUSES[status] then
            return nil, invalid("status must be AUTHORISED or DELETED")
        end
    end
    local extra_headers, ms_err = opt_modified_since_header(a.modified_since)
    if ms_err then return nil, ms_err end

    local conn, fail_res, err = M.load_and_resolve(connection_id, false, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    local params: { [string]: string? } = {}
    if page then
        params.page = tostring(page)
        params.pageSize = "100"
    end
    local clauses: { string } = {}
    if invoice_id then clauses[#clauses + 1] = 'Invoice.InvoiceID==Guid("' .. invoice_id .. '")' end
    if status then clauses[#clauses + 1] = 'Status=="' .. status .. '"' end
    if #clauses > 0 then params.where = table.concat(clauses, " AND ") end

    if a.stable_order == true then params.order = "PaymentID ASC" end

    local res, req_err = M._api.get(conn, "/api.xro/2.0/Payments", params, extra_headers, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end
    if res.not_modified == true then
        return {
            success = true,
            tenant_id = conn.tenant_id,
            payments = {},
            count = 0,
            page = page or 1,
            has_more = false,
            not_modified = true,
        }, nil
    end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Payments or nil
    if not is_json_array(raw_list) then
        return invalid_response(res.status_code, "Xero Payments response missing Payments array"), nil
    end
    local payments: { any } = {}
    for _, row in ipairs(raw_list :: { any }) do
        payments[#payments + 1] = normalize_payment(row)
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        payments = payments,
        count = #payments,
        page = page or 1,
        has_more = (#payments >= 100),
    }, nil
end

function M.get_report(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local report_name, rn_err = url_guard.req_string(a.report_name, "report_name", 64)
    if rn_err or not report_name then return nil, rn_err end
    if not VALID_REPORTS[report_name] then
        return nil, invalid("report_name must be ProfitAndLoss, BalanceSheet, or TrialBalance")
    end

    local params: { [string]: string? } = {}
    if a.from_date ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.from_date, "from_date")
        if d_err then return nil, d_err end
        params.fromDate = d
    end
    if a.to_date ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.to_date, "to_date")
        if d_err then return nil, d_err end
        params.toDate = d
    end
    if a.date ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.date, "date")
        if d_err then return nil, d_err end
        params.date = d
    end
    if a.periods ~= nil then
        if type(a.periods) ~= "number" or a.periods ~= math.floor(a.periods) or a.periods < 1 or a.periods > 12 then
            return nil, invalid("periods must be an integer between 1 and 12")
        end
        params.periods = tostring(math.floor(a.periods))
    end
    local timeframe, tf_err = url_guard.opt_string(a.timeframe, "timeframe", 16)
    if tf_err then return nil, tf_err end
    if timeframe then
        timeframe = timeframe:upper()
        if not VALID_REPORT_TIMEFRAMES[timeframe] then
            return nil, invalid("timeframe must be MONTH, QUARTER, or YEAR")
        end
        params.timeframe = timeframe
    end
    local standard_layout, sl_err = opt_bool(a.standard_layout, "standard_layout")
    if sl_err then return nil, sl_err end
    if standard_layout ~= nil then
        params.standardLayout = tostring(standard_layout)
    end

    local conn, fail_res, err = M.load_and_resolve(connection_id, false, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    local res, req_err = M._api.get(conn, "/api.xro/2.0/Reports/" .. report_name, params, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local reports = type(res.data) == "table" and (res.data :: { [string]: any }).Reports or nil
    if not is_json_array(reports) or #(reports :: { any }) == 0 then
        return invalid_response(res.status_code, "Xero Report response missing Reports array"), nil
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        report_name = report_name,
        report = (reports :: { any })[1],
    }, nil
end

-- Build contact payload with strict opt_string validation.
local function build_contact_payload(a: { [string]: any }, require_name: boolean): ({ [string]: any }?, error?)
    local payload: { [string]: any } = {}
    if require_name then
        local name, n_err = url_guard.req_string(a.name, "name", 255)
        if n_err then return nil, n_err end
        payload.Name = name
    elseif a.name ~= nil then
        local name, n_err = url_guard.opt_string(a.name, "name", 255)
        if n_err then return nil, n_err end
        payload.Name = name
    end

    local first_name, fn_err = url_guard.opt_string(a.first_name, "first_name", 255)
    if fn_err then return nil, fn_err end
    if first_name then payload.FirstName = first_name end

    local last_name, ln_err = url_guard.opt_string(a.last_name, "last_name", 255)
    if ln_err then return nil, ln_err end
    if last_name then payload.LastName = last_name end

    local email, em_err = url_guard.opt_string(a.email_address, "email_address", 255)
    if em_err then return nil, em_err end
    if email then payload.EmailAddress = email end

    local acc_num, an_err = url_guard.opt_string(a.account_number, "account_number", 50)
    if an_err then return nil, an_err end
    if acc_num then payload.AccountNumber = acc_num end

    local contact_num, cn_err = url_guard.opt_string(a.contact_number, "contact_number", 50)
    if cn_err then return nil, cn_err end
    if contact_num then payload.ContactNumber = contact_num end

    local tax_num, tn_err = url_guard.opt_string(a.tax_number, "tax_number", 50)
    if tn_err then return nil, tn_err end
    if tax_num then payload.TaxNumber = tax_num end

    local phone, ph_err = url_guard.opt_string(a.phone, "phone", 50)
    if ph_err then return nil, ph_err end
    if phone then
        payload.Phones = { { PhoneType = "DEFAULT", PhoneNumber = phone } }
    end

    return payload, nil
end

function M.create_contact(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "create_contact")
    if c_err then return nil, c_err end

    local payload, p_err = build_contact_payload(a, true)
    if p_err or not payload then return nil, p_err end

    local conn, fail_res, err = M.load_and_resolve(connection_id, true, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    -- PUT only creates; POST would overwrite a contact with the same name.
    local res, req_err = M._api.put(conn, "/api.xro/2.0/Contacts", { Contacts = { payload } }, { summarizeErrors = "true" }, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Contacts or nil
    if not is_json_array(raw_list) or #(raw_list :: { any }) == 0 then
        return invalid_response(res.status_code, "Xero create_contact response missing Contacts record"), nil
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        contact = normalize_contact((raw_list :: { any })[1]),
    }, nil
end

function M.update_contact(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "update_contact")
    if c_err then return nil, c_err end

    local contact_id, id_err = url_guard.validate_uuid(a.contact_id, "contact_id")
    if id_err or not contact_id then return nil, id_err end

    local payload, p_err = build_contact_payload(a, false)
    if p_err or not payload then return nil, p_err end
    if next(payload) == nil then
        return nil, invalid("update_contact requires at least one field to update")
    end
    payload.ContactID = contact_id

    local conn, fail_res, err = M.load_and_resolve(connection_id, true, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    local res, req_err = M._api.post(conn, "/api.xro/2.0/Contacts/" .. contact_id, { Contacts = { payload } }, nil, deadline)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Contacts or nil
    if not is_json_array(raw_list) or #(raw_list :: { any }) == 0 then
        return invalid_response(res.status_code, "Xero update_contact response missing Contacts record"), nil
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        contact = normalize_contact((raw_list :: { any })[1]),
    }, nil
end

-- Validates invoice line items, verifies quantity * unit_amount parity against
-- optional explicit line_amount (preventing cap bypass), and computes total.
-- When line_amount_types == "Inclusive", effective_line already includes tax so
-- line_tax is not double-counted.
local function build_and_total_line_items(raw_items: any, line_amount_types: string?): ({ any }?, number?, error?)
    if not is_json_array(raw_items) or #(raw_items :: { any }) == 0 then
        return nil, nil, invalid("line_items must be a non-empty array")
    end
    local items = raw_items :: { any }
    if #items > 200 then
        return nil, nil, invalid("line_items cannot exceed 200 items")
    end
    local out: { any } = {}
    local total = 0
    for idx, entry in ipairs(items) do
        if type(entry) ~= "table" then
            return nil, nil, invalid("line_items[" .. tostring(idx) .. "] must be an object")
        end
        local item = entry :: { [string]: any }
        local prefix = "line_items[" .. tostring(idx) .. "]"
        local desc, d_err = url_guard.req_string(item.description, prefix .. ".description", 4000)
        if d_err then return nil, nil, d_err end
        local acc_code, ac_err = url_guard.validate_account_code(item.account_code, prefix .. ".account_code")
        if ac_err then return nil, nil, ac_err end

        local qty = item.quantity
        if type(qty) ~= "number" or qty ~= qty or qty <= 0 or qty == math.huge then
            return nil, nil, invalid(prefix .. ".quantity must be a positive number")
        end
        local unit_amt = item.unit_amount
        if type(unit_amt) ~= "number" or unit_amt ~= unit_amt or unit_amt < 0 or unit_amt == math.huge then
            return nil, nil, invalid(prefix .. ".unit_amount must be a non-negative number")
        end

        local computed = qty * unit_amt
        local effective_line = computed
        if item.line_amount ~= nil then
            local la = item.line_amount
            if type(la) ~= "number" or la ~= la or la < 0 or la == math.huge then
                return nil, nil, invalid(prefix .. ".line_amount must be a non-negative number")
            end
            if math.abs(la - computed) > LINE_PARITY_TOLERANCE then
                return nil, nil, invalid(
                    prefix .. ".line_amount (" .. tostring(la) .. ") does not match quantity * unit_amount (" .. tostring(computed) .. ")"
                )
            end
            effective_line = math.max(computed, la)
        end

        local line_tax = 0
        if item.tax_amount ~= nil then
            local ta = item.tax_amount
            if type(ta) ~= "number" or ta ~= ta or ta < 0 or ta == math.huge then
                return nil, nil, invalid(prefix .. ".tax_amount must be a non-negative number")
            end
            line_tax = ta
        end

        local tax_type, tt_err = url_guard.opt_string(item.tax_type, prefix .. ".tax_type", 64)
        if tt_err then return nil, nil, tt_err end

        local xero_line: { [string]: any } = {
            Description = desc,
            Quantity = qty,
            UnitAmount = unit_amt,
            AccountCode = acc_code,
        }
        if item.line_amount ~= nil then xero_line.LineAmount = item.line_amount end
        if item.tax_amount ~= nil then xero_line.TaxAmount = item.tax_amount end
        if tax_type then xero_line.TaxType = tax_type end

        if line_amount_types == "Inclusive" then
            if line_tax > effective_line then
                return nil, nil, invalid(
                    prefix .. ".tax_amount (" .. tostring(line_tax) .. ") cannot exceed inclusive line amount (" .. tostring(effective_line) .. ")"
                )
            end
            total = total + effective_line
        else
            total = total + effective_line + line_tax
        end
        out[#out + 1] = xero_line
    end
    return out, total, nil
end

local function enforce_amount_cap(conn: any, amount: number, label: string): error?
    local cap = conn.max_invoice_amount
    if type(cap) == "number" and amount > cap then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = label .. " (" .. string.format("%.2f", amount) .. ") exceeds configured max_invoice_amount (" .. string.format("%.2f", cap) .. ")",
            details = { reason = "max_invoice_amount_exceeded", amount = amount, max_invoice_amount = cap },
        })
    end
    return nil
end

function M.create_invoice(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "create_invoice")
    if c_err then return nil, c_err end

    local inv_type, it_err = url_guard.req_string(a.invoice_type, "invoice_type", 16)
    if it_err or not inv_type then return nil, it_err end
    inv_type = inv_type:upper()
    if not VALID_INVOICE_TYPES[inv_type] then
        return nil, invalid("invoice_type must be ACCREC or ACCPAY")
    end

    local contact_id, cid_err = url_guard.validate_uuid(a.contact_id, "contact_id")
    if cid_err or not contact_id then return nil, cid_err end

    local status, st_err = url_guard.opt_string(a.status, "status", 16)
    if st_err then return nil, st_err end
    status = status and status:upper() or "DRAFT"
    if not VALID_CREATE_INVOICE_STATUSES[status] then
        return nil, invalid("status for create_invoice must be DRAFT, SUBMITTED, or AUTHORISED")
    end

    local line_amount_types, lat_err = url_guard.opt_string(a.line_amount_types, "line_amount_types", 16)
    if lat_err then return nil, lat_err end
    if line_amount_types and not VALID_LINE_AMOUNT_TYPES[line_amount_types] then
        return nil, invalid("line_amount_types must be Exclusive, Inclusive, or NoTax")
    end

    local line_items, computed_total, li_err = build_and_total_line_items(a.line_items, line_amount_types)
    if li_err or not line_items or not computed_total then return nil, li_err end

    local inv_date: string? = nil
    if a.date ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.date, "date")
        if d_err then return nil, d_err end
        inv_date = d
    end
    local due_date: string? = nil
    if a.due_date ~= nil then
        local d, d_err = url_guard.validate_iso_date(a.due_date, "due_date")
        if d_err then return nil, d_err end
        due_date = d
    end
    local reference, ref_err = url_guard.opt_string(a.reference, "reference", 255)
    if ref_err then return nil, ref_err end
    local currency_code, cur_err = url_guard.opt_string(a.currency_code, "currency_code", 8)
    if cur_err then return nil, cur_err end
    if currency_code then
        currency_code = currency_code:upper()
        if not currency_code:match("^[A-Z][A-Z][A-Z]$") then
            return nil, invalid("currency_code must be a 3-letter ISO currency code")
        end
    end

    -- Load connection (verifies ACCESS.WRITE, read_write mode, workspace settings) BEFORE cap check and HTTP.
    local conn, c_load_err = M._config.load_connection(connection_id, true)
    if c_load_err or not conn then return nil, c_load_err end

    -- Enforce max_invoice_amount BEFORE any outbound HTTP dispatch (including tenant discovery).
    local cap_err = enforce_amount_cap(conn, computed_total, "Invoice total")
    if cap_err then return nil, cap_err end

    -- Xero adds the account's default tax to an exclusive line without TaxAmount,
    -- so the total of such an invoice is unknown before Xero creates it.
    if type(conn.max_invoice_amount) == "number" and status ~= "DRAFT"
        and (line_amount_types == nil or line_amount_types == "Exclusive") then
        for _, line in ipairs(line_items :: { any }) do
            if (line :: { [string]: any }).TaxAmount == nil then
                return nil, invalid("max_invoice_amount cannot be checked for tax-exclusive lines without tax_amount; "
                    .. "give tax_amount on every line, use Inclusive or NoTax amounts, or create the invoice as DRAFT")
            end
        end
    end

    local tid, fail_res, t_err = M.resolve_tenant(conn, deadline)
    if t_err then return nil, t_err end
    if fail_res then return fail_res, nil end
    conn.tenant_id = tid

    local body_inv: { [string]: any } = {
        Type = inv_type,
        Contact = { ContactID = contact_id },
        LineItems = line_items,
        Status = status,
    }
    if inv_date then body_inv.Date = inv_date end
    if due_date then body_inv.DueDate = due_date end
    if reference then body_inv.Reference = reference end
    if currency_code then body_inv.CurrencyCode = currency_code end
    if line_amount_types then body_inv.LineAmountTypes = line_amount_types end

    local res, req_err = M._api.post(conn, "/api.xro/2.0/Invoices", { Invoices = { body_inv } }, nil, deadline, true)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Invoices or nil
    if not is_json_array(raw_list) or #(raw_list :: { any }) == 0 then
        return invalid_response(res.status_code, "Xero create_invoice response missing Invoices record", true), nil
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        invoice = normalize_invoice((raw_list :: { any })[1]),
    }, nil
end

function M.update_invoice_status(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "update_invoice_status")
    if c_err then return nil, c_err end

    local invoice_id, id_err = url_guard.validate_uuid(a.invoice_id, "invoice_id")
    if id_err or not invoice_id then return nil, id_err end

    local status, st_err = url_guard.req_string(a.status, "status", 16)
    if st_err or not status then return nil, st_err end
    status = status:upper()
    if not VALID_UPDATE_INVOICE_STATUSES[status] then
        return nil, invalid("status must be DRAFT, SUBMITTED, AUTHORISED, VOIDED, or DELETED")
    end

    local conn, fail_res, err = M.load_and_resolve(connection_id, true, deadline)
    if err then return nil, err end
    if fail_res then return fail_res, nil end

    -- When authorizing or submitting an invoice and max_invoice_amount is set,
    -- fetch the invoice first and refuse if its total exceeds the cap.
    if (status == "AUTHORISED" or status == "SUBMITTED") and type(conn.max_invoice_amount) == "number" then
        local get_res, get_err = M._api.get(conn, "/api.xro/2.0/Invoices/" .. invoice_id, nil, nil, deadline)
        if get_err then return nil, get_err end
        if type(get_res) ~= "table" or get_res.success ~= true then return get_res, nil end
        local existing_list = type(get_res.data) == "table" and (get_res.data :: { [string]: any }).Invoices or nil
        if not is_json_array(existing_list) or #(existing_list :: { any }) == 0 then
            return invalid_response(get_res.status_code, "Xero invoice lookup returned no invoice record"), nil
        end
        local existing = (existing_list :: { any })[1] :: { [string]: any }
        local existing_total = tonumber(existing.Total)
        if not existing_total or existing_total ~= existing_total then
            return nil, invalid("Cannot verify invoice Total against max_invoice_amount")
        end
        local cap_err = enforce_amount_cap(conn, existing_total, "Invoice total")
        if cap_err then return nil, cap_err end
    end

    local res, req_err = M._api.post(
        conn,
        "/api.xro/2.0/Invoices/" .. invoice_id,
        { Invoices = { { InvoiceID = invoice_id, Status = status } } },
        nil,
        deadline
    )
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Invoices or nil
    if not is_json_array(raw_list) or #(raw_list :: { any }) == 0 then
        return invalid_response(res.status_code, "Xero update_invoice_status response missing Invoices record"), nil
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        invoice = normalize_invoice((raw_list :: { any })[1]),
    }, nil
end

function M.record_payment(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local c_err = require_confirm(a, "record_payment")
    if c_err then return nil, c_err end

    local invoice_id, iid_err = url_guard.validate_uuid(a.invoice_id, "invoice_id")
    if iid_err or not invoice_id then return nil, iid_err end

    local account_id, aid_err = url_guard.opt_uuid(a.account_id, "account_id")
    if aid_err then return nil, aid_err end
    local account_code: string? = nil
    if a.account_code ~= nil then
        local ac, ac_err = url_guard.validate_account_code(a.account_code, "account_code")
        if ac_err then return nil, ac_err end
        account_code = ac
    end
    if not account_id and not account_code then
        return nil, invalid("record_payment requires account_id or account_code")
    end

    local pay_date, pd_err = url_guard.validate_iso_date(a.date, "date")
    if pd_err or not pay_date then return nil, pd_err end

    local amount, amt_err = url_guard.validate_positive_amount(a.amount, "amount")
    if amt_err or not amount then return nil, amt_err end

    local reference, ref_err = url_guard.opt_string(a.reference, "reference", 255)
    if ref_err then return nil, ref_err end

    local currency_rate: number? = nil
    if a.currency_rate ~= nil then
        local cr, cr_err = url_guard.validate_positive_amount(a.currency_rate, "currency_rate")
        if cr_err then return nil, cr_err end
        currency_rate = cr
    end

    local conn, c_load_err = M._config.load_connection(connection_id, true)
    if c_load_err or not conn then return nil, c_load_err end

    -- Enforce max_invoice_amount BEFORE any outbound HTTP dispatch.
    local cap_err = enforce_amount_cap(conn, amount, "Payment amount")
    if cap_err then return nil, cap_err end

    local tid, fail_res, t_err = M.resolve_tenant(conn, deadline)
    if t_err then return nil, t_err end
    if fail_res then return fail_res, nil end
    conn.tenant_id = tid

    local account_obj: { [string]: any } = {}
    if account_id then account_obj.AccountID = account_id end
    if account_code then account_obj.Code = account_code end

    local payment_body: { [string]: any } = {
        Invoice = { InvoiceID = invoice_id },
        Account = account_obj,
        Date = pay_date,
        Amount = amount,
    }
    if reference then payment_body.Reference = reference end
    if currency_rate then payment_body.CurrencyRate = currency_rate end

    local res, req_err = M._api.put(conn, "/api.xro/2.0/Payments", { Payments = { payment_body } }, nil, deadline, true)
    if req_err then return nil, req_err end
    if type(res) ~= "table" or res.success ~= true then return res, nil end

    local raw_list = type(res.data) == "table" and (res.data :: { [string]: any }).Payments or nil
    if not is_json_array(raw_list) or #(raw_list :: { any }) == 0 then
        return invalid_response(res.status_code, "Xero record_payment response missing Payments record", true), nil
    end
    return {
        success = true,
        tenant_id = conn.tenant_id,
        payment = normalize_payment((raw_list :: { any })[1]),
    }, nil
end

local function encode_discovery_cursor(stage: string, page: integer): string
    local raw = json.encode({ stage = stage, page = page }) :: string
    return base64.encode(raw) :: string
end

local function decode_discovery_cursor(cursor: any): (string?, integer?, error?)
    if cursor == nil or cursor == "" then
        return "tenants", 1, nil
    end
    if type(cursor) ~= "string" then
        return nil, nil, invalid("discovery cursor must be a string")
    end
    local decoded_raw, b_err = base64.decode(cursor)
    if b_err or type(decoded_raw) ~= "string" then
        return nil, nil, invalid("discovery cursor is malformed")
    end
    local parsed, j_err = json.decode(decoded_raw)
    if j_err or type(parsed) ~= "table" then
        return nil, nil, invalid("discovery cursor is malformed")
    end
    local p = parsed :: { [string]: any }
    local stage = p.stage
    local page = tonumber(p.page)
    if (stage ~= "tenants" and stage ~= "accounts" and stage ~= "contacts") or not page or page < 1 or page ~= math.floor(page) then
        return nil, nil, invalid("discovery cursor has invalid stage or page")
    end
    return stage :: string, math.floor(page) :: integer, nil
end

local function discovery_failure(res: any, stage_label: string): error
    local status = type(res) == "table" and tonumber((res :: { [string]: any }).status_code) or nil
    local detail = type(res) == "table" and tostring((res :: { [string]: any }).error or "unknown error") or "unknown error"
    local msg = "Xero " .. stage_label .. " discovery failed: " .. detail
    if status == 401 then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = msg,
            details = { code = "needs_reauth", status_code = 401 },
        })
    end
    if status == 403 then
        return errors.new({
            kind = errors.PERMISSION_DENIED,
            message = msg,
            details = { status_code = 403 },
        })
    end
    if status == 404 then
        return errors.new({
            kind = errors.NOT_FOUND,
            message = msg,
            details = { status_code = 404 },
        })
    end
    if status == 400 or status == 422 then
        return errors.new({
            kind = errors.INVALID,
            message = msg,
            details = { status_code = status },
        })
    end
    if status == 429 then
        return errors.new({
            kind = errors.RATE_LIMITED,
            retryable = true,
            message = msg,
            details = {
                status_code = 429,
                retry_after_ms = type(res) == "table" and (res :: { [string]: any }).retry_after_ms or nil,
            },
        })
    end
    return errors.new({
        kind = errors.UNAVAILABLE,
        retryable = true,
        message = msg,
    })
end

-- Paginated resource discovery across Tenants/Organisations, Chart of Accounts,
-- and Contacts. Every row carries selectable = true; ZERO silent error swallowing.
function M.discover_resources(connection_id: string, args: any?, deadline: string?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local stage, page, c_err = decode_discovery_cursor(a.cursor)
    if c_err or not stage or not page then return nil, c_err end

    local resources: { any } = {}
    if stage == "tenants" then
        local t_res, t_err = M.list_tenants(connection_id, nil, deadline)
        if t_err then return nil, t_err end
        if type(t_res) ~= "table" or t_res.success ~= true then
            return nil, discovery_failure(t_res, "tenant")
        end
        for _, t in ipairs((t_res :: { [string]: any }).tenants or {}) do
            local row = t :: { [string]: any }
            resources[#resources + 1] = {
                id = "xero:tenant:" .. tostring(row.tenant_id),
                name = tostring(row.tenant_name or row.tenant_id),
                type = "tenant",
                icon = "tabler:building-bank",
                selectable = true,
                drillable = false,
                tenant_id = row.tenant_id,
                tenant_type = row.tenant_type,
            }
        end
        return {
            resources = resources,
            next_cursor = encode_discovery_cursor("accounts", 1),
        }, nil
    end

    if stage == "accounts" then
        local a_res, a_err = M.list_accounts(connection_id, nil, deadline)
        if a_err then return nil, a_err end
        if type(a_res) ~= "table" or a_res.success ~= true then
            return nil, discovery_failure(a_res, "accounts")
        end
        local tid = (a_res :: { [string]: any }).tenant_id
        for _, acc in ipairs((a_res :: { [string]: any }).accounts or {}) do
            local row = acc :: { [string]: any }
            local label = row.code and (tostring(row.code) .. " — " .. tostring(row.name)) or tostring(row.name)
            resources[#resources + 1] = {
                id = "xero:account:" .. tostring(row.account_id),
                name = label,
                type = "account",
                icon = "tabler:list-numbers",
                parent_id = tid and ("xero:tenant:" .. tostring(tid)) or nil,
                selectable = true,
                drillable = false,
                account_id = row.account_id,
                code = row.code,
                account_type = row.type,
                status = row.status,
            }
        end
        return {
            resources = resources,
            next_cursor = encode_discovery_cursor("contacts", 1),
        }, nil
    end

    -- stage == "contacts"
    local ct_res, ct_err = M.list_contacts(connection_id, { page = page }, deadline)
    if ct_err then return nil, ct_err end
    if type(ct_res) ~= "table" or ct_res.success ~= true then
        return nil, discovery_failure(ct_res, "contacts")
    end
    local tid = (ct_res :: { [string]: any }).tenant_id
    for _, ct in ipairs((ct_res :: { [string]: any }).contacts or {}) do
        local row = ct :: { [string]: any }
        resources[#resources + 1] = {
            id = "xero:contact:" .. tostring(row.contact_id),
            name = tostring(row.name),
            type = "contact",
            icon = "tabler:users",
            parent_id = tid and ("xero:tenant:" .. tostring(tid)) or nil,
            selectable = true,
            drillable = false,
            contact_id = row.contact_id,
            email_address = row.email_address,
            contact_status = row.contact_status,
        }
    end
    local next_cursor: string? = nil
    if (ct_res :: { [string]: any }).has_more == true then
        next_cursor = encode_discovery_cursor("contacts", page + 1)
    end
    return {
        resources = resources,
        next_cursor = next_cursor,
    }, nil
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped QuickBooks Online service supporting canonical kickside/oauth
-- connections (persisted token storage, refresh-token rotation, needs_reauth) as
-- well as manual access-token connections. Enforces authenticated caller actor,
-- component READ/WRITE ACLs, strict NOT_FOUND hiding, server-side read_only
-- refusal, max_invoice_amount write caps, SyncToken optimistic concurrency,
-- confirm=true on all mutations, injection-safe QBO query construction,
-- allowlisted financial reports, and true QBO STARTPOSITION/MAXRESULTS paginated
-- resource discovery with upstream LIKE search pushdown.

local contract = require("contract")
local security = require("security")
local component = require("component")
local url_guard = require("url_guard")
local api = require("api")

local M = {}
M._component = component
M._api = api
M._contract = contract

local OAUTH_CONTRACT = "kickside.oauth:oauth_connection_contract"
local SETTINGS_CONTRACT = "kickside.settings:settings"
local OAUTH_SETTINGS_NS = "kickside.quickbooks.oauth"

local DEFAULT_TIMEOUT_SECONDS = 30
local MAX_INVOICE_LINES = 100
local MAX_LINKED_INVOICES = 50

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function clamp_int(v: any, default_val: number, min_val: number, max_val: number): number
    local n = tonumber(v)
    if not n or n ~= n then return default_val end
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return math.floor(n)
end

local function is_json_array(v: any): boolean
    if type(v) ~= "table" then return false end
    local t = v :: { [any]: any }
    local count = 0
    for k, _ in pairs(t) do
        if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
            return false
        end
        count = count + 1
    end
    return count == #t
end

local function invalid_shape(status: any, expected: string, unrepeatable: boolean?): { [string]: any }
    return {
        success = false,
        status_code = tonumber(status) or 200,
        error_kind = "invalid_response",
        error = "QuickBooks API returned unexpected response shape (expected " .. expected .. ")",
        retryable = unrepeatable ~= true,
    }
end

-- Fail-closed optional string validator: nil is omitted, while non-strings,
-- control characters, and empty/whitespace-only strings are rejected explicitly.
local function opt_string(raw: any, label: string): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    if raw:find("[%c]") then
        return nil, invalid(label .. " must not contain control characters")
    end
    local v = trim(raw)
    if v == "" then
        return nil, invalid(label .. " must not be empty")
    end
    return v, nil
end

local function validate_optional_text(raw: any, label: string, max_len: number): (string?, error?)
    local v, err = opt_string(raw, label)
    if err or v == nil then return nil, err end
    if #(v :: string) > max_len then
        return nil, invalid(label .. " exceeds maximum length of " .. tostring(max_len))
    end
    return v, nil
end

-- Strict non-empty text validator for explicit update fields (never silently drops "").
local function validate_update_text(raw: any, label: string, max_len: number): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a non-empty string")
    end
    local v, err = validate_optional_text(raw, label, max_len)
    if err or v == nil then
        return nil, err or invalid(label .. " must not be empty")
    end
    return v, nil
end

-- Fail-closed workspace OAuth defaults reader via kickside.settings:settings.
-- Never swallows contract/cache/DB/permission errors into nil so guardrails
-- (max_invoice_amount, environment, access_mode) can never fail open.
local function read_oauth_settings_namespace(): ({ [string]: any }?, error?)
    local def, def_err = M._contract.get(SETTINGS_CONTRACT)
    if def_err or not def then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "QuickBooks OAuth workspace settings unavailable: " .. tostring(def_err or "settings contract not found"),
        })
    end
    local inst, open_err = (def :: any):open()
    if open_err or not inst then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "QuickBooks OAuth workspace settings unavailable: " .. tostring(open_err or "failed to open settings contract"),
        })
    end
    local res, get_err = inst:get_namespace({ namespace = OAUTH_SETTINGS_NS })
    if get_err or type(res) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "QuickBooks OAuth workspace settings unavailable: " .. tostring(get_err or "invalid settings response"),
        })
    end
    local rt = res :: { [string]: any }
    if rt.success ~= true or type(rt.values) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "QuickBooks OAuth workspace settings unavailable: " .. tostring(rt.error or "settings read failed"),
        })
    end
    return rt.values :: { [string]: any }, nil
end

-- Reads per-connection configuration EXCLUSIVELY from protected private_context.
-- NEVER reads guardrails or realm_id from user-writable public_meta (which only
-- requires ACCESS.WRITE via component.set_meta and must never carry auth/policy claims).
-- Non-string values are returned verbatim so downstream strict validators reject them.
local function pick_connection_setting(cfg: { [string]: any }, key: string): any
    if cfg[key] ~= nil then
        if type(cfg[key]) == "string" then
            local v = trim(cfg[key])
            if v ~= "" then return v end
        else
            return cfg[key]
        end
    end
    return nil
end

local function pick_setting_value(
    per_conn: any,
    workspace_defaults: { [string]: any }?,
    key: string,
    default_val: string?
): any
    if per_conn ~= nil then return per_conn end
    if type(workspace_defaults) == "table" then
        local wv = (workspace_defaults :: { [string]: any })[key]
        if type(wv) == "string" then
            local t = trim(wv)
            if t ~= "" then return t end
        elseif wv ~= nil then
            return wv
        end
    end
    return default_val
end

local function is_transient_error(err: any): boolean
    return errors.is(err, errors.UNAVAILABLE)
        or errors.is(err, errors.TIMEOUT)
        or errors.is(err, errors.INTERNAL)
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "QuickBooks requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, invalid("QuickBooks connection_id is required")
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err then
        if errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "QuickBooks connection not found or inaccessible" })
        end
        return nil, err
    end
    if type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "QuickBooks connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }

    local access_token = ""
    local oauth_handle: any = nil
    local is_oauth = cfg.access_token == nil

    if not is_oauth then
        -- Fail closed on corrupted or whitespace-only manual access_token instead of falling into OAuth.
        if type(cfg.access_token) ~= "string" or trim(cfg.access_token) == "" then
            return nil, invalid("QuickBooks connection has an invalid or empty access_token")
        end
        access_token = trim(cfg.access_token)
    else
        -- Canonical kickside/oauth connection path: open oauth_connection_contract and
        -- verify authoritative provider & connection_state via opened:get_info({})
        -- (backed by kickside_oauth_connections — NEVER trust user-writable public_meta!).
        if type(cmp.open) ~= "function" then
            return nil, invalid("QuickBooks connection is missing an access_token")
        end
        local opened, open_err = cmp.open(connection_id, required, OAUTH_CONTRACT)
        if open_err then
            if is_transient_error(open_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "QuickBooks OAuth service temporarily unavailable: " .. tostring(open_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "QuickBooks OAuth connection unavailable; reconnect QuickBooks",
                details = { code = "needs_reauth" },
            })
        end
        if not opened or type((opened :: any).get_info) ~= "function" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "QuickBooks OAuth connection unavailable; reconnect QuickBooks",
                details = { code = "needs_reauth" },
            })
        end
        local info, info_err = (opened :: any):get_info({})
        if info_err then
            if is_transient_error(info_err) then
                return nil, errors.new({
                    kind = errors.UNAVAILABLE,
                    retryable = true,
                    message = "QuickBooks OAuth connection info temporarily unavailable: " .. tostring(info_err),
                })
            end
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "QuickBooks OAuth connection unavailable; reconnect QuickBooks",
                details = { code = "needs_reauth" },
            })
        end
        if type(info) ~= "table" or (info :: { [string]: any }).error ~= nil then
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "QuickBooks OAuth connection info unavailable: " .. tostring(type(info) == "table" and (info :: { [string]: any }).error or "invalid response"),
            })
        end
        local it = info :: { [string]: any }
        if it.provider ~= "quickbooks" then
            return nil, invalid("QuickBooks OAuth connection provider mismatch")
        end
        if it.connection_state == "needs_reauth" or it.connection_state == "disabled" then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "QuickBooks OAuth connection requires re-authorization",
                details = { code = "needs_reauth" },
            })
        end
        oauth_handle = opened
    end

    -- Read per-connection settings EXCLUSIVELY from protected private_context
    -- (NEVER from user-writable public_meta).
    local pc_realm = pick_connection_setting(cfg, "realm_id")
    local pc_env = pick_connection_setting(cfg, "environment")
    local pc_mv = pick_connection_setting(cfg, "minor_version")
    local pc_mode = pick_connection_setting(cfg, "access_mode")
    local pc_cap = pick_connection_setting(cfg, "max_invoice_amount")
    local pc_timeout = pick_connection_setting(cfg, "timeout_seconds")

    -- Only OAuth connections inherit admin-configured workspace defaults from
    -- kickside.settings:settings, and ONLY for keys not already specified in
    -- private_context. Any settings read failure FAILS CLOSED so guardrails
    -- (max_invoice_amount, environment, access_mode) can never fail open.
    local workspace_defaults: { [string]: any }? = nil
    if is_oauth and (pc_realm == nil or pc_env == nil or pc_mv == nil or pc_mode == nil or pc_cap == nil or pc_timeout == nil) then
        local ws, ws_err = read_oauth_settings_namespace()
        if ws_err then
            return nil, ws_err
        end
        workspace_defaults = ws
    end

    local raw_realm = pick_setting_value(pc_realm, workspace_defaults, "realm_id", nil)
    local realm_id, rid_err = url_guard.validate_realm_id(raw_realm)
    if not realm_id then return nil, rid_err end

    local raw_env = pick_setting_value(pc_env, workspace_defaults, "environment", "production")
    local environment, env_err = url_guard.validate_environment(raw_env)
    if not environment then return nil, env_err end

    local raw_mv = pick_setting_value(pc_mv, workspace_defaults, "minor_version", "75")
    local minor_version, mv_err = url_guard.validate_minor_version(raw_mv)
    if not minor_version then return nil, mv_err end

    local raw_mode = pick_setting_value(pc_mode, workspace_defaults, "access_mode", "read_only")
    local access_mode, mode_err = url_guard.validate_access_mode(raw_mode)
    if not access_mode then return nil, mode_err end
    if write and access_mode ~= "read_write" then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "QuickBooks connection is configured in read-only mode" })
    end

    local raw_cap = pick_setting_value(pc_cap, workspace_defaults, "max_invoice_amount", nil)
    local max_invoice_amount, cap_err = url_guard.validate_max_invoice_amount(raw_cap)
    if cap_err then return nil, cap_err end

    local raw_timeout = pick_setting_value(pc_timeout, workspace_defaults, "timeout_seconds", tostring(DEFAULT_TIMEOUT_SECONDS))
    local timeout_seconds, to_err = url_guard.validate_timeout_seconds(raw_timeout)
    if not timeout_seconds then return nil, to_err end

    return {
        component_id = connection_id,
        connection_id = connection_id,
        realm_id = realm_id,
        environment = environment,
        minor_version = minor_version,
        access_token = access_token ~= "" and access_token or nil,
        oauth = oauth_handle,
        access_mode = access_mode,
        max_invoice_amount = max_invoice_amount,
        timeout_seconds = timeout_seconds,
    }, nil
end

-- Validates connection credentials, access_mode, and resolved origin before
-- item-level work (used by writable sink to classify broken connection config
-- as invalid_config scope=connection instead of poisoning items).
function M.validate_connection(connection_id: any, write: boolean): (any?, error?)
    local conn, err = load_connection(connection_id, write)
    if not conn then return nil, err end
    local origin, o_err = url_guard.resolve_api_origin(conn.environment)
    if not origin then return nil, o_err end
    return conn, nil
end

local function extract_query_rows(data: any, entity: string): ({ any }?, number?)
    if type(data) ~= "table" then return nil, nil end
    local qr = (data :: { [string]: any }).QueryResponse
    if type(qr) ~= "table" then return nil, nil end
    local qrt = qr :: { [string]: any }
    local raw_list = qrt[entity]
    if raw_list == nil then
        return {}, tonumber(qrt.totalCount) or 0
    end
    if not is_json_array(raw_list) then
        return nil, nil
    end
    local rows = raw_list :: { any }
    return rows, tonumber(qrt.totalCount) or #rows
end

local function normalize_customer(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.Id) == "string" and r.Id or (type(r.Id) == "number" and tostring(math.floor(r.Id)) or "")
    if id == "" then return nil end
    local email = type(r.PrimaryEmailAddr) == "table" and (r.PrimaryEmailAddr :: { [string]: any }).Address or nil
    local phone = type(r.PrimaryPhone) == "table" and (r.PrimaryPhone :: { [string]: any }).FreeFormNumber or nil
    local meta = type(r.MetaData) == "table" and (r.MetaData :: { [string]: any }) or {}
    return {
        id = id,
        sync_token = type(r.SyncToken) == "string" and r.SyncToken or nil,
        display_name = type(r.DisplayName) == "string" and r.DisplayName or nil,
        company_name = type(r.CompanyName) == "string" and r.CompanyName or nil,
        given_name = type(r.GivenName) == "string" and r.GivenName or nil,
        family_name = type(r.FamilyName) == "string" and r.FamilyName or nil,
        email = type(email) == "string" and email or nil,
        phone = type(phone) == "string" and phone or nil,
        active = r.Active == nil and true or (r.Active == true),
        balance = tonumber(r.Balance),
        currency = type(r.CurrencyRef) == "table" and (r.CurrencyRef :: { [string]: any }).value or nil,
        created_at = type(meta.CreateTime) == "string" and meta.CreateTime or nil,
        updated_at = type(meta.LastUpdatedTime) == "string" and meta.LastUpdatedTime or nil,
    }
end

local function normalize_invoice(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.Id) == "string" and r.Id or (type(r.Id) == "number" and tostring(math.floor(r.Id)) or "")
    if id == "" then return nil end
    local cref = type(r.CustomerRef) == "table" and (r.CustomerRef :: { [string]: any }) or {}
    local meta = type(r.MetaData) == "table" and (r.MetaData :: { [string]: any }) or {}
    local bill_email = type(r.BillEmail) == "table" and (r.BillEmail :: { [string]: any }).Address or nil
    return {
        id = id,
        sync_token = type(r.SyncToken) == "string" and r.SyncToken or nil,
        doc_number = type(r.DocNumber) == "string" and r.DocNumber or nil,
        customer_id = type(cref.value) == "string" and cref.value or nil,
        customer_name = type(cref.name) == "string" and cref.name or nil,
        txn_date = type(r.TxnDate) == "string" and r.TxnDate or nil,
        due_date = type(r.DueDate) == "string" and r.DueDate or nil,
        total_amt = tonumber(r.TotalAmt),
        balance = tonumber(r.Balance),
        currency = type(r.CurrencyRef) == "table" and (r.CurrencyRef :: { [string]: any }).value or nil,
        email_status = type(r.EmailStatus) == "string" and r.EmailStatus or nil,
        bill_email = type(bill_email) == "string" and bill_email or nil,
        lines = is_json_array(r.Line) and r.Line or {},
        created_at = type(meta.CreateTime) == "string" and meta.CreateTime or nil,
        updated_at = type(meta.LastUpdatedTime) == "string" and meta.LastUpdatedTime or nil,
    }
end

local function normalize_payment(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.Id) == "string" and r.Id or (type(r.Id) == "number" and tostring(math.floor(r.Id)) or "")
    if id == "" then return nil end
    local cref = type(r.CustomerRef) == "table" and (r.CustomerRef :: { [string]: any }) or {}
    local meta = type(r.MetaData) == "table" and (r.MetaData :: { [string]: any }) or {}
    return {
        id = id,
        sync_token = type(r.SyncToken) == "string" and r.SyncToken or nil,
        customer_id = type(cref.value) == "string" and cref.value or nil,
        customer_name = type(cref.name) == "string" and cref.name or nil,
        txn_date = type(r.TxnDate) == "string" and r.TxnDate or nil,
        total_amt = tonumber(r.TotalAmt),
        unapplied_amt = tonumber(r.UnappliedAmt),
        payment_ref_num = type(r.PaymentRefNum) == "string" and r.PaymentRefNum or nil,
        currency = type(r.CurrencyRef) == "table" and (r.CurrencyRef :: { [string]: any }).value or nil,
        lines = is_json_array(r.Line) and r.Line or {},
        created_at = type(meta.CreateTime) == "string" and meta.CreateTime or nil,
        updated_at = type(meta.LastUpdatedTime) == "string" and meta.LastUpdatedTime or nil,
    }
end

local function normalize_bill(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.Id) == "string" and r.Id or (type(r.Id) == "number" and tostring(math.floor(r.Id)) or "")
    if id == "" then return nil end
    local vref = type(r.VendorRef) == "table" and (r.VendorRef :: { [string]: any }) or {}
    local meta = type(r.MetaData) == "table" and (r.MetaData :: { [string]: any }) or {}
    return {
        id = id,
        sync_token = type(r.SyncToken) == "string" and r.SyncToken or nil,
        doc_number = type(r.DocNumber) == "string" and r.DocNumber or nil,
        vendor_id = type(vref.value) == "string" and vref.value or nil,
        vendor_name = type(vref.name) == "string" and vref.name or nil,
        txn_date = type(r.TxnDate) == "string" and r.TxnDate or nil,
        due_date = type(r.DueDate) == "string" and r.DueDate or nil,
        total_amt = tonumber(r.TotalAmt),
        balance = tonumber(r.Balance),
        currency = type(r.CurrencyRef) == "table" and (r.CurrencyRef :: { [string]: any }).value or nil,
        lines = is_json_array(r.Line) and r.Line or {},
        created_at = type(meta.CreateTime) == "string" and meta.CreateTime or nil,
        updated_at = type(meta.LastUpdatedTime) == "string" and meta.LastUpdatedTime or nil,
    }
end

local function normalize_account(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.Id) == "string" and r.Id or (type(r.Id) == "number" and tostring(math.floor(r.Id)) or "")
    if id == "" then return nil end
    local meta = type(r.MetaData) == "table" and (r.MetaData :: { [string]: any }) or {}
    return {
        id = id,
        sync_token = type(r.SyncToken) == "string" and r.SyncToken or nil,
        name = type(r.Name) == "string" and r.Name or nil,
        fully_qualified_name = type(r.FullyQualifiedName) == "string" and r.FullyQualifiedName or nil,
        acct_num = type(r.AcctNum) == "string" and r.AcctNum or nil,
        classification = type(r.Classification) == "string" and r.Classification or nil,
        account_type = type(r.AccountType) == "string" and r.AccountType or nil,
        account_sub_type = type(r.AccountSubType) == "string" and r.AccountSubType or nil,
        active = r.Active == nil and true or (r.Active == true),
        current_balance = tonumber(r.CurrentBalance),
        currency = type(r.CurrencyRef) == "table" and (r.CurrencyRef :: { [string]: any }).value or nil,
        updated_at = type(meta.LastUpdatedTime) == "string" and meta.LastUpdatedTime or nil,
    }
end

local function normalize_item(raw: any): { [string]: any }?
    if type(raw) ~= "table" then return nil end
    local r = raw :: { [string]: any }
    local id = type(r.Id) == "string" and r.Id or (type(r.Id) == "number" and tostring(math.floor(r.Id)) or "")
    if id == "" then return nil end
    local meta = type(r.MetaData) == "table" and (r.MetaData :: { [string]: any }) or {}
    return {
        id = id,
        sync_token = type(r.SyncToken) == "string" and r.SyncToken or nil,
        name = type(r.Name) == "string" and r.Name or nil,
        sku = type(r.Sku) == "string" and r.Sku or nil,
        type = type(r.Type) == "string" and r.Type or nil,
        description = type(r.Description) == "string" and r.Description or nil,
        active = r.Active == nil and true or (r.Active == true),
        unit_price = tonumber(r.UnitPrice),
        qty_on_hand = tonumber(r.QtyOnHand),
        taxable = type(r.Taxable) == "boolean" and r.Taxable or nil,
        updated_at = type(meta.LastUpdatedTime) == "string" and meta.LastUpdatedTime or nil,
    }
end

-- ─── Connection lifecycle diagnostics & discovery ───────────────────────

function M.test_connection(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end

    local res, r_err = M._api.get_company_info(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then
        return {
            success = false,
            error = tostring(res.error or "QuickBooks test_connection failed"),
        }, nil
    end
    local info = type(res.data) == "table" and (res.data :: { [string]: any }).CompanyInfo or nil
    if type(info) ~= "table" then
        return {
            success = false,
            error = "QuickBooks API returned unexpected response shape for CompanyInfo",
        }, nil
    end
    local ci = info :: { [string]: any }
    return {
        success = true,
        details = {
            realm_id = conn.realm_id,
            company_name = type(ci.CompanyName) == "string" and ci.CompanyName or nil,
            legal_name = type(ci.LegalName) == "string" and ci.LegalName or nil,
            country = type(ci.Country) == "string" and ci.Country or nil,
            environment = conn.environment,
            minor_version = conn.minor_version,
            access_mode = conn.access_mode,
        },
    }, nil
end

local function normalize_discovery_type(raw: string): string?
    local t = string.lower(raw)
    if t == "qbo_account" or t == "account" or t == "accounts" then
        return "qbo_account"
    elseif t == "qbo_customer" or t == "customer" or t == "customers" then
        return "qbo_customer"
    end
    return nil
end

-- Structured upstream QBO pagination cursor: "a=<start_position>" (Accounts) or "c=<start_position>" (Customers).
local function parse_discovery_cursor(raw: string): (string?, number?)
    local phase, pos_str = raw:match("^([ac])=(%d+)$")
    if not phase or not pos_str then return nil, nil end
    local pos = tonumber(pos_str)
    if not pos or pos < 1 or pos > 1000000 or pos ~= math.floor(pos) then return nil, nil end
    return phase, pos
end

-- Paginates QuickBooks Chart of Accounts and Customers directly via QBO
-- STARTPOSITION / MAXRESULTS (scales cleanly past 1,000 entities) and pushes
-- search filter `q` upstream via QBO LIKE (Name / DisplayName).
function M.discover_resources(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filter_type_raw = trim(a.type)
    local want_accounts = true
    local want_customers = true
    if filter_type_raw ~= "" then
        local canonical = normalize_discovery_type(filter_type_raw)
        if not canonical then
            return { success = true, resources = {} }, nil
        end
        want_accounts = canonical == "qbo_account"
        want_customers = canonical == "qbo_customer"
    end

    local q_text, q_err = validate_optional_text(a.q, "q", 128)
    if q_err then
        return { success = false, error = tostring(q_err) }, nil
    end

    local limit = clamp_int(a.limit, 100, 1, 1000)
    local phase = want_accounts and "a" or "c"
    local start_pos = 1

    local cursor_str = trim(a.cursor)
    if cursor_str ~= "" then
        local parsed_phase, parsed_pos = parse_discovery_cursor(cursor_str)
        if not parsed_phase or not parsed_pos then
            return { success = false, error = "Invalid QuickBooks discovery cursor" }, nil
        end
        if (parsed_phase == "a" and not want_accounts) or (parsed_phase == "c" and not want_customers) then
            return { success = false, error = "Discovery cursor does not match requested resource type" }, nil
        end
        phase = parsed_phase :: string
        start_pos = parsed_pos :: number
    end

    local resources: { any } = {}
    local next_cursor: string? = nil

    if phase == "a" and want_accounts then
        local filters: { { field: string, op: string, value: any } } = {}
        if q_text then
            filters[#filters + 1] = { field = "Name", op = "LIKE", value = "%" .. q_text .. "%" }
        end
        local res, r_err = M._api.query(conn, {
            entity = "Account",
            filters = #filters > 0 and filters or nil,
            order_by = { field = "Id", dir = "ASC" },
            start_position = start_pos,
            max_results = limit,
        }, deadline)
        if not res then return nil, r_err end
        if not res.success then
            return {
                success = false,
                error = tostring(res.error or "Failed to discover QuickBooks Accounts"),
            }, nil
        end
        local rows = extract_query_rows(res.data, "Account")
        if not rows then
            return {
                success = false,
                error = "QuickBooks API returned unexpected response shape while discovering Accounts",
            }, nil
        end
        local raw_count = #(rows :: { any })
        for _, raw_acct in ipairs(rows :: { any }) do
            local acct = normalize_account(raw_acct)
            if acct then
                resources[#resources + 1] = {
                    type = "qbo_account",
                    id = "account:" .. tostring(acct.id),
                    key = tostring(acct.acct_num or acct.id),
                    name = tostring(acct.fully_qualified_name or acct.name or acct.id),
                    description = tostring(acct.account_type or ""),
                    selectable = true,
                    capabilities = { "read" },
                    metadata = {
                        entity = "Account",
                        entity_id = acct.id,
                        classification = acct.classification,
                        account_type = acct.account_type,
                        account_sub_type = acct.account_sub_type,
                        active = acct.active,
                    },
                }
            end
        end
        if raw_count >= limit then
            next_cursor = "a=" .. tostring(start_pos + raw_count)
        elseif want_customers then
            -- Accounts exhausted; if room remains in page, pull Customers now, else hand back c=1 cursor.
            local remaining = limit - #resources
            if remaining > 0 then
                phase = "c"
                start_pos = 1
                limit = remaining
            else
                next_cursor = "c=1"
            end
        end
    end

    if phase == "c" and want_customers and next_cursor == nil then
        local cust_caps: { string } = conn.access_mode == "read_write"
            and { "read", "write", "source", "sink" }
            or { "read", "source" }
        local filters: { { field: string, op: string, value: any } } = {}
        if q_text then
            filters[#filters + 1] = { field = "DisplayName", op = "LIKE", value = "%" .. q_text .. "%" }
        end
        local res, r_err = M._api.query(conn, {
            entity = "Customer",
            filters = #filters > 0 and filters or nil,
            order_by = { field = "Id", dir = "ASC" },
            start_position = start_pos,
            max_results = limit,
        }, deadline)
        if not res then return nil, r_err end
        if not res.success then
            return {
                success = false,
                error = tostring(res.error or "Failed to discover QuickBooks Customers"),
            }, nil
        end
        local rows = extract_query_rows(res.data, "Customer")
        if not rows then
            return {
                success = false,
                error = "QuickBooks API returned unexpected response shape while discovering Customers",
            }, nil
        end
        local raw_count = #(rows :: { any })
        for _, raw_cust in ipairs(rows :: { any }) do
            local cust = normalize_customer(raw_cust)
            if cust then
                resources[#resources + 1] = {
                    type = "qbo_customer",
                    id = "customer:" .. tostring(cust.id),
                    key = tostring(cust.id),
                    name = tostring(cust.display_name or cust.company_name or cust.id),
                    description = cust.email or cust.company_name or "",
                    selectable = true,
                    capabilities = cust_caps,
                    metadata = {
                        entity = "Customer",
                        entity_id = cust.id,
                        email = cust.email,
                        active = cust.active,
                        balance = cust.balance,
                    },
                }
            end
        end
        if raw_count >= limit then
            next_cursor = "c=" .. tostring(start_pos + raw_count)
        end
    end

    local out: { [string]: any } = {
        success = true,
        resources = resources,
    }
    if next_cursor ~= nil then
        out.next_cursor = next_cursor
    end
    return out, nil
end

-- ─── Read operations (ACCESS.READ) ──────────────────────────────────────

function M.get_company_info(connection_id: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local res, r_err = M._api.get_company_info(conn, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local info = type(res.data) == "table" and (res.data :: { [string]: any }).CompanyInfo or nil
    if type(info) ~= "table" then
        return invalid_shape(res.status_code, "CompanyInfo object"), nil
    end
    local ci = info :: { [string]: any }
    local email = type(ci.Email) == "table" and (ci.Email :: { [string]: any }).Address or nil
    return {
        success = true,
        realm_id = conn.realm_id,
        environment = conn.environment,
        company_name = type(ci.CompanyName) == "string" and ci.CompanyName or nil,
        legal_name = type(ci.LegalName) == "string" and ci.LegalName or nil,
        country = type(ci.Country) == "string" and ci.Country or nil,
        fiscal_year_start_month = type(ci.FiscalYearStartMonth) == "string" and ci.FiscalYearStartMonth or nil,
        email = type(email) == "string" and email or nil,
        company_start_date = type(ci.CompanyStartDate) == "string" and ci.CompanyStartDate or nil,
    }, nil
end

function M.query_entity(connection_id: any, spec: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local entity = type(spec) == "table" and tostring((spec :: { [string]: any }).entity or "") or ""
    local res, r_err = M._api.query(conn, spec, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows, total = extract_query_rows(res.data, entity)
    if not rows then
        return invalid_shape(res.status_code, "QueryResponse." .. entity .. " array"), nil
    end
    return {
        success = true,
        realm_id = conn.realm_id,
        entity = entity,
        rows = rows,
        count = #(rows :: { any }),
        total_count = total,
    }, nil
end

function M.list_customers(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filters: { { field: string, op: string, value: any } } = {}
    if a.include_inactive == true then
        filters[#filters + 1] = { field = "Active", op = "IN", value = { true, false } }
    elseif a.active ~= nil then
        if type(a.active) ~= "boolean" then return nil, invalid("active must be a boolean") end
        filters[#filters + 1] = { field = "Active", op = "=", value = a.active }
    end
    if a.display_name_contains ~= nil then
        local dn, dn_err = validate_optional_text(a.display_name_contains, "display_name_contains", 128)
        if dn_err then return nil, dn_err end
        filters[#filters + 1] = { field = "DisplayName", op = "LIKE", value = "%" .. (dn :: string) .. "%" }
    end
    if a.display_name ~= nil then
        local dn, dn_err = validate_optional_text(a.display_name, "display_name", 128)
        if dn_err then return nil, dn_err end
        filters[#filters + 1] = { field = "DisplayName", op = "=", value = dn }
    end
    if a.updated_since ~= nil then
        local us, us_err = opt_string(a.updated_since, "updated_since")
        if us_err then return nil, us_err end
        filters[#filters + 1] = { field = "MetaData.LastUpdatedTime", op = ">=", value = us }
    end

    local res, r_err = M._api.query(conn, {
        entity = "Customer",
        filters = #filters > 0 and filters or nil,
        order_by = { field = "MetaData.LastUpdatedTime", dir = "DESC" },
        start_position = clamp_int(a.start_position, 1, 1, 1000000),
        max_results = clamp_int(a.limit, 100, 1, 1000),
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows = extract_query_rows(res.data, "Customer")
    if not rows then return invalid_shape(res.status_code, "QueryResponse.Customer array"), nil end

    local customers: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local c = normalize_customer(raw)
        if c then customers[#customers + 1] = c end
    end
    return {
        success = true,
        realm_id = conn.realm_id,
        customers = customers,
        count = #customers,
    }, nil
end

function M.get_customer(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local id, id_err = url_guard.validate_qbo_id(a.customer_id or a.id, "customer_id")
    if not id then return nil, id_err end

    local res, r_err = M._api.get_entity(conn, "Customer", id, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and (res.data :: { [string]: any }).Customer or nil
    local cust = normalize_customer(raw)
    if not cust then return invalid_shape(res.status_code, "Customer object"), nil end
    return {
        success = true,
        realm_id = conn.realm_id,
        customer = cust,
    }, nil
end

function M.list_invoices(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filters: { { field: string, op: string, value: any } } = {}
    if a.customer_id ~= nil then
        local cid, cid_err = opt_string(a.customer_id, "customer_id")
        if cid_err then return nil, cid_err end
        filters[#filters + 1] = { field = "CustomerRef", op = "=", value = cid }
    end
    if a.doc_number ~= nil then
        local dn, dn_err = opt_string(a.doc_number, "doc_number")
        if dn_err then return nil, dn_err end
        filters[#filters + 1] = { field = "DocNumber", op = "=", value = dn }
    end
    if a.txn_date_from ~= nil then
        local df, df_err = opt_string(a.txn_date_from, "txn_date_from")
        if df_err then return nil, df_err end
        filters[#filters + 1] = { field = "TxnDate", op = ">=", value = df }
    end
    if a.txn_date_to ~= nil then
        local dt, dt_err = opt_string(a.txn_date_to, "txn_date_to")
        if dt_err then return nil, dt_err end
        filters[#filters + 1] = { field = "TxnDate", op = "<=", value = dt }
    end
    if a.min_balance ~= nil then
        filters[#filters + 1] = { field = "Balance", op = ">=", value = a.min_balance }
    end
    if a.updated_since ~= nil then
        local us, us_err = opt_string(a.updated_since, "updated_since")
        if us_err then return nil, us_err end
        filters[#filters + 1] = { field = "MetaData.LastUpdatedTime", op = ">=", value = us }
    end

    local res, r_err = M._api.query(conn, {
        entity = "Invoice",
        filters = #filters > 0 and filters or nil,
        order_by = { field = "TxnDate", dir = "DESC" },
        start_position = clamp_int(a.start_position, 1, 1, 1000000),
        max_results = clamp_int(a.limit, 100, 1, 1000),
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows = extract_query_rows(res.data, "Invoice")
    if not rows then return invalid_shape(res.status_code, "QueryResponse.Invoice array"), nil end

    local invoices: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local inv = normalize_invoice(raw)
        if inv then invoices[#invoices + 1] = inv end
    end
    return {
        success = true,
        realm_id = conn.realm_id,
        invoices = invoices,
        count = #invoices,
    }, nil
end

function M.get_invoice(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local id, id_err = url_guard.validate_qbo_id(a.invoice_id or a.id, "invoice_id")
    if not id then return nil, id_err end

    local res, r_err = M._api.get_entity(conn, "Invoice", id, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and (res.data :: { [string]: any }).Invoice or nil
    local inv = normalize_invoice(raw)
    if not inv then return invalid_shape(res.status_code, "Invoice object"), nil end
    return {
        success = true,
        realm_id = conn.realm_id,
        invoice = inv,
    }, nil
end

function M.list_payments(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filters: { { field: string, op: string, value: any } } = {}
    if a.customer_id ~= nil then
        local cid, cid_err = opt_string(a.customer_id, "customer_id")
        if cid_err then return nil, cid_err end
        filters[#filters + 1] = { field = "CustomerRef", op = "=", value = cid }
    end
    if a.txn_date_from ~= nil then
        local df, df_err = opt_string(a.txn_date_from, "txn_date_from")
        if df_err then return nil, df_err end
        filters[#filters + 1] = { field = "TxnDate", op = ">=", value = df }
    end
    if a.txn_date_to ~= nil then
        local dt, dt_err = opt_string(a.txn_date_to, "txn_date_to")
        if dt_err then return nil, dt_err end
        filters[#filters + 1] = { field = "TxnDate", op = "<=", value = dt }
    end
    if a.updated_since ~= nil then
        local us, us_err = opt_string(a.updated_since, "updated_since")
        if us_err then return nil, us_err end
        filters[#filters + 1] = { field = "MetaData.LastUpdatedTime", op = ">=", value = us }
    end

    local res, r_err = M._api.query(conn, {
        entity = "Payment",
        filters = #filters > 0 and filters or nil,
        order_by = { field = "TxnDate", dir = "DESC" },
        start_position = clamp_int(a.start_position, 1, 1, 1000000),
        max_results = clamp_int(a.limit, 100, 1, 1000),
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows = extract_query_rows(res.data, "Payment")
    if not rows then return invalid_shape(res.status_code, "QueryResponse.Payment array"), nil end

    local payments: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local p = normalize_payment(raw)
        if p then payments[#payments + 1] = p end
    end
    return {
        success = true,
        realm_id = conn.realm_id,
        payments = payments,
        count = #payments,
    }, nil
end

function M.list_bills(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filters: { { field: string, op: string, value: any } } = {}
    if a.vendor_id ~= nil then
        local vid, vid_err = opt_string(a.vendor_id, "vendor_id")
        if vid_err then return nil, vid_err end
        filters[#filters + 1] = { field = "VendorRef", op = "=", value = vid }
    end
    if a.txn_date_from ~= nil then
        local df, df_err = opt_string(a.txn_date_from, "txn_date_from")
        if df_err then return nil, df_err end
        filters[#filters + 1] = { field = "TxnDate", op = ">=", value = df }
    end
    if a.txn_date_to ~= nil then
        local dt, dt_err = opt_string(a.txn_date_to, "txn_date_to")
        if dt_err then return nil, dt_err end
        filters[#filters + 1] = { field = "TxnDate", op = "<=", value = dt }
    end
    if a.min_balance ~= nil then
        filters[#filters + 1] = { field = "Balance", op = ">=", value = a.min_balance }
    end
    if a.updated_since ~= nil then
        local us, us_err = opt_string(a.updated_since, "updated_since")
        if us_err then return nil, us_err end
        filters[#filters + 1] = { field = "MetaData.LastUpdatedTime", op = ">=", value = us }
    end

    local res, r_err = M._api.query(conn, {
        entity = "Bill",
        filters = #filters > 0 and filters or nil,
        order_by = { field = "TxnDate", dir = "DESC" },
        start_position = clamp_int(a.start_position, 1, 1, 1000000),
        max_results = clamp_int(a.limit, 100, 1, 1000),
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows = extract_query_rows(res.data, "Bill")
    if not rows then return invalid_shape(res.status_code, "QueryResponse.Bill array"), nil end

    local bills: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local b = normalize_bill(raw)
        if b then bills[#bills + 1] = b end
    end
    return {
        success = true,
        realm_id = conn.realm_id,
        bills = bills,
        count = #bills,
    }, nil
end

function M.list_accounts(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filters: { { field: string, op: string, value: any } } = {}
    if a.active ~= nil then
        if type(a.active) ~= "boolean" then return nil, invalid("active must be a boolean") end
        filters[#filters + 1] = { field = "Active", op = "=", value = a.active }
    end
    if a.account_type ~= nil then
        local at, at_err = opt_string(a.account_type, "account_type")
        if at_err then return nil, at_err end
        filters[#filters + 1] = { field = "AccountType", op = "=", value = at }
    end
    if a.classification ~= nil then
        local cl, cl_err = opt_string(a.classification, "classification")
        if cl_err then return nil, cl_err end
        filters[#filters + 1] = { field = "Classification", op = "=", value = cl }
    end

    local res, r_err = M._api.query(conn, {
        entity = "Account",
        filters = #filters > 0 and filters or nil,
        order_by = { field = "Name", dir = "ASC" },
        start_position = clamp_int(a.start_position, 1, 1, 1000000),
        max_results = clamp_int(a.limit, 100, 1, 1000),
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows = extract_query_rows(res.data, "Account")
    if not rows then return invalid_shape(res.status_code, "QueryResponse.Account array"), nil end

    local accounts: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local acct = normalize_account(raw)
        if acct then accounts[#accounts + 1] = acct end
    end
    return {
        success = true,
        realm_id = conn.realm_id,
        accounts = accounts,
        count = #accounts,
    }, nil
end

function M.list_items(connection_id: any, args: any?, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local filters: { { field: string, op: string, value: any } } = {}
    if a.active ~= nil then
        if type(a.active) ~= "boolean" then return nil, invalid("active must be a boolean") end
        filters[#filters + 1] = { field = "Active", op = "=", value = a.active }
    end
    if a.item_type ~= nil then
        local it, it_err = opt_string(a.item_type, "item_type")
        if it_err then return nil, it_err end
        filters[#filters + 1] = { field = "Type", op = "=", value = it }
    end
    if a.name_contains ~= nil then
        local nm, nm_err = validate_optional_text(a.name_contains, "name_contains", 128)
        if nm_err then return nil, nm_err end
        filters[#filters + 1] = { field = "Name", op = "LIKE", value = "%" .. (nm :: string) .. "%" }
    end

    local res, r_err = M._api.query(conn, {
        entity = "Item",
        filters = #filters > 0 and filters or nil,
        order_by = { field = "Name", dir = "ASC" },
        start_position = clamp_int(a.start_position, 1, 1, 1000000),
        max_results = clamp_int(a.limit, 100, 1, 1000),
    }, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local rows = extract_query_rows(res.data, "Item")
    if not rows then return invalid_shape(res.status_code, "QueryResponse.Item array"), nil end

    local items: { any } = {}
    for _, raw in ipairs(rows :: { any }) do
        local it = normalize_item(raw)
        if it then items[#items + 1] = it end
    end
    return {
        success = true,
        realm_id = conn.realm_id,
        items = items,
        count = #items,
    }, nil
end

function M.get_report(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    local report_name, rn_err = url_guard.validate_report_name(a.report_name)
    if not report_name then return nil, rn_err end

    local params: { { string } } = {}
    local start_date: string? = nil
    local end_date: string? = nil
    if a.start_date ~= nil then
        local sd_raw, sd_raw_err = opt_string(a.start_date, "start_date")
        if sd_raw_err then return nil, sd_raw_err end
        local sd, sd_err = url_guard.validate_date(sd_raw, "start_date")
        if not sd then return nil, sd_err end
        start_date = sd
        params[#params + 1] = { "start_date", sd :: string }
    end
    if a.end_date ~= nil then
        local ed_raw, ed_raw_err = opt_string(a.end_date, "end_date")
        if ed_raw_err then return nil, ed_raw_err end
        local ed, ed_err = url_guard.validate_date(ed_raw, "end_date")
        if not ed then return nil, ed_err end
        end_date = ed
        params[#params + 1] = { "end_date", ed :: string }
    end
    if start_date and end_date and (start_date :: string) > (end_date :: string) then
        return nil, invalid("start_date must not be later than end_date")
    end
    if a.accounting_method ~= nil then
        local am_raw, am_raw_err = opt_string(a.accounting_method, "accounting_method")
        if am_raw_err then return nil, am_raw_err end
        local am, am_err = url_guard.validate_accounting_method(am_raw)
        if not am then return nil, am_err end
        params[#params + 1] = { "accounting_method", am :: string }
    end

    local res, r_err = M._api.get_report(conn, report_name, #params > 0 and params or nil, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    if type(res.data) ~= "table" then
        return invalid_shape(res.status_code, "QuickBooks Report JSON object"), nil
    end
    local dt = res.data :: { [string]: any }
    return {
        success = true,
        realm_id = conn.realm_id,
        report_name = report_name,
        header = type(dt.Header) == "table" and dt.Header or nil,
        columns = type(dt.Columns) == "table" and dt.Columns or nil,
        rows = type(dt.Rows) == "table" and dt.Rows or nil,
    }, nil
end

-- ─── Write operations (ACCESS.WRITE + read_write + confirm=true) ────────

function M.create_customer(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to create a QuickBooks customer")
    end

    local display_name, dn_err = validate_optional_text(a.display_name, "display_name", 100)
    if dn_err then return nil, dn_err end
    if not display_name then
        return nil, invalid("display_name is required to create a QuickBooks customer")
    end

    local company_name, cn_err = validate_optional_text(a.company_name, "company_name", 100)
    if cn_err then return nil, cn_err end
    local given_name, gn_err = validate_optional_text(a.given_name, "given_name", 100)
    if gn_err then return nil, gn_err end
    local family_name, fn_err = validate_optional_text(a.family_name, "family_name", 100)
    if fn_err then return nil, fn_err end
    local phone, ph_err = validate_optional_text(a.phone, "phone", 30)
    if ph_err then return nil, ph_err end
    local notes, nt_err = validate_optional_text(a.notes, "notes", 2000)
    if nt_err then return nil, nt_err end

    local email: string? = nil
    if a.email ~= nil then
        local em_raw, em_raw_err = opt_string(a.email, "email")
        if em_raw_err then return nil, em_raw_err end
        local valid_email, em_err = url_guard.validate_email(em_raw, "email")
        if not valid_email then return nil, em_err end
        email = valid_email
    end

    local payload: { [string]: any } = {
        DisplayName = display_name,
    }
    if company_name then payload.CompanyName = company_name end
    if given_name then payload.GivenName = given_name end
    if family_name then payload.FamilyName = family_name end
    if email then payload.PrimaryEmailAddr = { Address = email } end
    if phone then payload.PrimaryPhone = { FreeFormNumber = phone } end
    if notes then payload.Notes = notes end
    if a.active ~= nil then
        if type(a.active) ~= "boolean" then
            return nil, invalid("active must be a boolean")
        end
        payload.Active = a.active
    end

    local res, r_err = M._api.create_entity(conn, "Customer", payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and (res.data :: { [string]: any }).Customer or nil
    local cust = normalize_customer(raw)
    if not cust then return invalid_shape(res.status_code, "Customer object"), nil end
    return {
        success = true,
        realm_id = conn.realm_id,
        customer = cust,
    }, nil
end

function M.update_customer(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to update a QuickBooks customer")
    end

    local customer_id, cid_err = url_guard.validate_qbo_id(a.customer_id or a.id, "customer_id")
    if not customer_id then return nil, cid_err end

    local sync_token, st_err = url_guard.validate_sync_token(a.sync_token)
    if not sync_token then return nil, st_err end

    local payload: { [string]: any } = {
        Id = customer_id :: string,
        SyncToken = sync_token :: string,
        sparse = true,
    }
    local changed = 0

    if a.display_name ~= nil then
        local dn, dn_err = validate_update_text(a.display_name, "display_name", 100)
        if not dn then return nil, dn_err end
        payload.DisplayName = dn
        changed = changed + 1
    end
    if a.company_name ~= nil then
        local cn, cn_err = validate_update_text(a.company_name, "company_name", 100)
        if not cn then return nil, cn_err end
        payload.CompanyName = cn
        changed = changed + 1
    end
    if a.given_name ~= nil then
        local gn, gn_err = validate_update_text(a.given_name, "given_name", 100)
        if not gn then return nil, gn_err end
        payload.GivenName = gn
        changed = changed + 1
    end
    if a.family_name ~= nil then
        local fn, fn_err = validate_update_text(a.family_name, "family_name", 100)
        if not fn then return nil, fn_err end
        payload.FamilyName = fn
        changed = changed + 1
    end
    if a.email ~= nil then
        local em, em_err = url_guard.validate_email(a.email, "email")
        if not em then return nil, em_err end
        payload.PrimaryEmailAddr = { Address = em :: string }
        changed = changed + 1
    end
    if a.phone ~= nil then
        local ph, ph_err = validate_update_text(a.phone, "phone", 30)
        if not ph then return nil, ph_err end
        payload.PrimaryPhone = { FreeFormNumber = ph }
        changed = changed + 1
    end
    if a.notes ~= nil then
        local nt, nt_err = validate_update_text(a.notes, "notes", 2000)
        if not nt then return nil, nt_err end
        payload.Notes = nt
        changed = changed + 1
    end
    if a.active ~= nil then
        if type(a.active) ~= "boolean" then
            return nil, invalid("active must be a boolean")
        end
        payload.Active = a.active
        changed = changed + 1
    end

    if changed == 0 then
        return nil, invalid("update_customer requires at least one field to update")
    end

    local res, r_err = M._api.update_entity(conn, "Customer", payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and (res.data :: { [string]: any }).Customer or nil
    local cust = normalize_customer(raw)
    if not cust then return invalid_shape(res.status_code, "Customer object"), nil end
    return {
        success = true,
        realm_id = conn.realm_id,
        customer = cust,
    }, nil
end

function M.create_invoice(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to create a QuickBooks invoice")
    end

    local customer_id, cid_err = url_guard.validate_qbo_id(a.customer_id, "customer_id")
    if not customer_id then return nil, cid_err end

    if not is_json_array(a.lines) then
        return nil, invalid("lines must be a non-empty array of invoice line items")
    end
    local raw_lines = a.lines :: { any }
    if #raw_lines < 1 or #raw_lines > MAX_INVOICE_LINES then
        return nil, invalid("lines must contain between 1 and " .. tostring(MAX_INVOICE_LINES) .. " items")
    end

    local qbo_lines: { any } = {}
    local total_amount = 0
    for idx, raw_line in ipairs(raw_lines) do
        if type(raw_line) ~= "table" then
            return nil, invalid("lines[" .. tostring(idx) .. "] must be an object")
        end
        local lt = raw_line :: { [string]: any }
        local amt, amt_err = url_guard.validate_positive_amount(lt.amount, "lines[" .. tostring(idx) .. "].amount")
        if not amt then return nil, amt_err end
        total_amount = total_amount + (amt :: number)

        local desc, d_err = validate_optional_text(lt.description, "lines[" .. tostring(idx) .. "].description", 4000)
        if d_err then return nil, d_err end

        local detail: { [string]: any } = {}
        if lt.item_id ~= nil then
            local iid_raw, iid_raw_err = opt_string(lt.item_id, "lines[" .. tostring(idx) .. "].item_id")
            if iid_raw_err then return nil, iid_raw_err end
            local iid, iid_err = url_guard.validate_qbo_id(iid_raw, "lines[" .. tostring(idx) .. "].item_id")
            if not iid then return nil, iid_err end
            detail.ItemRef = { value = iid :: string }
        end
        local qty_num: number? = nil
        local unit_price_num: number? = nil
        if lt.qty ~= nil then
            local qty, q_err = url_guard.validate_positive_amount(lt.qty, "lines[" .. tostring(idx) .. "].qty")
            if not qty then return nil, q_err end
            qty_num = qty
            detail.Qty = qty
        end
        if lt.unit_price ~= nil then
            local up, up_err = url_guard.validate_positive_amount(lt.unit_price, "lines[" .. tostring(idx) .. "].unit_price")
            if not up then return nil, up_err end
            unit_price_num = up
            detail.UnitPrice = up
        end
        if qty_num ~= nil and unit_price_num ~= nil then
            local expected_amt = (qty_num :: number) * (unit_price_num :: number)
            if math.abs(expected_amt - (amt :: number)) > 0.015 then
                return nil, invalid(string.format(
                    "lines[%d].amount (%.2f) does not match qty * unit_price (%.2f)",
                    idx,
                    amt :: number,
                    expected_amt
                ))
            end
        end

        local line_obj: { [string]: any } = {
            DetailType = "SalesItemLineDetail",
            Amount = amt,
            SalesItemLineDetail = detail,
        }
        if desc then line_obj.Description = desc end
        qbo_lines[#qbo_lines + 1] = line_obj
    end

    if conn.max_invoice_amount ~= nil and total_amount > (conn.max_invoice_amount :: number) then
        return nil, invalid(string.format(
            "Invoice total %.2f exceeds connection max_invoice_amount cap of %.2f",
            total_amount,
            conn.max_invoice_amount :: number
        ))
    end

    local payload: { [string]: any } = {
        CustomerRef = { value = customer_id :: string },
        Line = qbo_lines,
    }
    if a.txn_date ~= nil then
        local td_raw, td_raw_err = opt_string(a.txn_date, "txn_date")
        if td_raw_err then return nil, td_raw_err end
        local td, td_err = url_guard.validate_date(td_raw, "txn_date")
        if not td then return nil, td_err end
        payload.TxnDate = td
    end
    if a.due_date ~= nil then
        local dd_raw, dd_raw_err = opt_string(a.due_date, "due_date")
        if dd_raw_err then return nil, dd_raw_err end
        local dd, dd_err = url_guard.validate_date(dd_raw, "due_date")
        if not dd then return nil, dd_err end
        payload.DueDate = dd
    end
    if a.doc_number ~= nil then
        local dn, dn_err = validate_optional_text(a.doc_number, "doc_number", 21)
        if dn_err then return nil, dn_err end
        payload.DocNumber = dn
    end
    if a.customer_memo ~= nil then
        local cm, cm_err = validate_optional_text(a.customer_memo, "customer_memo", 1000)
        if cm_err then return nil, cm_err end
        payload.CustomerMemo = { value = cm }
    end
    if a.bill_email ~= nil then
        local be_raw, be_raw_err = opt_string(a.bill_email, "bill_email")
        if be_raw_err then return nil, be_raw_err end
        local be, be_err = url_guard.validate_email(be_raw, "bill_email")
        if not be then return nil, be_err end
        payload.BillEmail = { Address = be :: string }
    end

    local res, r_err = M._api.create_entity(conn, "Invoice", payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and (res.data :: { [string]: any }).Invoice or nil
    local inv = normalize_invoice(raw)
    if not inv then return invalid_shape(res.status_code, "Invoice object", true), nil end
    return {
        success = true,
        realm_id = conn.realm_id,
        invoice = inv,
    }, nil
end

function M.send_invoice(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to send a QuickBooks invoice")
    end

    local invoice_id, iid_err = url_guard.validate_qbo_id(a.invoice_id, "invoice_id")
    if not invoice_id then return nil, iid_err end

    local send_to: string? = nil
    if a.send_to ~= nil then
        local st_raw, st_raw_err = opt_string(a.send_to, "send_to")
        if st_raw_err then return nil, st_raw_err end
        local valid_email, em_err = url_guard.validate_email(st_raw, "send_to")
        if not valid_email then return nil, em_err end
        send_to = valid_email
    end

    local res, r_err = M._api.send_invoice(conn, invoice_id, send_to, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and (res.data :: { [string]: any }).Invoice or nil
    local inv = normalize_invoice(raw)
    if not inv then return invalid_shape(res.status_code, "Invoice object"), nil end
    return {
        success = true,
        realm_id = conn.realm_id,
        invoice = inv,
    }, nil
end

function M.record_payment(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to record a QuickBooks payment")
    end

    local customer_id, cid_err = url_guard.validate_qbo_id(a.customer_id, "customer_id")
    if not customer_id then return nil, cid_err end

    local total_amt, amt_err = url_guard.validate_positive_amount(a.total_amt, "total_amt")
    if not total_amt then return nil, amt_err end

    if conn.max_invoice_amount ~= nil and (total_amt :: number) > (conn.max_invoice_amount :: number) then
        return nil, invalid(string.format(
            "Payment total %.2f exceeds connection max_invoice_amount cap of %.2f",
            total_amt :: number,
            conn.max_invoice_amount :: number
        ))
    end

    local payload: { [string]: any } = {
        CustomerRef = { value = customer_id :: string },
        TotalAmt = total_amt,
    }

    if a.linked_invoices ~= nil then
        if not is_json_array(a.linked_invoices) then
            return nil, invalid("linked_invoices must be an array of { invoice_id, amount } objects")
        end
        local raw_links = a.linked_invoices :: { any }
        if #raw_links > MAX_LINKED_INVOICES then
            return nil, invalid("linked_invoices cannot exceed " .. tostring(MAX_LINKED_INVOICES) .. " entries")
        end
        local qbo_lines: { any } = {}
        local linked_sum = 0
        for idx, raw_link in ipairs(raw_links) do
            if type(raw_link) ~= "table" then
                return nil, invalid("linked_invoices[" .. tostring(idx) .. "] must be an object")
            end
            local lt = raw_link :: { [string]: any }
            local inv_id, inv_err = url_guard.validate_qbo_id(lt.invoice_id, "linked_invoices[" .. tostring(idx) .. "].invoice_id")
            if not inv_id then return nil, inv_err end
            local link_amt, l_err = url_guard.validate_positive_amount(lt.amount, "linked_invoices[" .. tostring(idx) .. "].amount")
            if not link_amt then return nil, l_err end
            linked_sum = linked_sum + (link_amt :: number)
            qbo_lines[#qbo_lines + 1] = {
                Amount = link_amt,
                LinkedTxn = {
                    { TxnId = inv_id :: string, TxnType = "Invoice" },
                },
            }
        end
        if linked_sum > (total_amt :: number) + 1e-6 then
            return nil, invalid("Sum of linked_invoices amounts exceeds payment total_amt")
        end
        if #qbo_lines > 0 then
            payload.Line = qbo_lines
        end
    end

    if a.txn_date ~= nil then
        local td_raw, td_raw_err = opt_string(a.txn_date, "txn_date")
        if td_raw_err then return nil, td_raw_err end
        local td, td_err = url_guard.validate_date(td_raw, "txn_date")
        if not td then return nil, td_err end
        payload.TxnDate = td
    end
    if a.payment_ref_num ~= nil then
        local prn, prn_err = validate_optional_text(a.payment_ref_num, "payment_ref_num", 21)
        if prn_err then return nil, prn_err end
        payload.PaymentRefNum = prn
    end
    if a.private_note ~= nil then
        local pn, pn_err = validate_optional_text(a.private_note, "private_note", 4000)
        if pn_err then return nil, pn_err end
        payload.PrivateNote = pn
    end

    local res, r_err = M._api.create_entity(conn, "Payment", payload, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and (res.data :: { [string]: any }).Payment or nil
    local pay = normalize_payment(raw)
    if not pay then return invalid_shape(res.status_code, "Payment object", true), nil end
    return {
        success = true,
        realm_id = conn.realm_id,
        payment = pay,
    }, nil
end

function M.void_invoice(connection_id: any, args: any, deadline: string?): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    local a = type(args) == "table" and (args :: { [string]: any }) or {}

    if a.confirm ~= true then
        return nil, invalid("Explicit confirmation (confirm: true) is required to void a QuickBooks invoice")
    end

    local invoice_id, iid_err = url_guard.validate_qbo_id(a.invoice_id, "invoice_id")
    if not invoice_id then return nil, iid_err end

    local sync_token, st_err = url_guard.validate_sync_token(a.sync_token)
    if not sync_token then return nil, st_err end

    local res, r_err = M._api.void_invoice(conn, invoice_id, sync_token, deadline)
    if not res then return nil, r_err end
    if not res.success then return res, nil end
    local raw = type(res.data) == "table" and (res.data :: { [string]: any }).Invoice or nil
    local inv = normalize_invoice(raw)
    if not inv then return invalid_shape(res.status_code, "Invoice object"), nil end
    return {
        success = true,
        realm_id = conn.realm_id,
        invoice = inv,
    }, nil
end

return M

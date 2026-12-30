-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable and reconcile.pull_keys implementation for all 4
-- QuickBooks Online accounting sources (qbo_invoices, qbo_customers, qbo_payments,
-- qbo_bills). Enforces:
--   - Valid QBO v3 Query Language (SELECT * in pull_keys, zero dotted SELECT fields)
--   - Second-precision UTC timestamps in WHERE MetaData.LastUpdatedTime >= '...'
--   - Composite (MetaData.LastUpdatedTime, Id, SyncToken) ordering, keyset delta paging
--   - Fixed-width UTC RFC3339NANO + zero-padded SyncToken source_version & dedup_key
--     so two updates within the same 1-second tick produce distinct monotonic versions
--   - Ambient component_id precedence & mismatch rejection
--   - Typed RPC pass-through for capacity-scoped errors.RATE_LIMITED so
--     failure_classification.lua preserves scope="capacity", retry_at_ms, and error.code.

local ctx = require("ctx")
local time = require("time")
local service = require("service")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_LIMIT = 100
local MAX_LIMIT = 1000
local EMPTY_PAGE_RETRY_MS = 250
local FIXED_RFC3339NANO_UTC = "2006-01-02T15:04:05.000000000Z"
local QBO_WHERE_SECONDS_UTC = "2006-01-02T15:04:05Z"

local SOURCE_ENTITIES: { [string]: string } = {
    qbo_invoices = "Invoice",
    qbo_customers = "Customer",
    qbo_payments = "Payment",
    qbo_bills = "Bill",
}

-- QuickBooks queries return only active list records unless Active is filtered.
local ANY_ACTIVE_STATE = { field = "Active", op = "IN", value = { true, false } }

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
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

-- Exact numeric-string comparison for arbitrarily large QBO numeric strings ("9" < "10").
local function compare_numeric_strings(a: string, b: string): number
    if a == b then return 0 end
    if a:match("^[0-9]+$") and b:match("^[0-9]+$") then
        local na = a:gsub("^0+", "")
        local nb = b:gsub("^0+", "")
        if #na ~= #nb then
            return #na < #nb and -1 or 1
        end
        return na < nb and -1 or 1
    end
    return a < b and -1 or 1
end

local function pad_sync_token(sync_token: string?): string
    if type(sync_token) == "string" then
        local s = trim(sync_token)
        if s:match("^[0-9]+$") and #s <= 16 then
            return string.rep("0", 16 - #s) .. s
        elseif s ~= "" then
            return s
        end
    end
    return "0000000000000000"
end

-- Parses RFC3339 / RFC3339NANO into fixed-width UTC RFC3339NANO for strict bytewise monotonicity.
function M.normalize_rfc3339nano_utc(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return nil end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed:utc():format(FIXED_RFC3339NANO_UTC)
    end
    return nil
end

-- Formats an RFC3339 / RFC3339NANO timestamp to second-precision UTC ("YYYY-MM-DDTHH:MM:SSZ")
-- for QBO WHERE MetaData.LastUpdatedTime >= '...' filters.
function M.format_qbo_where_timestamp(raw: any): string?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return nil end
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
    end
    if not err and parsed then
        return parsed:utc():format(QBO_WHERE_SECONDS_UTC)
    end
    return nil
end

local function data_failure(
    code: string,
    message: string,
    retriable: boolean,
    scope: string,
    retry_after_ms: number?,
    provider_code: string?
): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then err_obj.auth_expired = true end
    if type(provider_code) == "string" and provider_code ~= "" then
        err_obj.provider_code = provider_code
    end
    if type(retry_after_ms) == "number" and retry_after_ms >= 0 then
        err_obj.retry_after_ms = math.floor(retry_after_ms)
    end
    return { success = false, error = err_obj }
end

local function failure_from_api(res: any, action: string): { [string]: any }
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "QuickBooks request failed")
    local retry_ms = tonumber(r.retry_after_ms)
    local pcode = type(r.provider_code) == "string" and r.provider_code or nil
    if r.error_kind == "needs_reauth" or status == 401 then
        return data_failure("auth_expired", msg, false, "connection", nil, pcode)
    end
    if r.error_kind == "invalid_response" then
        return data_failure("provider_unavailable", msg, true, "provider", retry_ms, pcode)
    end
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "provider", retry_ms or 1000, pcode)
    end
    if status == 400 or status == 422 then return data_failure("invalid_request", msg, false, "flow", nil, pcode) end
    if status == 403 then return data_failure("permission_denied", msg, false, "flow", nil, pcode) end
    if status == 404 then return data_failure("not_found", msg, false, "flow", nil, pcode) end
    if status >= 500 or status == 0 then return data_failure("provider_unavailable", msg, true, "provider", retry_ms, pcode) end
    return data_failure("provider_error", msg, true, "provider", retry_ms, pcode)
end

-- Passes capacity-scoped errors.RATE_LIMITED and PERMISSION_DENIED through as
-- typed RPC errors (nil, err) so failure_classification.lua preserves
-- scope="capacity", retry_at_ms, and details.code without shadowing.
local function map_service_error(err: error): (any?, error?)
    if errors.is(err, errors.PERMISSION_DENIED) then
        local det = err:details()
        if type(det) == "table" and (det :: { [string]: any }).code == "needs_reauth" then
            return data_failure("auth_expired", tostring(err), false, "connection"), nil
        end
        return nil, err
    end
    if errors.is(err, errors.RATE_LIMITED) then return nil, err end
    if errors.is(err, errors.NOT_FOUND) then return data_failure("not_found", tostring(err), false, "connection"), nil end
    if errors.is(err, errors.INVALID) then return data_failure("invalid_config", tostring(err), false, "flow"), nil end
    return data_failure("provider_unavailable", tostring(err), true, "provider"), nil
end

local function resolve_connection_id(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): (string?, { [string]: any }?)
    local deps_cid = trim(deps.component_id)
    local ctx_cid = trim(M._ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(req.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return nil, data_failure("permission_denied", "config.connection_id does not match the bound component_id", false, "flow")
        end
    end

    local cid = ambient_cid
    if cid == "" then cid = req_cid end
    if cid == "" then cid = cfg_cid end
    if cid == "" then
        return nil, data_failure("invalid_config", "config.connection_id is required", false, "flow")
    end
    return cid, nil
end

local function resolve_deadline(req: { [string]: any }): string?
    local from_ctx = trim(M._ctx.get("deadline"))
    if from_ctx ~= "" then return from_ctx end
    local from_req = trim(req.deadline)
    if from_req ~= "" then return from_req end
    return nil
end

local function clamp_limit(raw: any): number
    local n = tonumber(raw) or DEFAULT_LIMIT
    if type(raw) == "boolean" or n ~= n or n < 1 then return DEFAULT_LIMIT end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return math.floor(n)
end

local function row_id_str(raw: { [string]: any }): string
    if type(raw.Id) == "string" then return trim(raw.Id) end
    if type(raw.Id) == "number" then return string.format("%.0f", raw.Id) end
    return ""
end

local function row_updated_str(raw: { [string]: any }): string
    local meta = type(raw.MetaData) == "table" and (raw.MetaData :: { [string]: any }) or nil
    if meta and type(meta.LastUpdatedTime) == "string" then
        return trim(meta.LastUpdatedTime)
    end
    return ""
end

local function row_sync_token_str(raw: { [string]: any }): string
    if type(raw.SyncToken) == "string" then return trim(raw.SyncToken) end
    if type(raw.SyncToken) == "number" then return string.format("%.0f", raw.SyncToken) end
    return ""
end

local function shape_payload(kind: string, realm_id: string, raw: { [string]: any }): { [string]: any }
    local id = row_id_str(raw)
    local meta = type(raw.MetaData) == "table" and (raw.MetaData :: { [string]: any }) or {}
    local base: { [string]: any } = {
        provider = "quickbooks",
        resource = kind,
        realm_id = realm_id,
        id = id,
        sync_token = type(raw.SyncToken) == "string" and raw.SyncToken or nil,
        created_at = type(meta.CreateTime) == "string" and meta.CreateTime or nil,
        updated_at = type(meta.LastUpdatedTime) == "string" and meta.LastUpdatedTime or nil,
    }
    if kind == "qbo_invoices" then
        local cref = type(raw.CustomerRef) == "table" and (raw.CustomerRef :: { [string]: any }) or {}
        local bill_email = type(raw.BillEmail) == "table" and (raw.BillEmail :: { [string]: any }).Address or nil
        base.doc_number = type(raw.DocNumber) == "string" and raw.DocNumber or nil
        base.customer_id = type(cref.value) == "string" and cref.value or nil
        base.customer_name = type(cref.name) == "string" and cref.name or nil
        base.txn_date = type(raw.TxnDate) == "string" and raw.TxnDate or nil
        base.due_date = type(raw.DueDate) == "string" and raw.DueDate or nil
        base.total_amt = tonumber(raw.TotalAmt)
        base.balance = tonumber(raw.Balance)
        base.currency = type(raw.CurrencyRef) == "table" and (raw.CurrencyRef :: { [string]: any }).value or nil
        base.email_status = type(raw.EmailStatus) == "string" and raw.EmailStatus or nil
        base.bill_email = type(bill_email) == "string" and bill_email or nil
        base.lines = is_json_array(raw.Line) and raw.Line or {}
    elseif kind == "qbo_customers" then
        local email = type(raw.PrimaryEmailAddr) == "table" and (raw.PrimaryEmailAddr :: { [string]: any }).Address or nil
        local phone = type(raw.PrimaryPhone) == "table" and (raw.PrimaryPhone :: { [string]: any }).FreeFormNumber or nil
        base.display_name = type(raw.DisplayName) == "string" and raw.DisplayName or nil
        base.company_name = type(raw.CompanyName) == "string" and raw.CompanyName or nil
        base.given_name = type(raw.GivenName) == "string" and raw.GivenName or nil
        base.family_name = type(raw.FamilyName) == "string" and raw.FamilyName or nil
        base.email = type(email) == "string" and email or nil
        base.phone = type(phone) == "string" and phone or nil
        base.active = raw.Active == nil and true or (raw.Active == true)
        base.balance = tonumber(raw.Balance)
        base.currency = type(raw.CurrencyRef) == "table" and (raw.CurrencyRef :: { [string]: any }).value or nil
    elseif kind == "qbo_payments" then
        local cref = type(raw.CustomerRef) == "table" and (raw.CustomerRef :: { [string]: any }) or {}
        base.customer_id = type(cref.value) == "string" and cref.value or nil
        base.customer_name = type(cref.name) == "string" and cref.name or nil
        base.txn_date = type(raw.TxnDate) == "string" and raw.TxnDate or nil
        base.total_amt = tonumber(raw.TotalAmt)
        base.unapplied_amt = tonumber(raw.UnappliedAmt)
        base.payment_ref_num = type(raw.PaymentRefNum) == "string" and raw.PaymentRefNum or nil
        base.currency = type(raw.CurrencyRef) == "table" and (raw.CurrencyRef :: { [string]: any }).value or nil
        base.lines = is_json_array(raw.Line) and raw.Line or {}
    elseif kind == "qbo_bills" then
        local vref = type(raw.VendorRef) == "table" and (raw.VendorRef :: { [string]: any }) or {}
        base.doc_number = type(raw.DocNumber) == "string" and raw.DocNumber or nil
        base.vendor_id = type(vref.value) == "string" and vref.value or nil
        base.vendor_name = type(vref.name) == "string" and vref.name or nil
        base.txn_date = type(raw.TxnDate) == "string" and raw.TxnDate or nil
        base.due_date = type(raw.DueDate) == "string" and raw.DueDate or nil
        base.total_amt = tonumber(raw.TotalAmt)
        base.balance = tonumber(raw.Balance)
        base.currency = type(raw.CurrencyRef) == "table" and (raw.CurrencyRef :: { [string]: any }).value or nil
        base.lines = is_json_array(raw.Line) and raw.Line or {}
    end
    return base
end

-- Combines fixed-width UTC RFC3339NANO + zero-padded 16-digit SyncToken so
-- multiple updates to the same entity within the same 1-second tick produce
-- distinct, strictly bytewise-monotonic source_version and dedup_key values.
local function make_item_identity(kind: string, realm_id: string, id: string, norm_ts: string?, sync_token: string?): (string, string, string)
    local item_key = "quickbooks:" .. realm_id .. ":" .. kind .. ":" .. id
    local padded_st = pad_sync_token(sync_token)
    local version: string
    if norm_ts and norm_ts ~= "" then
        version = norm_ts .. "|" .. padded_st
    elseif sync_token and trim(sync_token) ~= "" then
        version = "st:" .. padded_st
    else
        version = id
    end
    local dedup_key = item_key .. ":" .. version
    return item_key, dedup_key, version
end

local function parse_backfill_since(config: { [string]: any }): (string?, string?)
    if config.backfill_since == nil then return nil, nil end
    if type(config.backfill_since) ~= "string" then
        return nil, "config.backfill_since must be a valid RFC3339 timestamp string"
    end
    local s = trim(config.backfill_since)
    if s == "" then return nil, nil end
    local where_ts = M.format_qbo_where_timestamp(s)
    if not where_ts then
        return nil, "config.backfill_since must be a valid RFC3339 timestamp"
    end
    return where_ts, nil
end

-- Incremental pull ordered by MetaData.LastUpdatedTime ASC with deterministic
-- composite (MetaData.LastUpdatedTime, Id, SyncToken) ordering and
-- second-precision WHERE timestamps.
function M.pull(kind: string, req: any, deps: any?): (any?, error?)
    local entity = SOURCE_ENTITIES[kind]
    if not entity then
        return data_failure("invalid_config", "Unknown QuickBooks source: " .. tostring(kind), false, "flow"), nil
    end

    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local backfill_since, bf_err = parse_backfill_since(config)
    if bf_err then
        return data_failure("invalid_config", bf_err, false, "flow"), nil
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    -- Parse and validate cursor state.
    -- Watermark state (completed prior scans):
    --   watermark_ts: fixed-width UTC RFC3339NANO of last completed scan
    --   seen_at_wm:   bounded map of numeric_id -> highest numeric SyncToken at watermark_ts
    -- Active multi-page scan state (present ONLY while draining pages of one query window):
    --   query_watermark: fixed lower-bound UTC RFC3339NANO used across all pages of this scan
    --   start_position:  QBO STARTPOSITION (strictly advances by #raw_rows, never reset mid-scan)
    --   scan_max_ts:     highest norm_ts observed so far in this multi-page scan
    --   scan_seen_at_max: bounded map of numeric_id -> highest numeric SyncToken at scan_max_ts
    local MAX_SEEN_MAP = 5000

    local function parse_seen_map(raw: any, label: string): ({ [string]: string }?, string?)
        local out: { [string]: string } = {}
        if raw == nil then return out, nil end
        if type(raw) ~= "table" then
            return nil, label .. " must be an object mapping numeric id to numeric SyncToken"
        end
        local count = 0
        for k, v in pairs(raw :: { [any]: any }) do
            count = count + 1
            if count > MAX_SEEN_MAP then
                return nil, label .. " exceeds maximum size of " .. tostring(MAX_SEEN_MAP)
            end
            if type(k) ~= "string" or not k:match("^[0-9]+$") then
                return nil, label .. " keys must be numeric id strings"
            end
            if type(v) ~= "string" or (v ~= "" and not v:match("^[0-9]+$")) then
                return nil, label .. " values must be numeric SyncToken strings"
            end
            out[k] = v
        end
        return out, nil
    end

    local function merge_seen_entry(map: { [string]: string }, id: string, st: string)
        local cur = map[id]
        if cur ~= nil then
            if st ~= "" and (cur == "" or compare_numeric_strings(st, cur) > 0) then
                map[id] = st
            end
            return
        end
        local count = 0
        for _ in pairs(map) do count = count + 1 end
        if count < MAX_SEEN_MAP then
            map[id] = st
        end
    end

    local function has_seen(map: { [string]: string }, id: string, st: string): boolean
        local prev = map[id]
        if prev == nil then return false end
        if st ~= "" and (prev == "" or compare_numeric_strings(st, prev) > 0) then
            return false
        end
        return true
    end

    local watermark_ts = ""
    local raw_wm = cursor.watermark_ts ~= nil and cursor.watermark_ts or cursor.last_updated_time
    if raw_wm ~= nil then
        if type(raw_wm) ~= "string" then
            return data_failure("invalid_config", "cursor.watermark_ts must be a string", false, "flow"), nil
        end
        local norm = M.normalize_rfc3339nano_utc(raw_wm)
        if not norm then
            return data_failure("invalid_config", "cursor.watermark_ts must be a valid RFC3339 timestamp", false, "flow"), nil
        end
        watermark_ts = norm :: string
    end

    local seen_at_wm, seen_err = parse_seen_map(cursor.seen_at_wm, "cursor.seen_at_wm")
    if not seen_at_wm then
        return data_failure("invalid_config", seen_err :: string, false, "flow"), nil
    end

    local query_watermark = ""
    if cursor.query_watermark ~= nil then
        if type(cursor.query_watermark) ~= "string" then
            return data_failure("invalid_config", "cursor.query_watermark must be a string", false, "flow"), nil
        end
        if trim(cursor.query_watermark) ~= "" then
            local norm = M.normalize_rfc3339nano_utc(cursor.query_watermark)
            if not norm then
                return data_failure("invalid_config", "cursor.query_watermark must be a valid RFC3339 timestamp", false, "flow"), nil
            end
            query_watermark = norm :: string
        end
    end

    local start_pos = 1
    if cursor.start_position ~= nil then
        local sp = tonumber(cursor.start_position)
        if not sp or sp < 1 or sp ~= math.floor(sp) then
            return data_failure("invalid_config", "cursor.start_position must be a positive integer", false, "flow"), nil
        end
        start_pos = sp
    end

    local in_scan = start_pos > 1 or query_watermark ~= ""
    if start_pos > 1 and query_watermark == "" and watermark_ts ~= "" then
        return data_failure(
            "invalid_config",
            "cursor.query_watermark is required when cursor.start_position > 1 with cursor.watermark_ts",
            false,
            "flow"
        ), nil
    end
    local scan_max_ts = ""
    if cursor.scan_max_ts ~= nil then
        if type(cursor.scan_max_ts) ~= "string" then
            return data_failure("invalid_config", "cursor.scan_max_ts must be a string", false, "flow"), nil
        end
        if trim(cursor.scan_max_ts) ~= "" then
            local norm = M.normalize_rfc3339nano_utc(cursor.scan_max_ts)
            if not norm then
                return data_failure("invalid_config", "cursor.scan_max_ts must be a valid RFC3339 timestamp", false, "flow"), nil
            end
            scan_max_ts = norm :: string
        end
    end

    local scan_seen_at_max, scan_seen_err = parse_seen_map(cursor.scan_seen_at_max, "cursor.scan_seen_at_max")
    if not scan_seen_at_max then
        return data_failure("invalid_config", scan_seen_err :: string, false, "flow"), nil
    end

    -- start_position counts rows within the current lower bound only, see has_more below.
    local active_query_wm = in_scan and query_watermark or watermark_ts
    local query_where_ts: string? = nil
    if active_query_wm ~= "" then
        query_where_ts = M.format_qbo_where_timestamp(active_query_wm)
    elseif backfill_since ~= nil then
        query_where_ts = backfill_since
    end

    local limit = clamp_limit(r.limit)
    local filters: { { field: string, op: string, value: any } } = {}
    if entity == "Customer" then
        filters[#filters + 1] = ANY_ACTIVE_STATE
    end
    if query_where_ts ~= nil then
        filters[#filters + 1] = { field = "MetaData.LastUpdatedTime", op = ">=", value = query_where_ts }
    end

    local svc = d.service or M._service
    local res, err = svc.query_entity(conn_id, {
        entity = entity,
        filters = #filters > 0 and filters or nil,
        order_by = { field = "MetaData.LastUpdatedTime", dir = "ASC" },
        start_position = start_pos,
        max_results = limit,
    }, resolve_deadline(r))
    if err then
        return map_service_error(err)
    end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "pull QuickBooks " .. kind), nil
    end

    local rt = res :: { [string]: any }
    local realm_id = tostring(rt.realm_id or "")
    local raw_rows = type(rt.rows) == "table" and (rt.rows :: { any }) or {}

    type ParsedRow = {
        raw: { [string]: any },
        id: string,
        sync_token: string,
        raw_ts: string,
        norm_ts: string,
    }
    local parsed: { ParsedRow } = {}
    for _, raw in ipairs(raw_rows) do
        if type(raw) == "table" then
            local rtbl = raw :: { [string]: any }
            local id = row_id_str(rtbl)
            if id ~= "" then
                local raw_ts = row_updated_str(rtbl)
                local norm_ts = M.normalize_rfc3339nano_utc(raw_ts) or ""
                parsed[#parsed + 1] = {
                    raw = rtbl,
                    id = id,
                    sync_token = row_sync_token_str(rtbl),
                    raw_ts = raw_ts,
                    norm_ts = norm_ts,
                }
            end
        end
    end

    -- Enforce deterministic composite (MetaData.LastUpdatedTime, Id, SyncToken) ordering within the page.
    table.sort(parsed, function(a: ParsedRow, b: ParsedRow): boolean
        if a.norm_ts ~= b.norm_ts then
            return a.norm_ts < b.norm_ts
        end
        local id_cmp = compare_numeric_strings(a.id, b.id)
        if id_cmp ~= 0 then
            return id_cmp < 0
        end
        return compare_numeric_strings(a.sync_token, b.sync_token) < 0
    end)

    local items: { any } = {}
    local wm_seen = seen_at_wm :: { [string]: string }
    local run_max_ts = scan_max_ts
    local run_seen_at_max = scan_seen_at_max :: { [string]: string }

    for _, entry in ipairs(parsed) do
        local should_emit = true
        if watermark_ts ~= "" and entry.norm_ts ~= "" then
            if entry.norm_ts < watermark_ts then
                should_emit = false
            elseif entry.norm_ts == watermark_ts and has_seen(wm_seen, entry.id, entry.sync_token) then
                should_emit = false
            end
        elseif watermark_ts == "" and entry.norm_ts == "" and has_seen(wm_seen, entry.id, entry.sync_token) then
            should_emit = false
        end

        -- Deduplicate page-shift repeats within the same multi-page scan without ever
        -- comparing numeric Id inequalities (so Id=2 after Id=5 at the same timestamp emits!).
        if should_emit and run_max_ts ~= "" and entry.norm_ts == run_max_ts and has_seen(run_seen_at_max, entry.id, entry.sync_token) then
            should_emit = false
        elseif should_emit and run_max_ts == "" and entry.norm_ts == "" and has_seen(run_seen_at_max, entry.id, entry.sync_token) then
            should_emit = false
        end

        if should_emit then
            local item_key, dedup_key, version = make_item_identity(
                kind,
                realm_id,
                entry.id,
                entry.norm_ts ~= "" and entry.norm_ts or nil,
                entry.sync_token ~= "" and entry.sync_token or nil
            )
            local payload = shape_payload(kind, realm_id, entry.raw)
            local item: { [string]: any } = {
                item_key = item_key,
                dedup_key = dedup_key,
                op = "upsert",
                source_version = version,
                payload = payload,
            }
            if entry.norm_ts ~= "" then
                item.occurred_at = entry.norm_ts
            end
            items[#items + 1] = item
        end

        if entry.norm_ts ~= "" then
            if run_max_ts == "" or entry.norm_ts > run_max_ts then
                run_max_ts = entry.norm_ts
                run_seen_at_max = {}
                merge_seen_entry(run_seen_at_max, entry.id, entry.sync_token)
            elseif entry.norm_ts == run_max_ts then
                merge_seen_entry(run_seen_at_max, entry.id, entry.sync_token)
            end
        elseif run_max_ts == "" then
            merge_seen_entry(run_seen_at_max, entry.id, entry.sync_token)
        end
    end

    local has_more = #raw_rows >= limit
    local next_cursor: { [string]: any } = {}
    if has_more then
        -- A row updated during the scan moves to the end of the ordering and shifts
        -- every offset behind it. The next page therefore starts at the latest
        -- timestamp read; STARTPOSITION advances only while one second fills a page.
        if watermark_ts ~= "" then
            next_cursor.watermark_ts = watermark_ts
        end
        if next(wm_seen) ~= nil then
            next_cursor.seen_at_wm = wm_seen
        end
        local last_ts = #parsed > 0 and parsed[#parsed].norm_ts or ""
        if last_ts ~= "" and (query_where_ts == nil or M.format_qbo_where_timestamp(last_ts) > query_where_ts) then
            next_cursor.query_watermark = last_ts
            next_cursor.start_position = 1
        else
            if active_query_wm ~= "" then
                next_cursor.query_watermark = active_query_wm
            elseif backfill_since ~= nil then
                next_cursor.query_watermark = M.normalize_rfc3339nano_utc(backfill_since) or backfill_since
            end
            next_cursor.start_position = start_pos + #raw_rows
        end
        if run_max_ts ~= "" then
            next_cursor.scan_max_ts = run_max_ts
        end
        if next(run_seen_at_max) ~= nil then
            next_cursor.scan_seen_at_max = run_seen_at_max
        end
    else
        -- Scan complete: finalize watermark_ts and seen_at_wm, resetting start_position for next poll.
        local final_wm = watermark_ts
        local final_seen: { [string]: string } = {}
        if run_max_ts ~= "" and (final_wm == "" or run_max_ts > final_wm) then
            final_wm = run_max_ts
            for k, v in pairs(run_seen_at_max) do
                final_seen[k] = v
            end
        elseif run_max_ts == final_wm then
            for k, v in pairs(wm_seen) do
                final_seen[k] = v
            end
            for k, v in pairs(run_seen_at_max) do
                merge_seen_entry(final_seen, k, v)
            end
        else
            for k, v in pairs(wm_seen) do
                final_seen[k] = v
            end
        end
        if final_wm ~= "" then
            next_cursor.watermark_ts = final_wm
        end
        if next(final_seen) ~= nil then
            next_cursor.seen_at_wm = final_seen
        end
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

-- Reconcile key enumerator ordered strictly by immutable Id ASC using SELECT *
-- (QBO API v3 rejects dotted fields like MetaData.LastUpdatedTime in SELECT).
-- Reconcile deletes everything the listing omits, so backfill_since does not apply.
function M.pull_keys(kind: string, req: any, deps: any?): (any?, error?)
    local entity = SOURCE_ENTITIES[kind]
    if not entity then
        return data_failure("invalid_config", "Unknown QuickBooks source: " .. tostring(kind), false, "flow"), nil
    end

    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local start_pos = 1
    if cursor.start_position ~= nil then
        local sp = tonumber(cursor.start_position)
        if not sp or sp < 1 or sp ~= math.floor(sp) then
            return data_failure("invalid_config", "cursor.start_position must be a positive integer", false, "flow"), nil
        end
        start_pos = sp
    end

    local limit = clamp_limit(r.limit)
    local filters: { { field: string, op: string, value: any } } = {}
    if entity == "Customer" then
        filters[#filters + 1] = ANY_ACTIVE_STATE
    end

    local svc = d.service or M._service
    local res, err = svc.query_entity(conn_id, {
        entity = entity,
        filters = #filters > 0 and filters or nil,
        order_by = { field = "Id", dir = "ASC" },
        start_position = start_pos,
        max_results = limit,
    }, resolve_deadline(r))
    if err then
        return map_service_error(err)
    end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "list QuickBooks " .. kind .. " keys"), nil
    end

    local rt = res :: { [string]: any }
    local realm_id = tostring(rt.realm_id or "")
    local raw_rows = type(rt.rows) == "table" and (rt.rows :: { any }) or {}

    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, raw in ipairs(raw_rows) do
        if type(raw) == "table" then
            local rtbl = raw :: { [string]: any }
            local id = row_id_str(rtbl)
            if id ~= "" then
                local norm_ts = M.normalize_rfc3339nano_utc(row_updated_str(rtbl))
                local st = row_sync_token_str(rtbl)
                local item_key, dedup_key = make_item_identity(kind, realm_id, id, norm_ts, st ~= "" and st or nil)
                keys[#keys + 1] = {
                    item_key = item_key,
                    dedup_key = dedup_key,
                }
            end
        end
    end

    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)

    local has_more = #raw_rows >= limit
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { start_position = start_pos + #raw_rows } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_MS
    end
    return out, nil
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for Xero Accounting v2.0
-- (xero_invoices, xero_contacts, xero_payments).
--
-- Key invariants:
--   * Uses HTTP If-Modified-Since (1s granularity) + 1-based Xero page pagination
--   * Tracks a bounded deterministic seen_at_wm map { [id] = rfc3339nano } at the
--     watermark second across multi-page sweeps so same-second ties are NEVER
--     dropped regardless of UUID order
--   * Parses both Xero /Date(ms+0000)/ and ISO-8601 UpdatedDateUTC into
--     fixed-width UTC RFC3339NANO source_version
--   * Passes capacity-scoped errors.RATE_LIMITED through as typed RPC errors
--   * Supports reconcile.pull_keys

local ctx = require("ctx")
local time = require("time")
local service = require("service")
local timestamp = require("timestamp")

local M = {}

local PAGE_SIZE = 100
local MAX_INTERNAL_PAGES = 5
local MAX_SEEN_AT_WM = 500
local EMPTY_PAGE_RETRY_AFTER_MS = 100

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function data_failure(code: string, message: string, retriable: boolean, scope: string, retry_after_ms: number?): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        auth_expired = (code == "auth_expired"),
        scope = scope,
    }
    if retry_after_ms ~= nil then
        err_obj.retry_after_ms = math.floor(retry_after_ms)
    end
    local out: { [string]: any } = {
        success = false,
        error = err_obj,
    }
    if retry_after_ms ~= nil then
        out.retry_after_ms = math.floor(retry_after_ms)
    end
    return out
end

local function failure_from_result(result: any, action: string): { [string]: any }
    local r = type(result) == "table" and (result :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "capacity", tonumber(r.retry_after_ms) or 1000)
    end
    if status == 401 then
        return data_failure("auth_expired", msg, false, "connection")
    end
    if status == 403 then
        return data_failure("permission_denied", msg, false, "flow")
    end
    if status == 404 then
        return data_failure("not_found", msg, false, "flow")
    end
    if r.error_code == "invalid_response" or r.error_kind == "invalid_response" then
        return data_failure("provider_unavailable", msg, true, "provider")
    end
    if status >= 500 or status == 0 then
        return data_failure("provider_unavailable", msg, true, "provider")
    end
    return data_failure("provider_error", msg, false, "provider")
end

local function is_deadline_elapsed(deadline: string?): boolean
    if type(deadline) ~= "string" or deadline == "" then return false end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then return false end
    return parsed:sub(time.now()):seconds() <= 0
end

local function load_seen_map(raw: any): { [string]: string }
    local out: { [string]: string } = {}
    if type(raw) ~= "table" then return out end
    for k, v in pairs(raw :: { [any]: any }) do
        if type(k) == "string" and k ~= "" and type(v) == "string" and v ~= "" then
            out[k] = v
        end
    end
    return out
end

-- Deterministically bounds seen_at_wm to MAX_SEEN_AT_WM entries sorted by item_id.
local function bound_seen_map(map: { [string]: string }): { [string]: string }
    local keys: { string } = {}
    for k, _ in pairs(map) do
        keys[#keys + 1] = k
    end
    if #keys <= MAX_SEEN_AT_WM then
        return map
    end
    table.sort(keys)
    local out: { [string]: string } = {}
    for i = 1, MAX_SEEN_AT_WM do
        local k = keys[i]
        out[k] = map[k]
    end
    return out
end

local function merge_seen_maps(a: { [string]: string }, b: { [string]: string }): { [string]: string }
    local merged: { [string]: string } = {}
    for k, v in pairs(a) do merged[k] = v end
    for k, v in pairs(b) do
        if not merged[k] or v > merged[k] then
            merged[k] = v
        end
    end
    return bound_seen_map(merged)
end

local function record_id_of(kind: string, row: { [string]: any }): string
    if kind == "invoices" then return trim(row.invoice_id) end
    if kind == "contacts" then return trim(row.contact_id) end
    return trim(row.payment_id)
end

local function entity_prefix(kind: string): string
    if kind == "invoices" then return "invoice" end
    if kind == "contacts" then return "contact" end
    return "payment"
end

local function build_item(kind: string, tenant_id: string, row: { [string]: any }, parsed_ts: any?): { [string]: any }
    local id = record_id_of(kind, row)
    local source_version = type(parsed_ts) == "table" and (parsed_ts :: { [string]: any }).rfc3339nano or "1970-01-01T00:00:00.000000000Z"
    local occurred_at = type(parsed_ts) == "table" and (parsed_ts :: { [string]: any }).rfc3339 or nil
    local key = "xero:" .. tenant_id .. ":" .. entity_prefix(kind) .. ":" .. id

    local payload: { [string]: any } = {
        provider = "xero",
        tenant_id = tenant_id,
    }
    for k, v in pairs(row) do
        if k ~= "updated_date_raw" then
            payload[k] = v
        end
    end

    local is_deleted = false
    if kind == "invoices" and row.status == "DELETED" then
        is_deleted = true
    elseif kind == "payments" and row.status == "DELETED" then
        is_deleted = true
    elseif kind == "contacts" and row.contact_status == "ARCHIVED" then
        is_deleted = false
    end

    local item: { [string]: any } = {
        item_key = key,
        dedup_key = key .. ":" .. source_version,
        op = is_deleted and "delete" or "upsert",
        source_version = source_version,
        payload = payload,
    }
    if occurred_at then
        item.occurred_at = occurred_at
    end
    return item
end

local function fetch_page(svc: any, kind: string, component_id: string, config: { [string]: any }, page: integer, modified_since: string?, deadline: string?): (any?, error?)
    if kind == "invoices" then
        return svc.list_invoices(component_id, {
            page = page,
            status = config.status,
            invoice_type = config.invoice_type,
            contact_id = config.contact_id,
            modified_since = modified_since,
        }, deadline)
    elseif kind == "contacts" then
        return svc.list_contacts(component_id, {
            page = page,
            include_archived = config.include_archived,
            is_customer = config.is_customer,
            is_supplier = config.is_supplier,
            modified_since = modified_since,
        }, deadline)
    else
        return svc.list_payments(component_id, {
            page = page,
            invoice_id = config.invoice_id,
            status = config.status,
            modified_since = modified_since,
        }, deadline)
    end
end

local function extract_rows(kind: string, res: { [string]: any }): { any }
    local raw = res[kind]
    if type(raw) == "table" then return raw :: { any } end
    return {}
end

function M.pull(kind: string, req: any, deps: any?): (any?, error?)
    if kind ~= "invoices" and kind ~= "contacts" and kind ~= "payments" then
        return data_failure("invalid_config", "Unsupported Xero pullable resource kind: " .. tostring(kind), false, "flow"), nil
    end

    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = trim(d.component_id)
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
    if component_id == "" then component_id = trim(r.component_id) end
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then
        return data_failure("invalid_config", "Xero connection_id is required", false, "flow"), nil
    end

    local backfill_sec: integer? = nil
    if config.backfill_since ~= nil and config.backfill_since ~= "" then
        local parsed_bf = timestamp.parse(config.backfill_since)
        if not parsed_bf then
            return data_failure("invalid_config", "config.backfill_since must be a valid RFC3339/ISO-8601 or Xero timestamp", false, "flow"), nil
        end
        backfill_sec = parsed_bf.sec
    end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local in_sweep = (tonumber(cursor.page) ~= nil)

    local page: integer = in_sweep and math.max(1, math.floor(tonumber(cursor.page) :: number)) or 1
    local prev_wm_sec: integer? = nil
    local prev_seen: { [string]: string } = {}
    local sweep_wm_sec: integer? = nil
    local sweep_seen: { [string]: string } = {}
    local active_since_sec: integer? = nil

    if in_sweep then
        if tonumber(cursor.prev_wm_sec) ~= nil then
            prev_wm_sec = math.floor(tonumber(cursor.prev_wm_sec) :: number)
        end
        prev_seen = load_seen_map(cursor.prev_seen_at_wm)
        if tonumber(cursor.sweep_wm_sec) ~= nil then
            sweep_wm_sec = math.floor(tonumber(cursor.sweep_wm_sec) :: number)
        end
        sweep_seen = load_seen_map(cursor.sweep_seen_at_wm)
        if tonumber(cursor.active_since_sec) ~= nil then
            active_since_sec = math.floor(tonumber(cursor.active_since_sec) :: number)
        end
    else
        if tonumber(cursor.wm_sec) ~= nil then
            prev_wm_sec = math.floor(tonumber(cursor.wm_sec) :: number)
        end
        prev_seen = load_seen_map(cursor.seen_at_wm)
        sweep_wm_sec = prev_wm_sec
        active_since_sec = prev_wm_sec or backfill_sec
    end

    local modified_since_iso: string? = nil
    if active_since_sec ~= nil then
        modified_since_iso = timestamp.from_unix_sec(active_since_sec).rfc3339
    end

    local items: { any } = {}
    local emitted_in_call: { [string]: boolean } = {}
    local has_more = false
    local next_page = page

    for _iter = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_failure("provider_unavailable", "Xero pull deadline elapsed", true, "provider"), nil
        end

        local res, s_err = fetch_page(svc, kind, component_id, config, next_page, modified_since_iso, deadline)
        if s_err then
            -- Pass capacity-scoped RATE_LIMITED through directly as a typed RPC error.
            if errors.is(s_err, errors.RATE_LIMITED) then
                return nil, s_err
            end
            if errors.is(s_err, errors.PERMISSION_DENIED) then
                return nil, s_err
            end
            if errors.is(s_err, errors.INVALID) then
                return data_failure("invalid_config", tostring(s_err), false, "flow"), nil
            end
            if errors.is(s_err, errors.NOT_FOUND) then
                return data_failure("not_found", tostring(s_err), false, "connection"), nil
            end
            return data_failure("provider_unavailable", tostring(s_err), true, "provider"), nil
        end

        if type(res) ~= "table" or res.success ~= true then
            return failure_from_result(res, "list Xero " .. kind), nil
        end

        local rt = res :: { [string]: any }
        local tenant_id = trim(rt.tenant_id)
        if tenant_id == "" then tenant_id = "unknown" end
        local rows = extract_rows(kind, rt)

        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local row = raw :: { [string]: any }
                local rec_id = record_id_of(kind, row)
                if rec_id ~= "" then
                    local parsed_ts = timestamp.parse(row.updated_date_raw or row.updated_date_utc)
                    local rec_sec: integer? = parsed_ts and parsed_ts.sec or nil
                    local rec_ver = parsed_ts and parsed_ts.rfc3339nano or "1970-01-01T00:00:00.000000000Z"

                    -- Update sweep high-water mark and bounded seen_at_wm map.
                    if rec_sec ~= nil then
                        if sweep_wm_sec == nil or rec_sec > sweep_wm_sec then
                            sweep_wm_sec = rec_sec
                            sweep_seen = { [rec_id] = rec_ver }
                        elseif rec_sec == sweep_wm_sec then
                            if not sweep_seen[rec_id] or rec_ver > sweep_seen[rec_id] then
                                sweep_seen[rec_id] = rec_ver
                            end
                        end
                    end

                    -- Skip records strictly older than backfill_since on initial backfill.
                    local before_backfill = (prev_wm_sec == nil and backfill_sec ~= nil and rec_sec ~= nil and rec_sec < backfill_sec)

                    -- Skip records already emitted in a previous sweep (same-second tie check by exact item_id + source_version).
                    local already_emitted = false
                    if prev_wm_sec ~= nil and rec_sec ~= nil then
                        if rec_sec < prev_wm_sec then
                            already_emitted = true
                        elseif rec_sec == prev_wm_sec then
                            local seen_ver = prev_seen[rec_id]
                            if seen_ver ~= nil and seen_ver >= rec_ver then
                                already_emitted = true
                            end
                        end
                    end

                    if not before_backfill and not already_emitted and not emitted_in_call[rec_id] then
                        items[#items + 1] = build_item(kind, tenant_id, row, parsed_ts)
                        emitted_in_call[rec_id] = true
                    end
                end
            end
        end

        local page_full = (#rows >= PAGE_SIZE) or (rt.has_more == true)
        if page_full then
            next_page = next_page + 1
            has_more = true
            if #items > 0 then
                break
            end
            -- All rows on this full page were filtered out (e.g. already emitted at wm_sec);
            -- continue scanning internally up to MAX_INTERNAL_PAGES.
        else
            has_more = false
            break
        end
    end

    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = {
            page = next_page,
            active_since_sec = active_since_sec,
            prev_wm_sec = prev_wm_sec,
            prev_seen_at_wm = bound_seen_map(prev_seen),
            sweep_wm_sec = sweep_wm_sec,
            sweep_seen_at_wm = bound_seen_map(sweep_seen),
        }
    else
        local final_wm = sweep_wm_sec or prev_wm_sec or backfill_sec
        local final_seen: { [string]: string } = {}
        if final_wm ~= nil then
            if prev_wm_sec ~= nil and final_wm == prev_wm_sec then
                final_seen = merge_seen_maps(prev_seen, sweep_seen)
            elseif sweep_wm_sec ~= nil and final_wm == sweep_wm_sec then
                final_seen = bound_seen_map(sweep_seen)
            end
        end
        next_cursor = {
            wm_sec = final_wm,
            seen_at_wm = final_seen,
        }
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

-- Full-key enumeration for Data Sync reconcile (reconcile.lua).
-- Runs a clean page-based sweep (never sending delta If-Modified-Since or
-- leaking delta watermark state) and strictly excludes deleted records
-- (op == "delete", e.g. Status == "DELETED" invoices/payments) so reconcile
-- sweeps deleted records cleanly instead of stamping them alive.
function M.pull_keys(kind: string, req: any, deps: any?): (any?, error?)
    if kind ~= "invoices" and kind ~= "contacts" and kind ~= "payments" then
        return data_failure("invalid_config", "Unsupported Xero pullable resource kind: " .. tostring(kind), false, "flow"), nil
    end

    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id = trim(d.component_id)
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
    if component_id == "" then component_id = trim(r.component_id) end
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then
        return data_failure("invalid_config", "Xero connection_id is required", false, "flow"), nil
    end

    local backfill_sec: integer? = nil
    if config.backfill_since ~= nil and config.backfill_since ~= "" then
        local parsed_bf = timestamp.parse(config.backfill_since)
        if not parsed_bf then
            return data_failure("invalid_config", "config.backfill_since must be a valid RFC3339/ISO-8601 or Xero timestamp", false, "flow"), nil
        end
        backfill_sec = parsed_bf.sec
    end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = r.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local next_page: integer = (tonumber(cursor.page) ~= nil)
        and math.max(1, math.floor(tonumber(cursor.page) :: number))
        or 1

    local keys: { any } = {}
    local emitted: { [string]: boolean } = {}
    local has_more = false

    for _iter = 1, MAX_INTERNAL_PAGES do
        if is_deadline_elapsed(deadline) then
            return data_failure("provider_unavailable", "Xero reconcile pull_keys deadline elapsed", true, "provider"), nil
        end

        -- Full-key reconcile sweep: pass modified_since = nil (never leak delta watermark).
        local res, s_err = fetch_page(svc, kind, component_id, config, next_page, nil, deadline)
        if s_err then
            if errors.is(s_err, errors.RATE_LIMITED) then
                return nil, s_err
            end
            if errors.is(s_err, errors.PERMISSION_DENIED) then
                return nil, s_err
            end
            if errors.is(s_err, errors.INVALID) then
                return data_failure("invalid_config", tostring(s_err), false, "flow"), nil
            end
            if errors.is(s_err, errors.NOT_FOUND) then
                return data_failure("not_found", tostring(s_err), false, "connection"), nil
            end
            return data_failure("provider_unavailable", tostring(s_err), true, "provider"), nil
        end

        if type(res) ~= "table" or res.success ~= true then
            return failure_from_result(res, "list Xero " .. kind .. " keys"), nil
        end

        local rt = res :: { [string]: any }
        local tenant_id = trim(rt.tenant_id)
        if tenant_id == "" then tenant_id = "unknown" end
        local rows = extract_rows(kind, rt)

        for _, raw in ipairs(rows) do
            if type(raw) == "table" then
                local row = raw :: { [string]: any }
                local rec_id = record_id_of(kind, row)
                if rec_id ~= "" then
                    local parsed_ts = timestamp.parse(row.updated_date_raw or row.updated_date_utc)
                    local rec_sec: integer? = parsed_ts and parsed_ts.sec or nil
                    local before_backfill = (backfill_sec ~= nil and rec_sec ~= nil and rec_sec < backfill_sec)
                    local item = build_item(kind, tenant_id, row, parsed_ts)
                    -- Exclude deleted records (op == "delete") so reconcile sweeps them cleanly.
                    if not before_backfill and item.op ~= "delete" and not emitted[rec_id] then
                        keys[#keys + 1] = {
                            item_key = item.item_key,
                            dedup_key = item.item_key,
                        }
                        emitted[rec_id] = true
                    end
                end
            end
        end

        local page_full = (#rows >= PAGE_SIZE) or (rt.has_more == true)
        if page_full then
            next_page = next_page + 1
            has_more = true
            if #keys > 0 then
                break
            end
        else
            has_more = false
            break
        end
    end

    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { page = next_page } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

return M

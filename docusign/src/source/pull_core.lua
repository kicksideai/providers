-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementations for DocuSign envelopes and
-- templates. Supports from_date + start_position pagination, bounded
-- deterministic seen_at_wm tie tracking at lastModifiedDateTime second
-- granularity, fixed-width UTC RFC3339NANO source_version ordering,
-- reconcile.pull_keys, and capacity-scoped errors.RATE_LIMITED passthrough.

local ctx = require("ctx")
local time = require("time")
local service = require("service")

local M = {}

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100
local MAX_SEEN_AT_WM = 200
local EMPTY_PAGE_RETRY_AFTER_MS = 100
local DEFAULT_LOOKBACK_SECONDS = 30 * 24 * 60 * 60
local ALL_HISTORY_FROM_DATE = "2000-01-01T00:00:00Z"

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function is_capacity_error(err: any): boolean
    if type(err) ~= "userdata" or not errors.is(err, errors.RATE_LIMITED) then return false end
    local details = err.details and err:details() or nil
    return type(details) == "table" and details.scope == "capacity"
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
        err_obj.retry_after_ms = retry_after_ms
    end
    return {
        success = false,
        error = err_obj,
    }
end

local function failure_from_result(result: any, action: string): { [string]: any }
    local r = type(result) == "table" and (result :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = action .. ": " .. tostring(r.error or "request failed")
    if r.error_kind == "rate_limited" or status == 429 then
        return data_failure("rate_limited", msg, true, "provider", tonumber(r.retry_after_ms))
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

local function map_service_error(err: error): (any?, error?)
    -- Pass capacity-scoped RATE_LIMITED through as typed RPC error so the
    -- automation engine enforces shared connection capacity backpressure.
    if is_capacity_error(err) then
        return nil, err
    end
    if errors.is(err, errors.PERMISSION_DENIED) then
        local details = (err :: any).details and (err :: any):details() or nil
        if type(details) == "table" and details.code == "needs_reauth" then
            return data_failure("auth_expired", tostring(err), false, "connection"), nil
        end
        return nil, err
    end
    if errors.is(err, errors.INVALID) then
        return data_failure("invalid_config", tostring(err), false, "flow"), nil
    end
    if errors.is(err, errors.NOT_FOUND) then
        return data_failure("not_found", tostring(err), false, "connection"), nil
    end
    if errors.is(err, errors.RATE_LIMITED) then
        local details = (err :: any).details and (err :: any):details() or nil
        local delay = type(details) == "table" and tonumber(details.retry_after_ms) or nil
        return data_failure("rate_limited", tostring(err), true, "provider", delay), nil
    end
    return data_failure("provider_unavailable", tostring(err), true, "provider"), nil
end

-- Normalizes an RFC3339/RFC3339Nano timestamp into:
--   1. Fixed-width 30-char UTC RFC3339NANO ("YYYY-MM-DDTHH:MM:SS.NNNNNNNNNZ")
--      for strict bytewise-monotonic source_version comparison
--   2. Truncated UTC second string ("YYYY-MM-DDTHH:MM:SSZ") for watermark/tie tracking
function M.normalize_timestamp(raw: any): (string?, string?)
    if type(raw) ~= "string" then return nil, nil end
    local s = trim(raw)
    if s == "" then return nil, nil end

    -- Extract fractional digits manually before parsing so precision is never lost
    -- and always padded/truncated to exactly 9 digits.
    local frac_digits = s:match("%.(%d+)[Zz%+%-]") or ""
    if #frac_digits > 9 then
        frac_digits = frac_digits:sub(1, 9)
    elseif #frac_digits < 9 then
        frac_digits = frac_digits .. string.rep("0", 9 - #frac_digits)
    end

    local parsed, p_err = time.parse(time.RFC3339NANO, s)
    if p_err or not parsed then
        parsed, p_err = time.parse(time.RFC3339, s)
    end
    if p_err or not parsed then
        return nil, nil
    end

    local utc = parsed:utc()
    local sec_str = utc:format(time.RFC3339)
    -- Strip trailing Z to attach exact 9-digit fractional seconds
    local prefix = sec_str:gsub("Z$", "")
    return prefix .. "." .. frac_digits .. "Z", sec_str
end

local function is_deadline_elapsed(deadline: string?): boolean
    if type(deadline) ~= "string" or deadline == "" then return false end
    local parsed, err = time.parse(time.RFC3339, deadline)
    if err or not parsed then return false end
    return parsed:sub(time.now()):seconds() <= 0
end

-- Bounded deterministic seen_at_wm encoder: sorts keys lexicographically and
-- retains at most MAX_SEEN_AT_WM entries so cursor size stays strictly bounded.
local function encode_seen_at_wm(seen: { [string]: string }?): { [string]: string }?
    if type(seen) ~= "table" then return nil end
    local keys: { string } = {}
    for k, v in pairs(seen :: { [string]: any }) do
        if type(k) == "string" and k ~= "" and type(v) == "string" and v ~= "" then
            keys[#keys + 1] = k
        end
    end
    if #keys == 0 then return nil end
    table.sort(keys)
    local out: { [string]: string } = {}
    local start_idx = math.max(1, #keys - MAX_SEEN_AT_WM + 1)
    for i = start_idx, #keys do
        local k = keys[i]
        out[k] = (seen :: { [string]: string })[k]
    end
    return out
end

local function copy_seen(raw: any): { [string]: string }
    local out: { [string]: string } = {}
    if type(raw) ~= "table" then return out end
    for k, v in pairs(raw :: { [string]: any }) do
        if type(k) == "string" and k ~= "" and type(v) == "string" and v ~= "" then
            out[k] = v
        end
    end
    return out
end

function M.envelope_item_from(env: { [string]: any }, account_id: string): { [string]: any }
    local eid = trim(env.envelope_id)
    local status = trim(env.status)
    if status == "" then status = "unknown" end
    local raw_ts = env.last_modified_date_time or env.status_changed_date_time or env.sent_date_time or env.created_date_time
    local nano_ver, sec_ts = M.normalize_timestamp(raw_ts)
    local version = nano_ver or "1970-01-01T00:00:00.000000000Z"
    local occurred = sec_ts
    local key = "docusign:envelope:" .. account_id .. ":" .. eid
    return {
        item_key = key,
        dedup_key = key .. ":" .. version .. ":" .. status,
        op = "upsert",
        source_version = version,
        occurred_at = occurred,
        payload = {
            provider = "docusign",
            account_id = account_id,
            envelope_id = eid,
            status = env.status,
            email_subject = env.email_subject,
            created_date_time = env.created_date_time,
            sent_date_time = env.sent_date_time,
            delivered_date_time = env.delivered_date_time,
            completed_date_time = env.completed_date_time,
            voided_date_time = env.voided_date_time,
            voided_reason = env.voided_reason,
            status_changed_date_time = env.status_changed_date_time,
            last_modified_date_time = env.last_modified_date_time,
            sender_name = env.sender_name,
            sender_email = env.sender_email,
        },
    }
end

function M.template_item_from(tpl: { [string]: any }, account_id: string): { [string]: any }
    local tid = trim(tpl.template_id)
    local raw_ts = tpl.last_modified or tpl.created
    local nano_ver, sec_ts = M.normalize_timestamp(raw_ts)
    local version = nano_ver or "1970-01-01T00:00:00.000000000Z"
    local key = "docusign:template:" .. account_id .. ":" .. tid
    return {
        item_key = key,
        dedup_key = key .. ":" .. version,
        op = "upsert",
        source_version = version,
        occurred_at = sec_ts,
        payload = {
            provider = "docusign",
            account_id = account_id,
            template_id = tid,
            name = tpl.name,
            description = tpl.description,
            shared = tpl.shared,
            folder_id = tpl.folder_id,
            folder_name = tpl.folder_name,
            created = tpl.created,
            last_modified = tpl.last_modified,
            page_count = tpl.page_count,
            owner_name = tpl.owner_name,
            owner_email = tpl.owner_email,
            email_subject = tpl.email_subject,
        },
    }
end

local function resolve_component_and_deadline(req: { [string]: any }, config: { [string]: any }, deps: { [string]: any }): (string?, string?)
    local component_id = trim(deps.component_id)
    if component_id == "" then component_id = trim(ctx.get("component_id")) end
    if component_id == "" then component_id = trim(req.component_id) end
    if component_id == "" then component_id = trim(config.connection_id) end
    if component_id == "" then return nil, nil end

    local deadline_raw = ctx.get("deadline")
    if type(deadline_raw) ~= "string" or deadline_raw == "" then
        deadline_raw = req.deadline
    end
    local deadline: string? = (type(deadline_raw) == "string" and deadline_raw ~= "") and deadline_raw or nil
    return component_id, deadline
end

function M.pull_envelopes(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id, deadline = resolve_component_and_deadline(r, config, d)
    if not component_id then
        return data_failure("invalid_config", "DocuSign connection_id is required", false, "flow"), nil
    end
    if is_deadline_elapsed(deadline) then
        return data_failure("provider_unavailable", "DocuSign pull deadline elapsed", true, "provider"), nil
    end

    local limit = math.floor(tonumber(r.limit) or DEFAULT_LIMIT)
    if limit < 1 then limit = 1 end
    if limit > MAX_LIMIT then limit = MAX_LIMIT end

    local status_filter: string? = nil
    if config.status ~= nil then
        if type(config.status) ~= "string" or trim(config.status) == "" then
            return data_failure("invalid_config", "config.status must be a non-empty string", false, "flow"), nil
        end
        status_filter = trim(config.status)
    end

    local folder_filter: string? = nil
    if config.folder_ids ~= nil then
        if type(config.folder_ids) ~= "string" or trim(config.folder_ids) == "" then
            return data_failure("invalid_config", "config.folder_ids must be a non-empty string", false, "flow"), nil
        end
        folder_filter = trim(config.folder_ids)
    end

    local backfill_sec: string? = nil
    if config.backfill_since ~= nil then
        if type(config.backfill_since) ~= "string" or trim(config.backfill_since) == "" then
            return data_failure("invalid_config", "config.backfill_since must be a valid RFC3339 timestamp", false, "flow"), nil
        end
        local _, sec = M.normalize_timestamp(config.backfill_since)
        if not sec then
            return data_failure("invalid_config", "config.backfill_since must be a valid RFC3339 timestamp", false, "flow"), nil
        end
        backfill_sec = sec
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local start_position = tonumber(cursor.start_position)
    if start_position ~= nil then
        start_position = math.max(0, math.floor(start_position))
    end
    local wm_sec: string? = type(cursor.wm_sec) == "string" and cursor.wm_sec ~= "" and cursor.wm_sec or nil
    local seen_at_wm = copy_seen(cursor.seen_at_wm)

    -- Keep from_date stable across paginated pages of one poll; on a fresh poll
    -- resume from wm_sec (inclusive at second granularity, deduped via seen_at_wm).
    local from_date: string
    if start_position ~= nil and type(cursor.page_from_date) == "string" and cursor.page_from_date ~= "" then
        from_date = cursor.page_from_date
    elseif wm_sec then
        from_date = wm_sec
    elseif backfill_sec then
        from_date = backfill_sec
    else
        local lookback = time.unix(math.max(0, time.now():unix() - DEFAULT_LOOKBACK_SECONDS), 0):utc():format(time.RFC3339)
        from_date = lookback
    end

    local res, s_err = svc.list_envelopes(component_id, {
        from_date = from_date,
        status = status_filter,
        folder_ids = folder_filter,
        count = limit,
        start_position = start_position or 0,
        order = "asc",
        order_by = "last_modified",
    }, deadline)

    if s_err then
        return map_service_error(s_err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_result(res, "list DocuSign envelopes"), nil
    end

    local account_id = trim(res.account_id)
    if account_id == "" then account_id = "default" end
    local rows = type(res.envelopes) == "table" and (res.envelopes :: { any }) or {}

    local next_wm_sec = wm_sec
    local next_seen = copy_seen(seen_at_wm)
    local items: { any } = {}

    for _, raw in ipairs(rows) do
        if type(raw) == "table" then
            local env = raw :: { [string]: any }
            local eid = trim(env.envelope_id)
            if eid ~= "" then
                local raw_ts = env.last_modified_date_time or env.status_changed_date_time or env.sent_date_time or env.created_date_time
                local nano_ver, mod_sec = M.normalize_timestamp(raw_ts)
                local ver = nano_ver or "1970-01-01T00:00:00.000000000Z"
                local status = trim(env.status)
                local fp = ver .. ":" .. (status ~= "" and status or "unknown")

                local skip = false
                if wm_sec and mod_sec then
                    if mod_sec < wm_sec then
                        skip = true
                    elseif mod_sec == wm_sec and seen_at_wm[eid] == fp then
                        skip = true
                    end
                end

                if mod_sec then
                    if not next_wm_sec or mod_sec > next_wm_sec then
                        next_wm_sec = mod_sec
                        next_seen = { [eid] = fp }
                    elseif mod_sec == next_wm_sec then
                        next_seen[eid] = fp
                    end
                end

                if not skip then
                    items[#items + 1] = M.envelope_item_from(env, account_id)
                end
            end
        end
    end

    local next_start = tonumber(res.next_start_position)
    local has_more = next_start ~= nil and next_start > (start_position or 0)
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = {
            start_position = math.floor(next_start :: number),
            page_from_date = from_date,
            wm_sec = next_wm_sec,
            seen_at_wm = encode_seen_at_wm(next_seen),
        }
    else
        next_cursor = {
            wm_sec = next_wm_sec or from_date,
            seen_at_wm = encode_seen_at_wm(next_seen),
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

function M.pull_templates(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id, deadline = resolve_component_and_deadline(r, config, d)
    if not component_id then
        return data_failure("invalid_config", "DocuSign connection_id is required", false, "flow"), nil
    end
    if is_deadline_elapsed(deadline) then
        return data_failure("provider_unavailable", "DocuSign pull deadline elapsed", true, "provider"), nil
    end

    local limit = math.floor(tonumber(r.limit) or DEFAULT_LIMIT)
    if limit < 1 then limit = 1 end
    if limit > MAX_LIMIT then limit = MAX_LIMIT end

    local folder_filter: string? = nil
    if config.folder_ids ~= nil then
        if type(config.folder_ids) ~= "string" or trim(config.folder_ids) == "" then
            return data_failure("invalid_config", "config.folder_ids must be a non-empty string", false, "flow"), nil
        end
        folder_filter = trim(config.folder_ids)
    end
    local search_filter: string? = nil
    if config.search_text ~= nil then
        if type(config.search_text) ~= "string" or trim(config.search_text) == "" then
            return data_failure("invalid_config", "config.search_text must be a non-empty string", false, "flow"), nil
        end
        search_filter = trim(config.search_text)
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local start_position = tonumber(cursor.start_position)
    if start_position ~= nil then
        start_position = math.max(0, math.floor(start_position))
    else
        start_position = 0
    end
    local pass_key = type(cursor.pass_key) == "string" and cursor.pass_key ~= "" and cursor.pass_key
        or ("templates:" .. tostring(time.now():unix_nano()))

    local res, s_err = svc.list_templates(component_id, {
        folder_ids = folder_filter,
        search_text = search_filter,
        count = limit,
        start_position = start_position,
        order = "asc",
        order_by = "name",
    }, deadline)

    if s_err then
        return map_service_error(s_err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_result(res, "list DocuSign templates"), nil
    end

    local account_id = trim(res.account_id)
    if account_id == "" then account_id = "default" end
    local rows = type(res.templates) == "table" and (res.templates :: { any }) or {}
    local items: { any } = {}
    for _, raw in ipairs(rows) do
        if type(raw) == "table" then
            local tpl = raw :: { [string]: any }
            if trim(tpl.template_id) ~= "" then
                items[#items + 1] = M.template_item_from(tpl, account_id)
            end
        end
    end

    local next_start = tonumber(res.next_start_position)
    local has_more = next_start ~= nil and next_start > start_position
    local next_cursor: { [string]: any }
    if has_more then
        next_cursor = {
            start_position = math.floor(next_start :: number),
            pass_key = pass_key,
        }
    else
        next_cursor = {}
    end

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = {
            mode = "complete",
            pass_key = pass_key,
            scope_key = "global",
            final = not has_more,
        },
    }
    if has_more and #items == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

local function to_keys_page(page: any?, pull_err: error?): (any?, error?)
    if pull_err then return nil, pull_err end
    if type(page) ~= "table" or page.success ~= true then return page, nil end
    local keys: { any } = {}
    for _, item in ipairs(type(page.items) == "table" and (page.items :: { any }) or {}) do
        if type(item) == "table" then
            local it = item :: { [string]: any }
            keys[#keys + 1] = {
                item_key = it.item_key,
                dedup_key = it.dedup_key,
            }
        end
    end
    page.items = nil
    page.keys = keys
    return page, nil
end

-- Reconcile deletes every envelope this listing omits: it applies no filter and
-- pages by creation time, which never changes.
function M.pull_envelopes_keys(req: any, _opts: any?, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.service or service
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local component_id, deadline = resolve_component_and_deadline(r, config, d)
    if not component_id then
        return data_failure("invalid_config", "DocuSign connection_id is required", false, "flow"), nil
    end
    if is_deadline_elapsed(deadline) then
        return data_failure("provider_unavailable", "DocuSign pull deadline elapsed", true, "provider"), nil
    end

    local limit = math.floor(tonumber(r.limit) or DEFAULT_LIMIT)
    if limit < 1 then limit = 1 end
    if limit > MAX_LIMIT then limit = MAX_LIMIT end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local start_position = math.max(0, math.floor(tonumber(cursor.start_position) or 0))

    local res, s_err = svc.list_envelopes(component_id, {
        from_date = ALL_HISTORY_FROM_DATE,
        count = limit,
        start_position = start_position,
        order = "asc",
        order_by = "created",
    }, deadline)
    if s_err then
        return map_service_error(s_err)
    end
    if type(res) ~= "table" or res.success ~= true then
        return failure_from_result(res, "list DocuSign envelope keys"), nil
    end

    local account_id = trim(res.account_id)
    if account_id == "" then account_id = "default" end
    local keys: { any } = {}
    for _, raw in ipairs(type(res.envelopes) == "table" and (res.envelopes :: { any }) or {}) do
        if type(raw) == "table" and trim((raw :: { [string]: any }).envelope_id) ~= "" then
            local item = M.envelope_item_from(raw :: { [string]: any }, account_id)
            keys[#keys + 1] = { item_key = item.item_key, dedup_key = item.dedup_key }
        end
    end

    local next_start = tonumber(res.next_start_position)
    local has_more = next_start ~= nil and next_start > start_position
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { start_position = math.floor(next_start :: number) } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then
        out.retry_after_ms = EMPTY_PAGE_RETRY_AFTER_MS
    end
    return out, nil
end

function M.pull_templates_keys(req: any, opts: any?, deps: any?): (any?, error?)
    local page, err = M.pull_templates(req, opts, deps)
    return to_keys_page(page, err)
end

return M

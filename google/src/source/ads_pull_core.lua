-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable and reconcile.pull_keys implementation for
-- Google Ads sources inside kickside.google:
--   1. google_ads_campaigns (complete paginated pass + deterministic fingerprint + reconcile.pull_keys)
--   2. google_ads_campaign_daily_metrics (incremental segments.date watermark + 3-day trailing
--      attribution lookback + bounded <= 256 KiB cursor with compact 12-hex fingerprints)
--   3. google_ads_ad_groups (complete paginated pass + deterministic fingerprint + reconcile.pull_keys)

local ctx = require("ctx")
local hash = require("hash")
local json = require("json")
local time = require("time")
local ads = require("ads")
local ads_gaql = require("ads_gaql")

local M = {}
M._ads = ads
M._ctx = ctx

M.ATTRIBUTION_LOOKBACK_DAYS = 3
M.DEFAULT_BACKFILL_DAYS = 30
-- Hard encoded JSON byte cap on emitted cursor (<= 256 KiB).
-- Compact 12-hex-char (48-bit) fingerprints keep lookback state compact and
-- deterministic with zero self-bricking across 10,000-row pages.
M.MAX_CURSOR_BYTES = 256 * 1024
local MAX_STORED_FINGERPRINTS = 8000
local MAX_PARSE_FINGERPRINTS = 50000
local EMPTY_PAGE_RETRY_MS = 250

function M._today_utc(): string
    return time.now():utc():format("2006-01-02")
end

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function sha256_hex(input: string): string
    local digest, err = hash.sha256(input)
    if err or type(digest) ~= "string" or digest == "" then
        error("hash.sha256 failed: " .. tostring(err))
    end
    return digest
end

local function is_leap_year(y: number): boolean
    return (y % 4 == 0 and y % 100 ~= 0) or (y % 400 == 0)
end

local function days_in_month(y: number, m: number): number
    local dim: { number } = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    if m == 2 and is_leap_year(y) then return 29 end
    return dim[m] or 31
end

function M.subtract_days(date_str: string, days: number): string
    local y_s, m_s, d_s = date_str:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    local y = tonumber(y_s) or 2026
    local m = tonumber(m_s) or 1
    local d = tonumber(d_s) or 1
    local rem = math.max(0, math.floor(days))
    while rem > 0 do
        if d > rem then
            d = d - rem
            rem = 0
        else
            rem = rem - d
            m = m - 1
            if m < 1 then
                m = 12
                y = y - 1
            end
            d = days_in_month(y, m)
        end
    end
    return string.format("%04d-%02d-%02d", y, m, d)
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
    local msg = action .. ": " .. tostring(r.error or "Google Ads request failed")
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

local function map_service_error(err: error): (any?, error?)
    if errors.is(err, errors.RATE_LIMITED) then
        local det = err:details()
        if type(det) == "table" and (det :: { [string]: any }).scope == "capacity" then
            return nil, err
        end
        return data_failure("rate_limited", tostring(err), true, "provider"), nil
    end
    if errors.is(err, errors.PERMISSION_DENIED) then
        local det = err:details()
        if type(det) == "table" then
            local code = (det :: { [string]: any }).code
            local reason = (det :: { [string]: any }).reason
            if code == "needs_reauth" or code == "google_ads_scope_required" then
                return data_failure("auth_expired", tostring(err), false, "connection"), nil
            end
            if reason == "customer_id_not_allowed" then
                return data_failure("permission_denied", tostring(err), false, "flow"), nil
            end
        end
        return nil, err
    end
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

local function resolve_optional_customer_id(config: { [string]: any }): (string?, { [string]: any }?)
    if config.customer_id == nil then return nil, nil end
    if type(config.customer_id) == "string" and trim(config.customer_id) == "" then return nil, nil end
    local cid, err = ads_gaql.validate_customer_id(config.customer_id, "config.customer_id")
    if not cid then
        return nil, data_failure("invalid_config", tostring(err), false, "flow")
    end
    return cid, nil
end

local function num_or_zero(v: any): number
    if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then return v end
    if type(v) == "string" then
        local n = tonumber(v)
        if n and n == n and n ~= math.huge and n ~= -math.huge then return n end
    end
    return 0
end

local function shape_campaign_row(customer_id: string, raw: any): ({ [string]: any }?, string?, string?)
    if type(raw) ~= "table" then return nil, nil, nil end
    local rt = raw :: { [string]: any }
    local c = type(rt.campaign) == "table" and (rt.campaign :: { [string]: any }) or nil
    if not c then return nil, nil, nil end
    local cid = ads_gaql.format_int64(c.id)
    if not cid or cid == "" then return nil, nil, nil end
    local b = type(rt.campaignBudget) == "table" and (rt.campaignBudget :: { [string]: any }) or {}
    local budget_rn = type(b.resourceName) == "string" and b.resourceName
        or (type(c.campaignBudget) == "string" and c.campaignBudget or nil)
    local budget_id = ads_gaql.format_int64(b.id)
    if not budget_id and type(budget_rn) == "string" then
        budget_id = budget_rn:match("/campaignBudgets/([0-9]+)$")
    end
    local daily_micros = ads_gaql.format_int64(b.amountMicros)
    local payload: { [string]: any } = {
        provider = "google",
        resource = "google_ads_campaigns",
        customer_id = customer_id,
        campaign_id = cid,
        resource_name = type(c.resourceName) == "string" and c.resourceName or ("customers/" .. customer_id .. "/campaigns/" .. cid),
        name = type(c.name) == "string" and c.name or nil,
        status = type(c.status) == "string" and c.status or nil,
        advertising_channel_type = type(c.advertisingChannelType) == "string" and c.advertisingChannelType or nil,
        bidding_strategy_type = type(c.biddingStrategyType) == "string" and c.biddingStrategyType or nil,
        start_date_time = type(c.startDateTime) == "string" and c.startDateTime or nil,
        end_date_time = type(c.endDateTime) == "string" and c.endDateTime or nil,
        campaign_budget_id = budget_id,
        campaign_budget_resource_name = budget_rn,
        campaign_budget_name = type(b.name) == "string" and b.name or nil,
        daily_budget_micros = daily_micros,
        budget_delivery_method = type(b.deliveryMethod) == "string" and b.deliveryMethod or nil,
    }
    local fp_src = table.concat({
        tostring(payload.status or ""),
        tostring(payload.name or ""),
        tostring(payload.advertising_channel_type or ""),
        tostring(payload.bidding_strategy_type or ""),
        tostring(payload.campaign_budget_id or ""),
        tostring(payload.daily_budget_micros or ""),
        tostring(payload.start_date_time or ""),
        tostring(payload.end_date_time or ""),
    }, "|")
    return payload, cid, sha256_hex(fp_src)
end

local function shape_ad_group_row(customer_id: string, raw: any): ({ [string]: any }?, string?, string?)
    if type(raw) ~= "table" then return nil, nil, nil end
    local rt = raw :: { [string]: any }
    local ag = type(rt.adGroup) == "table" and (rt.adGroup :: { [string]: any }) or nil
    if not ag then return nil, nil, nil end
    local agid = ads_gaql.format_int64(ag.id)
    if not agid or agid == "" then return nil, nil, nil end
    local c = type(rt.campaign) == "table" and (rt.campaign :: { [string]: any }) or {}
    local payload: { [string]: any } = {
        provider = "google",
        resource = "google_ads_ad_groups",
        customer_id = customer_id,
        ad_group_id = agid,
        resource_name = type(ag.resourceName) == "string" and ag.resourceName or ("customers/" .. customer_id .. "/adGroups/" .. agid),
        name = type(ag.name) == "string" and ag.name or nil,
        status = type(ag.status) == "string" and ag.status or nil,
        type = type(ag.type) == "string" and ag.type or nil,
        cpc_bid_micros = ads_gaql.format_int64(ag.cpcBidMicros),
        cpm_bid_micros = ads_gaql.format_int64(ag.cpmBidMicros),
        target_cpa_micros = ads_gaql.format_int64(ag.targetCpaMicros),
        campaign_id = ads_gaql.format_int64(c.id),
        campaign_name = type(c.name) == "string" and c.name or nil,
        campaign_status = type(c.status) == "string" and c.status or nil,
    }
    local fp_src = table.concat({
        tostring(payload.status or ""),
        tostring(payload.name or ""),
        tostring(payload.type or ""),
        tostring(payload.cpc_bid_micros or ""),
        tostring(payload.cpm_bid_micros or ""),
        tostring(payload.target_cpa_micros or ""),
        tostring(payload.campaign_id or ""),
    }, "|")
    return payload, agid, sha256_hex(fp_src)
end

local function shape_metric_row(customer_id: string, raw: any): ({ [string]: any }?, string?, string?, string?)
    if type(raw) ~= "table" then return nil, nil, nil, nil end
    local rt = raw :: { [string]: any }
    local c = type(rt.campaign) == "table" and (rt.campaign :: { [string]: any }) or nil
    local s = type(rt.segments) == "table" and (rt.segments :: { [string]: any }) or {}
    local m = type(rt.metrics) == "table" and (rt.metrics :: { [string]: any }) or {}
    if not c then return nil, nil, nil, nil end
    local cid = ads_gaql.format_int64(c.id)
    local date = type(s.date) == "string" and trim(s.date) or ""
    if not cid or cid == "" or date == "" then return nil, nil, nil, nil end

    local impressions = ads_gaql.format_int64(m.impressions) or "0"
    local clicks = ads_gaql.format_int64(m.clicks) or "0"
    local cost_micros = ads_gaql.format_int64(m.costMicros) or "0"
    local interactions = ads_gaql.format_int64(m.interactions) or "0"
    local conversions = num_or_zero(m.conversions)
    local conversions_value = num_or_zero(m.conversionsValue)
    local ctr = num_or_zero(m.ctr)
    local avg_cpc = ads_gaql.format_int64(m.averageCpc) or string.format("%.0f", num_or_zero(m.averageCpc))

    local payload: { [string]: any } = {
        provider = "google",
        resource = "google_ads_campaign_daily_metrics",
        customer_id = customer_id,
        campaign_id = cid,
        campaign_resource_name = type(c.resourceName) == "string" and c.resourceName or nil,
        campaign_name = type(c.name) == "string" and c.name or nil,
        campaign_status = type(c.status) == "string" and c.status or nil,
        advertising_channel_type = type(c.advertisingChannelType) == "string" and c.advertisingChannelType or nil,
        date = date,
        impressions = impressions,
        clicks = clicks,
        cost_micros = cost_micros,
        interactions = interactions,
        conversions = conversions,
        conversions_value = conversions_value,
        ctr = ctr,
        average_cpc_micros = avg_cpc,
    }
    local fp_src = table.concat({
        impressions,
        clicks,
        cost_micros,
        interactions,
        string.format("%.6f", conversions),
        string.format("%.6f", conversions_value),
        string.format("%.6f", ctr),
        avg_cpc,
        tostring(payload.campaign_status or ""),
    }, "|")
    return payload, cid, date, sha256_hex(fp_src)
end

local function parse_page_token(cursor: { [string]: any }): (string?, { [string]: any }?)
    if cursor.page_token == nil then return nil, nil end
    if type(cursor.page_token) ~= "string" then
        return nil, data_failure("invalid_config", "cursor.page_token must be a string", false, "flow")
    end
    local tok = trim(cursor.page_token)
    return tok ~= "" and tok or nil, nil
end

-- ─── 1. google_ads_campaigns ────────────────────────────────────────────

function M.pull_campaigns(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cfg_customer_id, cust_fail = resolve_optional_customer_id(config)
    if cust_fail then return cust_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page_token, pt_fail = parse_page_token(cursor)
    if pt_fail then return pt_fail, nil end

    local query, q_err = ads_gaql.build_list_campaigns_query({ include_removed = false, omit_limit = true })
    if not query then return data_failure("invalid_config", tostring(q_err), false, "flow"), nil end

    local svc = d.ads or M._ads
    local res, err = svc.search_raw(conn_id, cfg_customer_id, query :: string, page_token, resolve_deadline(r))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "pull Google Ads campaigns"), nil
    end

    local rt = res :: { [string]: any }
    local customer_id = tostring(rt.customer_id or "")
    local rows = type(rt.results) == "table" and (rt.results :: { any }) or {}
    local next_tok = type(rt.next_page_token) == "string" and rt.next_page_token ~= "" and rt.next_page_token or nil

    local items: { any } = {}
    for _, raw in ipairs(rows) do
        local payload, camp_id, version = shape_campaign_row(customer_id, raw)
        if payload and camp_id and version then
            local item_key = "google_ads:" .. customer_id .. ":campaigns:" .. (camp_id :: string)
            items[#items + 1] = {
                item_key = item_key,
                dedup_key = item_key .. ":" .. (version :: string),
                op = "upsert",
                source_version = version,
                payload = payload,
            }
        end
    end

    local has_more = next_tok ~= nil
    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = has_more and { page_token = next_tok } or {},
        has_more = has_more,
        coverage = { mode = "full" },
    }
    if has_more and #items == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

function M.pull_campaigns_keys(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cfg_customer_id, cust_fail = resolve_optional_customer_id(config)
    if cust_fail then return cust_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page_token, pt_fail = parse_page_token(cursor)
    if pt_fail then return pt_fail, nil end

    local query, q_err = ads_gaql.build_list_campaigns_query({ include_removed = false, omit_limit = true })
    if not query then return data_failure("invalid_config", tostring(q_err), false, "flow"), nil end

    local svc = d.ads or M._ads
    local res, err = svc.search_raw(conn_id, cfg_customer_id, query :: string, page_token, resolve_deadline(r))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "list Google Ads campaigns keys"), nil
    end

    local rt = res :: { [string]: any }
    local customer_id = tostring(rt.customer_id or "")
    local rows = type(rt.results) == "table" and (rt.results :: { any }) or {}
    local next_tok = type(rt.next_page_token) == "string" and rt.next_page_token ~= "" and rt.next_page_token or nil

    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, raw in ipairs(rows) do
        local payload, camp_id, version = shape_campaign_row(customer_id, raw)
        if payload and camp_id and version then
            local item_key = "google_ads:" .. customer_id .. ":campaigns:" .. (camp_id :: string)
            keys[#keys + 1] = {
                item_key = item_key,
                dedup_key = item_key .. ":" .. (version :: string),
            }
        end
    end

    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)

    local has_more = next_tok ~= nil
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { page_token = next_tok } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

-- ─── 2. google_ads_campaign_daily_metrics ───────────────────────────────

local function parse_fingerprint_map(raw: any, label: string): ({ [string]: string }?, string?)
    local out: { [string]: string } = {}
    if raw == nil then return out, nil end
    if type(raw) ~= "table" then
        return nil, label .. " must be an object mapping '<YYYY-MM-DD>:<campaign_id>' to version hash"
    end
    local count = 0
    for k, v in pairs(raw :: { [any]: any }) do
        count = count + 1
        if count > MAX_PARSE_FINGERPRINTS then
            return nil, label .. " exceeds maximum size of " .. tostring(MAX_PARSE_FINGERPRINTS)
        end
        if type(k) ~= "string" or not k:match("^%d%d%d%d%-%d%d%-%d%d:[0-9]+$") then
            return nil, label .. " has invalid key format: " .. tostring(k)
        end
        if type(v) ~= "string" or v == "" then
            return nil, label .. " values must be non-empty version hashes"
        end
        out[k] = v
    end
    return out, nil
end

local function prune_fingerprint_map(
    source_map: { [string]: string },
    retain_floor: string,
    max_entries: number
): { [string]: string }
    local eligible: { string } = {}
    for k in pairs(source_map) do
        local d_part = k:sub(1, 10)
        if retain_floor == "" or d_part >= retain_floor then
            eligible[#eligible + 1] = k
        end
    end
    if #eligible <= max_entries then
        local out: { [string]: string } = {}
        for _, k in ipairs(eligible) do out[k] = source_map[k] end
        return out
    end
    table.sort(eligible, function(a: string, b: string): boolean return a > b end)
    local out: { [string]: string } = {}
    for i = 1, max_entries do
        local k = eligible[i]
        out[k] = source_map[k]
    end
    return out
end

-- Enforces hard M.MAX_CURSOR_BYTES (<= 256 KiB) ceiling on serialized JSON cursor
-- by deterministically evicting oldest entries first from window_fingerprints
-- and then scan_fingerprints.
local function enforce_cursor_byte_budget(cursor_tbl: { [string]: any })
    local encoded = json.encode(cursor_tbl)
    if type(encoded) ~= "string" or #encoded <= M.MAX_CURSOR_BYTES then return end
    local function trim_map(field: string)
        local map = cursor_tbl[field]
        if type(map) ~= "table" then return end
        local keys: { string } = {}
        for k in pairs(map :: { [string]: string }) do keys[#keys + 1] = k end
        table.sort(keys)
        local idx = 1
        while idx <= #keys do
            local cur_enc = json.encode(cursor_tbl)
            if type(cur_enc) == "string" and #cur_enc <= M.MAX_CURSOR_BYTES then return end
            local excess = type(cur_enc) == "string" and (#cur_enc - M.MAX_CURSOR_BYTES) or 1024
            local batch = math.max(1, math.ceil(excess / 28))
            for _ = 1, batch do
                if idx > #keys then break end
                (map :: { [string]: string })[keys[idx]] = nil
                idx = idx + 1
            end
        end
        if next(map :: { [string]: string }) == nil then
            cursor_tbl[field] = nil
        end
    end
    trim_map("window_fingerprints")
    trim_map("scan_fingerprints")
end

function M.pull_campaign_daily_metrics(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cfg_customer_id, cust_fail = resolve_optional_customer_id(config)
    if cust_fail then return cust_fail, nil end

    local backfill_since: string? = nil
    if config.backfill_since ~= nil and trim(tostring(config.backfill_since)) ~= "" then
        local valid_bf, bf_err = ads_gaql.validate_date(config.backfill_since, "config.backfill_since")
        if not valid_bf then return data_failure("invalid_config", tostring(bf_err), false, "flow"), nil end
        backfill_since = valid_bf
    end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page_token, pt_fail = parse_page_token(cursor)
    if pt_fail then return pt_fail, nil end

    local watermark_date = ""
    if cursor.watermark_date ~= nil and trim(tostring(cursor.watermark_date)) ~= "" then
        local valid_wm, wm_err = ads_gaql.validate_date(cursor.watermark_date, "cursor.watermark_date")
        if not valid_wm then return data_failure("invalid_config", tostring(wm_err), false, "flow"), nil end
        watermark_date = valid_wm :: string
    end

    local window_fps, wfp_err = parse_fingerprint_map(cursor.window_fingerprints, "cursor.window_fingerprints")
    if not window_fps then return data_failure("invalid_config", wfp_err :: string, false, "flow"), nil end

    local scan_fps, sfp_err = parse_fingerprint_map(cursor.scan_fingerprints, "cursor.scan_fingerprints")
    if not scan_fps then return data_failure("invalid_config", sfp_err :: string, false, "flow"), nil end

    local scan_max_date = ""
    if cursor.scan_max_date ~= nil and trim(tostring(cursor.scan_max_date)) ~= "" then
        local valid_sm, sm_err = ads_gaql.validate_date(cursor.scan_max_date, "cursor.scan_max_date")
        if not valid_sm then return data_failure("invalid_config", tostring(sm_err), false, "flow"), nil end
        scan_max_date = valid_sm :: string
    end

    local start_date: string
    local end_date: string

    if page_token ~= nil then
        local qs, qs_err = ads_gaql.validate_date(cursor.query_start_date, "cursor.query_start_date")
        if not qs then return data_failure("invalid_config", tostring(qs_err), false, "flow"), nil end
        local qe, qe_err = ads_gaql.validate_date(cursor.query_end_date, "cursor.query_end_date")
        if not qe then return data_failure("invalid_config", tostring(qe_err), false, "flow"), nil end
        start_date = qs :: string
        end_date = qe :: string
    else
        local today_fn = type(d.today_utc) == "function" and d.today_utc or M._today_utc
        end_date = tostring(today_fn())
        if watermark_date ~= "" then
            start_date = M.subtract_days(watermark_date, M.ATTRIBUTION_LOOKBACK_DAYS)
            if backfill_since ~= nil and start_date < (backfill_since :: string) then
                start_date = backfill_since :: string
            end
        elseif backfill_since ~= nil then
            start_date = backfill_since :: string
        else
            start_date = M.subtract_days(end_date, M.DEFAULT_BACKFILL_DAYS)
        end
        if start_date > end_date then start_date = end_date end
        scan_fps = {}
        scan_max_date = ""
    end

    local query, q_err = ads_gaql.build_campaign_metrics_query({
        start_date = start_date,
        end_date = end_date,
        include_removed = false,
        omit_limit = true,
    })
    if not query then return data_failure("invalid_config", tostring(q_err), false, "flow"), nil end

    local svc = d.ads or M._ads
    local res, err = svc.search_raw(conn_id, cfg_customer_id, query :: string, page_token, resolve_deadline(r))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "pull Google Ads campaign daily metrics"), nil
    end

    local rt = res :: { [string]: any }
    local customer_id = tostring(rt.customer_id or "")
    local rows = type(rt.results) == "table" and (rt.results :: { any }) or {}
    local next_tok = type(rt.next_page_token) == "string" and rt.next_page_token ~= "" and rt.next_page_token or nil

    local items: { any } = {}
    local prev_map = window_fps :: { [string]: string }
    local run_map = scan_fps :: { [string]: string }
    local run_max = scan_max_date

    local function compact_fp(v: string): string
        return #v > 12 and v:sub(1, 12) or v
    end

    for _, raw in ipairs(rows) do
        local payload, camp_id, date, version = shape_metric_row(customer_id, raw)
        if payload and camp_id and date and version then
            local d_str = date :: string
            local v_str = version :: string
            local c_fp = compact_fp(v_str)
            local row_key = d_str .. ":" .. (camp_id :: string)
            if run_max == "" or d_str > run_max then run_max = d_str end
            local prev_v = prev_map[row_key]
            local is_unchanged = prev_v ~= nil and (prev_v == v_str or compact_fp(prev_v) == c_fp)
            prev_map[row_key] = nil
            local active_floor = run_max ~= "" and M.subtract_days(run_max, M.ATTRIBUTION_LOOKBACK_DAYS) or ""
            if active_floor == "" or d_str >= active_floor then
                run_map[row_key] = c_fp
            end
            if not is_unchanged then
                local item_key = "google_ads:" .. customer_id .. ":campaign_daily_metrics:" .. row_key
                items[#items + 1] = {
                    item_key = item_key,
                    dedup_key = item_key .. ":" .. v_str,
                    op = "upsert",
                    source_version = v_str,
                    occurred_at = d_str .. "T00:00:00Z",
                    payload = payload,
                }
            end
        end
    end

    local has_more = next_tok ~= nil
    local next_cursor: { [string]: any } = {}

    if has_more then
        local mid_wm = run_max
        if watermark_date ~= "" and (mid_wm == "" or watermark_date > mid_wm) then mid_wm = watermark_date end
        local mid_floor = mid_wm ~= "" and M.subtract_days(mid_wm, M.ATTRIBUTION_LOOKBACK_DAYS) or ""
        local pruned_run = prune_fingerprint_map(run_map, mid_floor, MAX_STORED_FINGERPRINTS)
        local pruned_prev = prune_fingerprint_map(prev_map, mid_floor, MAX_STORED_FINGERPRINTS)

        if watermark_date ~= "" then next_cursor.watermark_date = watermark_date end
        if next(pruned_prev) ~= nil then next_cursor.window_fingerprints = pruned_prev end
        next_cursor.page_token = next_tok
        next_cursor.query_start_date = start_date
        next_cursor.query_end_date = end_date
        if run_max ~= "" then next_cursor.scan_max_date = run_max end
        if next(pruned_run) ~= nil then next_cursor.scan_fingerprints = pruned_run end
    else
        local final_wm = watermark_date
        if run_max ~= "" and (final_wm == "" or run_max > final_wm) then final_wm = run_max end
        local retain_floor = final_wm ~= "" and M.subtract_days(final_wm, M.ATTRIBUTION_LOOKBACK_DAYS) or ""
        local merged: { [string]: string } = {}
        for k, v in pairs(prev_map) do merged[k] = compact_fp(v) end
        for k, v in pairs(run_map) do merged[k] = compact_fp(v) end
        local pruned = prune_fingerprint_map(merged, retain_floor, MAX_STORED_FINGERPRINTS)
        if final_wm ~= "" then next_cursor.watermark_date = final_wm end
        if next(pruned) ~= nil then next_cursor.window_fingerprints = pruned end
    end

    enforce_cursor_byte_budget(next_cursor)

    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
        coverage = { mode = "delta" },
    }
    if has_more and #items == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

-- ─── 3. google_ads_ad_groups ────────────────────────────────────────────

function M.pull_ad_groups(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cfg_customer_id, cust_fail = resolve_optional_customer_id(config)
    if cust_fail then return cust_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page_token, pt_fail = parse_page_token(cursor)
    if pt_fail then return pt_fail, nil end

    local query, q_err = ads_gaql.build_list_ad_groups_query({ include_removed = false, omit_limit = true })
    if not query then return data_failure("invalid_config", tostring(q_err), false, "flow"), nil end

    local svc = d.ads or M._ads
    local res, err = svc.search_raw(conn_id, cfg_customer_id, query :: string, page_token, resolve_deadline(r))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "pull Google Ads ad groups"), nil
    end

    local rt = res :: { [string]: any }
    local customer_id = tostring(rt.customer_id or "")
    local rows = type(rt.results) == "table" and (rt.results :: { any }) or {}
    local next_tok = type(rt.next_page_token) == "string" and rt.next_page_token ~= "" and rt.next_page_token or nil

    local items: { any } = {}
    for _, raw in ipairs(rows) do
        local payload, ag_id, version = shape_ad_group_row(customer_id, raw)
        if payload and ag_id and version then
            local item_key = "google_ads:" .. customer_id .. ":ad_groups:" .. (ag_id :: string)
            items[#items + 1] = {
                item_key = item_key,
                dedup_key = item_key .. ":" .. (version :: string),
                op = "upsert",
                source_version = version,
                payload = payload,
            }
        end
    end

    local has_more = next_tok ~= nil
    local out: { [string]: any } = {
        success = true,
        items = items,
        next_cursor = has_more and { page_token = next_tok } or {},
        has_more = has_more,
        coverage = { mode = "full" },
    }
    if has_more and #items == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

function M.pull_ad_groups_keys(req: any, deps: any?): (any?, error?)
    local r = type(req) == "table" and (req :: { [string]: any }) or {}
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local config = type(r.config) == "table" and (r.config :: { [string]: any }) or {}

    local conn_id, cid_fail = resolve_connection_id(r, config, d)
    if not conn_id then return cid_fail, nil end

    local cfg_customer_id, cust_fail = resolve_optional_customer_id(config)
    if cust_fail then return cust_fail, nil end

    local cursor = type(r.cursor) == "table" and (r.cursor :: { [string]: any }) or {}
    local page_token, pt_fail = parse_page_token(cursor)
    if pt_fail then return pt_fail, nil end

    local query, q_err = ads_gaql.build_list_ad_groups_query({ include_removed = false, omit_limit = true })
    if not query then return data_failure("invalid_config", tostring(q_err), false, "flow"), nil end

    local svc = d.ads or M._ads
    local res, err = svc.search_raw(conn_id, cfg_customer_id, query :: string, page_token, resolve_deadline(r))
    if err then return map_service_error(err) end
    if type(res) ~= "table" or (res :: { [string]: any }).success ~= true then
        return failure_from_api(res, "list Google Ads ad groups keys"), nil
    end

    local rt = res :: { [string]: any }
    local customer_id = tostring(rt.customer_id or "")
    local rows = type(rt.results) == "table" and (rt.results :: { any }) or {}
    local next_tok = type(rt.next_page_token) == "string" and rt.next_page_token ~= "" and rt.next_page_token or nil

    local keys: { { item_key: string, dedup_key: string } } = {}
    for _, raw in ipairs(rows) do
        local payload, ag_id, version = shape_ad_group_row(customer_id, raw)
        if payload and ag_id and version then
            local item_key = "google_ads:" .. customer_id .. ":ad_groups:" .. (ag_id :: string)
            keys[#keys + 1] = {
                item_key = item_key,
                dedup_key = item_key .. ":" .. (version :: string),
            }
        end
    end

    table.sort(keys, function(a, b)
        if a.item_key ~= b.item_key then return a.item_key < b.item_key end
        return a.dedup_key < b.dedup_key
    end)

    local has_more = next_tok ~= nil
    local out: { [string]: any } = {
        success = true,
        keys = keys,
        next_cursor = has_more and { page_token = next_tok } or {},
        has_more = has_more,
    }
    if has_more and #keys == 0 then out.retry_after_ms = EMPTY_PAGE_RETRY_MS end
    return out, nil
end

return M

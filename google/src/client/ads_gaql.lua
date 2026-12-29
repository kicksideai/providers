-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Google Ads API v26 input validators, safe 64-bit integer helpers, and
-- injection-safe GAQL query builders / read-only SELECT validator.

local M = {}

local MAX_MICROS_STR = "1000000000000000"

local ALLOWED_CAMPAIGN_STATUSES: { [string]: boolean } = {
    ENABLED = true,
    PAUSED = true,
    REMOVED = true,
}

local ALLOWED_CHANNEL_TYPES: { [string]: boolean } = {
    SEARCH = true,
    DISPLAY = true,
    SHOPPING = true,
    HOTEL = true,
    VIDEO = true,
    MULTI_CHANNEL = true,
    LOCAL = true,
    SMART = true,
    PERFORMANCE_MAX = true,
    LOCAL_SERVICES = true,
    TRAVEL = true,
    DEMAND_GEN = true,
}

local ALLOWED_AD_GROUP_STATUSES: { [string]: boolean } = {
    ENABLED = true,
    PAUSED = true,
    REMOVED = true,
}

local ALLOWED_CRITERION_STATUSES: { [string]: boolean } = {
    ENABLED = true,
    PAUSED = true,
    REMOVED = true,
}

local FORBIDDEN_KEYWORDS: { string } = {
    "INSERT",
    "UPDATE",
    "DELETE",
    "DROP",
    "ALTER",
    "CREATE",
    "MUTATE",
    "REMOVE",
    "TRUNCATE",
    "EXEC",
    "EXECUTE",
    "GRANT",
    "REVOKE",
    "MERGE",
    "REPLACE",
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

-- Safe 64-bit integer string formatter (never uses Lua tostring() on large floats >= 1e14).
function M.format_int64(v: any): string?
    if type(v) == "string" then
        local s = trim(v)
        if s:match("^%-?[0-9]+$") then return s end
        return nil
    end
    if type(v) == "number" then
        if v ~= v or v == math.huge or v == -math.huge or math.floor(v) ~= v then
            return nil
        end
        return string.format("%.0f", v)
    end
    return nil
end

-- Exact arbitrary-precision unsigned integer string comparison.
function M.compare_uint_strings(a: string, b: string): number
    local na = a:gsub("^0+", "")
    local nb = b:gsub("^0+", "")
    if na == "" then na = "0" end
    if nb == "" then nb = "0" end
    if #na ~= #nb then
        return #na < #nb and -1 or 1
    end
    if na == nb then return 0 end
    return na < nb and -1 or 1
end

-- Strict 10-digit Google Ads customer ID normalizer ("123-456-7890" -> "1234567890").
function M.validate_customer_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "customer_id"
    local s: string
    if type(raw) == "string" then
        if raw:find("[%c]") then
            return nil, invalid(lbl .. " must not contain control characters")
        end
        s = trim(raw)
    elseif type(raw) == "number" then
        local fmt = M.format_int64(raw)
        if not fmt then
            return nil, invalid(lbl .. " must be a 10-digit Google Ads customer ID")
        end
        s = fmt
    else
        return nil, invalid(lbl .. " must be a 10-digit Google Ads customer ID string")
    end
    if s == "" then
        return nil, invalid(lbl .. " is required")
    end
    if not s:match("^[0-9%-]+$") then
        return nil, invalid(lbl .. " must contain only 10 decimal digits (optional hyphens)")
    end
    local digits = s:gsub("%-", "")
    if not digits:match("^%d%d%d%d%d%d%d%d%d%d$") then
        return nil, invalid(lbl .. " must normalize to exactly 10 decimal digits")
    end
    return digits, nil
end

function M.validate_allowed_customer_ids(raw: any): ({ string }?, { [string]: boolean }?, error?)
    if raw == nil then return nil, nil, nil end
    if type(raw) ~= "string" then
        return nil, nil, invalid("ads_allowed_customer_ids must be a comma-separated string of 10-digit customer IDs")
    end
    if raw:find("[%c]") then
        return nil, nil, invalid("ads_allowed_customer_ids must not contain control characters")
    end
    local s = trim(raw)
    if s == "" then return nil, nil, nil end
    local list: { string } = {}
    local seen: { [string]: boolean } = {}
    local start_idx = 1
    while true do
        local comma = s:find(",", start_idx, true)
        local token = comma and s:sub(start_idx, comma - 1) or s:sub(start_idx)
        local trimmed = trim(token)
        if trimmed == "" then
            return nil, nil, invalid("ads_allowed_customer_ids contains an empty entry")
        end
        local cid, err = M.validate_customer_id(trimmed, "ads_allowed_customer_ids entry")
        if not cid then return nil, nil, err end
        if not seen[cid :: string] then
            seen[cid :: string] = true
            list[#list + 1] = cid :: string
        end
        if not comma then break end
        start_idx = comma + 1
    end
    if #list > 500 then
        return nil, nil, invalid("ads_allowed_customer_ids supports at most 500 customer IDs")
    end
    return list, seen, nil
end

function M.validate_entity_id(raw: any, label: string?): (string?, error?)
    local lbl = label or "id"
    local s: string
    if type(raw) == "string" then
        if raw:find("[%c]") then
            return nil, invalid(lbl .. " must not contain control characters")
        end
        s = trim(raw)
    elseif type(raw) == "number" then
        local fmt = M.format_int64(raw)
        if not fmt then
            return nil, invalid(lbl .. " must be a positive integer ID")
        end
        s = fmt
    else
        return nil, invalid(lbl .. " must be a positive numeric ID string")
    end
    if #s < 1 or #s > 20 or not s:match("^[0-9]+$") then
        return nil, invalid(lbl .. " must match ^[0-9]{1,20}$")
    end
    if s:match("^0+$") then
        return nil, invalid(lbl .. " must be a positive numeric ID")
    end
    return s, nil
end

function M.validate_positive_micros(raw: any, label: string?): (string?, error?)
    local lbl = label or "amount_micros"
    local s: string
    if type(raw) == "string" then
        if raw:find("[%c]") then
            return nil, invalid(lbl .. " must not contain control characters")
        end
        s = trim(raw)
    elseif type(raw) == "number" then
        local fmt = M.format_int64(raw)
        if not fmt then
            return nil, invalid(lbl .. " must be a positive integer in micros")
        end
        s = fmt
    else
        return nil, invalid(lbl .. " must be a positive integer or integer string in micros")
    end
    if s == "" or #s > 18 or not s:match("^[0-9]+$") then
        return nil, invalid(lbl .. " must be a positive integer in micros")
    end
    local normalized = s:gsub("^0+", "")
    if normalized == "" then
        return nil, invalid(lbl .. " must be greater than 0")
    end
    if M.compare_uint_strings(normalized, MAX_MICROS_STR) > 0 then
        return nil, invalid(lbl .. " exceeds maximum allowed value of " .. MAX_MICROS_STR .. " micros")
    end
    return normalized, nil
end

function M.validate_max_daily_budget_micros(raw: any): (string?, error?)
    if raw == nil then return nil, nil end
    if type(raw) == "string" and trim(raw) == "" then return nil, nil end
    return M.validate_positive_micros(raw, "ads_max_daily_budget_micros")
end

function M.validate_secret_token(raw: any, label: string?): (string?, error?)
    local lbl = label or "developer_token"
    if type(raw) ~= "string" then
        return nil, invalid(lbl .. " must be a string")
    end
    if raw:find("[%c%s]") then
        return nil, invalid(lbl .. " must not contain whitespace or control characters")
    end
    if #raw < 1 or #raw > 4096 then
        return nil, invalid(lbl .. " must be between 1 and 4096 characters")
    end
    return raw, nil
end

function M.validate_access_mode(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("ads_access_mode must be 'read_only' or 'read_write'")
    end
    local v = trim(raw)
    if v ~= "read_only" and v ~= "read_write" then
        return nil, invalid("ads_access_mode must be 'read_only' or 'read_write'")
    end
    return v, nil
end

function M.validate_timeout_seconds(raw: any): (number?, error?)
    local n: number? = nil
    if type(raw) == "number" then
        if raw == raw and raw == math.floor(raw) then n = raw end
    elseif type(raw) == "string" then
        local v = trim(raw)
        if v:match("^[0-9]+$") then n = tonumber(v) end
    end
    if not n or n ~= math.floor(n) or n < 5 or n > 120 then
        return nil, invalid("ads_timeout_seconds must be an integer between 5 and 120")
    end
    return n, nil
end

function M.validate_budget_name(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("name must be a non-empty string")
    end
    if raw:find("[%c]") then
        return nil, invalid("name must not contain control characters")
    end
    local v = trim(raw)
    if v == "" or #v > 255 then
        return nil, invalid("name must be between 1 and 255 characters")
    end
    return v, nil
end

function M.validate_date(raw: any, label: string): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a YYYY-MM-DD date string")
    end
    local v = trim(raw)
    local y_s, m_s, d_s = v:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y_s then
        return nil, invalid(label .. " must match YYYY-MM-DD")
    end
    local y = tonumber(y_s) :: number
    local m = tonumber(m_s) :: number
    local d = tonumber(d_s) :: number
    if y < 2000 or y > 2200 or m < 1 or m > 12 or d < 1 then
        return nil, invalid(label .. " is not a valid calendar date")
    end
    local days_in_month = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    local is_leap = (y % 4 == 0 and y % 100 ~= 0) or (y % 400 == 0)
    if is_leap then days_in_month[2] = 29 end
    if d > days_in_month[m] then
        return nil, invalid(label .. " is not a valid calendar date")
    end
    return v, nil
end

function M.validate_resource_name(raw: any, expected_customer_id: string, collection: string, label: string?): (string?, string?, error?)
    local lbl = label or "resource_name"
    if type(raw) ~= "string" then
        return nil, nil, invalid(lbl .. " must be a string")
    end
    local v = trim(raw)
    local cid, col, eid = v:match("^customers/(%d%d%d%d%d%d%d%d%d%d)/([A-Za-z]+)/([0-9]+)$")
    if not cid or col ~= collection then
        return nil, nil, invalid(lbl .. " must match customers/<10-digit-id>/" .. collection .. "/<id>")
    end
    if cid ~= expected_customer_id then
        return nil, nil, invalid(lbl .. " customer ID does not match target customer_id")
    end
    local valid_eid, eid_err = M.validate_entity_id(eid, lbl .. " entity id")
    if not valid_eid then return nil, nil, eid_err end
    return v, valid_eid, nil
end

function M.validate_ads_base_url(raw: any): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid("Google Ads endpoint must be an HTTPS URL")
    end
    local v = trim(raw):gsub("/+$", "")
    if v == "" or #v > 2048 or v:find("[%c%s#%?@\\]") then
        return nil, invalid("Google Ads endpoint contains invalid characters")
    end
    local lowered = v:lower()
    if lowered:find("%2e", 1, true) or lowered:find("%2f", 1, true) or lowered:find("%5c", 1, true) or v:find("..", 1, true) then
        return nil, invalid("Google Ads endpoint contains invalid path traversal sequence")
    end
    if not v:match("^https://[^/]+/v[0-9]+$") then
        return nil, invalid("Google Ads endpoint must be https://<host>/v<version>")
    end
    return v, nil
end

function M.escape_string(raw: any, label: string, max_len: number?): (string?, error?)
    if type(raw) ~= "string" then
        return nil, invalid(label .. " must be a string")
    end
    if raw:find("[%c]") then
        return nil, invalid(label .. " must not contain control characters")
    end
    local v = trim(raw)
    local cap = max_len or 256
    if v == "" or #v > cap then
        return nil, invalid(label .. " must be between 1 and " .. tostring(cap) .. " characters")
    end
    local escaped = v:gsub("\\", "\\\\"):gsub("'", "\\'")
    return "'" .. escaped .. "'", nil
end

local function clamp_limit(raw: any, default_val: number, max_val: number): (number?, error?)
    if raw == nil then return default_val, nil end
    if type(raw) ~= "number" or raw ~= raw or raw ~= math.floor(raw) or raw < 1 or raw > max_val then
        return nil, invalid("limit must be an integer between 1 and " .. tostring(max_val))
    end
    return raw, nil
end

function M.build_get_customer_query(): string
    return "SELECT customer.resource_name, customer.id, customer.descriptive_name, customer.currency_code, customer.time_zone, customer.manager, customer.test_account, customer.status, customer.auto_tagging_enabled FROM customer LIMIT 1"
end

function M.build_list_campaigns_query(opts: any?): (string?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local clauses: { string } = {}

    if o.campaign_id ~= nil then
        local cid, err = M.validate_entity_id(o.campaign_id, "campaign_id")
        if not cid then return nil, err end
        clauses[#clauses + 1] = "campaign.id = " .. (cid :: string)
    end

    if o.status ~= nil then
        if type(o.status) ~= "string" then
            return nil, invalid("status must be one of ENABLED, PAUSED, REMOVED")
        end
        local st = string.upper(trim(o.status))
        if not ALLOWED_CAMPAIGN_STATUSES[st] then
            return nil, invalid("status must be one of ENABLED, PAUSED, REMOVED")
        end
        clauses[#clauses + 1] = "campaign.status = '" .. st .. "'"
    elseif o.include_removed ~= true then
        clauses[#clauses + 1] = "campaign.status != 'REMOVED'"
    end

    if o.channel_type ~= nil then
        if type(o.channel_type) ~= "string" then
            return nil, invalid("channel_type must be a valid Google Ads advertising channel type")
        end
        local ct = string.upper(trim(o.channel_type))
        if not ALLOWED_CHANNEL_TYPES[ct] then
            return nil, invalid("unsupported channel_type: " .. ct)
        end
        clauses[#clauses + 1] = "campaign.advertising_channel_type = '" .. ct .. "'"
    end

    if o.name_contains ~= nil then
        local lit, err = M.escape_string(o.name_contains, "name_contains", 128)
        if not lit then return nil, err end
        local cleaned = (lit :: string):sub(2, -2):gsub("%%", ""):gsub("_", "")
        if trim(cleaned) == "" then
            return nil, invalid("name_contains must contain at least one non-wildcard character")
        end
        clauses[#clauses + 1] = "campaign.name LIKE '%" .. cleaned .. "%'"
    end

    local limit_val, l_err = clamp_limit(o.limit, 100, 1000)
    if not limit_val then return nil, l_err end

    local q = "SELECT campaign.resource_name, campaign.id, campaign.name, campaign.status, campaign.advertising_channel_type, campaign.bidding_strategy_type, campaign.campaign_budget, campaign.start_date_time, campaign.end_date_time, campaign_budget.id, campaign_budget.resource_name, campaign_budget.name, campaign_budget.amount_micros, campaign_budget.delivery_method FROM campaign"
    if #clauses > 0 then
        q = q .. " WHERE " .. table.concat(clauses, " AND ")
    end
    q = q .. " ORDER BY campaign.id ASC"
    if o.omit_limit ~= true then
        q = q .. " LIMIT " .. tostring(limit_val)
    end
    return q, nil
end

function M.build_campaign_metrics_query(opts: any): (string?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local start_date, s_err = M.validate_date(o.start_date, "start_date")
    if not start_date then return nil, s_err end
    local end_date, e_err = M.validate_date(o.end_date, "end_date")
    if not end_date then return nil, e_err end
    if (start_date :: string) > (end_date :: string) then
        return nil, invalid("start_date must be on or before end_date")
    end

    local clauses: { string } = {
        "segments.date >= '" .. (start_date :: string) .. "'",
        "segments.date <= '" .. (end_date :: string) .. "'",
    }

    if o.campaign_id ~= nil then
        local cid, err = M.validate_entity_id(o.campaign_id, "campaign_id")
        if not cid then return nil, err end
        clauses[#clauses + 1] = "campaign.id = " .. (cid :: string)
    end

    if o.status ~= nil then
        if type(o.status) ~= "string" then
            return nil, invalid("status must be one of ENABLED, PAUSED, REMOVED")
        end
        local st = string.upper(trim(o.status))
        if not ALLOWED_CAMPAIGN_STATUSES[st] then
            return nil, invalid("status must be one of ENABLED, PAUSED, REMOVED")
        end
        clauses[#clauses + 1] = "campaign.status = '" .. st .. "'"
    elseif o.include_removed ~= true then
        clauses[#clauses + 1] = "campaign.status != 'REMOVED'"
    end

    local limit_val, l_err = clamp_limit(o.limit, 250, 1000)
    if not limit_val then return nil, l_err end

    local q = "SELECT campaign.resource_name, campaign.id, campaign.name, campaign.status, campaign.advertising_channel_type, segments.date, metrics.impressions, metrics.clicks, metrics.cost_micros, metrics.conversions, metrics.conversions_value, metrics.ctr, metrics.average_cpc, metrics.interactions FROM campaign WHERE "
        .. table.concat(clauses, " AND ")
        .. " ORDER BY segments.date ASC, campaign.id ASC"
    if o.omit_limit ~= true then
        q = q .. " LIMIT " .. tostring(limit_val)
    end
    return q, nil
end

function M.build_list_ad_groups_query(opts: any?): (string?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local clauses: { string } = {}

    if o.campaign_id ~= nil then
        local cid, err = M.validate_entity_id(o.campaign_id, "campaign_id")
        if not cid then return nil, err end
        clauses[#clauses + 1] = "campaign.id = " .. (cid :: string)
    end

    if o.ad_group_id ~= nil then
        local agid, err = M.validate_entity_id(o.ad_group_id, "ad_group_id")
        if not agid then return nil, err end
        clauses[#clauses + 1] = "ad_group.id = " .. (agid :: string)
    end

    if o.status ~= nil then
        if type(o.status) ~= "string" then
            return nil, invalid("status must be one of ENABLED, PAUSED, REMOVED")
        end
        local st = string.upper(trim(o.status))
        if not ALLOWED_AD_GROUP_STATUSES[st] then
            return nil, invalid("status must be one of ENABLED, PAUSED, REMOVED")
        end
        clauses[#clauses + 1] = "ad_group.status = '" .. st .. "'"
    elseif o.include_removed ~= true then
        clauses[#clauses + 1] = "ad_group.status != 'REMOVED'"
    end

    local limit_val, l_err = clamp_limit(o.limit, 100, 1000)
    if not limit_val then return nil, l_err end

    local q = "SELECT ad_group.resource_name, ad_group.id, ad_group.name, ad_group.status, ad_group.type, ad_group.cpc_bid_micros, ad_group.cpm_bid_micros, ad_group.target_cpa_micros, campaign.id, campaign.name, campaign.status FROM ad_group"
    if #clauses > 0 then
        q = q .. " WHERE " .. table.concat(clauses, " AND ")
    end
    q = q .. " ORDER BY ad_group.id ASC"
    if o.omit_limit ~= true then
        q = q .. " LIMIT " .. tostring(limit_val)
    end
    return q, nil
end

function M.build_list_keywords_query(opts: any?): (string?, error?)
    local o = type(opts) == "table" and (opts :: { [string]: any }) or {}
    local clauses: { string } = {
        "ad_group_criterion.type = 'KEYWORD'",
    }

    if o.campaign_id ~= nil then
        local cid, err = M.validate_entity_id(o.campaign_id, "campaign_id")
        if not cid then return nil, err end
        clauses[#clauses + 1] = "campaign.id = " .. (cid :: string)
    end

    if o.ad_group_id ~= nil then
        local agid, err = M.validate_entity_id(o.ad_group_id, "ad_group_id")
        if not agid then return nil, err end
        clauses[#clauses + 1] = "ad_group.id = " .. (agid :: string)
    end

    if o.status ~= nil then
        if type(o.status) ~= "string" then
            return nil, invalid("status must be one of ENABLED, PAUSED, REMOVED")
        end
        local st = string.upper(trim(o.status))
        if not ALLOWED_CRITERION_STATUSES[st] then
            return nil, invalid("status must be one of ENABLED, PAUSED, REMOVED")
        end
        clauses[#clauses + 1] = "ad_group_criterion.status = '" .. st .. "'"
    elseif o.include_removed ~= true then
        clauses[#clauses + 1] = "ad_group_criterion.status != 'REMOVED'"
    end

    local limit_val, l_err = clamp_limit(o.limit, 100, 1000)
    if not limit_val then return nil, l_err end

    local q = "SELECT ad_group_criterion.resource_name, ad_group_criterion.criterion_id, ad_group_criterion.status, ad_group_criterion.keyword.text, ad_group_criterion.keyword.match_type, ad_group_criterion.cpc_bid_micros, ad_group_criterion.negative, ad_group_criterion.quality_info.quality_score, ad_group.id, ad_group.name, campaign.id, campaign.name FROM ad_group_criterion WHERE "
        .. table.concat(clauses, " AND ")
        .. " ORDER BY ad_group_criterion.criterion_id ASC"
    if o.omit_limit ~= true then
        q = q .. " LIMIT " .. tostring(limit_val)
    end
    return q, nil
end

local function strip_quoted_literals(q: string): (string?, error?)
    local out: { string } = {}
    local i = 1
    local n = #q
    while i <= n do
        local ch = q:sub(i, i)
        if ch == "'" or ch == '"' then
            local quote = ch
            out[#out + 1] = "''"
            i = i + 1
            local closed = false
            while i <= n do
                local c = q:sub(i, i)
                if c == "\\" then
                    i = i + 2
                elseif c == quote then
                    closed = true
                    i = i + 1
                    break
                else
                    i = i + 1
                end
            end
            if not closed then
                return nil, invalid("GAQL query has an unterminated string literal")
            end
        else
            out[#out + 1] = ch
            i = i + 1
        end
    end
    return table.concat(out), nil
end

local function find_unquoted_keyword_offset(q: string, keyword_upper: string): number?
    local i = 1
    local n = #q
    local klen = #keyword_upper
    local upper_q = string.upper(q)
    while i <= n do
        local ch = q:sub(i, i)
        if ch == "'" or ch == '"' then
            local quote = ch
            i = i + 1
            while i <= n do
                local c = q:sub(i, i)
                if c == "\\" then
                    i = i + 2
                elseif c == quote then
                    i = i + 1
                    break
                else
                    i = i + 1
                end
            end
        else
            if upper_q:sub(i, i + klen - 1) == keyword_upper then
                local prev_ch = i > 1 and upper_q:sub(i - 1, i - 1) or " "
                local next_ch = (i + klen) <= n and upper_q:sub(i + klen, i + klen) or " "
                if not prev_ch:match("[%w_]") and not next_ch:match("[%w_]") then
                    return i
                end
            end
            i = i + 1
        end
    end
    return nil
end

function M.validate_readonly_gaql(raw_query: any, page_size: any?): (string?, number?, error?)
    if type(raw_query) ~= "string" then
        return nil, nil, invalid("query must be a GAQL SELECT string")
    end
    if raw_query:find("[%z\1-\8\11\12\14-\31\127]") then
        return nil, nil, invalid("query contains disallowed control characters")
    end
    local q = trim((raw_query:gsub("[\r\n\t]+", " "):gsub("%s+", " ")))
    if q == "" or #q > 8192 then
        return nil, nil, invalid("query must be between 1 and 8192 characters")
    end

    local stripped, s_err = strip_quoted_literals(q)
    if not stripped then return nil, nil, s_err end
    local upper = string.upper(stripped :: string)

    if upper:find(";", 1, true) then
        return nil, nil, invalid("GAQL query must not contain semicolons or multiple statements")
    end
    if upper:find("--", 1, true) or upper:find("/*", 1, true) or upper:find("*/", 1, true) then
        return nil, nil, invalid("GAQL query must not contain comments")
    end
    if not upper:match("^SELECT%s+") then
        return nil, nil, invalid("GAQL query must be a read-only SELECT statement")
    end
    local from_res = (stripped :: string):match("[Ff][Rr][Oo][Mm]%s+([A-Za-z][A-Za-z0-9_]*)")
    if not from_res then
        return nil, nil, invalid("GAQL query must include a valid FROM <resource> clause")
    end

    local padded = " " .. upper .. " "
    for _, kw in ipairs(FORBIDDEN_KEYWORDS) do
        if padded:match("[^%w_]" .. kw .. "[^%w_]") then
            return nil, nil, invalid("GAQL query contains forbidden non-read-only keyword: " .. kw)
        end
    end

    local limit_cap, l_err = clamp_limit(page_size, 100, 1000)
    if not limit_cap then return nil, nil, l_err end

    -- Reject duplicate LIMIT clauses outside quoted literals.
    local limit_count = 0
    local first_limit_pos: number? = nil
    local search_idx = 1
    while true do
        local s_pos, e_pos = padded:find("[^%w_]LIMIT[^%w_]", search_idx)
        if not s_pos then break end
        limit_count = limit_count + 1
        if first_limit_pos == nil then first_limit_pos = s_pos end
        if limit_count > 1 then
            return nil, nil, invalid("GAQL query must not contain multiple LIMIT clauses")
        end
        search_idx = e_pos :: number
    end

    local params_pos = padded:find("[^%w_]PARAMETERS[^%w_]")

    if limit_count == 1 then
        if params_pos ~= nil and (params_pos :: number) < (first_limit_pos :: number) then
            return nil, nil, invalid("GAQL LIMIT clause must appear before PARAMETERS")
        end
        local existing_limit = padded:match("[^%w_]LIMIT%s+(%d+)[^%w_]")
        if not existing_limit then
            return nil, nil, invalid("GAQL LIMIT must specify an integer between 1 and 1000")
        end
        local n = tonumber(existing_limit)
        if not n or n < 1 or n > 1000 then
            return nil, nil, invalid("GAQL LIMIT must be between 1 and 1000")
        end
        if page_size ~= nil and n > (limit_cap :: number) then
            return nil, nil, invalid("GAQL LIMIT (" .. tostring(n) .. ") exceeds page_size (" .. tostring(limit_cap) .. "); align LIMIT with page_size")
        end
        limit_cap = n
    else
        local params_offset = find_unquoted_keyword_offset(q, "PARAMETERS")
        if params_offset then
            local before = trim(q:sub(1, params_offset - 1))
            local after = q:sub(params_offset)
            q = before .. " LIMIT " .. tostring(limit_cap) .. " " .. after
        else
            q = q .. " LIMIT " .. tostring(limit_cap)
        end
    end

    return q, limit_cap, nil
end

return M

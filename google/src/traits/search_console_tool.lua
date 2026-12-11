-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local transport = require("transport")
local search_console = require("search_console")
local ctx = require("ctx")
local time = require("time")
local tool_result = require("tool_result")

-- Search Console reader: verified sites, search analytics queries, a
-- period-over-period comparison for content reviews, and sitemaps.

type Args = {
    action: string,
    site_url: string?,
    date_start: string?,
    date_end: string?,
    days: number?,
    dimensions: any?,
    dimension: string?,
    search_type: string?,
    page_contains: string?,
    query_contains: string?,
    country: string?,
    device: string?,
    row_limit: number?,
    start_row: number?,
    sitemap_url: string?,
    inspection_url: string?,
    language_code: string?,
}

local M = {}

-- Search Console finalizes data about three days late; ranges end there by
-- default so a period is not compared against a half-filled one.
local DATA_LAG_DAYS = 3

local DIMENSIONS = { query = true, page = true, country = true, device = true, date = true, searchAppearance = true }
local SEARCH_TYPES = { web = true, image = true, video = true, news = true, discover = true, googleNews = true }
local DEVICES = { DESKTOP = true, MOBILE = true, TABLET = true }
local COMPARE_FETCH_ROWS = 1000
local READ_SCOPE = "https://www.googleapis.com/auth/webmasters.readonly"
local WRITE_SCOPE = "https://www.googleapis.com/auth/webmasters"
local ACTIONS = {list_sites = true, query = true, compare_periods = true,
    list_sitemaps = true, get_sitemap = true, inspect_url = true}

local function reconnect(): error
    return errors.new({kind = errors.PERMISSION_DENIED,
        message = "Reconnect to grant Search Console access. Select Read Search Console on the Google connection.",
        details = {code = "google_search_console_scope_required"}})
end

local function open_connection(): (any?, error?)
    local selected = ctx.get("connection_id")
    local conn, err = transport.connect(type(selected) == "string" and selected or nil)
    if err then
        return nil, errors.new({kind = err:kind(), message = "Could not open the Google connection."})
    end
    if not conn then return nil, reconnect() end
    local info, info_err = (conn :: any):get_info({})
    if info_err or type(info) ~= "table" or info.error or info.provider ~= "google" then
        return nil, errors.new({kind = errors.PERMISSION_DENIED, message = "Select an accessible Google OAuth connection."})
    end
    for scope in tostring(info.scopes_granted or ""):gmatch("%S+") do
        if scope == READ_SCOPE or scope == WRITE_SCOPE then return conn, nil end
    end
    return nil, reconnect()
end

local function google_error(r: any): any
    return tool_result.domain_error(r.error, {status_code = r.status_code})
end

-- Civil-date arithmetic on day numbers (days since 1970-01-01), so ranges
-- never depend on the host time zone.
local function days_from_civil(y: integer, m: integer, d: integer): integer
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = m > 2 and m - 3 or m + 9
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

local function civil_from_days(z: integer): string
    z = z + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    if m <= 2 then y = y + 1 end
    return string.format("%04d-%02d-%02d", y, m, d)
end

local function parse_day(value: string): integer?
    local y, m, d = value:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y then return nil end
    local yi, mi, di = tonumber(y) :: integer, tonumber(m) :: integer, tonumber(d) :: integer
    if mi < 1 or mi > 12 or di < 1 or di > 31 then return nil end
    local day = days_from_civil(yi, mi, di)
    if civil_from_days(day) ~= value then return nil end
    return day
end

local function default_end_day(): integer
    local pacific = assert(time.load_location("America/Los_Angeles"))
    local local_date = time.now():in_location(pacific):format("2006-01-02")
    return (parse_day(local_date) :: integer) - DATA_LAG_DAYS
end

local function integer_in(value: any, default: integer, low: integer, high: integer, name: string): (integer?, string?)
    if value == nil then return default, nil end
    local n = tonumber(value)
    if not n or n ~= math.floor(n) or n < low or n > high then
        return nil, name .. " must be an integer from " .. tostring(low) .. " to " .. tostring(high)
    end
    return math.floor(n) :: integer, nil
end

local function require_site(args: Args): (string?, any?)
    local site = args.site_url
    if type(site) ~= "string" or not (site:match("^https?://[^%s]+$") or site:match("^sc%-domain:[^/%s]+$")) then
        return nil, tool_result.domain_error("site_url is required: a URL-prefix property such as https://example.com/ or a domain property such as sc-domain:example.com (list_sites shows them)")
    end
    return site, nil
end

-- filter_groups turns the convenience filters into one AND filter group.
local function filter_groups(args: Args): ({ any }?, string?)
    local filters: { any } = {}
    if type(args.page_contains) == "string" and args.page_contains ~= "" then
        filters[#filters + 1] = { dimension = "page", operator = "contains", expression = args.page_contains }
    end
    if type(args.query_contains) == "string" and args.query_contains ~= "" then
        filters[#filters + 1] = { dimension = "query", operator = "contains", expression = args.query_contains }
    end
    if type(args.country) == "string" and args.country ~= "" then
        if not (args.country :: string):match("^%a%a%a$") then return nil, "country must be an ISO 3166-1 alpha-3 code such as usa" end
        filters[#filters + 1] = { dimension = "country", operator = "equals", expression = (args.country :: string):lower() }
    end
    if type(args.device) == "string" and args.device ~= "" then
        local device = (args.device :: string):upper()
        if not DEVICES[device] then return nil, "device must be DESKTOP, MOBILE or TABLET" end
        filters[#filters + 1] = { dimension = "device", operator = "equals", expression = device }
    end
    if #filters == 0 then return nil, nil end
    return { { groupType = "and", filters = filters } }, nil
end

local function search_type(args: Args): (string?, string?)
    local value = args.search_type or "web"
    if not SEARCH_TYPES[value] then return nil, "search_type must be web, image, video, news, discover or googleNews" end
    return value, nil
end

local function shaped_rows(rows: any, dimensions: { string }): { any }
    local out: { any } = {}
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local item: { [string]: any } = { clicks = row.clicks, impressions = row.impressions, ctr = row.ctr, position = row.position }
        for index, name in ipairs(dimensions) do item[name] = row.keys and row.keys[index] or nil end
        out[#out + 1] = item
    end
    return out
end

local function query(conn: any, args: Args): (any?, error?)
    local site, site_err = require_site(args)
    if not site then return site_err end
    local dimensions: { string } = {}
    local raw = args.dimensions
    if type(raw) == "string" then raw = { raw } end
    local seen = {}
    if raw ~= nil and type(raw) ~= "table" then return tool_result.domain_error("dimensions must be an array") end
    for _, name in ipairs(raw or { "query" }) do
        if not DIMENSIONS[name] then return tool_result.domain_error("Unsupported Search Console dimension") end
        if seen[name] then return tool_result.domain_error("dimensions must be unique") end
        seen[name] = true
        dimensions[#dimensions + 1] = name
    end
    if raw and next(raw) ~= nil and #dimensions == 0 then return tool_result.domain_error("dimensions must be an array") end
    local last = default_end_day()
    if args.date_end ~= nil then
        local day = parse_day(tostring(args.date_end))
        if not day then return tool_result.domain_error("date_end must be YYYY-MM-DD") end
        last = day
    end
    local first = last - 27
    if args.date_start ~= nil then
        local day = parse_day(tostring(args.date_start))
        if not day then return tool_result.domain_error("date_start must be YYYY-MM-DD") end
        first = day
    end
    if first > last then return tool_result.domain_error("date_start must not be after date_end") end
    local row_limit, limit_err = integer_in(args.row_limit, 100, 1, 25000, "row_limit")
    if not row_limit then return tool_result.domain_error(limit_err) end
    local start_row, start_err = integer_in(args.start_row, 0, 0, 2147483647, "start_row")
    if start_row == nil then return tool_result.domain_error(start_err) end
    local kind, kind_err = search_type(args)
    if not kind then return tool_result.domain_error(kind_err) end
    local groups, filter_err = filter_groups(args)
    if filter_err then return tool_result.domain_error(filter_err) end

    local body: { [string]: any } = {
        startDate = civil_from_days(first), endDate = civil_from_days(last),
        dimensions = #dimensions > 0 and dimensions or nil, type = kind, rowLimit = row_limit, startRow = start_row,
        dimensionFilterGroups = groups,
    }
    local r, r_err = search_console.query(conn, site :: string, body)
    if not r then return nil, r_err end
    if not r.success then return google_error(r) end
    local rows = shaped_rows(r.data and r.data.rows, dimensions)
    return { success = true, site_url = site, date_start = body.startDate, date_end = body.endDate,
        dimensions = dimensions, rows = rows, start_row = start_row, row_limit = row_limit,
        aggregation_type = r.data and r.data.responseAggregationType,
        next_start_row = #dimensions > 0 and #rows == row_limit and start_row + row_limit <= 2147483647
            and start_row + row_limit or nil }
end

local function round(value: number, places: integer): number
    local scale = 10 ^ places
    return math.floor(value * scale + 0.5) / scale
end

-- compare_periods runs the same query over the last N days and the N days
-- before, merges rows by page or query, and reports both periods with deltas,
-- largest current impressions first. A position delta below zero is better.
local function compare_periods(conn: any, args: Args): (any?, error?)
    local site, site_err = require_site(args)
    if not site then return site_err end
    local dimension = args.dimension or "page"
    if dimension ~= "page" and dimension ~= "query" then return tool_result.domain_error("dimension must be page or query") end
    local days, days_err = integer_in(args.days, 28, 1, 180, "days")
    if not days then return tool_result.domain_error(days_err) end
    local row_limit, limit_err = integer_in(args.row_limit, 25, 1, 250, "row_limit")
    if not row_limit then return tool_result.domain_error(limit_err) end
    local kind, kind_err = search_type(args)
    if not kind then return tool_result.domain_error(kind_err) end
    local groups, filter_err = filter_groups(args)
    if filter_err then return tool_result.domain_error(filter_err) end

    local last = default_end_day()
    if args.date_end ~= nil then
        local day = parse_day(tostring(args.date_end))
        if not day then return tool_result.domain_error("date_end must be YYYY-MM-DD") end
        last = day
    end
    local current_first = last - days + 1
    local previous_last = current_first - 1
    local previous_first = previous_last - days + 1

    local periods: {[string]: any} = {}
    local merged: {[string]: any} = {}
    local rows: {any} = {}
    local ranges = {
        {label = "current", first = current_first, last = last},
        {label = "previous", first = previous_first, last = previous_last},
    }
    for _, range in ipairs(ranges) do
        -- Use the same filters for aggregates and samples in both periods.
        -- Aggregate requests count traffic outside the sampled page/query rows.
        local body: {[string]: any} = {
            startDate = civil_from_days(range.first), endDate = civil_from_days(range.last),
            type = kind, rowLimit = 1, dimensionFilterGroups = groups,
        }
        local aggregate, aggregate_err = search_console.query(conn, site :: string, body)
        if not aggregate then return nil, aggregate_err end
        if not aggregate.success then return google_error(aggregate) end
        local totals = shaped_rows(aggregate.data and aggregate.data.rows, {})[1] or {}
        totals.date_start, totals.date_end = body.startDate, body.endDate
        totals.returned = totals.clicks ~= nil
        totals.aggregation_type = aggregate.data and aggregate.data.responseAggregationType
        periods[range.label] = totals

        body.dimensions, body.rowLimit = {dimension}, COMPARE_FETCH_ROWS
        local sample, sample_err = search_console.query(conn, site :: string, body)
        if not sample then return nil, sample_err end
        if not sample.success then return google_error(sample) end
        local sample_rows = shaped_rows(sample.data and sample.data.rows, {dimension})
        totals.sample_row_count = #sample_rows
        totals.sample_limit_reached = #sample_rows == COMPARE_FETCH_ROWS
        for _, metrics in ipairs(sample_rows) do
            local key = metrics[dimension]
            if type(key) == "string" then
                local item = merged[key]
                if not item then
                    item = {[dimension] = key}
                    merged[key] = item
                    rows[#rows + 1] = item
                end
                metrics[dimension] = nil
                item[range.label] = metrics
            end
        end
    end

    for _, item in ipairs(rows) do
        local current, previous = item.current, item.previous
        if current and previous then
            item.delta_clicks = current.clicks - previous.clicks
            item.delta_impressions = current.impressions - previous.impressions
            if current.position and previous.position then
                item.delta_position = round(current.position - previous.position, 2)
            end
        end
    end
    table.sort(rows, function(a: any, b: any): boolean
        local a_impressions = a.current and a.current.impressions or -1
        local b_impressions = b.current and b.current.impressions or -1
        if a_impressions ~= b_impressions then return a_impressions > b_impressions end
        return a[dimension] < b[dimension]
    end)
    local top: {any} = {}
    for index = 1, math.min(row_limit, #rows) do top[index] = rows[index] end
    return {success = true, site_url = site, dimension = dimension,
        current = periods.current, previous = periods.previous, rows = top, row_count = #rows}
end

function M.handler(args: Args): (any?, error?)
    args = type(args) == "table" and args or ({} :: any)
    local action = args.action
    if not ACTIONS[action] then
        return tool_result.domain_error("Use list_sites, query, compare_periods, list_sitemaps, get_sitemap, or inspect_url.")
    end
    local conn, err = open_connection()
    if not conn then return nil, err end

    if action == "list_sites" then
        local r, r_err = search_console.list_sites(conn)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local sites: {any} = {}
        for _, entry in ipairs(r.data and r.data.siteEntry or {}) do
            sites[#sites + 1] = {site_url = entry.siteUrl, permission_level = entry.permissionLevel}
        end
        return {success = true, sites = sites}
    end
    if action == "query" then return query(conn, args) end
    if action == "compare_periods" then return compare_periods(conn, args) end

    local site, site_err = require_site(args)
    if not site then return site_err end
    local r, r_err
    if action == "list_sitemaps" then
        r, r_err = search_console.list_sitemaps(conn, site :: string)
    elseif action == "get_sitemap" then
        local sitemap = args.sitemap_url
        if type(sitemap) ~= "string" or not sitemap:match("^https?://[^%s]+$") then
            return tool_result.domain_error("sitemap_url must be the full URL from list_sitemaps.")
        end
        r, r_err = search_console.get_sitemap(conn, site :: string, sitemap)
    else
        local url = args.inspection_url
        if type(url) ~= "string" or not url:match("^https?://[^%s]+$") then
            return tool_result.domain_error("inspection_url must be a full HTTP or HTTPS URL in the selected property.")
        end
        r, r_err = search_console.inspect_url(conn, site :: string, url, args.language_code)
    end
    if not r then return nil, r_err end
    if not r.success then return google_error(r) end
    if action == "list_sitemaps" then
        return {success = true, site_url = site, sitemaps = r.data and r.data.sitemap or {}}
    elseif action == "get_sitemap" then
        return {success = true, site_url = site, sitemap = r.data}
    end
    return {success = true, site_url = site, inspection_result = r.data and r.data.inspectionResult}
end

return M

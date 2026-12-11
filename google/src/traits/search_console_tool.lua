-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local transport = require("transport")
local search_console = require("search_console")
local ctx = require("ctx")
local time = require("time")
local tool_result = require("tool_result")
local google_types = require("types")

-- Search Console reader: verified sites, search analytics queries, a
-- period-over-period comparison for content reviews, and sitemaps.

type Args = google_types.SearchConsoleArgs
type ToolResult = google_types.SearchConsoleToolResult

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

local function open_connection(): (google_types.Connection?, error?)
    local selected = ctx.get("connection_id")
    local conn, err = transport.connect(type(selected) == "string" and selected or nil)
    if err then
        return nil, transport.safe_error(err, "Could not open the Google connection.")
    end
    if not conn then return nil, reconnect() end
    if not conn.get_info then
        return nil, errors.new({kind = errors.INTERNAL, message = "Google connection does not provide metadata."})
    end
    local info, info_err = (conn :: google_types.ConnectionWithInfo):get_info({})
    if info_err then return nil, transport.safe_error(info_err, "Could not read Google connection metadata.") end
    if type(info) ~= "table" or info.error or type(info.provider) ~= "string" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Could not read Google connection metadata."})
    end
    if info.provider ~= google_types.PROVIDER then
        return nil, errors.new({kind = errors.INVALID, message = "Select a Google OAuth connection."})
    end
    local scopes = type(info.scopes_granted) == "string" and info.scopes_granted or ""
    for scope in scopes:gmatch("%S+") do
        if scope == READ_SCOPE or scope == WRITE_SCOPE then return conn, nil end
    end
    return nil, reconnect()
end

local function google_error(r: google_types.SearchConsoleResponse): ToolResult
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

local function integer_in(value: unknown, default: integer, low: integer, high: integer, name: string): (integer?, string?)
    if value == nil then return default, nil end
    local n = tonumber(value)
    if not n or n ~= math.floor(n) or n < low or n > high then
        return nil, name .. " must be an integer from " .. tostring(low) .. " to " .. tostring(high)
    end
    return math.floor(n) :: integer, nil
end

local function require_site(args: Args): (string?, ToolResult?)
    local site = args.site_url
    if type(site) ~= "string" or not (site:match("^https?://[^%s]+$") or site:match("^sc%-domain:[^/%s]+$")) then
        return nil, tool_result.domain_error("site_url is required: a URL-prefix property such as https://example.com/ or a domain property such as sc-domain:example.com (list_sites shows them)")
    end
    return site, nil
end

-- filter_groups turns the convenience filters into one AND filter group.
local function filter_groups(args: Args): ({ google_types.SearchConsoleFilterGroup }?, string?)
    local filters: { google_types.SearchConsoleFilter } = {}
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

local function row_metrics(row: google_types.SearchConsoleAnalyticsRow?): google_types.SearchConsoleMetrics
    if type(row) ~= "table" then return {} end
    return {
        clicks = type(row.clicks) == "number" and row.clicks or nil,
        impressions = type(row.impressions) == "number" and row.impressions or nil,
        ctr = type(row.ctr) == "number" and row.ctr or nil,
        position = type(row.position) == "number" and row.position or nil,
    }
end

local function shaped_rows(rows: { google_types.SearchConsoleAnalyticsRow }?, dimensions: { string }): { google_types.SearchConsoleQueryRow }
    local out: { google_types.SearchConsoleQueryRow } = {}
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local metrics = row_metrics(row)
        local item: google_types.SearchConsoleQueryRow = {
            clicks = metrics.clicks, impressions = metrics.impressions, ctr = metrics.ctr, position = metrics.position,
        }
        if type(row) == "table" and type(row.keys) == "table" then
            for index, name in ipairs(dimensions) do
                local key = row.keys[index]
                if type(key) == "string" then item[name] = key end
            end
        end
        out[#out + 1] = item
    end
    return out
end

local function query(conn: google_types.Connection, args: Args): (ToolResult?, error?)
    local site, site_err = require_site(args)
    if not site then return site_err end
    local dimensions: { string } = {}
    local raw = args.dimensions
    if type(raw) == "string" then raw = { raw } end
    local seen = {}
    if raw ~= nil and type(raw) ~= "table" then return tool_result.domain_error("dimensions must be an array") end
    for _, name in ipairs(raw or { "query" }) do
        if type(name) ~= "string" or not DIMENSIONS[name] then return tool_result.domain_error("Unsupported Search Console dimension") end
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

    local body: google_types.SearchConsoleQuery = {
        startDate = civil_from_days(first), endDate = civil_from_days(last),
        dimensions = #dimensions > 0 and dimensions or nil, type = kind, rowLimit = row_limit, startRow = start_row,
        dimensionFilterGroups = groups,
    }
    local r, r_err = search_console.query(conn, site, body)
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
local function compare_periods(conn: google_types.Connection, args: Args): (ToolResult?, error?)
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

    local periods: {[string]: google_types.SearchConsolePeriod} = {}
    local merged: {[string]: google_types.SearchConsoleComparisonRow} = {}
    local rows: {google_types.SearchConsoleComparisonRow} = {}
    local ranges = {
        {label = "current", first = current_first, last = last},
        {label = "previous", first = previous_first, last = previous_last},
    }
    for _, range in ipairs(ranges) do
        -- Use the same filters for aggregates and samples in both periods.
        -- Aggregate requests count traffic outside the sampled page/query rows.
        local body: google_types.SearchConsoleQuery = {
            startDate = civil_from_days(range.first), endDate = civil_from_days(range.last),
            type = kind, rowLimit = 1, dimensionFilterGroups = groups,
        }
        local aggregate, aggregate_err = search_console.query(conn, site, body)
        if not aggregate then return nil, aggregate_err end
        if not aggregate.success then return google_error(aggregate) end
        local aggregate_rows = aggregate.data and aggregate.data.rows
        local totals = row_metrics(type(aggregate_rows) == "table" and aggregate_rows[1] or nil)

        body.dimensions, body.rowLimit = {dimension}, COMPARE_FETCH_ROWS
        local sample, sample_err = search_console.query(conn, site, body)
        if not sample then return nil, sample_err end
        if not sample.success then return google_error(sample) end
        local sample_rows = sample.data and sample.data.rows
        sample_rows = type(sample_rows) == "table" and sample_rows or {}
        periods[range.label] = {
            clicks = totals.clicks, impressions = totals.impressions, ctr = totals.ctr, position = totals.position,
            date_start = body.startDate, date_end = body.endDate, returned = totals.clicks ~= nil,
            aggregation_type = aggregate.data and aggregate.data.responseAggregationType,
            sample_row_count = #sample_rows, sample_limit_reached = #sample_rows == COMPARE_FETCH_ROWS,
        }
        for _, row in ipairs(sample_rows) do
            local key = type(row) == "table" and type(row.keys) == "table" and row.keys[1] or nil
            if type(key) == "string" then
                local item = merged[key]
                if not item then
                    item = {page = dimension == "page" and key or nil, query = dimension == "query" and key or nil}
                    merged[key] = item
                    rows[#rows + 1] = item
                end
                if range.label == "current" then item.current = row_metrics(row)
                else item.previous = row_metrics(row) end
            end
        end
    end

    for _, item in ipairs(rows) do
        local current, previous = item.current, item.previous
        if current and previous then
            if current.clicks and previous.clicks then item.delta_clicks = current.clicks - previous.clicks end
            if current.impressions and previous.impressions then item.delta_impressions = current.impressions - previous.impressions end
            if current.position and previous.position then
                item.delta_position = round(current.position - previous.position, 2)
            end
        end
    end
    table.sort(rows, function(a: google_types.SearchConsoleComparisonRow, b: google_types.SearchConsoleComparisonRow): boolean
        local a_impressions = a.current and a.current.impressions or -1
        local b_impressions = b.current and b.current.impressions or -1
        if a_impressions ~= b_impressions then return a_impressions > b_impressions end
        return (a.page or a.query or "") < (b.page or b.query or "")
    end)
    local top: {google_types.SearchConsoleComparisonRow} = {}
    for index = 1, math.min(row_limit, #rows) do top[index] = rows[index] end
    return {success = true, site_url = site, dimension = dimension,
        current = periods.current, previous = periods.previous, rows = top, row_count = #rows}
end

function M.handler(args: Args): (ToolResult?, error?)
    args = type(args) == "table" and args or {}
    local action = args.action
    if type(action) ~= "string" or not ACTIONS[action] then
        return tool_result.domain_error("Use list_sites, query, compare_periods, list_sitemaps, get_sitemap, or inspect_url.")
    end
    local conn, err = open_connection()
    if not conn then return nil, err end

    if action == "list_sites" then
        local r, r_err = search_console.list_sites(conn)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local sites: {{site_url: string, permission_level: string?}} = {}
        local entries = r.data and r.data.siteEntry
        for _, entry in ipairs(type(entries) == "table" and entries or {}) do
            if type(entry) == "table" and type(entry.siteUrl) == "string" then
                sites[#sites + 1] = {site_url = entry.siteUrl, permission_level = entry.permissionLevel}
            end
        end
        return {success = true, sites = sites}
    end
    if action == "query" then return query(conn, args) end
    if action == "compare_periods" then return compare_periods(conn, args) end

    local site, site_err = require_site(args)
    if not site then return site_err end
    local r, r_err
    if action == "list_sitemaps" then
        r, r_err = search_console.list_sitemaps(conn, site)
    elseif action == "get_sitemap" then
        local sitemap = args.sitemap_url
        if type(sitemap) ~= "string" or not sitemap:match("^https?://[^%s]+$") then
            return tool_result.domain_error("sitemap_url must be the full URL from list_sitemaps.")
        end
        r, r_err = search_console.get_sitemap(conn, site, sitemap)
    else
        local url = args.inspection_url
        if type(url) ~= "string" or not url:match("^https?://[^%s]+$") then
            return tool_result.domain_error("inspection_url must be a full HTTP or HTTPS URL in the selected property.")
        end
        r, r_err = search_console.inspect_url(conn, site, url, args.language_code)
    end
    if not r then return nil, r_err end
    if not r.success then return google_error(r) end
    if action == "list_sitemaps" then
        return {success = true, site_url = site, sitemaps = r.data and r.data.sitemap or {}}
    elseif action == "get_sitemap" then
        return {success = true, site_url = site, sitemap = r.data :: google_types.JsonObject?}
    end
    return {success = true, site_url = site, inspection_result = r.data and r.data.inspectionResult}
end

return M

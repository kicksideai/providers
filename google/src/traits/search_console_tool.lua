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
}

local M = {}

-- Search Console finalizes data about three days late; ranges end there by
-- default so a period is not compared against a half-filled one.
M.DATA_LAG_DAYS = 3
M._now = function(): integer return time.now():unix() end

local DIMENSIONS = { query = true, page = true, country = true, device = true, date = true, searchAppearance = true }
local SEARCH_TYPES = { web = true, image = true, video = true, news = true, discover = true, googleNews = true }
local DEVICES = { DESKTOP = true, MOBILE = true, TABLET = true }
local COMPARE_FETCH_ROWS = 1000

local function connection_id(): string?
    local configured = ctx.get("connection_id")
    if type(configured) == "string" and configured ~= "" then return configured end
    return nil
end

local function google_error(r: any): any
    return tool_result.domain_error(r.error, r)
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

M.civil_from_days = civil_from_days
M.parse_day = parse_day

local function today(): integer
    return math.floor(M._now() / 86400)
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
    if type(site) ~= "string" or site == "" then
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

local function default_range(days: integer): (integer, integer)
    local last = today() - M.DATA_LAG_DAYS
    return last - days + 1, last
end

local function query(conn: any, args: Args): (any?, error?)
    local site, site_err = require_site(args)
    if not site then return site_err end
    local dimensions: { string } = {}
    local raw = args.dimensions
    if type(raw) == "string" then raw = { raw } end
    for _, name in ipairs(type(raw) == "table" and raw or { "query" }) do
        if not DIMENSIONS[name] then return tool_result.domain_error("Unsupported dimension: " .. tostring(name)) end
        dimensions[#dimensions + 1] = name
    end
    local first, last = default_range(28)
    if args.date_start ~= nil then
        local day = parse_day(tostring(args.date_start))
        if not day then return tool_result.domain_error("date_start must be YYYY-MM-DD") end
        first = day
    end
    if args.date_end ~= nil then
        local day = parse_day(tostring(args.date_end))
        if not day then return tool_result.domain_error("date_end must be YYYY-MM-DD") end
        last = day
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
        dimensions = dimensions, type = kind, rowLimit = row_limit, startRow = start_row,
        dimensionFilterGroups = groups,
    }
    local r, r_err = search_console.query(conn, site :: string, body)
    if not r then return nil, r_err end
    if not r.success then return google_error(r) end
    local rows = shaped_rows(r.data and r.data.rows, dimensions)
    return { success = true, site_url = site, date_start = body.startDate, date_end = body.endDate,
        dimensions = dimensions, rows = rows, start_row = start_row,
        next_start_row = #rows == row_limit and start_row + row_limit or nil }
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

    local last = today() - M.DATA_LAG_DAYS
    if args.date_end ~= nil then
        local day = parse_day(tostring(args.date_end))
        if not day then return tool_result.domain_error("date_end must be YYYY-MM-DD") end
        last = day
    end
    local current_first = last - days + 1
    local previous_last = current_first - 1
    local previous_first = previous_last - days + 1

    local periods = {}
    for index, range in ipairs({ { current_first, last }, { previous_first, previous_last } }) do
        local body = { startDate = civil_from_days(range[1]), endDate = civil_from_days(range[2]), dimensions = { dimension },
            type = kind, rowLimit = COMPARE_FETCH_ROWS, dimensionFilterGroups = groups }
        local r, r_err = search_console.query(conn, site :: string, body)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        periods[index] = { range = body, rows = r.data and r.data.rows or {} }
    end

    local merged: { [string]: any } = {}
    local order: { string } = {}
    local totals = { current = { clicks = 0, impressions = 0 }, previous = { clicks = 0, impressions = 0 } }
    for index, label in ipairs({ "current", "previous" }) do
        for _, row in ipairs(periods[index].rows) do
            local key = row.keys and row.keys[1]
            if type(key) == "string" then
                if not merged[key] then merged[key] = { [dimension] = key }; order[#order + 1] = key end
                merged[key][label] = { clicks = row.clicks or 0, impressions = row.impressions or 0, ctr = row.ctr, position = row.position }
                totals[label].clicks = totals[label].clicks + (row.clicks or 0)
                totals[label].impressions = totals[label].impressions + (row.impressions or 0)
            end
        end
    end
    local rows: { any } = {}
    for _, key in ipairs(order) do
        local item = merged[key]
        local now, before = item.current or { clicks = 0, impressions = 0 }, item.previous or { clicks = 0, impressions = 0 }
        item.current, item.previous = now, before
        item.delta_clicks = now.clicks - before.clicks
        item.delta_impressions = now.impressions - before.impressions
        if now.position and before.position then item.delta_position = round(now.position - before.position, 2) end
        rows[#rows + 1] = item
    end
    table.sort(rows, function(a: any, b: any): boolean
        if a.current.impressions ~= b.current.impressions then return a.current.impressions > b.current.impressions end
        return a[dimension] < b[dimension]
    end)
    local top: { any } = {}
    for index = 1, math.min(row_limit, #rows) do top[index] = rows[index] end
    return { success = true, site_url = site, dimension = dimension,
        current = { date_start = periods[1].range.startDate, date_end = periods[1].range.endDate, clicks = totals.current.clicks, impressions = totals.current.impressions },
        previous = { date_start = periods[2].range.startDate, date_end = periods[2].range.endDate, clicks = totals.previous.clicks, impressions = totals.previous.impressions },
        rows = top, row_count = #rows }
end

function M.handler(args: Args): (any?, error?)
    args = type(args) == "table" and args or ({} :: any)
    local action = args.action
    if action ~= "list_sites" and action ~= "query" and action ~= "compare_periods" and action ~= "list_sitemaps" then
        return tool_result.domain_error("unknown action '" .. tostring(action) .. "'. Use: list_sites, query, compare_periods, list_sitemaps")
    end
    local conn, err = transport.connect(connection_id())
    if not conn then return nil, err end

    if action == "list_sites" then
        local r, r_err = search_console.list_sites(conn)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        local sites: { any } = {}
        for _, entry in ipairs(r.data and r.data.siteEntry or {}) do
            sites[#sites + 1] = { site_url = entry.siteUrl, permission_level = entry.permissionLevel }
        end
        return { success = true, sites = sites }
    elseif action == "list_sitemaps" then
        local site, site_err = require_site(args)
        if not site then return site_err end
        local r, r_err = search_console.list_sitemaps(conn, site :: string)
        if not r then return nil, r_err end
        if not r.success then return google_error(r) end
        return { success = true, site_url = site, sitemaps = r.data and r.data.sitemap or {} }
    elseif action == "query" then
        return query(conn, args)
    end
    return compare_periods(conn, args)
end

return M

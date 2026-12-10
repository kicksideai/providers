-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local transport = require("transport")
local search_console = require("search_console")
local tool = require("tool")

-- 2026-12-10T12:00:00Z; with the three-day data lag the default range ends 2026-12-07.
local NOW = 1796904000

local function with_fake(answer: any, fn: any)
    local calls: { any } = {}
    local saved = { connect = transport.connect, get = transport.get, post = transport.post, now = tool._now }
    transport.connect = function(): (any, any) return { access_token = "token" }, nil end
    transport.get = function(_, endpoint: string, query: any): any
        calls[#calls + 1] = { method = "GET", endpoint = endpoint, query = query }
        return answer(calls[#calls])
    end
    transport.post = function(_, endpoint: string, body: any): any
        calls[#calls + 1] = { method = "POST", endpoint = endpoint, body = body }
        return answer(calls[#calls])
    end
    tool._now = function(): integer return NOW end
    local ok, err = pcall(fn, calls)
    transport.connect, transport.get, transport.post, tool._now = saved.connect, saved.get, saved.post, saved.now
    if not ok then error(err) end
end

local function rows(list: any): any
    return function(): any return { success = true, data = { rows = list } } end
end

local function define_tests()
    test.describe("Google Search Console", function()
        test.it("does civil date arithmetic without the host time zone", function()
            test.eq(tool.civil_from_days(0), "1970-01-01")
            test.eq(tool.parse_day("2024-02-29"), (tool.parse_day("2024-03-01") :: integer) - 1)
            test.eq(tool.civil_from_days((tool.parse_day("2026-12-31") :: integer) + 1), "2027-01-01")
            test.is_nil(tool.parse_day("2026-02-30"))
            test.is_nil(tool.parse_day("12/01/2026"))
        end)

        test.it("lists verified sites in a compact shape", function()
            with_fake(function(): any
                return { success = true, data = { siteEntry = {
                    { siteUrl = "https://example.com/", permissionLevel = "siteOwner" },
                    { siteUrl = "sc-domain:example.com", permissionLevel = "siteFullUser" },
                } } }
            end, function(calls)
                local result = tool.handler({ action = "list_sites" })
                test.is_true(result.success)
                test.eq(#result.sites, 2)
                test.eq(result.sites[2].site_url, "sc-domain:example.com")
                test.eq(calls[1].endpoint, "https://www.googleapis.com/webmasters/v3/sites")
            end)
        end)

        test.it("queries with default dates, encoded property paths and named row keys", function()
            with_fake(rows({ { keys = { "ai agents", "https://example.com/a/" }, clicks = 3, impressions = 120, ctr = 0.025, position = 8.4 } }), function(calls)
                local result = tool.handler({ action = "query", site_url = "sc-domain:example.com", dimensions = { "query", "page" },
                    page_contains = "/blog/", device = "mobile", row_limit = 1 })
                test.is_true(result.success)
                test.eq(calls[1].method, "POST")
                test.eq(calls[1].endpoint, "https://www.googleapis.com/webmasters/v3/sites/sc-domain%3Aexample.com/searchAnalytics/query")
                test.eq(calls[1].body.startDate, "2026-11-10")
                test.eq(calls[1].body.endDate, "2026-12-07")
                test.eq(calls[1].body.type, "web")
                local filters = calls[1].body.dimensionFilterGroups[1].filters
                test.eq(filters[1].dimension, "page")
                test.eq(filters[1].operator, "contains")
                test.eq(filters[2].expression, "MOBILE")
                test.eq(result.rows[1].query, "ai agents")
                test.eq(result.rows[1].page, "https://example.com/a/")
                test.eq(result.rows[1].impressions, 120)
                test.eq(result.next_start_row, 1)
            end)
        end)

        test.it("compares two equal periods by page with deltas, largest first", function()
            local answers: any = {
                { { keys = { "/a" }, clicks = 10, impressions = 500, ctr = 0.02, position = 6.0 }, { keys = { "/b" }, clicks = 1, impressions = 900, ctr = 0.001, position = 11.5 } },
                { { keys = { "/a" }, clicks = 4, impressions = 300, ctr = 0.013, position = 9.25 }, { keys = { "/gone" }, clicks = 2, impressions = 50, ctr = 0.04, position = 20 } },
            }
            with_fake(function(call: any): any
                local index = call.body.endDate == "2026-12-07" and 1 or 2
                return { success = true, data = { rows = answers[index] } }
            end, function(calls)
                local result = tool.handler({ action = "compare_periods", site_url = "https://example.com/", days = 7 })
                test.is_true(result.success)
                test.eq(#calls, 2)
                test.eq(result.current.date_start, "2026-12-01")
                test.eq(result.current.date_end, "2026-12-07")
                test.eq(result.previous.date_start, "2026-11-24")
                test.eq(result.previous.date_end, "2026-11-30")
                test.eq(result.current.impressions, 1400)
                test.eq(result.row_count, 3)
                test.eq(result.rows[1].page, "/b")
                test.eq(result.rows[1].previous.impressions, 0)
                test.eq(result.rows[2].page, "/a")
                test.eq(result.rows[2].delta_clicks, 6)
                test.eq(result.rows[2].delta_impressions, 200)
                test.eq(result.rows[2].delta_position, -3.25)
                test.eq(result.rows[3].page, "/gone")
                test.eq(result.rows[3].current.impressions, 0)
            end)
        end)

        test.it("rejects bad arguments before calling Google", function()
            with_fake(rows({}), function(calls)
                test.is_false(tool.handler({ action = "query" }).success)
                test.is_false(tool.handler({ action = "query", site_url = "https://example.com/", dimensions = { "keyword" } }).success)
                test.is_false(tool.handler({ action = "query", site_url = "https://example.com/", date_start = "2026-13-01" }).success)
                test.is_false(tool.handler({ action = "query", site_url = "https://example.com/", date_start = "2026-12-05", date_end = "2026-12-01" }).success)
                test.is_false(tool.handler({ action = "query", site_url = "https://example.com/", row_limit = 30000 }).success)
                test.is_false(tool.handler({ action = "query", site_url = "https://example.com/", device = "watch" }).success)
                test.is_false(tool.handler({ action = "compare_periods", site_url = "https://example.com/", dimension = "country" }).success)
                test.is_false(tool.handler({ action = "delete_site", site_url = "https://example.com/" }).success)
                test.eq(#calls, 0)
            end)
        end)

        test.it("passes Google's rejection through as a domain error", function()
            with_fake(function(): any return { success = false, error = "User does not have sufficient permission for site", status_code = 403 } end, function()
                local result = tool.handler({ action = "list_sitemaps", site_url = "https://other.example/" })
                test.is_false(result.success)
                test.contains(result.error, "permission")
            end)
        end)

        test.it("builds the sitemaps path from the property", function()
            with_fake(function(): any return { success = true, data = { sitemap = { { path = "https://example.com/sitemap.xml" } } } } end, function(calls)
                local result = search_console.list_sitemaps({} :: any, "https://example.com/")
                test.is_true(result.success)
                test.eq(calls[1].endpoint, "https://www.googleapis.com/webmasters/v3/sites/https%3A%2F%2Fexample.com%2F/sitemaps")
            end)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local ctx = require("ctx")
local endpoints = require("endpoints")
local capacity_http = require("capacity_http")
local transport = require("transport")
local google_types = require("types")

local search_console = {}

local function request(conn: google_types.Connection, method: string, endpoint: string, path: string, body: any?): (google_types.Result?, error?)
    local deadline = ctx.get("deadline")
    local result, err = transport.request_json(conn, method,
        endpoints.get("kickside.google:endpoints", endpoint) .. path, body, nil,
        {deadline = type(deadline) == "string" and deadline or nil, safe_errors = true})
    if err then
        if errors.is(err, errors.RATE_LIMITED) then return nil, err end
        return nil, errors.new({kind = err:kind(), retryable = err:retryable(),
            message = "Google Search Console request could not complete (" .. tostring(err:kind()) .. ")."})
    end
    if result and result.error_kind == "rate_limited" then
        return nil, capacity_http.rate_limit("Google Search Console rate limit reached.", result.retry_after_ms or 60000)
    end
    return result, nil
end

-- Each property and sitemap URL occupies one escaped path segment.
local function site_path(site_url: string): string
    return "/sites/" .. transport.encode_segment(site_url)
end

function search_console.list_sites(conn: google_types.Connection): (google_types.Result?, error?)
    return request(conn, "GET", "search_console", "/sites")
end

function search_console.query(conn: google_types.Connection, site_url: string, body: any): (google_types.Result?, error?)
    return request(conn, "POST", "search_console", site_path(site_url) .. "/searchAnalytics/query", body)
end

function search_console.list_sitemaps(conn: google_types.Connection, site_url: string): (google_types.Result?, error?)
    return request(conn, "GET", "search_console", site_path(site_url) .. "/sitemaps")
end

function search_console.get_sitemap(conn: google_types.Connection, site_url: string, sitemap_url: string): (google_types.Result?, error?)
    return request(conn, "GET", "search_console", site_path(site_url) .. "/sitemaps/" .. transport.encode_segment(sitemap_url))
end

function search_console.inspect_url(conn: google_types.Connection, site_url: string, url: string, language_code: string?): (google_types.Result?, error?)
    return request(conn, "POST", "search_console_inspection", "/urlInspection/index:inspect",
        {siteUrl = site_url, inspectionUrl = url, languageCode = language_code})
end

return search_console

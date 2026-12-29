-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local ctx = require("ctx")
local endpoints = require("endpoints")
local capacity_http = require("capacity_http")
local transport = require("transport")
local redact = require("credential_redaction").new()
local google_types = require("types")

local search_console = {}

local REQUEST_FAILED = "Google Search Console request could not complete."

local function rejection_message(status_code: number?): string
    if status_code == 403 then
        return "Google denied access. Check the connection's Search Console property permissions."
    elseif status_code == 404 then
        return "Google could not find the requested Search Console property or sitemap."
    elseif status_code == 401 then
        return "Google rejected the connection. Reconnect the Google account."
    end
    return "Google Search Console rejected the request (HTTP " .. tostring(status_code) .. ")."
end

local function request(conn: google_types.Connection, method: string, endpoint: string, path: string,
        body: google_types.SearchConsoleQuery | google_types.SearchConsoleInspection | nil): (google_types.SearchConsoleResponse?, error?)
    local base = endpoints.get("kickside.google:endpoints", endpoint)
    if not base:match("^https://[^/%s]+") then
        return nil, errors.new({kind = errors.INVALID, message = "Google Search Console requires an HTTPS endpoint."})
    end
    local deadline = ctx.get("deadline")
    local result, err = transport.request_json(conn, method, base .. path, body, nil,
        {deadline = type(deadline) == "string" and deadline or nil})
    if err then
        if errors.is(err, errors.RATE_LIMITED) then return nil, err end
        return nil, redact.wrap(err, REQUEST_FAILED)
    end
    if not result then return nil, nil end
    if result.error_kind == "rate_limited" then
        return nil, capacity_http.rate_limit("Google Search Console rate limit reached.", result.retry_after_ms or 60000)
    end
    if result.error_kind == "invalid_response" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = REQUEST_FAILED})
    end
    if not result.success then
        return {success = false, status_code = result.status_code, error = rejection_message(result.status_code)}, nil
    end
    if type(result.data) ~= "table" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = REQUEST_FAILED})
    end
    return result :: google_types.SearchConsoleResponse, nil
end

-- Each property and sitemap URL occupies one escaped path segment.
local function site_path(site_url: string): string
    return "/sites/" .. transport.encode_segment(site_url)
end

function search_console.list_sites(conn: google_types.Connection): (google_types.SearchConsoleResponse?, error?)
    return request(conn, "GET", "search_console", "/sites")
end

function search_console.query(conn: google_types.Connection, site_url: string,
        body: google_types.SearchConsoleQuery): (google_types.SearchConsoleResponse?, error?)
    return request(conn, "POST", "search_console", site_path(site_url) .. "/searchAnalytics/query", body)
end

function search_console.list_sitemaps(conn: google_types.Connection, site_url: string): (google_types.SearchConsoleResponse?, error?)
    return request(conn, "GET", "search_console", site_path(site_url) .. "/sitemaps")
end

function search_console.get_sitemap(conn: google_types.Connection, site_url: string, sitemap_url: string): (google_types.SearchConsoleResponse?, error?)
    return request(conn, "GET", "search_console", site_path(site_url) .. "/sitemaps/" .. transport.encode_segment(sitemap_url))
end

function search_console.inspect_url(conn: google_types.Connection, site_url: string, url: string,
        language_code: string?): (google_types.SearchConsoleResponse?, error?)
    return request(conn, "POST", "search_console_inspection", "/urlInspection/index:inspect",
        {siteUrl = site_url, inspectionUrl = url, languageCode = language_code})
end

return search_console

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local http = require("http")
local json = require("json")
local ctx = require("ctx")
local funcs = require("funcs")

local PROPERTY = "https://example.com/"
local DOMAIN = "sc-domain:example.com"
local SITEMAP = PROPERTY .. "map.xml?one=1&two=2"
local ACCESS_TOKEN = "fixture-gsc-access-token"

local function rejection(res: any, status: number, reason: string): any
    res:set_status(status)
    return res:write_json({error = {message = "Fixture upstream echoed " .. ACCESS_TOKEN, errors = {{reason = reason}}}})
end

local function query(res: any, site: string, body: any): any
    if site == "sc-domain:empty.example" then return res:write_json({responseAggregationType = "byProperty"}) end
    if site == PROPERTY then
        local group = body.dimensionFilterGroups and body.dimensionFilterGroups[1]
        local filters = group and group.filters or {}
        if body.startDate ~= "2026-02-01" or body.endDate ~= "2026-02-28" or body.type ~= "image"
            or body.dimensions[1] ~= "page" or body.dimensions[2] ~= "country"
            or group.groupType ~= "and" or #filters ~= 4
            or filters[1].operator ~= "contains" or filters[1].expression ~= "/guide?"
            or filters[2].dimension ~= "query" or filters[2].expression ~= "setup"
            or filters[3].expression ~= "usa" or filters[4].expression ~= "MOBILE"
            or body.rowLimit ~= 2 then
            return rejection(res, 400, "badQueryShape")
        end
        local rows: {any} = {}
        local pages = {"guide?a=1", "guide?a=2", "guide?a=3"}
        for index = body.startRow + 1, math.min(body.startRow + body.rowLimit, #pages) do
            rows[#rows + 1] = {keys = {PROPERTY .. pages[index], "usa"}, clicks = 12 - index, impressions = 20,
                ctr = (12 - index) / 20, position = 3}
        end
        return res:write_json({rows = rows, responseAggregationType = "byPage"})
    end
    if site ~= DOMAIN then return rejection(res, 404, "unknownProperty") end

    if body.dimensionFilterGroups and body.dimensionFilterGroups[1].filters[1].expression ~= "/guide?" then
        return rejection(res, 400, "badComparisonFilter")
    end
    local current = body.endDate == "2026-02-28"
    if not body.dimensions or #body.dimensions == 0 then
        return res:write_json({rows = {{clicks = current and 5000 or 4000, impressions = 20000, ctr = 0.25,
            position = 4}}, responseAggregationType = "byProperty"})
    end
    local rows: {any} = {{keys = {"shared"}, clicks = current and 20 or 18, impressions = 90, ctr = 0.2, position = 3}}
    rows[2] = {keys = {current and "current-only" or "previous-only"}, clicks = 10, impressions = 50, ctr = 0.2, position = 9}
    -- Fill the sampled page. The aggregate includes traffic outside it.
    for index = 3, body.rowLimit do
        rows[index] = {keys = {"other-" .. tostring(index)}, clicks = 1, impressions = 2, ctr = 0.5, position = 20}
    end
    return res:write_json({rows = rows, responseAggregationType = "byPage"})
end

local function handle(): any
    local req, res = http.request(), http.response()
    if req:header("Authorization") ~= "Bearer " .. ACCESS_TOKEN then return rejection(res, 401, "invalidCredentials") end
    local site, sitemap = req:param("site"), req:param("sitemap")
    if req:method() == "POST" then
        local body = json.decode(assert(req:body())) :: any
        if not site or site == "" then
            if body.siteUrl ~= PROPERTY or body.inspectionUrl ~= PROPERTY .. "guide?a=1&b=2" or body.languageCode ~= "en-US" then
                return rejection(res, 400, "badInspectionShape")
            end
            return res:write_json({inspectionResult = {indexStatusResult = {verdict = "PASS", pageFetchState = "SUCCESSFUL"}}})
        end
        return query(res, site, body)
    end
    if not site or site == "" then
        return res:write_json({siteEntry = {{siteUrl = PROPERTY, permissionLevel = "siteOwner"},
            {siteUrl = DOMAIN, permissionLevel = "siteFullUser"}}})
    end
    if site == "sc-domain:forbidden.example" then return rejection(res, 403, "forbidden") end
    if site == "sc-domain:quota.example" or site == "sc-domain:throttled.example" then
        res:set_header("Retry-After", "30")
        return rejection(res, site == "sc-domain:quota.example" and 403 or 429, "userRateLimitExceeded")
    end
    if site == "sc-domain:invalid-json.example" then return res:write("not JSON") end
    if site == "sc-domain:echo.example" then return res:write_json({sitemap = {{path = ACCESS_TOKEN}}}) end
    if site == "sc-domain:escaped-value.example" then
        return res:write([[{"sitemap":[{"path":"\u0066ixture-gsc-access-token"}]}]])
    end
    if site == "sc-domain:escaped-key.example" then
        return res:write([[{"sitemap":[{"\u0066ixture-gsc-access-token":true}]}]])
    end
    if site == "sc-domain:empty.example" then return res:write_json({}) end
    if site ~= PROPERTY then return rejection(res, 404, "unknownProperty") end
    local entry = {path = SITEMAP, type = "sitemap", isPending = false, errors = "0"}
    if not sitemap or sitemap == "" then return res:write_json({sitemap = {entry}}) end
    if sitemap ~= SITEMAP then return rejection(res, 404, "sitemapNotFound") end
    return res:write_json(entry)
end

local function get_info(request: any): (any?, error?)
    local fixture_error = ctx.get("gsc_info_error")
    if fixture_error == "native" then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Fixture metadata unavailable", retryable = true,
            details = {code = "fixture_info_unavailable", retry_after_ms = 500}})
    end
    if fixture_error == "legacy" then return {error = "Fixture metadata unavailable"} end
    return funcs.call("kickside.oauth.binding:get_info_func", request)
end

local function call_reader(args: any): (any?, error?)
    return funcs.call("kickside.google.traits:search_console_read_tool", args)
end

return {handle = handle, get_info = get_info, call_reader = call_reader}

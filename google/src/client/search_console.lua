-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local endpoints = require("endpoints")
-- Google Search Console read-only domain service over the transport: verified
-- sites, search analytics queries and sitemaps (Search Console API v3).

local transport = require("transport")
local google_types = require("types")

local search_console = {}

local function api(): string
    return endpoints.get("kickside.google:endpoints", "search_console")
end

-- site_segment encodes a property as one path segment. URL-prefix properties
-- are full URLs (https://example.com/) and domain properties use the
-- sc-domain: prefix (sc-domain:example.com); both must be escaped whole.
local function site_segment(site_url: string): string
    return transport.encode_segment(tostring(site_url or ""))
end

function search_console.list_sites(conn: google_types.Connection): (google_types.Result?, error?)
    return transport.get(conn, api() .. "/sites", nil)
end

function search_console.query(conn: google_types.Connection, site_url: string, body: any): (google_types.Result?, error?)
    return transport.post(conn, api() .. "/sites/" .. site_segment(site_url) .. "/searchAnalytics/query", body)
end

function search_console.list_sitemaps(conn: google_types.Connection, site_url: string): (google_types.Result?, error?)
    return transport.get(conn, api() .. "/sites/" .. site_segment(site_url) .. "/sitemaps", nil)
end

return search_console

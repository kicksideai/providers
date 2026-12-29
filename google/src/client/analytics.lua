local endpoints = require("endpoints")
-- Google Analytics Admin/Data read-only domain service over the transport.

local transport = require("transport")
local google_types = require("types")
local pagination = require("pagination")

local analytics = {}

local function ga_admin_api(): string
    return endpoints.get("kickside.google:endpoints", "analytics_admin")
end
local function ga_data_api(): string
    return endpoints.get("kickside.google:endpoints", "analytics_data")
end
local DEFAULT_PAGE_SIZE = 50
local MAX_PAGE_SIZE = 200

local function property_segment(property_id: string): (string?, string?)
    if type(property_id) ~= "string" then return nil, "property_id is required" end
    local id = property_id
    if id:sub(1, 11) == "properties/" then id = id:sub(12) end
    return transport.path_segment(id, "property_id")
end

local function account_segment(account_id: string): (string?, string?)
    if type(account_id) ~= "string" then return nil, "account_id is required" end
    local raw = account_id
    if raw:sub(1, 9) == "accounts/" then raw = raw:sub(10) end
    local encoded, err = transport.path_segment(raw, "account_id")
    if not encoded then return nil, err end
    if raw:find("[^%w%-_]") then return nil, "account_id contains invalid characters" end
    return encoded, nil
end

function analytics.list_properties(conn: google_types.Connection, account_id: string, max_results: number?, page_token: string?, fields: string?): (google_types.Result?, error?)
    local size, size_err = pagination.page_size(max_results, DEFAULT_PAGE_SIZE, MAX_PAGE_SIZE, "max_results")
    if size_err then return { success = false, error = size_err } end
    local account, account_err = account_segment(account_id)
    if not account then return { success = false, error = account_err } end
    local query: { [string]: any } = {
        fields = "nextPageToken,properties(" .. (fields or "name,displayName,propertyType,parent,timeZone,currencyCode,createTime,updateTime") .. ")",
        filter = "parent:accounts/" .. account,
        pageSize = size,
    }
    if page_token and page_token ~= "" then query.pageToken = page_token end
    return transport.get(conn, ga_admin_api() .. "/properties", query)
end

function analytics.list_account_summaries(conn: google_types.Connection, max_results: number?, page_token: string?): (google_types.Result?, error?)
    local size, size_err = pagination.page_size(max_results, DEFAULT_PAGE_SIZE, MAX_PAGE_SIZE, "max_results")
    if size_err then return { success = false, error = size_err } end
    local query: { [string]: any } = { pageSize = size }
    if page_token and page_token ~= "" then query.pageToken = page_token end
    return transport.get(conn, ga_admin_api() .. "/accountSummaries", query)
end

function analytics.run_report(conn: google_types.Connection, property_id: string, body: any): (google_types.Result?, error?)
    local segment, seg_err = property_segment(property_id)
    if not segment then return { success = false, error = seg_err } end
    return transport.post(conn, ga_data_api() .. "/properties/" .. segment .. ":runReport", body)
end

return analytics

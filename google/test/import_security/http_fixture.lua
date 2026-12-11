-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local http_client = require("http_client")
local json = require("json")

return {request = function(method: string, endpoint: string, options: any): (any?, error?)
    if endpoint:match("^https://127%.0%.0%.1:%d+/search%-console/") then
        endpoint = endpoint:gsub("^https:", "http:")
    end
    if endpoint:find("redirect.example", 1, true) then
        -- Model the no_redirect option before the local HTTP fixture, which runs
        -- on released Wippy versions that follow redirects unconditionally.
        if options.no_redirect == true then return {status_code = 302, body = ""} end
        endpoint = endpoint:gsub("redirect%.example", "empty.example")
    end
    if endpoint:find("transport-error.example", 1, true) then
        return nil, errors.new({kind = errors.UNAVAILABLE, message = "Fixture transport unavailable", retryable = true,
            details = {code = "fixture_transport_unavailable", retry_after_ms = 250,
                upstream = options.headers.Authorization}})
    end
    if endpoint:find("private.example", 1, true) then
        endpoint = endpoint:gsub("127%.0%.0%.1", "127.0.0.2"):gsub("private%.example", "empty.example")
    end
    if endpoint:find("https://sheets.googleapis.com/", 1, true) == 1 then
        if endpoint:find("/values/", 1, true) then
            return {status_code = 200, body = json.encode({range = "Sheet1!A1:A2", values = {{"Value"}, {"imported"}}})}, nil
        end
        return {status_code = 200, body = json.encode({sheets = {{data = {{rowData = {}}}}}})}, nil
    end
    if endpoint:find("googleapis.com", 1, true) then error("Unexpected Google HTTP request in test") end
    return http_client.request(method, endpoint, options)
end}

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local http = require("http_client")
local json = require("json")
local registry = require("registry")

local DOCUMENT = "http://127.0.0.1:19129/api/public/mcp-client/client-metadata.json"
local HANDLER = "kickside.mcp_client.oauth.api:client_metadata"
local ADDRESS = "app:public_api_url"

local function fetch(): (number, any)
    local response, err = http.get(DOCUMENT)
    test.is_nil(err)
    return response.status_code, assert(json.decode(response.body))
end

local function update(entry: any, data: any)
    local change = assert(registry.snapshot()):changes()
    change:update({ id = entry.id, kind = entry.kind, meta = entry.meta, data = data })
    local _, err = change:apply()
    test.is_nil(err)
end

local function define_tests()
    test.describe("MCP client metadata document", function()
        test.it("names this installation to a caller without a session", function()
            local status, document = fetch()
            test.eq(status, 200, tostring(document.error))
            test.eq(document.client_id, DOCUMENT)
            test.eq(document.redirect_uris[1], "http://127.0.0.1:19129/api/public/oauth/callback")
            test.eq(document.token_endpoint_auth_method, "none")
        end)

        test.it("says the address is not configured when the host sets none", function()
            local entry = assert(registry.get(ADDRESS))
            local unset: any = {}
            for key, value in pairs(entry.data) do unset[key] = value end
            unset.default = nil
            update(entry, unset)
            local ok, err = pcall(function()
                local status, document = fetch()
                test.eq(status, 500)
                test.eq(document.error, "PUBLIC_API_URL is not configured")
            end)
            update(entry, entry.data)
            assert(ok, tostring(err))
        end)

        test.it("answers the reason the address cannot be read", function()
            local entry = assert(registry.get(HANDLER))
            local refused: any = {}
            for key, value in pairs(entry.data) do refused[key] = value end
            refused.security = nil
            update(entry, refused)
            local ok, err = pcall(function()
                local status, document = fetch()
                test.eq(status, 500)
                test.is_true(tostring(document.error):find("PUBLIC_API_URL is not configured", 1, true) == nil, document.error)
                test.is_true(tostring(document.error):lower():find("not allowed", 1, true) ~= nil, document.error)
            end)
            update(entry, entry.data)
            assert(ok, tostring(err))
        end)
    end)
end

return { run = test.run_cases(define_tests) }

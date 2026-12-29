-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Test-only probe function that runs under the exact production tool_security
-- policies + host DB read (zero wildcards) while mocking api._http in-frame so
-- live OAuth resolution, workspace settings reads, and real capacity_http.wrap
-- are exercised completely offline without external network calls.

local json = require("json")
local api = require("api")
local service = require("service")

local M = {}

function M.run(args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local prod_oauth_id = tostring(a.prod_oauth_id or "")
    local demo_oauth_id = tostring(a.demo_oauth_id or "")

    local orig_http = api._http
    local seen_urls: { string } = {}
    local demo_hits = 0

    api._http = {
        request = function(_m: string, url: string, opts: any): (any?, error?)
            seen_urls[#seen_urls + 1] = url
            if url == "https://account.docusign.com/oauth/userinfo" then
                if opts.headers.Authorization ~= "Bearer ds_live_oauth_token_999" then
                    return { status_code = 401, url = url, body = '{"error":"bad_token"}' }, nil
                end
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        accounts = {
                            { account_id = "acc-live-prod-other", base_uri = "https://na2.docusign.net", is_default = true },
                            { account_id = "acc-live-prod", base_uri = "https://na1.docusign.net", is_default = false },
                        },
                    }),
                }, nil
            elseif url == "https://na1.docusign.net/restapi/v2.1/accounts/acc-live-prod" then
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({ accountIdGuid = "acc-live-prod", accountName = "Live OAuth Prod" }),
                }, nil
            elseif url == "https://account-d.docusign.com/oauth/userinfo" then
                if opts.headers.Authorization ~= "Bearer ds_live_demo_oauth_tok_888" then
                    return { status_code = 401, url = url, body = '{"error":"bad_token"}' }, nil
                end
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        accounts = {
                            { account_id = "acc-live-demo-other", base_uri = "https://demo.docusign.net", is_default = true },
                            { account_id = "acc-live-demo", base_uri = "https://demo.docusign.net", is_default = false },
                        },
                    }),
                }, nil
            elseif url == "https://demo.docusign.net/restapi/v2.1/accounts/acc-live-demo" then
                demo_hits = demo_hits + 1
                return {
                    status_code = 429,
                    url = url,
                    headers = { ["Retry-After"] = "60" },
                    body = json.encode({ errorCode = "RATE_LIMITED", message = "slow down" }),
                }, nil
            end
            return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected url: " .. url })
        end,
    }

    local prod_res, prod_err = service.get_account(prod_oauth_id)
    local demo_r1, demo_e1 = service.get_account(demo_oauth_id)
    local demo_r2, demo_e2 = service.get_account(demo_oauth_id)

    api._http = orig_http

    local e2_kind = demo_e2 and demo_e2:kind() or nil
    local e2_details = demo_e2 and demo_e2:details() or nil
    return {
        prod_res = prod_res,
        prod_err = prod_err and tostring(prod_err) or nil,
        demo_r1 = demo_r1,
        demo_e1 = demo_e1 and tostring(demo_e1) or nil,
        demo_r2 = demo_r2,
        demo_e2_kind = e2_kind,
        demo_e2_scope = type(e2_details) == "table" and e2_details.scope or nil,
        demo_hits = demo_hits,
        seen_urls = seen_urls,
    }, nil
end

return M

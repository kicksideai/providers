-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local json = require("json")
local connector = require("connector")
local authorize = require("authorize")

local ENDPOINTS = {
    authorize = "https://github.com/login/oauth/authorize",
    token = "https://github.com/login/oauth/access_token",
    userinfo = "https://api.github.com/user",
    emails = "https://api.github.com/user/emails",
}

local CONNECTOR = {
    name = "github",
    client_id = "cid",
    client_secret = "csecret",
    endpoints = ENDPOINTS,
}

local PARAMS = {
    code = "code-123",
    redirect_uri = "https://app.example.test/api/public/sso/github/callback",
}

local function make_client(overrides: any)
    local seen = { post = {}, get = {} }
    local client = {
        post = function(url: string, opts: any)
            seen.post[#seen.post + 1] = { url = url, opts = opts }
            if overrides.post then return overrides.post(url, opts) end
            return {
                status_code = 200,
                url = url,
                body = json.encode({ access_token = "gho_valid_token" }),
            }, nil
        end,
        get = function(url: string, opts: any)
            seen.get[#seen.get + 1] = { url = url, opts = opts }
            if overrides.get then return overrides.get(url, opts) end
            if url == ENDPOINTS.userinfo then
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        id = 12345,
                        login = "octocat",
                        name = "The Octocat",
                        avatar_url = "https://avatars.githubusercontent.com/u/12345",
                    }),
                }, nil
            end
            return {
                status_code = 200,
                url = url,
                body = json.encode({
                    { email = "octo@example.test", primary = true, verified = true },
                }),
            }, nil
        end,
    }
    return client, seen
end

local function define_tests()
    test.describe("sso-github connector hardening", function()
        test.it("sends timeout and max_response_body on every HTTP call and verifies origin parity", function()
            local client, seen = make_client({})
            local res = connector.complete(CONNECTOR, PARAMS, client)
            test.is_nil(res.error)
            test.not_nil(res.identity)
            test.eq(res.identity.subject, "12345")
            test.eq(res.identity.email, "octo@example.test")
            test.is_true(res.identity.email_verified)
            test.eq(res.identity.name, "The Octocat")
            test.eq(res.identity.avatar, "https://avatars.githubusercontent.com/u/12345")

            test.eq(#seen.post, 1)
            test.eq(seen.post[1].opts.timeout, "30s")
            test.eq(seen.post[1].opts.max_response_body, 2 * 1024 * 1024)
            test.eq(#seen.get, 2)
            for _, call in ipairs(seen.get) do
                test.eq(call.opts.timeout, "30s")
                test.eq(call.opts.max_response_body, 2 * 1024 * 1024)
            end
        end)

        test.it("rejects cross-origin redirects and plaintext downgrades", function()
            local client1 = make_client({
                post = function()
                    return { status_code = 200, url = "http://github.com/login/oauth/access_token", body = '{"access_token":"tok"}' }, nil
                end,
            })
            local r1 = connector.complete(CONNECTOR, PARAMS, client1)
            test.is_nil(r1.identity)
            test.contains(r1.error, "origin mismatch")

            local client2 = make_client({
                get = function(url: string)
                    if url == ENDPOINTS.userinfo then
                        return { status_code = 200, url = "https://evil.example.test/user", body = '{"id":1}' }, nil
                    end
                    return { status_code = 200, url = url, body = "[]" }, nil
                end,
            })
            local r2 = connector.complete(CONNECTOR, PARAMS, client2)
            test.is_nil(r2.identity)
            test.contains(r2.error, "origin mismatch")
        end)

        test.it("rejects non-200 responses including 3xx and nil responses", function()
            local client_nil = make_client({
                post = function() return nil, nil end,
            })
            local r_nil = connector.complete(CONNECTOR, PARAMS, client_nil)
            test.is_nil(r_nil.identity)
            test.contains(r_nil.error, "token exchange request failed")

            local client_302 = make_client({
                post = function(url: string) return { status_code = 302, url = url, body = "" }, nil end,
            })
            local r_302 = connector.complete(CONNECTOR, PARAMS, client_302)
            test.is_nil(r_302.identity)
            test.contains(r_302.error, "302")
        end)

        test.it("rejects non-string, empty, or whitespace-containing access tokens", function()
            for _, bad_body in ipairs({
                '{"access_token":12345}',
                '{"access_token":true}',
                '{"access_token":""}',
                '{"access_token":"tok\\r\\nX-Bad: 1"}',
            }) do
                local client = make_client({
                    post = function(url: string) return { status_code = 200, url = url, body = bad_body }, nil end,
                })
                local r = connector.complete(CONNECTOR, PARAMS, client)
                test.is_nil(r.identity)
                test.contains(r.error, "no access token")
            end
        end)

        test.it("requires strict boolean verified == true and non-empty email, rejects bad subject IDs, falls back empty name to login, and validates avatar scheme", function()
            local client = make_client({
                get = function(url: string)
                    if url == ENDPOINTS.userinfo then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                id = 42,
                                login = "fallback_login",
                                name = "",
                                avatar_url = "javascript:alert(1)",
                            }),
                        }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            { email = "fake@example.test", primary = true, verified = "false" },
                            { email = "", primary = true, verified = true },
                            { email = "real@example.test", primary = false, verified = true },
                        }),
                    }, nil
                end,
            })
            local r = connector.complete(CONNECTOR, PARAMS, client)
            test.is_nil(r.error)
            test.eq(r.identity.email, "real@example.test")
            test.is_true(r.identity.email_verified)
            test.eq(r.identity.name, "fallback_login")
            test.is_nil(r.identity.avatar)

            for _, bad_id in ipairs({ true, {}, "" }) do
                local bad_client = make_client({
                    get = function(url: string)
                        return { status_code = 200, url = url, body = json.encode({ id = bad_id }) }, nil
                    end,
                })
                local bad_r = connector.complete(CONNECTOR, PARAMS, bad_client)
                test.is_nil(bad_r.identity)
                test.contains(bad_r.error, "invalid userinfo")
            end
        end)

        test.it("authorize merges default scopes and rejects non-HTTPS authorize endpoints", function()
            local url = authorize.build_authorize_url({
                client_id = "cid",
                scopes = { "repo" },
                endpoints = ENDPOINTS,
            }, { redirect_uri = PARAMS.redirect_uri, state = "st" })
            test.contains(url, "https://github.com/login/oauth/authorize?")
            test.contains(url, "read%3Auser")
            test.contains(url, "user%3Aemail")
            test.contains(url, "repo")

            local ok = pcall(function()
                authorize.build_authorize_url({
                    client_id = "cid",
                    endpoints = {
                        authorize = "http://github.com/login/oauth/authorize",
                        token = ENDPOINTS.token,
                        userinfo = ENDPOINTS.userinfo,
                        emails = ENDPOINTS.emails,
                    },
                }, { redirect_uri = PARAMS.redirect_uri, state = "st" })
            end)
            test.is_false(ok)
        end)
    end)
end

local cases = test.run_cases(define_tests)
return { run = function(options) return cases(options) end }

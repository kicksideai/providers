-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local worker = require("worker")
local fixture = require("fixture")
local socket_api = require("socket_api")
return {run = test.run_cases(function()
    test.describe("Slack stored worker credentials", function()
        test.it("normalizes the stored token before constructing the authentication header", function()
            worker.main({component_id = "fixture-connection"})
            test.eq(fixture.authorization, "Bearer xapp-valid-token")
        end)
        test.it("keeps credential-bearing dial errors out of returned errors", function()
            local ticket = "socket-ticket-sentinel"
            local url = "wss://socket.example.invalid/link?ticket=" .. ticket
            fixture.url = url
            for _, detail in ipairs({
                'Get "' .. url .. '": context deadline exceeded',
                'dial "' .. url .. '": ' .. string.rep("untrusted-detail", 1000),
            }) do
                fixture.dial_error = detail
                local client, err = socket_api.connect(url)
                test.is_nil(client)
                test.contains(err, "socket connect failed: ")
                test.is_nil((err:find(ticket, 1, true)))
                test.is_nil((err:find(url, 1, true)))
                test.eq(fixture.dialed_url, url)
                test.eq(fixture.dial_timeout, "10s")
            end
            fixture.url, fixture.dial_error = nil, nil
        end)
        test.it("keeps the websocket ticket out of worker logs", function()
            fixture.url = "wss://socket.example.invalid/link?ticket=worker-ticket-sentinel"
            fixture.dial_error = 'Get "' .. fixture.url .. '": context deadline exceeded'
            worker.main({component_id = "fixture-connection"})
            test.eq(fixture.logged_error, 'socket connect failed: Get "[redacted]": context deadline exceeded')
            test.is_nil(fixture.logged_error:find("worker-ticket-sentinel", 1, true))
            test.is_nil(fixture.logged_message:find("worker-ticket-sentinel", 1, true))
            fixture.url, fixture.dial_error = nil, nil
        end)
        test.it("keeps reflected app credentials out of socket-open logs", function()
            fixture.open_body = '{"ok":false,"error":"scope_required for xapp-valid-token"}'
            worker.main({component_id = "fixture-connection"})
            fixture.open_body = nil
            test.eq(fixture.logged_error, "scope_required for [redacted]")
            test.is_nil(fixture.logged_error:find("xapp-valid-token", 1, true), "worker log contained the app token")
        end)
        test.it("keeps socket-open transport diagnostics in worker logs", function()
            fixture.open_transport = true
            worker.main({component_id = "fixture-connection"})
            fixture.open_transport = nil
            test.contains(fixture.logged_error, "dial https://")
            test.contains(fixture.logged_error, "?key=[redacted]: timeout")
        end)
        test.it("reports an absent websocket client without exposing the URL", function()
            fixture.dial_error = nil
            local client, err = socket_api.connect("wss://socket.example.invalid/?ticket=absent-client-sentinel")
            test.is_nil(client)
            test.eq(err, "socket connect failed: transport")
        end)
        test.it("dials the socket address the configured endpoint answers with", function()
            fixture.dial_error = nil
            fixture.client = {}
            for _, url in ipairs({ "ws://10.0.0.5:8080/link?ticket=a", "wss://slack-proxy.internal/link?ticket=b" }) do
                fixture.url = url
                local opened, open_err = socket_api.open_url("xapp-valid-token")
                test.is_nil(open_err)
                test.eq(opened, url)
                local client, err = socket_api.connect(url)
                test.is_nil(err)
                test.eq(client, fixture.client)
            end
            fixture.url, fixture.client = nil, nil
        end)
        test.it("preserves a successful websocket client", function()
            fixture.dial_error = nil
            fixture.client = {}
            local client, err = socket_api.connect("wss://socket.example.invalid/?ticket=success-sentinel")
            test.eq(client, fixture.client)
            test.is_nil(err)
            fixture.client = nil
        end)
    end)
end)}

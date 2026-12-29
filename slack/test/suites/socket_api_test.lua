local test = require("test")
local socket_api = require("socket_api")

-- The only pure logic in the I/O layer is frame decode; apps.connections.open and
-- the socket send/recv are integration. decode is pinned here so the worker can
-- trust the envelope it receives.
local function define_tests()
    test.describe("socket_api", function()
        test.it("decodes a text frame into an envelope table", function()
            local p, err = socket_api.decode({ data = '{"type":"events_api","envelope_id":"e1"}' })
            test.is_nil(err)
            test.eq(p.type, "events_api")
            test.eq(p.envelope_id, "e1")
        end)

        test.it("decodes a bare string frame", function()
            local p, err = socket_api.decode('{"type":"hello"}')
            test.is_nil(err)
            test.eq(p.type, "hello")
        end)

        test.it("rejects a non-text frame", function()
            local p, err = socket_api.decode({ data = 123 })
            test.is_nil(p)
            test.ok(err:find("non-text", 1, true) ~= nil)
        end)

        test.it("validates wss:// urls against official Slack Socket Mode hosts and rejects private, non-canonical IP, and arbitrary public hosts", function()
            for _, allowed in ipairs({
                "wss://wss-primary.slack.com/link/?ticket=abc",
                "wss://wss-backup.slack.com/link/?ticket=abc",
                "wss://wss-mobile.slack.com/link/?ticket=abc",
                "wss://primary.slack-msgs.com/link/?ticket=abc",
            }) do
                local ok, err = socket_api.validate_wss_url(allowed)
                test.is_nil(err, "expected allowed: " .. allowed)
                test.not_nil(ok, "expected allowed: " .. allowed)
            end
            for _, bad in ipairs({
                "ws://wss-primary.slack.com/link/",
                "https://wss-primary.slack.com/link/",
                "wss://user:pass@wss-primary.slack.com/link/",
                "wss://slack.com\\@127.0.0.1/",
                "wss://127.0.0.1.nip.io/link",
                "wss://localtest.me/link",
                "wss://evil.example/link",
                "wss://evil-slack.com/link",
                "wss://localhost./link/",
                "wss://foo.local./link/",
                "wss://foo.internal./link/",
                "wss://127.0.0.1/link/",
                "wss://127.1/link/",
                "wss://2130706433/link/",
                "wss://0x7f000001/link/",
                "wss://0177.0.0.1/link/",
                "wss://169.254.169.254/latest",
                "wss://localhost:8443/link/",
                "wss://[::1]/link/",
                "wss://[0:0:0:0:0:0:0:1]/link/",
                "wss://[0:0:0:0:0:ffff:127.0.0.1]/link/",
                "wss://10.0.0.1/link/",
            }) do
                local u, berr = socket_api.validate_wss_url(bad)
                test.is_nil(u, "should reject " .. bad)
                test.not_nil(berr, "expected error for " .. bad)
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

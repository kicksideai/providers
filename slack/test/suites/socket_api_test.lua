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

        test.it("validates wss:// urls and rejects plain ws, userinfo, and private/loopback hosts", function()
            local ok, err = socket_api.validate_wss_url("wss://wss-primary.slack.com/link/?ticket=abc")
            test.is_nil(err)
            test.not_nil(ok)
            for _, bad in ipairs({
                "ws://wss-primary.slack.com/link/",
                "https://wss-primary.slack.com/link/",
                "wss://user:pass@wss-primary.slack.com/link/",
                "wss://slack.com\\@127.0.0.1/",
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

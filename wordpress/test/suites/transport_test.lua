-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local transport = require("transport")

type Credentials = {site_url: string, username: string, application_password: string?}

local function with_context(ctx: Credentials?, err: error?, fn: () -> ())
    local previous = transport._component
    transport._component = {
        ACCESS = { READ = "read" },
        get_runtime_context = function(_id: string, access: string): (Credentials?, error?)
            test.eq(access, "read")
            return ctx, err
        end,
    }
    local ok, run_err = pcall(fn)
    transport._component = previous
    if not ok then error(run_err) end
end

local function define_tests()
    test.describe("wordpress transport", function()
        test.it("resolves a credential connection", function()
            with_context({ site_url = "https://Example.com/", username = "editor", application_password = "abcd efgh" }, nil, function()
                local conn, err = transport.connect("c1")
                test.is_nil(err)
                test.eq(conn.component_id, "c1")
                test.eq(conn.site_url, "https://example.com")
                test.eq(conn.username, "editor")
                test.eq(conn.application_password, "abcd efgh")
            end)
        end)

        test.it("refuses missing fields and denied reads", function()
            with_context({ site_url = "https://example.com", username = "editor" }, nil, function()
                local _, err = transport.connect("c1")
                test.contains(tostring(err), "application_password")
            end)
            with_context({ site_url = "http://example.com", username = "editor", application_password = "x" }, nil, function()
                test.is_nil((transport.connect("c1")))
            end)
            with_context(nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "denied" }), function()
                local _, err = transport.connect("c1")
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)
            local _, err = transport.connect(nil)
            test.not_nil(err)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

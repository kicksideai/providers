local test = require("test")
local funcs = require("funcs")
local security = require("security")
local registry = require("registry")
local function call(url, granted)
    local policies = { security.policy("app:request_scope") }
    if granted then policies[#policies + 1] = security.policy("app:private_scope") end
    return funcs.new():with_actor(security.new_actor("fixture", {})):with_scope(security.new_scope(policies)):call("app:native_fetch", { url = url })
end
local function define_tests()
    test.describe("Native private IP policy", function()
        test.it("denies private destinations without a private IP grant", function()
            for _, url in ipairs({ "http://localhost/admin", "http://127.0.0.1:8080/admin", "http://10.0.0.2/metadata", "http://172.16.0.2/internal", "http://169.254.169.254/latest", "http://192.168.1.2/router", "http://[::1]/admin" }) do
                local result, err = call(url, false)
                test.is_nil(err)
                test.is_nil(result.response)
                test.not_nil(result.error)
                test.is_true(result.error:find("denied", 1, true) ~= nil or result.error:find("private", 1, true) ~= nil)
            end
        end)
        test.it("allows the granted loopback fixture", function()
            local entry = registry.get("app:fixture")
            local result, err = call(entry.data.url, true)
            test.is_nil(err)
            test.is_nil(result.error)
            test.eq(result.response.status_code, 200)
            test.contains(result.response.body, "NORTHWIND-NATIVE-731")
        end)

        test.it("enforces deny_metadata_egress natively against cloud metadata IPs while allowing loopback", function()
            local scope = security.new_scope({
                security.policy("app:request_scope"),
                security.policy("app:private_all_scope"),
            })
            local actor = security.new_actor("metadata-fixture", {})
            local function fetch_meta(url: string): (any, any)
                return funcs.new():with_actor(actor):with_scope(scope):call("app:native_metadata_fetch", { url = url })
            end

            local entry = registry.get("app:fixture")
            local ok_res, ok_err = fetch_meta(entry.data.url)
            test.is_nil(ok_err)
            test.is_nil(ok_res.error)
            test.eq(ok_res.response.status_code, 200)

            for _, url in ipairs({
                "http://169.254.169.254/latest/meta-data/",
                "http://169.254.170.2/v2/credentials",
                "http://169.254.169.253/dns",
                "http://[fd00:ec2::254]/latest/meta-data/",
                "http://100.100.100.200/latest/meta-data/",
                "http://[::ffff:169.254.169.254]/latest/meta-data/",
            }) do
                local res, err = fetch_meta(url)
                test.is_nil(err, url)
                test.is_nil(res.response, url)
                test.not_nil(res.error, url)
                test.is_true(
                    res.error:find("denied", 1, true) ~= nil or res.error:find("private", 1, true) ~= nil,
                    url .. ": " .. tostring(res.error)
                )
            end
        end)
    end)
end
local cases = test.run_cases(define_tests)
return { run = function(options) return cases(options) end }

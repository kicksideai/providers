-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive SSRF, HTTPS:443, origin-pinning, path-traversal, and redirect tests.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("openapi url_guard", function()
        test.it("accepts canonical public HTTPS base URLs and strips trailing slashes", function()
            local b1, e1 = url_guard.normalize_base_url("https://api.example.com/v1/")
            test.is_nil(e1)
            test.eq(b1.origin, "https://api.example.com")
            test.eq(b1.path, "/v1")

            local b2, e2 = url_guard.normalize_base_url("https://api.example.com:443/api")
            test.is_nil(e2)
            test.eq(b2.origin, "https://api.example.com")
            test.eq(b2.path, "/api")

            local b3, e3 = url_guard.normalize_base_url("https://api.example.com")
            test.is_nil(e3)
            test.eq(b3.origin, "https://api.example.com")
            test.eq(b3.path, "")
        end)

        test.it("blocks plain HTTP, non-443 ports, userinfo, queries, fragments, and whitespace", function()
            local blocked = {
                "http://api.example.com",
                "ftp://api.example.com",
                "https://api.example.com:8443/v1",
                "https://api.example.com:80",
                "https://user:pass@api.example.com",
                "https://api.example.com/v1?foo=bar",
                "https://api.example.com/v1#frag",
                "https://api.example.com/v1\\evil",
                "https://api.example.com/ v1",
                "",
            }
            for _, raw in ipairs(blocked) do
                local b, err = url_guard.normalize_base_url(raw)
                test.is_nil(b, raw)
                test.not_nil(err, raw)
            end
        end)

        test.it("blocks loopback, metadata, RFC1918, CGNAT, local/internal, single-label, obfuscated IPv4, and IPv6", function()
            local blocked = {
                "https://localhost/v1",
                "https://sub.localhost/v1",
                "https://printer.local/v1",
                "https://service.internal/v1",
                "https://metadata.google.internal/computeMetadata/v1",
                "https://1.0.0.127.in-addr.arpa/v1",
                "https://internal/v1",
                "https://127.0.0.1/v1",
                "https://127.1.2.3/v1",
                "https://169.254.169.254/latest/meta-data",
                "https://10.0.0.1/v1",
                "https://172.16.0.1/v1",
                "https://172.31.255.254/v1",
                "https://192.168.1.10/v1",
                "https://100.64.0.1/v1",
                "https://0.0.0.0/v1",
                "https://224.0.0.1/v1",
                "https://2130706433/v1",
                "https://0x7f000001/v1",
                "https://[::1]/v1",
                "https://[fe80::1]/v1",
                "https://[fd00::1]/v1",
            }
            for _, raw in ipairs(blocked) do
                local b, err = url_guard.normalize_base_url(raw)
                test.is_nil(b, raw)
                test.not_nil(err, raw)
            end
        end)

        test.it("accepts internal hosts, own ports, and http only for internal services", function()
            for raw, origin in pairs({
                ["http://127.0.0.1:8080/v1"] = "http://127.0.0.1:8080",
                ["https://10.0.0.1/v1"] = "https://10.0.0.1",
                ["http://192.168.1.10:80/v1"] = "http://192.168.1.10",
                ["https://stock:8443/v1"] = "https://stock:8443",
                ["http://localhost/v1"] = "http://localhost",
                ["https://service.internal/v1"] = "https://service.internal",
                ["http://printer.local/v1"] = "http://printer.local",
                ["http://api.example.com/v1"] = "http://api.example.com",
                ["http://[::1]:8080/v1"] = "http://[::1]:8080",
                ["https://[fd00::1]/v1"] = "https://[fd00::1]",
            }) do
                local base, err = url_guard.normalize_base_url(raw, true)
                test.is_nil(err, raw .. ": " .. tostring(err))
                test.eq(base.origin, origin)
                test.eq(base.path, "/v1")

                local refused, refusal = url_guard.normalize_base_url(raw)
                test.is_nil(refused, raw)
                test.is_true(tostring(refusal):find(url_guard.INTERNAL_HINT, 1, true) ~= nil, raw .. ": " .. tostring(refusal))
            end
        end)

        test.it("keeps the URL, path, and redirect checks for internal services", function()
            local _, scheme_err = url_guard.normalize_base_url("ftp://stock/v1", true)
            test.is_true(tostring(scheme_err):find("https:// or http://", 1, true) ~= nil, tostring(scheme_err))
            for _, raw in ipairs({
                "ftp://10.0.0.1/v1",
                "http://user:pass@10.0.0.1/v1",
                "http://10.0.0.1:0/v1",
                "http://10.0.0.1:70000/v1",
                "http://10.0.0.1:/v1",
                "http://[::1/v1",
                "http://[::1]x/v1",
                "http://10.0.0.1/../admin",
                "http://10.0.0.1/%2e%2e/admin",
                "http://10.0.0.1/v1?a=b",
                "http://bad_host/v1",
            }) do
                local base, err = url_guard.normalize_base_url(raw, true)
                test.is_nil(base, raw)
                test.not_nil(err, raw)
            end

            local origin, current = "http://10.0.0.1:8080", "http://10.0.0.1:8080/v1/orders"
            test.eq(url_guard.validate_redirect(origin, current, "/v2/orders", true), "http://10.0.0.1:8080/v2/orders")
            for _, location in ipairs({
                "http://10.0.0.1/v2/orders",
                "https://10.0.0.1:8080/v2/orders",
                "http://10.0.0.2:8080/v2/orders",
                "//10.0.0.2:8080/v2/orders",
                "/../admin",
            }) do
                local target, err = url_guard.validate_redirect(origin, current, location, true)
                test.is_nil(target, location)
                test.not_nil(err, location)
            end
        end)

        test.it("blocks path traversal and host escape in request URLs", function()
            local base = assert(url_guard.normalize_base_url("https://api.example.com/v1"))
            local bad_paths = {
                "//evil.example.com/steal",
                "https://evil.example.com/steal",
                "/../admin",
                "/items/../../secret",
                "/items/%2e%2e/secret",
                "/items/%2fsecret",
                "/items/%5csecret",
                "/items\\secret",
                "/items?inject=1",
                "relative/path",
            }
            for _, p in ipairs(bad_paths) do
                local u, err = url_guard.build_request_url(base, p, nil)
                test.is_nil(u, p)
                test.not_nil(err, p)
            end

            local ok, ok_err = url_guard.build_request_url(base, "/orders/42", { expand = "items", active = true })
            test.is_nil(ok_err)
            test.eq(ok, "https://api.example.com/v1/orders/42?active=true&expand=items")
        end)

        test.it("allows same-origin HTTPS redirects and blocks cross-origin or downgrade redirects", function()
            local origin = "https://api.example.com"
            local cur = "https://api.example.com/v1/orders"

            local same1, e1 = url_guard.validate_redirect(origin, cur, "/v2/orders")
            test.is_nil(e1)
            test.eq(same1, "https://api.example.com/v2/orders")

            local same2, e2 = url_guard.validate_redirect(origin, cur, "https://api.example.com/v2/orders?p=1")
            test.is_nil(e2)
            test.eq(same2, "https://api.example.com/v2/orders?p=1")

            local bad = {
                "https://evil.example.com/steal",
                "http://api.example.com/v2/orders",
                "https://169.254.169.254/latest/meta-data",
                "https://api.example.com/../../etc/passwd",
                "//evil.example.com/x",
                "",
            }
            for _, loc in ipairs(bad) do
                local r, err = url_guard.validate_redirect(origin, cur, loc)
                test.is_nil(r, loc)
                test.not_nil(err, loc)
            end
        end)

        test.it("allows strictly host-configured endpoint_api prefix while still rejecting all other SSRF targets", function()
            local prev = url_guard._endpoint_api_override
            url_guard._endpoint_api_override = "http://127.0.0.1:18440/provider-origins/openapi"

            local base, berr = url_guard.normalize_base_url("http://127.0.0.1:18440/provider-origins/openapi/")
            test.is_nil(berr)
            test.eq(base.origin, "http://127.0.0.1:18440")
            test.eq(base.path, "/provider-origins/openapi")

            local spec_u, serr = url_guard.validate_spec_url("http://127.0.0.1:18440/provider-origins/openapi/openapi.json?v=3")
            test.is_nil(serr)
            test.eq(spec_u, "http://127.0.0.1:18440/provider-origins/openapi/openapi.json?v=3")

            -- Every other loopback, private IP, or non-prefix URL remains blocked.
            for _, bad in ipairs({
                "http://127.0.0.1:18440/other-path",
                "https://127.0.0.1/v1",
                "https://10.0.0.1/v1",
                "https://169.254.169.254/latest/meta-data",
                "https://localhost/v1",
                "https://metadata.google.internal/v1",
                "http://api.example.com/v1",
                "http://127.0.0.1:18440/provider-origins/openapi/../../etc/passwd",
            }) do
                local r, err = url_guard.normalize_base_url(bad)
                test.is_nil(r, "must still reject " .. bad)
                test.not_nil(err, "expected error for " .. bad)
            end

            url_guard._endpoint_api_override = prev
        end)
    end)
end

return { run = test.run_cases(define_tests) }

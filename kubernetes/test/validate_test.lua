-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Validation, SSRF/metadata guard, RFC-1123, kind allowlist, Secret hard-deny,
-- allowed_namespaces, bounds, and redaction unit tests.

local test = require("test")
local validate = require("validate")

local function define_tests()
    test.describe("kubernetes validate", function()
        test.it("accepts valid HTTPS public and private cluster API URLs", function()
            for _, url in ipairs({
                "https://100.100.100.200",
                "https://0.1.2.3:6443",
                "https://metadata.tencentyun.com",
                "https://[::]:6443",
            }) do
                local accepted, accept_err = validate.api_url(url)
                test.is_nil(accept_err, "expected accept for " .. url)
                test.eq(accepted, url)
            end

            local u1, e1 = validate.api_url("https://10.0.0.1:6443/")
            test.is_nil(e1)
            test.eq(u1, "https://10.0.0.1:6443")

            local u2, e2 = validate.api_url("  https://K8S.Example.COM:6443/k8s/clusters/c-1/  ")
            test.is_nil(e2)
            test.eq(u2, "https://k8s.example.com:6443/k8s/clusters/c-1")

            local u3, e3 = validate.api_url("https://[fd00::1]:6443")
            test.is_nil(e3)
            test.eq(u3, "https://[fd00::1]:6443")

            local u4, e4 = validate.api_url("https://192.168.1.10:6443")
            test.is_nil(e4)
            test.eq(u4, "https://192.168.1.10:6443")
        end)

        test.it("rejects HTTP, metadata endpoints, userinfo, query/fragment, and path traversal", function()
            for _, bad in ipairs({
                "",
                "http://10.0.0.1:6443",
                "ftp://10.0.0.1:6443",
                "https://169.254.169.254",
                "https://169.254.170.2:6443",
                "https://metadata.google.internal",
                "https://metadata.azure.internal",
                "https://[fe80::1]:6443",
                "https://[febf::1]:6443",
                "https://[::ffff:169.254.169.254]",
                "https://[::ffff:169.254.169.254]:443",
                "https://[::ffff:a9fe:a9fe]",
                "https://[0:0:0:0:0:ffff:a9fe:a9fe]:6443",
                "https://[::169.254.169.254]",
                "https://[::a9fe:a9fe]",
                "https://[64:ff9b::169.254.169.254]",
                "https://[64:ff9b::a9fe:a9fe]",
                "https://[64:ff9b:1::1]:6443",
                "https://[64:ff9b:1:abcd::169.254.169.254]",
                "https://[fd00:ec2::254]",
                "https://[fd00:0ec2:0:0:0:0:0:0254]:443",
                "https://2852039166",
                "https://0xa9fea9fe",
                "https://0251.0376.0251.0376",
                "https://169.254.43518",
                "https://169.254.0169.254",
                "https://0.0.0.0:6443",
                "https://user:pass@10.0.0.1:6443",
                "https://10.0.0.1:6443?foo=bar",
                "https://10.0.0.1:6443#frag",
                "https://10.0.0.1:6443/api/../secrets",
                "https://10.0.0.1:6443/api/%2e%2e",
                "https://10.0.0.1:99999",
                "https://bad..host:6443",
            }) do
                local u, err = validate.api_url(bad)
                test.is_nil(u, "expected reject for " .. bad)
                test.not_nil(err, "expected error for " .. bad)
            end
        end)

        test.it("validates RFC-1123 dns labels and resource names against traversal", function()
            local ns, e1 = validate.dns_label("prod-api-1", "namespace")
            test.is_nil(e1)
            test.eq(ns, "prod-api-1")

            local single, e2 = validate.dns_label("a", "namespace")
            test.is_nil(e2)
            test.eq(single, "a")

            for _, bad in ipairs({ "", "Prod", "-bad", "bad-", "a/b", "../kube-system", "a?b", "a%2fb", string.rep("a", 64) }) do
                local r, err = validate.dns_label(bad, "namespace")
                test.is_nil(r, "expected reject for " .. bad)
                test.not_nil(err)
            end

            local rn, re = validate.resource_name("web-0.web.svc.cluster.local", "name")
            test.is_nil(re)
            test.eq(rn, "web-0.web.svc.cluster.local")

            for _, bad in ipairs({ "", "a..b", ".a", "a.", "pod/exec", "pod?x=1", "UPPER" }) do
                local r, err = validate.resource_name(bad, "name")
                test.is_nil(r, "expected reject for " .. bad)
                test.not_nil(err)
            end
        end)

        test.it("hard-denies Kubernetes Secret resources and allows safe kinds", function()
            for _, secret_kind in ipairs({ "secret", "Secret", "secrets", "SECRET", "sealedsecret", "externalsecrets", "my-secret-ref" }) do
                local spec, err = validate.resolve_kind(secret_kind)
                test.is_nil(spec, "must deny " .. secret_kind)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED), "must be PERMISSION_DENIED for " .. secret_kind)
            end

            local pod, p_err = validate.resolve_kind("po")
            test.is_nil(p_err)
            test.eq(pod.kind, "pod")
            test.eq(pod.plural, "pods")
            test.eq(pod.api_prefix, "/api/v1")
            test.is_true(pod.namespaced)

            local deploy, d_err = validate.resolve_kind("Deployments")
            test.is_nil(d_err)
            test.eq(deploy.kind, "deployment")
            test.eq(deploy.api_prefix, "/apis/apps/v1")

            local node, n_err = validate.resolve_kind("node")
            test.is_nil(n_err)
            test.is_false(node.namespaced)

            local unk, u_err = validate.resolve_kind("rolebinding")
            test.is_nil(unk)
            test.not_nil(u_err)
            test.is_true(errors.is(u_err, errors.INVALID))
        end)

        test.it("enforces allowed_namespaces, int clamping, and credential redaction", function()
            local allow = validate.parse_allowed_namespaces("default, staging , prod")
            test.not_nil(allow)
            test.is_nil(validate.check_namespace_allowed("staging", allow))
            local denied = validate.check_namespace_allowed("kube-system", allow)
            test.not_nil(denied)
            test.is_true(errors.is(denied, errors.PERMISSION_DENIED))

            test.is_nil((validate.parse_allowed_namespaces("  ")))
            local empty, empty_err = validate.parse_allowed_namespaces(" , ")
            test.is_nil(empty)
            test.eq(empty_err:kind(), errors.INVALID)
            local _, bad_nan = validate.clamp_int(0 / 0, 200, 1, 2000, "tail_lines")
            test.not_nil(bad_nan)

            local v, ve = validate.clamp_int(nil, 200, 1, 2000, "tail_lines")
            test.is_nil(ve)
            test.eq(v, 200)
            local _, bad1 = validate.clamp_int(2001, 200, 1, 2000, "tail_lines")
            test.not_nil(bad1)
            local _, bad2 = validate.clamp_int(1.5, 200, 1, 2000, "tail_lines")
            test.not_nil(bad2)

            local tok = "k8s-sa-sample-val"
            local redacted = validate.redact("Authorization failed for " .. tok .. " end", { tok })
            test.is_true(redacted:find(tok, 1, true) == nil)
            test.is_true(redacted:find("[REDACTED]", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

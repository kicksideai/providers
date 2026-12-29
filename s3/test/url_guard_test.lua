-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- SSRF, endpoint URL, bucket/key/prefix, redirect sanitization, override, and
-- credential redaction tests for kickside.s3.client:url_guard.

local test = require("test")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("s3 url_guard SSRF and validation", function()
        test.it("accepts valid Cloudflare R2, AWS S3, and public HTTPS:443 endpoints", function()
            local r2, err1 = url_guard.parse_endpoint_url("https://abc123def456.r2.cloudflarestorage.com/")
            test.is_nil(err1)
            test.eq(r2.origin, "https://abc123def456.r2.cloudflarestorage.com")
            test.eq(r2.path, "")

            local aws, err2 = url_guard.parse_endpoint_url("https://s3.us-east-1.amazonaws.com:443")
            test.is_nil(err2)
            test.eq(aws.origin, "https://s3.us-east-1.amazonaws.com")
            test.eq(aws.host, "s3.us-east-1.amazonaws.com")

            local b2, err3 = url_guard.parse_endpoint_url("https://s3.us-west-004.backblazeb2.com")
            test.is_nil(err3)
            test.eq(b2.origin, "https://s3.us-west-004.backblazeb2.com")
        end)

        test.it("rejects plain http, non-443 ports, private/loopback/metadata/IPv6/obfuscated IPs, userinfo, and fragments", function()
            local bad_urls = {
                "http://s3.us-east-1.amazonaws.com",
                "https://s3.us-east-1.amazonaws.com:9000",
                "https://127.0.0.1",
                "https://10.0.0.1",
                "https://172.16.0.5",
                "https://192.168.1.10",
                "https://169.254.169.254",
                "https://100.64.0.1",
                "https://0.0.0.0",
                "https://224.0.0.1",
                "https://[::1]",
                "https://2130706433",
                "https://0x7f000001",
                "https://0177.0.0.1",
                "https://010.0.0.1",
                "https://127.0.0.01",
                "https://localhost",
                "https://minio.localhost",
                "https://minio.local",
                "https://metadata.google.internal",
                "https://minio",
                "https://user:pass@s3.us-east-1.amazonaws.com",
                "https://s3.us-east-1.amazonaws.com#frag",
                "https://s3.us-east-1.amazonaws.com?foo=bar",
                "https://s3.us-east-1.amazonaws.com/../etc",
                "https://s3.us-east-1.amazonaws.com/%2e%2e/secret",
                "https://s3.us-east-1.amazonaws.com/%5cbad",
            }
            for _, raw in ipairs(bad_urls) do
                local parsed, err = url_guard.parse_endpoint_url(raw)
                test.is_nil(parsed, "expected rejection for " .. raw)
                test.not_nil(err, "expected error for " .. raw)
            end
        end)

        test.it("supports host endpoint_override for CI/mock HTTP tests while still blocking traversal and userinfo", function()
            url_guard._endpoint_override = "http://127.0.0.1:18333"
            local ok, res = pcall(function()
                local parsed, err = url_guard.parse_endpoint_url("http://127.0.0.1:18333")
                test.is_nil(err)
                test.eq(parsed.origin, "http://127.0.0.1:18333")
                test.is_true(parsed.is_override)

                local bad_trav = url_guard.parse_endpoint_url("http://127.0.0.1:18333/../escape")
                test.is_nil(bad_trav)

                local bad_user = url_guard.parse_endpoint_url("http://user@127.0.0.1:18333")
                test.is_nil(bad_user)

                local bad_other = url_guard.parse_endpoint_url("http://127.0.0.1:19999")
                test.is_nil(bad_other)
            end)
            url_guard._endpoint_override = nil
            test.is_true(ok, tostring(res))
        end)

        test.it("validates buckets, keys, and prefixes against leading slash and traversal attacks", function()
            test.eq(assert(url_guard.validate_bucket("my-r2-bucket-01")), "my-r2-bucket-01")
            test.is_nil(url_guard.validate_bucket("ab"))
            test.is_nil(url_guard.validate_bucket("UpperCase"))
            test.is_nil(url_guard.validate_bucket("192.168.1.1"))
            test.is_nil(url_guard.validate_bucket("bad..bucket"))

            test.eq(assert(url_guard.validate_key("datasets/2026/hello world+1.jsonl")), "datasets/2026/hello world+1.jsonl")
            local bad_keys = {
                "",
                "/leading/slash.txt",
                "../escape.txt",
                "a/./b.txt",
                "a/../b.txt",
                "a/%2e%2e/b.txt",
                "a/%2f/b.txt",
                "a/%5c/b.txt",
                "a\\b.txt",
                "a#frag.txt",
                "bad\nline.txt",
            }
            for _, k in ipairs(bad_keys) do
                local v, err = url_guard.validate_key(k)
                test.is_nil(v, "expected key rejection: " .. k)
                test.not_nil(err)
            end

            test.eq(assert(url_guard.validate_prefix(nil)), "")
            test.eq(assert(url_guard.validate_prefix("staging/runpod/")), "staging/runpod/")
            test.is_nil(url_guard.validate_prefix("/staging/"))
            test.is_nil(url_guard.validate_prefix("staging/../prod/"))
        end)

        test.it("builds path-style and virtual-hosted-style object URLs with RFC 3986 path encoding", function()
            local ep = assert(url_guard.parse_endpoint_url("https://s3.us-east-1.amazonaws.com"))
            local ps = assert(url_guard.build_target(ep, "acme-data", "dir/hello world+1.txt", true))
            test.eq(ps.host, "s3.us-east-1.amazonaws.com")
            test.eq(ps.canonical_uri, "/acme-data/dir/hello%20world%2B1.txt")
            test.eq(ps.url, "https://s3.us-east-1.amazonaws.com/acme-data/dir/hello%20world%2B1.txt")

            local vh = assert(url_guard.build_target(ep, "acme-data", "dir/hello world+1.txt", false))
            test.eq(vh.host, "acme-data.s3.us-east-1.amazonaws.com")
            test.eq(vh.canonical_uri, "/dir/hello%20world%2B1.txt")
            test.eq(vh.url, "https://acme-data.s3.us-east-1.amazonaws.com/dir/hello%20world%2B1.txt")
        end)

        test.it("redacts access keys, secret keys, session tokens, and SigV4 signatures", function()
            local raw = "Failed with AKIAIOSFODNN7EXAMPLE secret=superSecretKey99 X-Amz-Signature=deadbeef1234 AWS4-HMAC-SHA256 Credential=a/b, SignedHeaders=host, Signature=cafebabe"
            local out = url_guard.redact(raw, { "superSecretKey99" })
            test.is_true(out:find("superSecretKey99", 1, true) == nil)
            test.is_true(out:find("AKIAIOSFODNN7EXAMPLE", 1, true) == nil)
            test.is_true(out:find("deadbeef1234", 1, true) == nil)
            test.is_true(out:find("cafebabe", 1, true) == nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

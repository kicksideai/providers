-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- AWS Signature Version 4 (AWS4-HMAC-SHA256) official test vectors for both
-- header-based signing and S3 query-string presigned URLs.
-- All keys below are AWS documentation example values, not real credentials.

local test = require("test")
local sigv4 = require("sigv4")

local function hex(bytes: string): string
    return (bytes:gsub(".", function(char: string): string
        return string.format("%02x", char:byte())
    end))
end

local function define_tests()
    test.describe("pure-Lua AWS SigV4 signing and presigned URLs", function()
        test.it("matches official AWS IAM ListUsers signing key and signature vector", function()
            local secret = "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY"
            local key = assert(sigv4.signing_key(secret, "20150830", "us-east-1", "iam"))
            test.eq(hex(key), "c4afb1cc5771d871763a393e44b703571b55cc28424d1a5e86da6ed3c154a4b9")

            local signed = assert(sigv4.sign({
                method = "GET",
                host = "iam.amazonaws.com",
                path = "/",
                query = { Action = "ListUsers", Version = "2010-05-08" },
                headers = { ["Content-Type"] = "application/x-www-form-urlencoded; charset=utf-8" },
                body = "",
                access_key_id = "AKIDEXAMPLE",
                secret_access_key = secret,
                region = "us-east-1",
                service = "iam",
                amz_date = "20150830T123600Z",
                include_content_sha256 = false,
            }))
            test.eq(signed.signature, "5d672d79c15b13162d9279b0855cfba6789a8edb4c82c400e06b5924a6f2b5d7")
            test.eq(signed.signed_headers, "content-type;host;x-amz-date")
        end)

        test.it("matches official AWS S3 GET Object header-based SigV4 test vector", function()
            -- Official AWS S3 documentation vector:
            -- https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-header-based-auth.html
            local signed = assert(sigv4.sign({
                method = "GET",
                host = "examplebucket.s3.amazonaws.com",
                path = "/test.txt",
                headers = { ["Range"] = "bytes=0-9" },
                body = "",
                access_key_id = "AKIAIOSFODNN7EXAMPLE",
                secret_access_key = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
                region = "us-east-1",
                service = "s3",
                amz_date = "20130524T000000Z",
            }))
            test.eq(signed.signed_headers, "host;range;x-amz-content-sha256;x-amz-date")
            test.eq(signed.payload_hash, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
            test.eq(signed.signature, "f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41")
            test.eq(
                signed.headers["Authorization"],
                "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, "
                    .. "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, "
                    .. "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41"
            )
        end)

        test.it("matches official AWS S3 Presigned GET URL query-string SigV4 test vector", function()
            -- Official AWS S3 documentation vector:
            -- https://docs.aws.amazon.com/AmazonS3/latest/API/sigv4-query-string-auth.html
            local presigned = assert(sigv4.presign_url({
                method = "GET",
                host = "examplebucket.s3.amazonaws.com",
                path = "/test.txt",
                access_key_id = "AKIAIOSFODNN7EXAMPLE",
                secret_access_key = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
                region = "us-east-1",
                service = "s3",
                amz_date = "20130524T000000Z",
                expires = 86400,
            }))
            test.eq(presigned.signed_headers, "host")
            test.eq(presigned.signature, "aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404")
            test.eq(
                presigned.url,
                "https://examplebucket.s3.amazonaws.com/test.txt"
                    .. "?X-Amz-Algorithm=AWS4-HMAC-SHA256"
                    .. "&X-Amz-Credential=AKIAIOSFODNN7EXAMPLE%2F20130524%2Fus-east-1%2Fs3%2Faws4_request"
                    .. "&X-Amz-Date=20130524T000000Z"
                    .. "&X-Amz-Expires=86400"
                    .. "&X-Amz-SignedHeaders=host"
                    .. "&X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404"
            )
        end)

        test.it("signs Cloudflare R2 auto-region presigned PUT URLs and STS session tokens", function()
            local put_res = assert(sigv4.presign_url({
                method = "PUT",
                host = "acct123.r2.cloudflarestorage.com",
                path = "/artifacts/staging/model%20v1.bin",
                access_key_id = "R2ACCESSKEYEXAMPLE",
                secret_access_key = "R2SECRETKEYEXAMPLE",
                session_token = "sts-token-123",
                region = "auto",
                service = "s3",
                amz_date = "20261229T010203Z",
                expires = 900,
            }))
            test.is_true(put_res.url:find("X-Amz-Algorithm=AWS4-HMAC-SHA256", 1, true) ~= nil)
            test.is_true(put_res.url:find("X-Amz-Credential=R2ACCESSKEYEXAMPLE%2F20261229%2Fauto%2Fs3%2Faws4_request", 1, true) ~= nil)
            test.is_true(put_res.url:find("X-Amz-Date=20261229T010203Z", 1, true) ~= nil)
            test.is_true(put_res.url:find("X-Amz-Expires=900", 1, true) ~= nil)
            test.is_true(put_res.url:find("X-Amz-SignedHeaders=host", 1, true) ~= nil)
            test.is_true(put_res.url:find("X-Amz-Security-Token=sts-token-123", 1, true) ~= nil)
            test.is_true(put_res.url:find("&X-Amz-Signature=" .. put_res.signature, 1, true) ~= nil)

            -- Same path/params with GET produces a distinct signature from PUT.
            local get_res = assert(sigv4.presign_url({
                method = "GET",
                host = "acct123.r2.cloudflarestorage.com",
                path = "/artifacts/staging/model%20v1.bin",
                access_key_id = "R2ACCESSKEYEXAMPLE",
                secret_access_key = "R2SECRETKEYEXAMPLE",
                session_token = "sts-token-123",
                region = "auto",
                service = "s3",
                amz_date = "20261229T010203Z",
                expires = 900,
            }))
            test.neq(put_res.signature, get_res.signature)
        end)

        test.it("rejects malformed timestamps, missing fields, and out-of-range expires", function()
            local s1, e1 = sigv4.sign({
                method = "GET",
                host = "s3.amazonaws.com",
                path = "/",
                access_key_id = "AKIA",
                secret_access_key = "SECRET",
                region = "us-east-1",
                service = "s3",
                amz_date = "2026-12-29T00:00:00Z",
            })
            test.is_nil(s1)
            test.not_nil(e1)

            local p1, pe1 = sigv4.presign_url({
                method = "GET",
                host = "s3.amazonaws.com",
                path = "/a",
                access_key_id = "AKIA",
                secret_access_key = "SECRET",
                region = "us-east-1",
                service = "s3",
                amz_date = "20261229T000000Z",
                expires = 0,
            })
            test.is_nil(p1)
            test.not_nil(pe1)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

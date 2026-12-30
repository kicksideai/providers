-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit & service tests for kickside.s3.client:api, xml, and service:
-- SigV4 headers, XML parsing (including self-closing <Prefix/> with CommonPrefixes),
-- Cloudflare R2 bucket-scoped fallback, allowed_buckets, allowed_prefix,
-- max_object_bytes, max_presign_seconds, read_only enforcement, confirm=true
-- single-key delete, post-response reply.url origin checks, and 5xx + secret redaction.

local test = require("test")
local api = require("api")
local service = require("service")
local xml = require("xml")

local function base_conn(overrides: { [string]: any }?): { [string]: any }
    local cfg: { [string]: any } = {
        provider_preset = "cloudflare_r2",
        endpoint_url = "https://acct999.r2.cloudflarestorage.com",
        region = "auto",
        default_bucket = "ml-artifacts",
        access_key_id = "R2KEYIDEXAMPLE001",
        secret_access_key = "r2SecretKeyExampleValue999",
        path_style = true,
        access_mode = "read_write",
        allowed_buckets = "ml-artifacts, ml-archive",
        allowed_prefix = "staging/",
        max_object_bytes = 64,
        max_presign_seconds = 1800,
        timeout_seconds = 15,
        project_storage_entry = false,
    }
    for k, v in pairs(overrides or {}) do
        cfg[k] = v
    end
    return cfg
end

local function with_mocks(conn_cfg: { [string]: any }, http_handler: any, fn: () -> ())
    local orig_http = api._http
    local orig_date = api._now_amz_date
    local orig_cmp = service._component
    local orig_proj = service._projection

    api._http = { request = http_handler }
    api._now_amz_date = function(): string
        return "20261229T040506Z"
    end
    service._component = {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _access: number)
            return conn_cfg, nil
        end,
    }

    local ok, err = pcall(fn)
    api._http = orig_http
    api._now_amz_date = orig_date
    service._component = orig_cmp
    service._projection = orig_proj
    if not ok then error(err) end
end

local function define_tests()
    test.describe("s3 xml, api, and service guardrails", function()
        test.it("parses S3 XML responses including entity escaping, pagination, copy results, errors, and self-closing <Prefix/> with CommonPrefixes", function()
            local lb = xml.parse_list_buckets([[
                <?xml version="1.0" encoding="UTF-8"?>
                <ListAllMyBucketsResult>
                  <Buckets>
                    <Bucket><Name>ml-artifacts</Name><CreationDate>2026-01-01T00:00:00.000Z</CreationDate></Bucket>
                    <Bucket><Name>other-bucket</Name><CreationDate>2026-02-01T00:00:00.000Z</CreationDate></Bucket>
                  </Buckets>
                </ListAllMyBucketsResult>
            ]])
            test.eq(#lb, 2)
            test.eq(lb[1].name, "ml-artifacts")

            local lo = xml.parse_list_objects_v2([[
                <ListBucketResult>
                  <Name>ml-artifacts</Name>
                  <Prefix>staging/</Prefix>
                  <KeyCount>1</KeyCount>
                  <MaxKeys>10</MaxKeys>
                  <IsTruncated>true</IsTruncated>
                  <NextContinuationToken>tok+next&amp;2</NextContinuationToken>
                  <Contents>
                    <Key>staging/a &amp; b.txt</Key>
                    <LastModified>2026-12-28T10:00:00.000Z</LastModified>
                    <ETag>&quot;abc123&quot;</ETag>
                    <Size>42</Size>
                    <StorageClass>STANDARD</StorageClass>
                  </Contents>
                  <CommonPrefixes><Prefix>staging/runs/</Prefix></CommonPrefixes>
                </ListBucketResult>
            ]])
            test.is_true(lo.is_truncated)
            test.eq(lo.next_continuation_token, "tok+next&2")
            test.eq(#lo.objects, 1)
            test.eq(lo.objects[1].key, "staging/a & b.txt")
            test.eq(lo.objects[1].etag, "abc123")
            test.eq(lo.objects[1].size, 42)
            test.eq(lo.common_prefixes[1], "staging/runs/")

            -- Regression test for B3: self-closing top-level <Prefix/> must NOT capture child <CommonPrefixes><Prefix>logs/</Prefix>.
            local root_lo = xml.parse_list_objects_v2([[
                <ListBucketResult>
                  <Name>ml-artifacts</Name>
                  <Prefix/>
                  <KeyCount>0</KeyCount>
                  <IsTruncated>false</IsTruncated>
                  <CommonPrefixes><Prefix>logs/</Prefix></CommonPrefixes>
                  <CommonPrefixes><Prefix>datasets/</Prefix></CommonPrefixes>
                </ListBucketResult>
            ]])
            test.eq(root_lo.prefix, "")
            test.eq(#root_lo.common_prefixes, 2)
            test.eq(root_lo.common_prefixes[1], "logs/")
            test.eq(root_lo.common_prefixes[2], "datasets/")

            -- Regression tests for XML tag boundary & first-occurrence scan:
            -- <Prefix> must never match <PrefixMode>, and <Tag>value</Tag> followed by <Tag/> returns "value".
            test.eq(xml.first_tag("<Root><PrefixMode>foo</PrefixMode><Prefix>bar</Prefix></Root>", "Prefix"), "bar")
            test.eq(xml.first_tag("<Root><Tag>value</Tag><Tag/></Root>", "Tag"), "value")
            test.eq(xml.first_tag("<Root><Tag/><Tag>later</Tag></Root>", "Tag"), "")
            test.eq(xml.first_tag("<Root><Tag attr=\"1\">hello</Tag></Root>", "Tag"), "hello")

            local err = xml.parse_error("<Error><Code>AccessDenied</Code><Message>Denied</Message><RequestId>req-1</RequestId></Error>")
            test.eq(err.code, "AccessDenied")
            test.eq(err.message, "Denied")
        end)

        test.it("signs requests with SigV4, executes list/head/get/put/copy/delete, and respects allowed_buckets & allowed_prefix", function()
            local calls: { any } = {}
            local cfg = base_conn()
            with_mocks(cfg, function(method: string, url: string, opts: any)
                calls[#calls + 1] = { method = method, url = url, headers = opts.headers, body = opts.body }
                if method == "GET" and url:find("list%-type=2") then
                    return {
                        status_code = 200,
                        headers = {},
                        body = [[
                            <ListBucketResult>
                              <Name>ml-artifacts</Name>
                              <Prefix>staging/</Prefix>
                              <KeyCount>1</KeyCount>
                              <IsTruncated>false</IsTruncated>
                              <Contents>
                                <Key>staging/hello.txt</Key>
                                <LastModified>2026-12-28T10:00:00.000Z</LastModified>
                                <ETag>"etag-1"</ETag>
                                <Size>11</Size>
                              </Contents>
                            </ListBucketResult>
                        ]],
                    }, nil
                elseif method == "GET" and url:match("/ml%-artifacts/staging/hello%.txt$") then
                    return {
                        status_code = 200,
                        headers = { ["ETag"] = "\"etag-1\"", ["Content-Type"] = "text/plain" },
                        body = "hello world",
                    }, nil
                elseif method == "HEAD" then
                    return {
                        status_code = 200,
                        headers = {
                            ["Content-Length"] = "11",
                            ["ETag"] = "\"etag-1\"",
                            ["Content-Type"] = "text/plain",
                            ["Last-Modified"] = "Mon, 28 Dec 2026 10:00:00 GMT",
                        },
                        body = "",
                    }, nil
                elseif method == "PUT" and opts.headers["x-amz-copy-source"] then
                    return {
                        status_code = 200,
                        headers = {},
                        body = "<CopyObjectResult><ETag>&quot;copy-etag&quot;</ETag><LastModified>2026-12-29T00:00:00Z</LastModified></CopyObjectResult>",
                    }, nil
                elseif method == "PUT" then
                    return {
                        status_code = 200,
                        headers = { ["ETag"] = "\"put-etag\"" },
                        body = "",
                    }, nil
                elseif method == "DELETE" then
                    return { status_code = 204, headers = {}, body = "" }, nil
                elseif method == "GET" and url:match("r2%.cloudflarestorage%.com/$") then
                    return {
                        status_code = 200,
                        headers = {},
                        body = [[
                            <ListAllMyBucketsResult><Buckets>
                              <Bucket><Name>ml-artifacts</Name></Bucket>
                              <Bucket><Name>forbidden-bucket</Name></Bucket>
                            </Buckets></ListAllMyBucketsResult>
                        ]],
                    }, nil
                end
                return { status_code = 404, headers = {}, body = "<Error><Code>NoSuchKey</Code><Message>Missing</Message></Error>" }, nil
            end, function()
                local tc = assert(service.test_connection("conn-1"))
                test.is_true(tc.success)
                test.eq(tc.default_bucket, "ml-artifacts")
                test.eq(tc.sample_key_count, 1)

                local buckets = assert(service.list_buckets("conn-1"))
                test.is_true(buckets.success)
                test.eq(#buckets.buckets, 1)
                test.eq(buckets.buckets[1].name, "ml-artifacts")

                local lo = assert(service.list_objects("conn-1", {}))
                test.eq(#lo.objects, 1)
                test.eq(lo.objects[1].key, "staging/hello.txt")

                local head = assert(service.head_object("conn-1", { key = "staging/hello.txt" }))
                test.eq(head.size, 11)
                test.eq(head.etag, "etag-1")

                local got = assert(service.get_object_text("conn-1", { key = "staging/hello.txt" }))
                test.eq(got.content, "hello world")

                local put = assert(service.put_object_text("conn-1", {
                    key = "staging/new.txt",
                    content = "payload",
                    content_type = "text/markdown",
                }))
                test.is_true(put.success)
                test.eq(put.etag, "put-etag")

                local cp = assert(service.copy_object("conn-1", {
                    source_bucket = "ml-artifacts",
                    source_key = "staging/new.txt",
                    dest_bucket = "ml-archive",
                    dest_key = "staging/archived.txt",
                }))
                test.is_true(cp.success)
                test.eq(cp.etag, "copy-etag")

                test.is_true(tostring(calls[1].headers["Authorization"]):find("AWS4-HMAC-SHA256 Credential=R2KEYIDEXAMPLE001/20261229/auto/s3/aws4_request", 1, true) ~= nil)
                test.eq(calls[1].headers["X-Amz-Date"], "20261229T040506Z")

                local _, no_confirm = service.delete_object("conn-1", { key = "staging/new.txt" })
                test.not_nil(no_confirm)
                test.is_true(errors.is(no_confirm, errors.INVALID))

                local del = assert(service.delete_object("conn-1", { key = "staging/new.txt", confirm = true }))
                test.is_true(del.deleted)
            end)
        end)

        test.it("enforces default allowed_buckets=[default_bucket], allowed_prefix, max_object_bytes, max_presign_seconds, and read_only mode", function()
            local ro_cfg = base_conn({
                access_mode = "read_only",
                allowed_buckets = "",
                allowed_prefix = "tenant-a/",
                max_object_bytes = 1024,
                max_presign_seconds = 600,
            })
            with_mocks(ro_cfg, function(_m: string, _u: string, _o: any)
                return { status_code = 200, headers = {}, body = string.rep("x", 1025) }, nil
            end, function()
                local _, b_err = service.list_objects("conn-1", { bucket = "other-bucket" })
                test.not_nil(b_err)
                test.is_true(errors.is(b_err, errors.PERMISSION_DENIED))

                local _, p_err = service.head_object("conn-1", { key = "tenant-b/secret.txt" })
                test.not_nil(p_err)
                test.is_true(errors.is(p_err, errors.PERMISSION_DENIED))

                local _, lp_err = service.list_objects("conn-1", { prefix = "other/" })
                test.not_nil(lp_err)
                test.is_true(errors.is(lp_err, errors.PERMISSION_DENIED))

                local _, sz_err = service.get_object_text("conn-1", { key = "tenant-a/big.txt" })
                test.not_nil(sz_err)
                test.is_true(errors.is(sz_err, errors.INVALID))

                local _, ttl_err = service.presign_get_url("conn-1", { key = "tenant-a/file.txt", expires_in = 601 })
                test.not_nil(ttl_err)
                test.is_true(errors.is(ttl_err, errors.INVALID))

                local pg = assert(service.presign_get_url("conn-1", { key = "tenant-a/file.txt", expires_in = 300 }))
                test.eq(pg.method, "GET")
                test.eq(pg.expires_in, 300)
                test.is_true(pg.url:find("X-Amz-Expires=300", 1, true) ~= nil)

                local _, e1 = service.put_object_text("conn-1", { key = "tenant-a/a.txt", content = "hi" })
                local _, e2 = service.presign_put_url("conn-1", { key = "tenant-a/a.txt", expires_in = 300 })
                local _, e3 = service.copy_object("conn-1", { source_key = "tenant-a/a.txt", dest_key = "tenant-a/b.txt" })
                local _, e4 = service.delete_object("conn-1", { key = "tenant-a/a.txt", confirm = true })
                for _, e in ipairs({ e1, e2, e3, e4 }) do
                    test.not_nil(e)
                    test.is_true(errors.is(e, errors.PERMISSION_DENIED))
                end
            end)
        end)

        test.it("falls back to allowed_buckets on R2 403 AccessDenied for ListAllMyBuckets", function()
            local cfg = base_conn({ allowed_buckets = "r2-bucket-a, r2-bucket-b", default_bucket = "r2-bucket-a" })
            with_mocks(cfg, function()
                return {
                    status_code = 403,
                    headers = {},
                    body = "<Error><Code>AccessDenied</Code><Message>Token scoped to bucket</Message></Error>",
                }, nil
            end, function()
                local res = assert(service.list_buckets("conn-r2"))
                test.is_true(res.success)
                test.eq(res.source, "allowlist_fallback")
                test.eq(#res.buckets, 2)
                test.eq(res.buckets[1].name, "r2-bucket-a")
                test.eq(res.buckets[2].name, "r2-bucket-b")
            end)
        end)

        test.it("validates post-response reply.url origin and redacts 5xx upstream bodies and secrets", function()
            local cfg = base_conn({ allowed_prefix = "" })
            with_mocks(cfg, function(method: string, url: string, _opts: any)
                if url:find("bad%-final%.txt") then
                    return {
                        status_code = 200,
                        url = "http://169.254.169.254/latest/meta-data/",
                        headers = {},
                        body = "metadata",
                    }, nil
                elseif method == "PUT" and url:find("cross%-origin%.txt") then
                    return {
                        status_code = 200,
                        url = "https://other-host.example.com/cross-origin.txt",
                        headers = {},
                        body = "",
                    }, nil
                elseif url:find("fail500%.txt") then
                    return {
                        status_code = 502,
                        headers = {},
                        body = "internal stack trace leaking r2SecretKeyExampleValue999 and internal-db-host",
                    }, nil
                end
                return { status_code = 200, headers = {}, body = "ok" }, nil
            end, function()
                local _, bad_url_err = service.get_object_text("conn-1", { key = "bad-final.txt" })
                test.not_nil(bad_url_err)
                test.is_true(errors.is(bad_url_err, errors.PERMISSION_DENIED))

                local _, cross_put_err = service.put_object_text("conn-1", { key = "cross-origin.txt", content = "x" })
                test.not_nil(cross_put_err)
                test.is_true(errors.is(cross_put_err, errors.PERMISSION_DENIED))

                local err500 = assert(service.get_object_text("conn-1", { key = "fail500.txt" }))
                test.is_false(err500.success)
                test.eq(err500.status_code, 502)
                test.is_true(tostring(err500.error):find("redacted", 1, true) ~= nil)
                test.is_true(tostring(err500.error):find("r2SecretKeyExampleValue999", 1, true) == nil)
                test.is_true(tostring(err500.error):find("internal-db-host", 1, true) == nil)
            end)

            -- STS session_token requests MUST reject cross-origin reply.url on ALL methods including GET and HEAD!
            local sts_cfg = base_conn({ allowed_prefix = "", session_token = "AQoDYXdzEJrSTS_TOKEN_TEST" })
            with_mocks(sts_cfg, function(_method: string, _url: string, _opts: any)
                return {
                    status_code = 200,
                    url = "https://other-host.example.com/sts-redirected.txt",
                    headers = {},
                    body = "redirected",
                }, nil
            end, function()
                local _, sts_get_err = service.get_object_text("conn-1", { key = "sts-redirected.txt" })
                test.not_nil(sts_get_err)
                test.is_true(errors.is(sts_get_err, errors.PERMISSION_DENIED))

                local _, sts_head_err = service.head_object("conn-1", { key = "sts-redirected.txt" })
                test.not_nil(sts_head_err)
                test.is_true(errors.is(sts_head_err, errors.PERMISSION_DENIED))
            end)

            -- HTTP client response body too large error maps cleanly to errors.INVALID (consistent with max_bytes + 1).
            with_mocks(cfg, function(_method: string, _url: string, _opts: any)
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "response body too large: exceeds 10485761 bytes" })
            end, function()
                local _, big_err = service.get_object_text("conn-1", { key = "huge.txt" })
                test.not_nil(big_err)
                test.is_true(errors.is(big_err, errors.INVALID), "response body too large must map to INVALID: " .. tostring(big_err))
            end)
        end)

        test.it("returns the error carried by a 200 CopyObject answer", function()
            with_mocks(base_conn(), function()
                return {
                    status_code = 200,
                    headers = {},
                    body = [[<?xml version="1.0" encoding="UTF-8"?>
<Error><Code>InternalError</Code><Message>We encountered an internal error. Please try again.</Message><RequestId>656c76696e6727732072657175657374</RequestId></Error>]],
                }, nil
            end, function()
                local res, err = service.copy_object("conn-1", { source_key = "staging/a.txt", dest_key = "staging/b.txt" })
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.error_code, "InternalError")
                test.not_nil(res.error:find("We encountered an internal error", 1, true))
            end)
        end)

        test.it("reports a failed object listing during discovery", function()
            with_mocks(base_conn(), function()
                return {
                    status_code = 403,
                    headers = {},
                    body = "<Error><Code>AccessDenied</Code><Message>Access Denied</Message></Error>",
                }, nil
            end, function()
                local res, err = service.discover_resources("conn-1")
                test.is_nil(err)
                test.is_false(res.success)
                test.is_nil(res.resources)
                test.not_nil(res.error:find("AccessDenied", 1, true))
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

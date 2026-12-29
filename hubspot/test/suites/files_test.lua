-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local refs = require("refs")
local fetcher = require("fetcher")
local registry = require("registry")

local LINK = "https://api-na2.hubspot.com/form-integrations/v1/uploaded-files/signed-url-redirect/"
local SIGNED = "https://cdn.example.test/signed/abc?X-Signature=secret"

type Calls = { meta: integer, url: integer, http: integer, url_seen: string?, options: any? }

local function stub(opts: any): Calls
    local calls: Calls = { meta = 0, url = 0, http = 0 }
    fetcher._transport = {
        connect = function(_component_id: string): (any, any)
            if opts.no_conn then return nil, "no connection" end
            return { api_key = "pat" }, nil
        end,
        get_file = function(_conn: any, _id: string): (any, any)
            calls.meta = calls.meta + 1
            return opts.meta or { success = true, status_code = 200,
                data = { name = "Northwind_brief", extension = "pdf", size = 5, archived = false } }, nil
        end,
        get_file_signed_url = function(_conn: any, _id: string): (any, any)
            calls.url = calls.url + 1
            return opts.signed or { success = true, status_code = 200, data = { url = SIGNED } }, nil
        end,
    }
    fetcher._http = {
        request = function(method: string, url: string, options: any): (any, any)
            calls.http = calls.http + 1
            calls.url_seen = method .. " " .. url
            calls.options = options
            if opts.http_err then return nil, opts.http_err end
            return opts.response or { status_code = 200, body = "%PDF-",
                headers = { ["Content-Type"] = "application/pdf" } }, nil
        end,
    }
    return calls
end

local function define_tests()
    test.describe("HubSpot form file refs", function()
        test.it("parses ids from ;-separated form links in order, without duplicates", function()
            local value = LINK .. "421352880884?portalId=1&sign=x ; " .. LINK .. "421331183346;"
                .. LINK .. "421352880884?again=1"
            local parsed = refs.parse(value)
            test.eq(#parsed.refs, 2)
            test.eq(parsed.refs[1].ref, "421352880884")
            test.eq(parsed.refs[2].ref, "421331183346")
            test.eq(parsed.skipped, 0)
        end)

        test.it("counts non-HubSpot entries as skipped and accepts empty values", function()
            local parsed = refs.parse("https://example.test/file.pdf; ;" .. LINK .. "7")
            test.eq(#parsed.refs, 1)
            test.eq(parsed.refs[1].ref, "7")
            test.eq(parsed.skipped, 1)
            test.eq(#refs.parse(nil).refs, 0)
            test.eq(#refs.parse("").refs, 0)
        end)

        test.it("accepts global and regional HubSpot form upload hosts", function()
            for _, host in ipairs({ "api.hubspot.com", "api-na1.hubspot.com", "api-eu1.hubspot.com", -- gitleaks:allow
                "api.hubapi.com", "api-na2.hubapi.com", "API-EU1.HUBSPOT.COM" }) do -- gitleaks:allow
                local parsed = refs.parse("https://" .. host .. "/form-integrations/v1/uploaded-files/signed-url-redirect/17?sign=x")
                test.eq(#parsed.refs, 1)
                test.eq(parsed.refs[1].ref, "17")
                test.eq(parsed.skipped, 0)
            end
        end)

        test.it("skips lookalike hosts and links outside the form upload path", function()
            for _, link in ipairs({
                "https://evil.example/form-integrations/v1/uploaded-files/signed-url-redirect/17",
                "https://api-na2.hubspot.com.evil.example/form-integrations/v1/uploaded-files/signed-url-redirect/17",
                "https://evilhubspot.com/form-integrations/v1/uploaded-files/signed-url-redirect/17",
                "https://api-na2.hubspot.com@evil.example/form-integrations/v1/uploaded-files/signed-url-redirect/17",
                "https://api-na2.hubspot.com/signed-url-redirect/17",
                "https://api-na2.hubspot.com/other/form-integrations/v1/uploaded-files/signed-url-redirect/17",
                "https://api-na2.hubspot.com/form-integrations/v2/uploaded-files/signed-url-redirect/17",
                "http://api-na2.hubspot.com/form-integrations/v1/uploaded-files/signed-url-redirect/17",
                LINK .. "17/extra", LINK .. "invalid",
            }) do
                local parsed = refs.parse(link)
                test.eq(#parsed.refs, 0)
                test.eq(parsed.skipped, 1)
            end
        end)

        test.it("refuses non-string values", function()
            local parsed, err = refs.parse({})
            test.is_nil(parsed)
            test.not_nil(err)
        end)
    end)

    test.describe("HubSpot attachment fetcher", function()
        test.it("downloads metadata, signed URL and bytes", function()
            local calls = stub({})
            local out = fetcher.fetch_attachment({ ref = "421352880884", component_id = "c1" })
            test.is_nil(out.error)
            test.eq(out.bytes, "%PDF-")
            test.eq(out.filename, "Northwind_brief.pdf")
            test.eq(out.content_type, "application/pdf")
            test.eq(out.size, 5)
            test.eq(calls.url_seen, "GET " .. SIGNED)
        end)

        test.it("falls back to the extension for the content type", function()
            stub({ response = { status_code = 200, body = "png", headers = { ["content-type"] = "application/octet-stream" } },
                meta = { success = true, data = { name = "logo.png", extension = "png", size = 3 } } })
            local out = fetcher.fetch_attachment({ ref = "1" })
            test.eq(out.filename, "logo.png")
            test.eq(out.content_type, "image/png")
        end)

        test.it("takes the type from the extension over the download's header", function()
            stub({ response = { status_code = 200, body = "%PDF-", headers = { ["Content-Type"] = "binary/octet-stream" } } })
            test.eq(fetcher.fetch_attachment({ ref = "1" }).content_type, "application/pdf")
            stub({ response = { status_code = 200, body = "%PDF-", headers = { ["Content-Type"] = "text/html" } } })
            test.eq(fetcher.fetch_attachment({ ref = "1" }).content_type, "application/pdf")
        end)

        test.it("uses the header for an unknown extension, never a generic octet-stream", function()
            local meta = { success = true, data = { name = "notes", extension = "md", size = 3 } }
            stub({ meta = meta, response = { status_code = 200, body = "# x", headers = { ["Content-Type"] = "text/markdown; charset=utf-8" } } })
            test.eq(fetcher.fetch_attachment({ ref = "1" }).content_type, "text/markdown")
            for _, generic in ipairs({ "binary/octet-stream", "application/octet-stream" }) do
                stub({ meta = meta, response = { status_code = 200, body = "# x", headers = { ["Content-Type"] = generic } } })
                test.is_nil(fetcher.fetch_attachment({ ref = "1" }).content_type)
            end
        end)

        test.it("maps HubSpot access and missing files onto shared codes", function()
            stub({ meta = { success = false, status_code = 403 } })
            test.is_true(fetcher.fetch_attachment({ ref = "1" }).error:find("^no_access:") ~= nil)
            stub({ meta = { success = false, status_code = 404 } })
            test.is_true(fetcher.fetch_attachment({ ref = "1" }).error:find("^not_found:") ~= nil)
            stub({ meta = { success = true, data = { archived = true } } })
            test.is_true(fetcher.fetch_attachment({ ref = "1" }).error:find("^not_found:") ~= nil)
            stub({ no_conn = true })
            test.is_true(fetcher.fetch_attachment({ ref = "1" }).error:find("^no_access:") ~= nil)
            test.is_true(fetcher.fetch_attachment({ ref = "../x" }).error:find("^not_found:") ~= nil)
        end)

        test.it("refuses a declared oversize file before asking for a URL", function()
            local calls = stub({ meta = { success = true, data = { size = fetcher.MAX_BYTES + 1 } } })
            local out = fetcher.fetch_attachment({ ref = "1" })
            test.is_true(out.error:find("^too_large:") ~= nil)
            test.eq(calls.url, 0)
            test.eq(calls.http, 0)
        end)

        test.it("bounds downloads with understated or missing metadata size", function()
            for _, metadata in ipairs({ { size = 1 }, {} }) do
                local calls = stub({ meta = { success = true, data = metadata },
                    http_err = "response body too large (max 52428800 bytes)" })
                local out = fetcher.fetch_attachment({ ref = "1" })
                test.eq(calls.options.max_response_body, 50 * 1024 * 1024)
                test.eq(calls.options.timeout, fetcher.DOWNLOAD_TIMEOUT_S)
                test.eq(out.error, "too_large: download exceeds 52428800 bytes")
                test.is_nil(out.bytes)
            end
        end)

        test.it("maps signed download HTTP status codes", function()
            for _, entry in ipairs({ { 401, "no_access" }, { 403, "no_access" },
                { 404, "not_found" }, { 500, "download_failed" } }) do
                stub({ response = { status_code = entry[1], body = SIGNED } })
                local out = fetcher.fetch_attachment({ ref = "1" })
                test.eq(out.error, entry[2] .. ": download HTTP " .. entry[1])
            end
        end)

        test.it("never returns the signed URL inside an error", function()
            stub({ http_err = "dial " .. SIGNED })
            local out = fetcher.fetch_attachment({ ref = "1" })
            test.is_true(out.error:find("^download_failed:") ~= nil)
            test.is_false(out.error:find("signed", 1, true) ~= nil, out.error)
            stub({ response = { status_code = 403, body = SIGNED } })
            out = fetcher.fetch_attachment({ ref = "1" })
            test.eq(out.error, "no_access: download HTTP 403")
        end)

        test.it("rejects unsafe signed download URLs and unsafe redirects before returning bytes (HS-2)", function()
            local unsafe_urls = {
                "http://cdn.example.test/signed/abc",
                "https://169.254.169.254/latest/meta-data/",
                "https://127.0.0.1/internal",
                "https://127.1/internal",
                "https://169.254.43518/latest/meta-data/",
                "https://0x7f.0.0.1/internal",
                "https://0177.0.0.1/internal",
                "https://10.0.0.5/secret",
                "https://[::1]/secret",
                "https://localhost/secret",
                "https://localhost./secret",
                "https://metadata.goog./computeMetadata/v1/",
                "https://foo.metadata.goog/computeMetadata/v1/",
                "https://foo.home.arpa/secret",
                "https://metadata.google.internal/computeMetadata/v1/",
                "https://user:pass@cdn.example.test/signed/abc",
                "https://cdn.example.test:8443/signed/abc",
                "https://2130706433/secret",
                "file:///etc/passwd",
            }
            for _, bad_url in ipairs(unsafe_urls) do
                local calls = stub({ signed = { success = true, status_code = 200, data = { url = bad_url } } })
                local out = fetcher.fetch_attachment({ ref = "1" })
                test.eq(calls.http, 0, "must not download unsafe URL " .. bad_url)
                test.is_true(tostring(out.error):find("^download_failed:") ~= nil, bad_url .. " -> " .. tostring(out.error))
                test.is_nil(out.bytes)
            end

            -- Unsafe redirect target on response.url must also be rejected.
            stub({ response = { status_code = 200, url = "http://169.254.169.254/latest/meta-data/", body = "secret" } })
            local redirected = fetcher.fetch_attachment({ ref = "1" })
            test.is_true(tostring(redirected.error):find("^download_failed:") ~= nil, tostring(redirected.error))
            test.is_nil(redirected.bytes)
        end)
    end)

    test.describe("HubSpot attachment.fetcher declaration", function()
        test.it("names the fetch and parse functions", function()
            local entry = registry.get("kickside.hubspot.files:attachment_fetcher")
            test.not_nil(entry)
            test.eq(entry.meta.type, "attachment.fetcher")
            test.eq(entry.data.provider, "hubspot")
            test.eq(entry.data.fetch_func, "kickside.hubspot.files:fetch_attachment")
            test.eq(entry.data.parse_func, "kickside.hubspot.files:parse_refs")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

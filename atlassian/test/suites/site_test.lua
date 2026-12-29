local test = require("test")
local site = require("site")

local function define_tests()
    test.describe("Atlassian site resolution", function()
        test.it("detects cloud vs server strictly from the parsed hostname", function()
            test.is_true(site.is_cloud("https://acme.atlassian.net"))
            test.is_false(site.is_cloud("https://jira.acme.com"))
            test.is_false(site.is_cloud("https://evil.example/a.atlassian.net"))
            test.is_false(site.is_cloud("https://foo.atlassian.net.evil.example"))
            test.is_false(site.is_cloud("https://user.atlassian.net@evil.example"))
            test.is_false(site.is_cloud("http://acme.atlassian.net"))
            test.is_false(site.is_cloud(nil))
            test.eq(site.detect_deployment("https://acme.atlassian.net"), "cloud")
            test.eq(site.detect_deployment("https://jira.acme.com"), "server")
            test.eq(site.detect_deployment("https://evil.example/a.atlassian.net"), "server")
        end)

        test.it("normalizes URLs and rejects cleartext HTTP, userinfo, traversal, and SSRF targets", function()
            test.eq(site.normalize_url("https://acme.atlassian.net/"), "https://acme.atlassian.net")
            test.eq(site.normalize_url("acme.atlassian.net"), "https://acme.atlassian.net")
            test.eq(site.normalize_url(""), "")
            for _, bad in ipairs({
                "http://acme.atlassian.net",
                "http://jira.acme.com",
                "https://user:pass@acme.atlassian.net",
                "https://acme.atlassian.net?x=1",
                "https://acme.atlassian.net#frag",
                "https://169.254.169.254",
                "https://127.0.0.1",
                "https://10.0.0.5",
                "https://192.168.1.1",
                "https://localhost",
                "https://jira.internal",
                "https://metadata.google.internal",
                "https://[::1]",
                "https://2130706433",
                "https://0177.0.0.1",
                "https://012.0.0.1",
                "https://0144.0100.0.1",
                "https://127.1",
                "https://0x7f.0.0.1",
                "https://169.254.43518",
                "https://localhost.",
                "https://metadata.goog",
                "https://metadata.goog.",
                "https://metadata.azure.internal",
                "https://acme.atlassian.net/../admin",
            }) do
                local out, err = site.normalize_url(bad)
                test.eq(out, "", bad)
                test.not_nil(err, bad)
            end
        end)

        test.it("builds the Jira base per deployment and OAuth gateway and validates cloud_id", function()
            test.eq(site.jira_base("cloud", "https://acme.atlassian.net", nil), "https://acme.atlassian.net/rest/api/3")
            test.eq(site.jira_base("server", "https://jira.acme.com", nil), "https://jira.acme.com/rest/api/2")
            test.eq(site.jira_base("cloud", nil, "cid-123"), "https://api.atlassian.com/ex/jira/cid-123/rest/api/3")
            for _, bad_id in ipairs({ "../admin", "cid/extra", "cid?x=1", "cid#frag", "bad id" }) do
                local ok_id, id_err = site.validate_cloud_id(bad_id)
                test.is_nil(ok_id, bad_id)
                test.not_nil(id_err, bad_id)
                local ok = pcall(site.jira_base, "cloud", nil, bad_id)
                test.is_false(ok, bad_id)
            end
            -- Invalid or empty site_url errors instead of silently returning "/rest/api/3".
            for _, bad_site in ipairs({ "", "http://acme.atlassian.net", "https://0177.0.0.1" }) do
                local ok_j = pcall(site.jira_base, "cloud", bad_site, nil)
                local ok_c = pcall(site.confluence_base, "server", bad_site, nil)
                test.is_false(ok_j, "jira_base must reject " .. bad_site)
                test.is_false(ok_c, "confluence_base must reject " .. bad_site)
            end
        end)

        test.it("builds the Confluence v1 REST base per deployment and OAuth gateway", function()
            test.eq(site.confluence_base("cloud", "https://acme.atlassian.net", nil), "https://acme.atlassian.net/wiki/rest/api")
            test.eq(site.confluence_base("server", "https://wiki.acme.com", nil), "https://wiki.acme.com/rest/api")
            test.eq(site.confluence_base("cloud", nil, "cid-123"), "https://api.atlassian.com/ex/confluence/cid-123/wiki/rest/api")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

local test = require("test")
local source = require("source")
local operation_policy = require("operation_policy")

type JsonMap = { [string]: unknown }
type HttpResponse = { status_code: number, body: unknown }

local CAPABILITIES = {
    company_discovery = "market.company.discovery",
    prospect_context = "prospect.current_context",
    person_context = "person.current_context",
    product_proof = "product.relevant_proof",
    relationship_context = "relationship.external_context",
    company_news = "company.news.discovery",
}

local FRESHNESS = "year"
local SAFE_SEARCH = "moderate"

-- One caller-owned envelope per request: host-installed bounds, the owner's
-- selection within them, and an input that matches that selection. The Source
-- rejects anything else, so the fixture has to build all three.
local function request(operation: string, query: string, limits: JsonMap?): JsonMap
    local requested = limits or {}
    local raw_bounds: JsonMap = {
        version = "SourceOperationControlBounds/v1", policy_ref = "webscout-brave-fixture",
        revision = "r1", operation_id = operation,
        limits = { max_results = { minimum = 1, maximum = 20 }, timeout_seconds = { minimum = 1, maximum = 60 } },
        catalog = { page_size = { minimum = 1, maximum = 20 }, max_provider_calls = { minimum = 1, maximum = 10 }, max_provider_pages = { minimum = 1, maximum = 10 } },
        lifecycle = { stale_after_seconds = { minimum = 1, maximum = 3600 } },
        storage = { limit_chars = { minimum = 1, maximum = 100000 }, retention = { max_age_seconds = { minimum = 1, maximum = 86400 } } },
        controls = { response_body_bytes = { minimum = 1, maximum = 1000000 } },
        search = { freshness = { "day", "week", "month", "year" }, safe_search = { "off", "moderate", "strict" } },
    }
    local bounds, bounds_err = operation_policy.with_bounds_digest(raw_bounds)
    if bounds_err or not bounds then return {} end
    local effective: JsonMap = {
        version = "SourceOperationPolicy/v1", policy_id = "webscout-brave-fixture", revision = "r1",
        source_binding_id = "kickside.webscout.providers.brave:source", operation_id = operation,
        limits = { max_results = requested.max_results or 8, timeout_seconds = 10 },
        storage = { mode = "bounded", limit_chars = 30000, retention = { class = "source_specific", max_age_seconds = 3600 } },
        controls = { response_body_bytes = 50000 },
        search = { freshness = FRESHNESS, safe_search = SAFE_SEARCH },
    }
    return {
        input = {
            case_id = "case-brave-fixture",
            idempotency_key = "case-brave-fixture:probe:1",
            operation = operation,
            capability = CAPABILITIES[operation],
            subject = { kind = "company", ref = "company-fixture" },
            input = { query = query, user_agent = "Kickside-WebScout-Fixture/1", freshness = FRESHNESS, safe_search = SAFE_SEARCH },
            limits = requested,
        },
        config = { control_bounds = bounds, operation_policy = effective },
    }
end

local function error_code(value: unknown): string
    return type(value) == "userdata" and tostring((value :: error):details().code or "") or ""
end

local function define_tests()
    test.describe("Brave Research Source", function()
        test.it("normalizes bounded web discovery without exposing its credential", function()
            local result, run_err = source.run(request("prospect_context", "Fixture Systems current initiatives", { max_results = 4 }), {
                get = function(url: string, options: unknown): (HttpResponse?, error?)
                    test.contains(url, "/web/search?")
                    test.contains(url, "count=4")
                    test.eq((options :: JsonMap).headers["X-Subscription-Token"], "fixture-key")
                    return { status_code = 200, body = { web = { results = {
                        { title = "Fixture Systems", url = "https://fixture.example.test/current", description = "Current public context.", profile = { long_name = "fixture.example.test" } },
                    } } } }, nil
                end,
            }, "fixture-key")
            test.is_nil(run_err)
            test.eq(result.source_id, "kickside.webscout.providers.brave:source")
            test.eq(result.artifacts[1].content.provider, "brave")
            test.eq(result.retrieval.transport, "brave")
            test.is_nil(result.artifacts[1].content.api_key)
        end)

        test.it("uses the news index for company coverage", function()
            local result, run_err = source.run(request("company_news", "Fixture Systems", {}), {
                get = function(url: string, _options: unknown): (HttpResponse?, error?)
                    test.contains(url, "/news/search?")
                    return { status_code = 200, body = { results = {
                        { title = "Fixture Systems announces expansion", url = "https://news.example.test/fixture", description = "Attributable coverage.", page_age = "2026-07-30T12:00:00Z" },
                    } } }, nil
                end,
            }, "fixture-key")
            test.is_nil(run_err)
            test.eq(result.operation, "company_news")
            test.eq(result.artifacts[1].content.result_kind, "news")
            test.eq(result.artifacts[1].published_at, "2026-07-30T12:00:00Z")
        end)

        test.it("uses the web index for market company discovery", function()
            local result, run_err = source.run(request("company_discovery", "legal analytics platform companies", {}), {
                get = function(url: string, _options: unknown): (HttpResponse?, error?)
                    test.contains(url, "/web/search?")
                    return { status_code = 200, body = { web = { results = {
                        { title = "Fixture Analytics", url = "https://analytics.example.test", description = "Legal analytics software." },
                    } } } }, nil
                end,
            }, "fixture-key")
            test.is_nil(run_err)
            test.eq(result.operation, "company_discovery")
            test.eq(result.artifacts[1].subject_refs[1].ref, "company-fixture")
        end)

        test.it("requires canonical ownership and an explicit key", function()
            local missing, missing_err = source.run(request("company_news", "Fixture Systems", {}))
            test.is_nil(missing)
            test.eq(error_code(missing_err), "connection_not_configured")
            local malformed, malformed_err = source.run({ input = {
                operation = "company_news",
                capability = "company.news.discovery",
                input = { query = "Fixture Systems" },
                limits = {},
            } }, nil, "fixture-key")
            test.is_nil(malformed)
            test.eq(error_code(malformed_err), "invalid_input")
        end)

        test.it("returns bounded typed failures for throttling and access denial", function()
            local rate, rate_err = source.run(request("company_news", "Fixture Systems", {}), {
                get = function(_url: string, _options: unknown): (HttpResponse?, error?)
                    return { status_code = 429, body = '{"message":"Monthly quota spent for fixture-key"}' }, nil
                end,
            }, "fixture-key")
            test.is_nil(rate)
            test.eq(error_code(rate_err), "rate_limited")
            test.eq(rate_err:message(), "Brave Search returned status 429: Monthly quota spent for [redacted]")

            local _, refused = source.run(request("company_news", "Fixture Systems", {}), {
                get = function(url: string, _options: unknown): (HttpResponse?, error?)
                    return nil, errors.new({kind = errors.TIMEOUT, message = "dial " .. url ..
                        "&key=fixture-key: timeout after checking rate limit metadata"})
                end,
            }, "fixture-key")
            test.eq(error_code(refused), "provider_error")
            test.eq(refused:kind(), errors.TIMEOUT)
            test.contains(refused:message(), "&key=[redacted]: timeout")

            local denied, denied_err = source.run(request("company_news", "Fixture Systems", {}), {
                get = function(_url: string, _options: unknown): (HttpResponse?, error?)
                    return { status_code = 403, body = "" }, nil
                end,
            }, "fixture-key")
            test.is_nil(denied)
            test.eq(error_code(denied_err), "access_denied")
        end)

        test.it("rejects empty attributable results", function()
            local empty, empty_err = source.run(request("company_news", "Fixture Systems", {}), {
                get = function(_url: string, _options: unknown): (HttpResponse?, error?)
                    return { status_code = 200, body = { results = {} } }, nil
                end,
            }, "fixture-key")
            test.is_nil(empty)
            test.eq(error_code(empty_err), "no_attributable_results")
        end)

        test.it("does not promote private search result URLs to evidence", function()
            local result, run_err = source.run(request("company_discovery", "Fixture Systems", {}), {
                get = function(_url: string, _options: unknown): (HttpResponse?, error?)
                    return { status_code = 200, body = { web = { results = {
                        { title = "Internal", url = "http://127.0.0.1/admin", description = "private" },
                        { title = "Public", url = "https://fixture.example.test/public", description = "public" },
                    } } } }, nil
                end,
            }, "fixture-key")
            test.is_nil(run_err)
            test.eq(#result.artifacts, 1)
            test.eq(result.artifacts[1].canonical_uri, "https://fixture.example.test/public")
        end)

        test.it("honors an overridden api_base for web and news operations", function()
            test.eq(source.api_base(), "https://api.search.brave.com")
            local seen_urls: { string } = {}
            local orig = source.api_base
            source.api_base = function(): string return "http://127.0.0.1:18090/provider-origins/brave/" end
            local ok, call_err = pcall(function()
                local _, web_err = source.run(request("company_discovery", "Fixture Systems", {}), {
                    get = function(url: string, _options: unknown): (HttpResponse?, error?)
                        seen_urls[#seen_urls + 1] = url
                        return { status_code = 200, body = { web = { results = {
                            { title = "Public", url = "https://fixture.example.test/public", description = "public" },
                        } } } }, nil
                    end,
                }, "fixture-key")
                test.is_nil(web_err)
                local _, news_err = source.run(request("company_news", "Fixture Systems", {}), {
                    get = function(url: string, _options: unknown): (HttpResponse?, error?)
                        seen_urls[#seen_urls + 1] = url
                        return { status_code = 200, body = { results = {
                            { title = "News", url = "https://fixture.example.test/news", description = "news" },
                        } } }, nil
                    end,
                }, "fixture-key")
                test.is_nil(news_err)
            end)
            source.api_base = orig
            if not ok then error(call_err) end
            test.contains(seen_urls[1], "http://127.0.0.1:18090/provider-origins/brave/res/v1/web/search?")
            test.contains(seen_urls[2], "http://127.0.0.1:18090/provider-origins/brave/res/v1/news/search?")
        end)

        test.it("attaches deny_metadata_egress to Brave search and run and blocks metadata IPs even for admin callers", function()
            local registry = require("registry")
            local security = require("security")
            for _, id in ipairs({
                "kickside.webscout.providers.brave:run",
                "kickside.webscout.providers.brave:search",
            }) do
                local entry = registry.get(id)
                test.not_nil(entry, id)
                local policies = entry.data and entry.data.security and entry.data.security.policies or {}
                local has_deny_meta = false
                for _, p in ipairs(policies) do
                    test.neq(p, "kickside.webscout.security:deny_private_egress")
                    if p == "kickside.webscout.security:deny_metadata_egress" then has_deny_meta = true end
                end
                test.is_true(has_deny_meta, id .. " missing deny_metadata_egress")
            end

            local actor = security.new_actor("webscout-brave-admin", {})
            local admin_policy, admin_err = security.policy("app:admin")
            test.is_nil(admin_err)
            test.not_nil(admin_policy)
            local deny_meta, deny_err = security.policy("kickside.webscout.security:deny_metadata_egress")
            test.is_nil(deny_err)
            test.not_nil(deny_meta)
            local scope = security.new_scope({ admin_policy, deny_meta })
            for _, ip in ipairs({
                "169.254.169.254",
                "169.254.170.2",
                "169.254.169.253",
                "169.254.0.1",
                "fd00:ec2::254",
                "100.100.100.200",
            }) do
                test.eq(scope:evaluate(actor, "http_client.private_ip", ip), "deny", ip)
            end
            test.eq(scope:evaluate(actor, "http_client.private_ip", "127.0.0.1"), "allow")
        end)

        test.it("attaches deny_plaintext_provider and imports webscout.client on Brave search and run", function()
            local registry = require("registry")
            local security = require("security")
            for _, id in ipairs({
                "kickside.webscout.providers.brave:run",
                "kickside.webscout.providers.brave:search",
            }) do
                local entry = registry.get(id)
                test.not_nil(entry, id)
                local policies = entry.data and entry.data.security and entry.data.security.policies or {}
                local has_plain = false
                for _, p in ipairs(policies) do
                    if p == "kickside.webscout.providers.brave:deny_plaintext_provider" then has_plain = true end
                end
                test.is_true(has_plain, id .. " missing deny_plaintext_provider")
            end
            local run_entry = registry.get("kickside.webscout.providers.brave:run")
            test.eq(run_entry.data.imports.client, "kickside.webscout.client:client")

            local actor = security.new_actor("webscout-brave-admin", {})
            local plain_policy = assert(security.policy("kickside.webscout.providers.brave:deny_plaintext_provider"))
            test.eq(plain_policy:evaluate(actor, "http_client.request", "http://api.search.brave.com/res/v1/web/search"), "deny")
        end)

        test.it("preserves fc*/fd* public domains while blocking IPv6 private/mapped, CGNAT, trailing-dot localhost, and non-standard IPv4", function()
            for _, public_url in ipairs({
                "https://fda.gov/drugs",
                "https://fcc.gov/wireless",
                "https://fdic.gov/resources",
                "https://fc.com/news",
            }) do
                test.eq(source._test.safe_result_url(public_url), public_url, public_url)
            end
            for _, blocked_url in ipairs({
                "http://localhost./admin",
                "http://[::]/",
                "http://[::1]/",
                "http://[fe80::1]/",
                "http://[fc00::1]/",
                "http://[fd00:ec2::254]/",
                "http://[::ffff:127.0.0.1]/",
                "http://[::ffff:169.254.169.254]/",
                "http://[64:ff9b::127.0.0.1]/",
                "http://[2002:a9fe:a9fe::1]/",
                "http://127.0.0.1\\foo",
                "https://fda.gov\\evil.com",
                "http://100.64.0.1/",
                "http://100.100.100.200/",
                "http://168.63.129.16/",
                "http://0177.0.0.1/",
                "http://2130706433/",
                "http://0x7f000001/",
                "http://127.1/",
                "https://user:pass@fda.gov/",
                "javascript:alert(1)",
            }) do
                test.is_nil(source._test.safe_result_url(blocked_url), blocked_url)
            end
        end)

        test.it("suppresses raw 5xx upstream bodies and rejects control-char user_agent", function()
            local r500, e500 = source.run(request("company_news", "Fixture Systems", {}), {
                get = function(_url: string, _options: unknown): (HttpResponse?, error?)
                    return { status_code = 503, body = '{"internal":"secret traceback"}' }, nil
                end,
            }, "fixture-key")
            test.is_nil(r500)
            test.eq(e500:message(), "Brave Search returned status 503")
            test.is_nil((e500:message():find("traceback", 1, true)))

            local bad_req = request("company_news", "Fixture Systems", {})
            local bad_input: any = bad_req.input
            bad_input.input.user_agent = "Agent\r\nX-Bad: 1"
            local bad_res, bad_err = source.run(bad_req, {
                get = function() error("must not call transport") end,
            }, "fixture-key")
            test.is_nil(bad_res)
            test.eq(error_code(bad_err), "invalid_input")
            test.contains(bad_err:message(), "control")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

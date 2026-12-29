local test = require("test")
local search = require("search")
local available = require("available")
local dispatcher = require("dispatcher")

local PROVIDER_TYPE = "kickside.webscout:search_provider"
local SETTINGS_NS = "kickside.webscout.providers.brave"

-- A config reader that answers one namespace only and records what it was
-- asked, so a test can prove the key is read from this provider's own namespace
-- and not from the WebScout core one.
local function config_of(value, asked)
    return {
        get = function(key, namespace)
            asked[#asked + 1] = { key = key, namespace = namespace }
            if namespace == SETTINGS_NS and key == "api_key" then return value end
            return nil
        end,
    }
end

local function responder(body, seen)
    return {
        get = function(url, options)
            seen.url = url
            seen.options = options
            return { status_code = 200, body = body }, nil
        end,
    }
end

local ARGS = {
    query = "fixture systems hiring",
    num = 4,
    offset = 0,
    max_response_body = 2048,
    timeout = 12,
    user_agent = "WebScout/1.0",
}

local BODY = [[{"web":{"results":[
  {"title":"Fixture Systems","url":"https://fixture.example/current","description":"Current public context.","profile":{"long_name":"fixture.example"}},
  {"title":"Fixture careers","url":"https://careers.example/fixture","description":"Open roles."},
  {"title":"No link here","description":"Dropped because it has no URL."}
]}}]]

local function define_tests()
    test.describe("Brave search provider", function()
        test.it("publishes module documentation through its definition", function()
            local registry = require("registry")
            local entry, err = registry.get("kickside.webscout.providers.brave:definition")
            test.is_nil(err)
            test.not_nil(entry)
            test.contains(tostring(entry.data.readme), "# kickside/webscout-brave")
            test.contains(tostring(entry.data.readme), "kickside.webscout:search_provider")
            test.contains(tostring(entry.data.readme), "api_key")
            local dependency, dep_err = registry.get("kickside.webscout.providers.brave:dep.kickside.webscout")
            test.is_nil(dep_err)
            test.eq(dependency.data.version, ">=0.1.32")
        end)

        test.it("declares the descriptor the WebScout protocol reads", function()
            local registry = require("registry")
            local entries, err = registry.find({
                [".kind"] = "registry.entry",
                ["meta.type"] = PROVIDER_TYPE,
            })
            test.is_nil(err)
            -- Against the real registry, with the core mounted beside this
            -- module: the descriptor read here is the one the module declares,
            -- and WebScout's own Google descriptor is visible next to it.
            local d: any, core: any = nil, nil
            for _, entry in ipairs(entries) do
                if (entry.data :: any).id == "brave" then d = entry.data end
                if (entry.data :: any).id == "google" then core = entry.data end
            end
            test.not_nil(core)
            test.not_nil(d)
            test.eq(d.id, "brave")
            test.eq(d.label, "Brave")
            test.eq(d.search_func, "kickside.webscout.providers.brave:search")
            test.eq(d.available_func, "kickside.webscout.providers.brave:available")
            test.eq(d.settings_ns, SETTINGS_NS)
            test.eq(d.max_results, 20)
            -- Brave is not the default: WebScout ships Google marked default and
            -- installing this module must not move the selection by itself.
            test.is_nil(d.default)
        end)

        test.it("receives the initial offset through the core dispatcher", function()
            local registry = require("registry")
            local descriptor, descriptor_err = registry.get(SETTINGS_NS .. ":provider")
            test.is_nil(descriptor_err)
            local seen: any = {}
            local result, err = dispatcher.handle({ query = ARGS.query, num = ARGS.num }, {
                config = { get = function() return "brave" end },
                providers = { selected = function() return descriptor.data end },
                call = function(id, args)
                    if id == descriptor.data.available_func then
                        return available.available(args, config_of("token", {}))
                    end
                    test.eq(id, descriptor.data.search_func)
                    test.eq(args.offset, 0)
                    return search.search(args, {
                        config = config_of("token", {}),
                        client = responder(BODY, seen),
                    })
                end,
            })
            test.is_nil(err)
            test.not_nil(seen.url)
            test.eq(result.count, 2)
            test.eq(result.results[1].link, "https://fixture.example/current")
        end)

        test.it("reads its key from its own settings namespace", function()
            local asked: any = {}
            test.eq(available.available(nil, config_of("token", asked)).available, true)
            test.eq(asked[1].namespace, SETTINGS_NS)
            test.eq(asked[1].key, "api_key")

            local empty: any = {}
            test.eq(available.available(nil, config_of(nil, empty)).available, false)
        end)

        test.it("says so when the key is not set, before any request", function()
            local asked: any = {}
            local seen: any = {}
            local result, err = search.search(ARGS, {
                config = config_of(nil, asked),
                client = responder(BODY, seen),
            })
            test.is_nil(result)
            test.contains(tostring(err), "not configured")
            test.is_nil(seen.url)
        end)

        test.it("normalizes Brave results into the shared search result shape", function()
            local asked: any = {}
            local seen: any = {}
            local result, err = search.search(ARGS, {
                config = config_of("token", asked),
                client = responder(BODY, seen),
            })
            test.is_nil(err)
            test.contains(seen.url, "/res/v1/web/search?")
            test.contains(seen.url, "count=4")
            test.eq(seen.options.headers["X-Subscription-Token"], "token")
            test.eq(seen.options.headers["User-Agent"], "WebScout/1.0")
            test.eq(seen.options.timeout, 12)
            test.eq(seen.options.max_response_body, 2048)

            test.eq(result.query, "fixture systems hiring")
            test.eq(result.count, 2)
            test.eq(#result.results, 2)
            test.eq(result.results[1].title, "Fixture Systems")
            test.eq(result.results[1].link, "https://fixture.example/current")
            test.eq(result.results[1].snippet, "Current public context.")
            test.eq(result.results[1].displayLink, "fixture.example")
            -- No profile on the second row: the host is taken from the URL.
            test.eq(result.results[2].displayLink, "careers.example")
            -- The credential never travels back out with the results.
            test.is_nil(result.api_key)
        end)

        test.it("starts each page at the requested result offset and reports more results", function()
            local seen: any = {}
            local more = search.search({ query = "q", num = 4, offset = 8 }, {
                config = config_of("token", {}),
                client = responder([[{"query":{"more_results_available":true},"web":{"results":[{"title":"A","url":"https://a.example/"}]}}]], seen),
            })
            test.contains(seen.url, "count=4")
            test.contains(seen.url, "offset=2")
            test.is_true(more.has_more)
            search.search({ query = "q", num = 4, offset = 10 }, { config = config_of("token", {}), client = responder(BODY, seen) })
            test.contains(seen.url, "count=2")
            test.contains(seen.url, "offset=5")
            local last = search.search(ARGS, { config = config_of("token", {}), client = responder(BODY, {}) })
            test.is_false(last.has_more)
        end)

        test.it("reports a provider error rather than returning a partial answer", function()
            local asked: any = {}
            local result, err = search.search(ARGS, {
                config = config_of("token", asked),
                client = { get = function() return { status_code = 429, body = "" }, nil end },
            })
            test.is_nil(result)
            test.eq(err:details().status_code, 429)
            test.contains(err:message(), "429")
        end)
        test.it("keeps status and diagnostics while redacting the search key", function()
            local cfg = config_of("fixture/key", {})
            local result, rejected = search.search(ARGS, {config = cfg, client = {
                get = function() return {status_code = 429, body = [=[{"message":"Monthly limit for fixture/key"}]=]} end,
            }})
            local missing, transport_err = search.search(ARGS, {config = cfg, client = {
                get = function(url) return nil, "dial " .. url .. "?key=fixture%2Fkey" end,
            }})
            test.is_nil(result)
            test.contains(tostring(rejected), "429")
            test.contains(tostring(rejected), "Monthly limit")
            test.contains(tostring(rejected), "[redacted]")
            test.is_nil(missing)
            test.contains(tostring(transport_err), "dial https://")
            test.contains(tostring(transport_err), "?key=[redacted]")
        end)

        test.it("declares endpoint_api and honors an overridden api_base", function()
            local registry = require("registry")
            local req, req_err = registry.get("kickside.webscout.providers.brave:endpoint_api")
            test.is_nil(req_err)
            test.not_nil(req)
            test.eq(req.data.default, "https://api.search.brave.com")
            test.eq(search.api_base(), "https://api.search.brave.com")
            local seen: any = {}
            local orig = search.api_base
            search.api_base = function(): string return "http://127.0.0.1:18090/provider-origins/brave/" end
            local ok, call_err = pcall(function()
                local _, err = search.search(ARGS, {
                    config = config_of("token", {}),
                    client = responder(BODY, seen),
                })
                test.is_nil(err)
                test.contains(seen.url, "http://127.0.0.1:18090/provider-origins/brave/res/v1/web/search?")
            end)
            search.api_base = orig
            if not ok then error(call_err) end
        end)

        test.it("drops non-http(s), credentialed, and private result URLs while preserving fc*/fd* public domains", function()
            local mixed = [[{"web":{"results":[
              {"title":"FDA","url":"https://fda.gov/drugs","description":"Public FDA"},
              {"title":"FCC","url":"https://fcc.gov/rules","description":"Public FCC"},
              {"title":"FDIC","url":"https://fdic.gov/banks","description":"Public FDIC"},
              {"title":"FC","url":"https://fc.com/info","description":"Public FC"},
              {"title":"XSS","url":"javascript:alert(1)","description":"bad"},
              {"title":"Data","url":"data:text/html,hi","description":"bad"},
              {"title":"File","url":"file:///etc/passwd","description":"bad"},
              {"title":"Creds","url":"https://user:pass@example.com/","description":"bad"},
              {"title":"Loopback","url":"http://127.0.0.1/admin","description":"bad"},
              {"title":"Backslash","url":"http://127.0.0.1\\foo","description":"bad"},
              {"title":"Meta","url":"http://169.254.169.254/latest","description":"bad"},
              {"title":"Mapped","url":"http://[::ffff:169.254.169.254]/latest","description":"bad"},
              {"title":"NAT64","url":"http://[64:ff9b::127.0.0.1]/admin","description":"bad"},
              {"title":"SixToFour","url":"http://[2002:7f00:0001::1]/admin","description":"bad"}
            ]}}]]
            local result, err = search.search(ARGS, {
                config = config_of("token", {}),
                client = responder(mixed, {}),
            })
            test.is_nil(err)
            test.eq(result.count, 4)
            test.eq(result.results[1].link, "https://fda.gov/drugs")
            test.eq(result.results[2].link, "https://fcc.gov/rules")
            test.eq(result.results[3].link, "https://fdic.gov/banks")
            test.eq(result.results[4].link, "https://fc.com/info")
        end)

        test.it("suppresses raw 5xx upstream bodies, clamps transport limits, rejects control-char user_agent, trims whitespace keys, and validates num", function()
            -- Whitespace-only API key is unconfigured
            test.eq(available.available(nil, config_of("   \t\n ", {})).available, false)
            local ws_res, ws_err = search.search(ARGS, { config = config_of("   ", {}), client = responder(BODY, {}) })
            test.is_nil(ws_res)
            test.contains(tostring(ws_err), "not configured")

            -- 5xx upstream body is never leaked
            local r500, e500 = search.search(ARGS, {
                config = config_of("token", {}),
                client = { get = function() return { status_code = 502, body = "secret internal stack trace" }, nil end },
            })
            test.is_nil(r500)
            test.eq(e500:message(), "Search API error: 502")
            test.is_nil((e500:message():find("stack trace", 1, true)))

            -- Transport limits are clamped to safe upper bounds and num is clamped to 20
            local seen: any = {}
            local ok_res, ok_err = search.search({
                query = "q",
                num = 500,
                offset = 0,
                max_response_body = 999999999,
                timeout = 9999,
            }, {
                config = config_of("token", {}),
                client = responder(BODY, seen),
            })
            test.is_nil(ok_err)
            test.not_nil(ok_res)
            test.contains(seen.url, "count=20")
            test.eq(seen.options.max_response_body, 10 * 1024 * 1024)
            test.eq(seen.options.timeout, 60)

            -- Invalid num <= 0 and CRLF user_agent are rejected
            local bad_num, bad_num_err = search.search({ query = "q", num = 0, offset = 0 }, { config = config_of("token", {}), client = responder(BODY, {}) })
            test.is_nil(bad_num)
            test.contains(tostring(bad_num_err), "num")

            local bad_ua, bad_ua_err = search.search({ query = "q", num = 4, offset = 0, user_agent = "Bad\r\nX-Inject: 1" }, { config = config_of("token", {}), client = responder(BODY, {}) })
            test.is_nil(bad_ua)
            test.contains(tostring(bad_ua_err), "control")
        end)

    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

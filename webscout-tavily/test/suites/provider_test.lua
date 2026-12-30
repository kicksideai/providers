local test = require("test")
local json = require("json")
local search = require("search")
local available = require("available")
local dispatcher = require("dispatcher")

local PROVIDER_TYPE = "kickside.webscout:search_provider"
local SETTINGS_NS = "kickside.webscout.providers.tavily"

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

local function responder(status, body, seen)
    return {
        post = function(url, options)
            seen.url = url
            seen.options = options
            return { status_code = status, body = body }, nil
        end,
    }
end

local ARGS = {
    query = "open source workflow automation platform written in Go",
    num = 4,
    offset = 0,
    max_response_body = 2048,
    timeout = 12,
    user_agent = "WebScout/1.0",
}

local function run_search(status, body, seen)
    return search.search(ARGS, {
        config = config_of("token", {}),
        client = responder(status, body, seen or {}),
    })
end

-- Three rows from a live Tavily answer with domains replaced, plus two
-- synthetic ones: an empty title with no content, and a row without a URL.
local BODY = [[{"query":"open source workflow automation platform written in Go","follow_up_questions":null,"answer":null,"images":[],"results":[
  {"title":"Awesome workflow engines: a curated list of open source workflow engines","url":"https://repo.example/awesome-workflow-engines","score":0.8810534,"raw_content":null,
   "content":"Restate Stars - A low-latency durable execution engine for workflows, event-driven handlers, transactional state machines, and stateful orchestration. Fully self-contained in a single binary."},
  {"title":"Open Source Workflow Engine: Top Tools & Selection Guide","url":"https://engine.example/resources/open-source-workflow-engine","score":0.8302782,"raw_content":null,
   "content":"Windmill is an open-source platform designed for developers to build internal tools, scripts, and workflows. It combines a visual builder with the ability to write scripts in Python, TypeScript, Go, and Bash."},
  {"title":"Open Source Workflow Automation: Capabilities Compared","url":"https://blog.automation.example/open-source-workflow-automation","score":0.79293,"raw_content":null,
   "content":"Temporal is not a visual tool — it's a durable execution engine for code-first teams. Its MIT-licensed server is free to self-host, and you write workflows directly in Go, Java, Python and TypeScript."},
  {"title":"","url":"https://untitled.example/page","score":0.5,"raw_content":null},
  {"title":"No link here","content":"Dropped because it has no URL.","score":0.4}
],"response_time":1.02,"request_id":"00000000-0000-4000-8000-000000000000"}]]

local ERROR_432 = [[{"detail":{"error":"This request exceeds your plan's set usage limit. Please upgrade your plan or contact support@tavily.com"}}]]
local ERROR_422 = [[{"detail":[{"type":"missing","loc":["body","query"],"msg":"Field required","input":{}}]}]]

local function define_tests()
    test.describe("Tavily search provider", function()
        test.it("publishes module documentation through its definition", function()
            local registry = require("registry")
            local entry, err = registry.get("kickside.webscout.providers.tavily:definition")
            test.is_nil(err)
            test.not_nil(entry)
            test.contains(tostring(entry.data.readme), "# kickside/webscout-tavily")
            test.contains(tostring(entry.data.readme), "kickside.webscout:search_provider")
            test.contains(tostring(entry.data.readme), "api_key")
            local dependency, dep_err = registry.get("kickside.webscout.providers.tavily:dep.kickside.webscout")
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
            local d: any, core: any = nil, nil
            for _, entry in ipairs(entries) do
                if (entry.data :: any).id == "tavily" then d = entry.data end
                if (entry.data :: any).id == "google" then core = entry.data end
            end
            test.not_nil(core)
            test.not_nil(d)
            test.eq(d.label, "Tavily")
            test.eq(d.search_func, "kickside.webscout.providers.tavily:search")
            test.eq(d.available_func, "kickside.webscout.providers.tavily:available")
            test.eq(d.settings_ns, SETTINGS_NS)
            test.eq(d.max_results, 20)
            -- Installing this module must not move the selection by itself.
            test.is_nil(d.default)
        end)

        test.it("receives the initial offset through the core dispatcher", function()
            local registry = require("registry")
            local descriptor, descriptor_err = registry.get(SETTINGS_NS .. ":provider")
            test.is_nil(descriptor_err)
            local seen: any = {}
            local result, err = dispatcher.handle({ query = ARGS.query, num = ARGS.num }, {
                config = { get = function() return "tavily" end },
                providers = { selected = function() return descriptor.data end },
                call = function(id, args)
                    if id == descriptor.data.available_func then
                        return available.available(args, config_of("token", {}))
                    end
                    test.eq(id, descriptor.data.search_func)
                    test.eq(args.offset, 0)
                    return search.search(args, {
                        config = config_of("token", {}),
                        client = responder(200, BODY, seen),
                    })
                end,
            })
            test.is_nil(err)
            test.not_nil(seen.url)
            test.eq(result.count, 4)
            test.eq(result.results[1].link, "https://repo.example/awesome-workflow-engines")
        end)

        test.it("reads its key from its own settings namespace", function()
            local asked: any = {}
            test.eq(available.available(nil, config_of("token", asked)).available, true)
            test.eq(asked[1].namespace, SETTINGS_NS)
            test.eq(asked[1].key, "api_key")
            test.eq(available.available(nil, config_of(nil, {})).available, false)
        end)

        test.it("says so when the key is not set, before any request", function()
            local seen: any = {}
            local result, err = search.search(ARGS, {
                config = config_of(nil, {}),
                client = responder(200, BODY, seen),
            })
            test.is_nil(result)
            test.contains(tostring(err), "not configured")
            test.is_nil(seen.url)
        end)

        test.it("answers one page and refuses to continue from an offset", function()
            local result, err = run_search(200, BODY, {})
            test.is_nil(err)
            test.is_false(result.has_more)
            local seen: any = {}
            local later, later_err = search.search({ query = "q", num = 4, offset = 4 }, {
                config = config_of("token", {}),
                client = responder(200, BODY, seen),
            })
            test.is_nil(later)
            test.contains(tostring(later_err), "cannot continue from offset 4")
            test.is_nil(seen.url)
        end)

        test.it("posts the query with basic depth and nothing else", function()
            local seen: any = {}
            local _, err = run_search(200, BODY, seen)
            test.is_nil(err)
            test.eq(seen.url, "https://api.tavily.com/search")
            test.eq(seen.options.headers["Authorization"], "Bearer token")
            test.eq(seen.options.headers["Content-Type"], "application/json")
            test.eq(seen.options.headers["User-Agent"], "WebScout/1.0")
            test.eq(seen.options.timeout, 12)
            test.eq(seen.options.max_response_body, 2048)

            local sent: any = json.decode(seen.options.body)
            local keys = {}
            for key in pairs(sent) do keys[#keys + 1] = key end
            table.sort(keys)
            test.eq(table.concat(keys, ","), "max_results,query,search_depth")
            test.eq(sent.query, ARGS.query)
            test.eq(sent.max_results, 4)
            test.eq(sent.search_depth, "basic")
        end)

        test.it("normalizes Tavily results into the shared search result shape", function()
            local result: any, err = run_search(200, BODY)
            test.is_nil(err)
            test.eq(result.query, ARGS.query)
            -- The row without a URL is dropped.
            test.eq(result.count, 4)
            test.eq(result.total_results, 4)
            test.eq(#result.results, 4)
            local first = result.results[1]
            test.eq(first.title, "Awesome workflow engines: a curated list of open source workflow engines")
            test.eq(first.link, "https://repo.example/awesome-workflow-engines")
            test.contains(first.snippet, "durable execution engine")
            test.eq(first.displayLink, "repo.example")
            test.eq(result.results[3].displayLink, "blog.automation.example")
            -- An empty title falls back to the host, missing content to "".
            test.eq(result.results[4].title, "untitled.example")
            test.eq(result.results[4].snippet, "")
            test.is_nil(first.score)
            test.is_nil(result.api_key)
        end)

        test.it("drops a row whose URL has no host instead of failing the search", function()
            local body = json.encode({ results = {
                { title = "", url = "https:///path", content = "No host." },
                { title = "Kept", url = "https://kept.example/", content = "Kept." },
            } })
            local result: any, err = run_search(200, body)
            test.is_nil(err)
            test.eq(result.count, 1)
            test.eq(result.results[1].link, "https://kept.example/")
        end)

        test.it("treats an empty result list as an answer, not an error", function()
            local result: any, err = run_search(200, [[{"query":"x","results":[]}]])
            test.is_nil(err)
            test.eq(result.count, 0)
            test.eq(#result.results, 0)
        end)

        test.it("returns the full title, snippet and error detail", function()
            local long = string.rep("я", 4001)
            local title = string.rep("Workflow engines ", 40)
            local body = json.encode({ results = { { title = title, url = "https://long.example/", content = long } } })
            local result: any, err = run_search(200, body)
            test.is_nil(err)
            test.eq(result.results[1].snippet, long)
            test.eq(result.results[1].title, title)
            local detail = string.rep("Quota detail. ", 30)
            local _, error_text = run_search(429, json.encode({ detail = { error = detail } }))
            test.eq(error_text:message(), "Search API error: 429: " .. detail)
        end)

        test.it("names the exhausted monthly credits on 432", function()
            local result, err = run_search(432, ERROR_432)
            test.is_nil(result)
            test.contains(tostring(err), "Tavily monthly credit limit reached (432)")
            test.contains(tostring(err), "exceeds your plan's set usage limit")
        end)

        test.it("reports a provider error with its detail and no partial answer", function()
            local result, err = run_search(422, ERROR_422)
            test.is_nil(result)
            test.eq(err:message(), "Search API error: 422: Field required")

            local _, err429 = run_search(429, [[{"detail":{"error":"Rate limit exceeded"}}]])
            test.eq(err429:details().status_code, 429)
            test.eq(err429:message(), "Search API error: 429: Rate limit exceeded")

            local _, err500 = run_search(500, "Internal Server Error")
            test.eq(err500:message(), "Search API error: 500")
        end)
        test.it("keeps status and diagnostics while redacting the search key", function()
            local cfg = config_of("fixture/key", {})
            local result, rejected = search.search(ARGS, {config = cfg, client = {
                post = function() return {status_code = 422, body = [=[{"detail":[{"msg":"Field is required for fixture/key"}]}]=]} end,
            }})
            local missing, transport_err = search.search(ARGS, {config = cfg, client = {
                post = function(url) return nil, "dial " .. url .. "?key=fixture%2Fkey" end,
            }})
            test.is_nil(result)
            test.contains(tostring(rejected), "422")
            test.contains(tostring(rejected), "Field is required")
            test.contains(tostring(rejected), "[redacted]")
            test.is_nil(missing)
            test.contains(tostring(transport_err), "dial https://")
            test.contains(tostring(transport_err), "?key=[redacted]")
        end)

        test.it("declares endpoint_api and honors an overridden api_base", function()
            local registry = require("registry")
            local req, req_err = registry.get("kickside.webscout.providers.tavily:endpoint_api")
            test.is_nil(req_err)
            test.not_nil(req)
            test.eq(req.data.default, "https://api.tavily.com")
            test.eq(search.api_base(), "https://api.tavily.com")
            local seen: any = {}
            local orig = search.api_base
            search.api_base = function(): string return "http://127.0.0.1:18090/provider-origins/tavily/" end
            local ok, call_err = pcall(function()
                local _, err = run_search(200, BODY, seen)
                test.is_nil(err)
                test.eq(seen.url, "http://127.0.0.1:18090/provider-origins/tavily/search")
            end)
            search.api_base = orig
            if not ok then error(call_err) end
        end)

        test.it("attaches deny_metadata_egress to Tavily search and blocks metadata IPs even for admin callers", function()
            local registry = require("registry")
            local security = require("security")
            local entry = registry.get("kickside.webscout.providers.tavily:search")
            test.not_nil(entry)
            local policies = entry.data and entry.data.security and entry.data.security.policies or {}
            local has_deny_meta = false
            for _, p in ipairs(policies) do
                test.neq(p, "kickside.webscout.security:deny_private_egress")
                if p == "kickside.webscout.security:deny_metadata_egress" then has_deny_meta = true end
            end
            test.is_true(has_deny_meta, "kickside.webscout.providers.tavily:search missing deny_metadata_egress")

            local actor = security.new_actor("webscout-tavily-admin", {})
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

        test.it("lets an endpoint override use plain http", function()
            local registry = require("registry")
            local security = require("security")
            local actor = security.new_actor("webscout-admin", {})
            for _, id in ipairs({ "kickside.webscout.providers.tavily:search" }) do
                local entry = assert(registry.get(id))
                for _, policy_id in ipairs(entry.data.security.policies) do
                    local policy = assert(security.policy(policy_id))
                    test.neq(policy:evaluate(actor, "http_client.request", "http://search.example.test/v1"), "deny", policy_id)
                end
            end
        end)

        test.it("keeps result links that point at private hosts", function()
            local result, err = run_search(200, json.encode({ results = {
                { title = "Wiki", url = "http://10.0.0.5/wiki", content = "internal" },
                { title = "Docs", url = "https://docs.internal/start", content = "internal" },
            } }))
            test.is_nil(err)
            test.eq(result.count, 2)
        end)

        test.it("sends a long query and the transport limits its caller owns", function()
            local seen: any = {}
            local result, err = search.search({
                query = string.rep("a", 3000), num = 200, offset = 0,
                max_response_body = 20 * 1024 * 1024, timeout = 120,
            }, { config = config_of("token", {}), client = responder(200, BODY, seen) })
            test.is_nil(err)
            test.not_nil(result)
            test.eq(seen.options.max_response_body, 20 * 1024 * 1024)
            test.eq(seen.options.timeout, 120)
            test.eq((json.decode(seen.options.body) :: any).max_results, 20)
        end)

        test.it("reports the provider's answer text on a server error", function()
            local result, err = run_search(503, [[{"detail":{"error":"search is restarting"}}]])
            test.is_nil(result)
            test.contains(err:message(), "search is restarting")
        end)

        test.it("treats a blank API key as not configured", function()
            test.eq(available.available(nil, config_of("   \t\n ", {})).available, false)
            local result, err = search.search(ARGS, { config = config_of("   ", {}), client = responder(200, BODY, {}) })
            test.is_nil(result)
            test.contains(tostring(err), "not configured")
        end)

    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

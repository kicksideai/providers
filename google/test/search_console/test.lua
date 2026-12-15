-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local sql = require("sql")
local json = require("json")
local time = require("time")
local component = require("component")
local connection_manager = require("connection_manager")
local registry = require("registry")

local TOOL = "kickside.google.traits:search_console_read_tool"
local SCOPE = "https://www.googleapis.com/auth/webmasters.readonly"
local PROPERTY = "https://example.com/"
local DOMAIN = "sc-domain:example.com"
local EMPTY = "sc-domain:empty.example"
local SITEMAP = PROPERTY .. "map.xml?one=1&two=2"
local ACCESS_TOKEN = "fixture-gsc-access-token"
local REFRESH_TOKEN = "fixture-gsc-refresh-token"
local ID_TOKEN = "fixture-gsc-id-token"
local CLIENT_SECRET = "fixture-gsc-client-secret"

local function excludes_secrets(value: any)
    local text = type(value) == "string" and value or assert(json.encode(value))
    for _, secret in ipairs({ACCESS_TOKEN, REFRESH_TOKEN, ID_TOKEN, CLIENT_SECRET}) do
        test.is_nil(text:find(secret, 1, true), "credential leaked")
    end
end

local function seed(input: any): (string?, any?)
    return connection_manager.register_authorized_connection({
        provider_name = "google", connection_name = "Search Console fixture",
        oauth_connection = {
            access_token = ACCESS_TOKEN, refresh_token = REFRESH_TOKEN, id_token = ID_TOKEN,
            client_credentials = {client_id = "fixture-gsc-client", client_secret = CLIENT_SECRET},
            scopes_granted = input.scopes_granted, connection_state = "connected", token_type = "Bearer",
        },
        user_context = {},
    })
end

local function selected(scopes: string?): (any, string)
    local actor = security.new_actor("gsc-" .. uuid.v7(), {})
    local caller = funcs.new():with_actor(actor):with_scope(security.named_scope("wippy.security:process"))
    local id, err = caller:call("app.search_console:seed", {scopes_granted = scopes or SCOPE})
    test.is_nil(err, tostring(err))
    test.not_nil(id)
    return caller:with_context({connection_id = id}), id
end

local function call(caller: any, args: any): (any, error?)
    local result, err = caller:call(TOOL, args)
    if err then
        excludes_secrets(tostring(err))
        excludes_secrets(err:details() or {})
    end
    if result then excludes_secrets(result) end
    return result, err
end

local function success(caller: any, args: any): any
    local result, err = call(caller, args)
    test.is_nil(err, tostring(err))
    test.is_true(result.success, tostring(result.error))
    return result
end

local function compare(site: string?): any
    local caller = selected()
    return success(caller, {action = "compare_periods", site_url = site or DOMAIN,
        date_end = "2026-02-28", days = 7, page_contains = "/guide?"})
end

local function connection_view(id: string): any
    local conn = assert(component.open(id, component.ACCESS.READ, "kickside.oauth:oauth_connection_contract"))
    local info = (conn :: any):get_info({})
    local service = assert(component.get_service())
    local external = service:get_access_context({component_id = id, include_context = true, access_mask = component.ACCESS.READ})
    return {info = info, external = external}
end

local run = test.run_cases(function()
    test.describe("Registered Google Search Console reader", function()
        test.it("requires the exact reader policy while preserving existing trait calls", function()
            local seed_caller, id = selected()
            local actor = security.actor()
            local member = security.new_scope({
                assert(security.policy("app.search_console:member_fixture")),
                assert(security.policy("kickside.google.security:module_access")),
                assert(security.policy("kickside.google.security:module_runtime")),
            })
            test.eq(member:evaluate(actor, "funcs.call", "kickside.google.traits:drive_read_tool"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", TOOL), "undefined")
            local args = {action = "list_sites"}
            local denied, err = seed_caller:with_scope(member):call("app.search_console:call_reader", args)
            test.is_nil(denied)
            test.eq(err:kind(), errors.PERMISSION_DENIED)
            local policy = assert(security.policy("kickside.google.security:search_console_reader_access"))
            test.eq(policy:evaluate(actor, "funcs.call", TOOL), "allow")
            test.eq(policy:evaluate(actor, "funcs.call", TOOL .. "_other"), "undefined")
            test.eq(policy:evaluate(actor, "registry.get", "kickside.google.traits:search_console_reader"), "allow")
            local result, call_err = seed_caller:with_scope(member:with(policy)):with_context({connection_id = id})
                :call("app.search_console:call_reader", args)
            test.is_nil(call_err, tostring(call_err))
            test.is_true(result.success)
            excludes_secrets(result)
            local requirement = assert(registry.get("kickside.google.security:user_security_scope"))
            test.eq(requirement.meta.value_kind, "security.scope")
            test.eq(requirement.data.default, "kickside.security.groups:members")
            local composition = assert(registry.get("kickside.google.security:user_module_access"))
            test.eq(composition.data.group_id, requirement.data.default)
            test.eq(composition.data.policies[1], "kickside.google.security:module_access")
        end)

        test.it("publishes the scope and reader in the definition README", function()
            local definition = assert(registry.get("kickside.google:definition"))
            test.contains(definition.data.readme, SCOPE)
            test.contains(definition.data.readme, "Google Search Console Reader")
            test.contains(definition.meta.comment, "Search Console")
        end)

        test.it("denies private IP requests even with a host grant", function()
            local caller = selected()
            local result, err = call(caller, {action = "list_sitemaps", site_url = "sc-domain:private.example"})
            test.is_nil(result)
            test.eq(err:kind(), errors.PERMISSION_DENIED)
        end)

        test.it("preserves native connection info failures and treats legacy info failures as unavailable", function()
            local caller, id = selected()
            local args = {action = "list_sites"}
            local result, err = call(caller:with_context({connection_id = id, gsc_info_error = "native"}), args)
            test.is_nil(result)
            test.eq(err:kind(), errors.UNAVAILABLE)
            test.is_true(err:retryable())
            test.eq(err:details().code, "fixture_info_unavailable")
            test.eq(err:details().retry_after_ms, 500)
            test.contains(tostring(err), "Fixture metadata unavailable")
            local legacy, legacy_err = call(caller:with_context({connection_id = id, gsc_info_error = "legacy"}), args)
            test.is_nil(legacy)
            test.eq(legacy_err:kind(), errors.UNAVAILABLE)
        end)

        test.it("preserves typed transport causes and redacts the access token", function()
            local result, err = call(selected(), {action = "list_sitemaps", site_url = "sc-domain:transport-error.example"})
            test.is_nil(result)
            test.eq(err:kind(), errors.UNAVAILABLE)
            test.is_true(err:retryable())
            test.eq(err:details().code, "fixture_transport_unavailable")
            test.eq(err:details().upstream, "Bearer [redacted]")
            test.contains(tostring(err), "Fixture transport unavailable for Bearer [redacted]")
            test.eq(err:details().retry_after_ms, 250)
        end)

        test.it("reads totals from aggregate queries when the dimension page is capped", function()
            local result = compare()
            test.eq(result.current.clicks, 5000)
            test.eq(result.previous.clicks, 4000)
            test.eq(result.current.impressions, 20000)
            test.eq(result.current.date_start, "2026-02-22")
            test.eq(result.previous.date_end, "2026-02-21")
            test.eq(result.previous.aggregation_type, "byProperty")
            test.is_true(result.current.sample_limit_reached)
            test.eq(result.current.sample_row_count, 1000)
            test.eq(result.row_count, 1001)
            test.eq(#result.rows, 25)
        end)

        test.it("preserves missing rows and calculates deltas only for matched rows", function()
            local result = compare()
            local rows = {}
            for _, row in ipairs(result.rows) do rows[row.page] = row end
            test.eq(rows.shared.delta_clicks, 2)
            test.is_nil(rows["current-only"].previous)
            test.is_nil(rows["current-only"].delta_clicks)
        end)

        test.it("lists both URL-prefix and domain properties through the selected OAuth connection", function()
            local caller = selected()
            local result = success(caller, {action = "list_sites"})
            test.eq(result.sites[1].site_url, PROPERTY)
            test.eq(result.sites[2].site_url, DOMAIN)
            test.eq(result.sites[2].permission_level, "siteFullUser")
        end)

        test.it("queries ordered dimensions, filters, and inclusive dates across pages", function()
            local caller = selected()
            local args = {action = "query", site_url = PROPERTY, dimensions = {"page", "country"},
                date_end = "2026-02-28", search_type = "image", row_limit = 2,
                page_contains = "/guide?", query_contains = "setup", country = "USA", device = "MOBILE"}
            local first = success(caller, args)
            test.eq(first.rows[1].page, PROPERTY .. "guide?a=1")
            test.eq(first.rows[1].country, "usa")
            test.eq(first.next_start_row, 2)
            test.eq(first.aggregation_type, "byPage")
            args.start_row = first.next_start_row
            local last = success(caller, args)
            test.eq(last.rows[1].page, PROPERTY .. "guide?a=3")
            test.is_nil(last.next_start_row)
            args.start_row = 4
            local empty = success(caller, args)
            test.eq(#empty.rows, 0)
            test.is_nil(empty.next_start_row)
        end)

        test.it("queries a dimensionless aggregate without a paging hint", function()
            local result = success(selected(), {action = "query", site_url = DOMAIN, dimensions = {},
                date_start = "2026-02-22", date_end = "2026-02-28", row_limit = 1})
            test.eq(result.rows[1].clicks, 5000)
            test.is_nil(result.next_start_row)
        end)

        test.it("lists sitemaps and gets one using its full URL as a single encoded segment", function()
            local caller = selected()
            local list = success(caller, {action = "list_sitemaps", site_url = PROPERTY})
            test.eq(list.sitemaps[1].path, SITEMAP)
            local get = success(caller, {action = "get_sitemap", site_url = PROPERTY, sitemap_url = list.sitemaps[1].path})
            test.eq(get.sitemap.path, SITEMAP)
            test.is_false(get.sitemap.isPending)
        end)

        test.it("inspects the indexed URL with the read-only grant", function()
            local result = success(selected(), {action = "inspect_url", site_url = PROPERTY,
                inspection_url = PROPERTY .. "guide?a=1&b=2", language_code = "en-US"})
            test.eq(result.inspection_result.indexStatusResult.verdict, "PASS")
        end)

        test.it("preserves empty property queries, comparison totals and sitemap lists", function()
            local caller = selected()
            test.eq(#success(caller, {action = "list_sitemaps", site_url = EMPTY}).sitemaps, 0)
            local query = success(caller, {action = "query", site_url = EMPTY})
            test.eq(#query.rows, 0)
            test.is_nil(query.next_start_row)
            local comparison = compare(EMPTY)
            test.is_false(comparison.current.returned)
            test.is_nil(comparison.previous.clicks)
            test.eq(comparison.row_count, 0)
        end)

        test.it("compares adjacent calendar periods across a leap day", function()
            local result = success(selected(), {action = "compare_periods", site_url = EMPTY,
                date_end = "2024-03-02", days = 3})
            test.eq(result.current.date_start, "2024-02-29")
            test.eq(result.current.date_end, "2024-03-02")
            test.eq(result.previous.date_start, "2024-02-26")
            test.eq(result.previous.date_end, "2024-02-28")
        end)

        test.it("gives an older Google connection a reconnect error before any requests", function()
            local caller = selected("openid https://www.googleapis.com/auth/drive.readonly")
            for _, action in ipairs({"list_sites", "query", "compare_periods", "list_sitemaps", "get_sitemap", "inspect_url"}) do
                local result, err = call(caller, {action = action, site_url = PROPERTY})
                test.is_nil(result)
                test.eq(err:kind(), errors.PERMISSION_DENIED)
                test.eq(err:details().code, "google_search_console_scope_required")
                test.eq(err:message(), "Reconnect to grant Search Console access. Select Read Search Console on the Google connection.")
            end
        end)

        test.it("returns safe property permission and missing sitemap errors", function()
            local caller = selected()
            local denied, err = call(caller, {action = "list_sitemaps", site_url = "sc-domain:forbidden.example"})
            test.is_nil(err)
            test.is_false(denied.success)
            test.eq(denied.status_code, 403)
            test.is_nil(denied.data)
            test.eq(denied.error, "Google denied access. Check the connection's Search Console property permissions.")
            local missing = call(caller, {action = "get_sitemap", site_url = PROPERTY, sitemap_url = PROPERTY .. "unknown.xml"})
            test.eq(missing.status_code, 404)
            test.eq(missing.error, "Google could not find the requested Search Console property or sitemap.")
        end)

        test.it("returns retry delay for 429 and quota 403 and respects the connection retry floor", function()
            for _, site in ipairs({"sc-domain:throttled.example", "sc-domain:quota.example"}) do
                local caller = selected()
                caller = caller:with_context({deadline = time.now():add("10s"):utc():format(time.RFC3339)})
                local result, err = call(caller, {action = "list_sitemaps", site_url = site})
                test.is_nil(result)
                test.eq(err:kind(), errors.RATE_LIMITED)
                test.eq(err:details().retry_after_ms, 30000)
                local blocked, blocked_err = call(caller, {action = "list_sites"})
                test.is_nil(blocked)
                test.eq(blocked_err:details().code, "connection_capacity_wait")
            end
        end)

        test.it("uses the caller deadline for requests with more than 30 seconds remaining", function()
            local caller = selected():with_context({deadline = time.now():add("90s"):utc():format(time.RFC3339)})
            local result, err = call(caller, {action = "get_sitemap", site_url = "sc-domain:deadline.example",
                sitemap_url = "https://deadline.example/sitemap.xml"})
            test.is_nil(err)
            local ms = tonumber(tostring(result.sitemap.timeout):match("^(%d+)ms$"))
            test.is_true(ms ~= nil and ms > 30000 and ms <= 90000)
        end)

        test.it("fails when the caller deadline has elapsed", function()
            local caller = selected()
            caller = caller:with_context({deadline = "2026-01-01T00:00:00Z"})
            local result, err = call(caller, {action = "list_sites"})
            test.is_nil(result)
            test.eq(err:kind(), errors.TIMEOUT)
        end)

        test.it("rejects malformed Search Console JSON", function()
            local result, err = call(selected(), {action = "list_sitemaps", site_url = "sc-domain:invalid-json.example"})
            test.is_nil(result)
            test.eq(err:kind(), errors.UNAVAILABLE)
        end)

        test.it("rejects invalid actions, property selectors, dates, dimensions, limits, filters and URLs", function()
            local caller = selected()
            for _, args in ipairs({
                {action = "submit_sitemap"},
                {action = "query", site_url = "http://"},
                {action = "query", site_url = DOMAIN, date_start = "2026-02-29"},
                {action = "query", site_url = DOMAIN, date_start = "2026-03-01", date_end = "2026-02-28"},
                {action = "query", site_url = DOMAIN, dimensions = {"page", "page"}},
                {action = "query", site_url = DOMAIN, dimensions = {"unknown"}},
                {action = "query", site_url = DOMAIN, row_limit = 25001},
                {action = "query", site_url = DOMAIN, start_row = -1},
                {action = "query", site_url = DOMAIN, search_type = "shopping"},
                {action = "query", site_url = DOMAIN, country = "US"},
                {action = "query", site_url = DOMAIN, device = "OTHER"},
                {action = "compare_periods", site_url = DOMAIN, days = 181},
                {action = "compare_periods", site_url = DOMAIN, row_limit = 251},
                {action = "get_sitemap", site_url = PROPERTY},
                {action = "inspect_url", site_url = PROPERTY, inspection_url = "/relative"},
            }) do
                local result, err = call(caller, args)
                test.is_nil(err, tostring(err))
                test.is_false(result.success, tostring(args.action))
            end
        end)

        test.it("stores OAuth credentials as ciphertext and omits them from connection views", function()
            local caller, id = selected()
            local public, read_err = caller:call("app.search_console:connection_view", id)
            test.is_nil(read_err, tostring(read_err))
            test.eq(public.info.scopes_granted, SCOPE)
            test.is_true(public.external.success)
            excludes_secrets(public)

            local db = assert(sql.get("app:db"))
            local rows, query_err = db:query([[SELECT * FROM kickside_oauth_connections WHERE component_id = $1]], {id})
            local components, component_err = db:query([[SELECT * FROM kickside_components WHERE component_id = $1]], {id})
            db:release()
            test.is_nil(query_err, tostring(query_err))
            test.is_nil(component_err, tostring(component_err))
            test.eq(#rows, 1)
            test.eq(#components, 1)
            local stored = rows[1]
            test.is_true(type(stored.access_token_encrypted) == "string" and #stored.access_token_encrypted > #ACCESS_TOKEN)
            test.is_true(type(stored.oauth_data_encrypted) == "string" and #stored.oauth_data_encrypted > #REFRESH_TOKEN)
            excludes_secrets(stored)
            excludes_secrets(components[1])
            success(caller, {action = "list_sites"})
        end)
    end)
end)

return {run = run, seed = seed, connection_view = connection_view}

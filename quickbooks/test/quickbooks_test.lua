-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit tests for kickside.quickbooks.client:api & service:
-- canonical kickside/oauth contract integration (persisted token retrieval,
-- single-retry rejected_access_token refresh, needs_reauth refusal, fresh
-- per-call context snapshots with zero shared mutable config tables),
-- test_connection, native QBO STARTPOSITION/MAXRESULTS paginated
-- discover_resources with upstream LIKE search pushdown, all 10 read & 6 write
-- operations, active=false on create_customer, qty*unit_price invoice line
-- consistency, explicit empty-string rejection on update_customer,
-- max_invoice_amount caps, SyncToken concurrency, and transport hardening.

local test = require("test")
local contract = require("contract")
local json = require("json")
local api = require("api")
local service = require("service")
local capacity_http = require("capacity_http")

local REALM_ID = "1234567890123456"
local REALM_ID_B = "9999888877776666"
local ACCESS_TOKEN = "qbo-test-access-token-01"
local OAUTH_SETTINGS_NS = "kickside.quickbooks.oauth"

local function open_real_settings()
    local def = assert(contract.get("kickside.settings:settings"))
    return assert((def :: any):open())
end

local function stub_capacity()
    return capacity_http.new({
        owner = {
            invoke = function(_cid: any, op: any) return op() end,
            record = function() return true, nil end,
        },
    })
end

-- Always returns a fresh shallow copy per call so tests never share mutable state.
local function mock_component_snapshot(cfg: { [string]: any }, extra: { meta?: { [string]: any }, oauth?: any }?)
    local ex = extra or {}
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            local copy: { [string]: any } = {}
            for k, v in pairs(cfg) do copy[k] = v end
            return copy, nil
        end,
        query = function(_q: any)
            if ex.meta then
                local mcopy: { [string]: any } = {}
                for k, v in pairs(ex.meta) do mcopy[k] = v end
                return { { component_id = "conn-1", meta = mcopy } }, nil
            end
            return {}, nil
        end,
        open = function(_id: string, _mask: number, contract_id: string)
            if contract_id == "kickside.oauth:oauth_connection_contract" and ex.oauth then
                return ex.oauth, nil
            end
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "oauth contract not available" })
        end,
    }
end

local function define_tests()
    test.describe("quickbooks canonical OAuth integration, discovery pagination, and service methods", function()
        test.it("integrates kickside.oauth:oauth_connection_contract with real kickside.settings:settings, fail-closed settings errors, per-connection overrides, 401 refresh, and error classification", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_contract = service._contract
            api._capacity = stub_capacity()

            -- Persist real workspace OAuth defaults into kickside.settings:settings (SQLite & Postgres)
            -- Wrapped in pcall so settings overrides and module hooks are ALWAYS cleaned up even on failure.
            local settings_inst = open_real_settings()
            local keys_to_set = {
                realm_id = REALM_ID,
                environment = "sandbox",
                minor_version = "75",
                access_mode = "read_write",
                max_invoice_amount = "500.00",
                timeout_seconds = "30",
            }
            local ok_run, run_err = pcall(function()
                for k, v in pairs(keys_to_set) do
                    local sr, serr = settings_inst:set({ namespace = OAUTH_SETTINGS_NS, key = k, value = v })
                    test.is_nil(serr, k)
                    test.is_true(sr and sr.success, tostring(sr and sr.error))
                end

                -- Simulate persisted OAuth token store owned by kickside/oauth with authoritative get_info
                local persisted_token = "qbo-oauth-tok-gen-1"
                local refresh_count = 0
                local last_rejected: string? = nil
                local token_calls = 0
                local function make_fake_oauth(info_fn: any)
                    return {
                        get_info = info_fn or function()
                            return { provider = "quickbooks", connection_state = "connected" }, nil
                        end,
                        get_access_token = function(_self: any, req: any)
                            token_calls = token_calls + 1
                            if type(req) == "table" and req.rejected_access_token == persisted_token then
                                refresh_count = refresh_count + 1
                                last_rejected = req.rejected_access_token
                                persisted_token = "qbo-oauth-tok-gen-" .. tostring(refresh_count + 1)
                            end
                            return { success = true, access_token = persisted_token, token_type = "Bearer", is_expired = false }, nil
                        end,
                    }
                end
                local fake_oauth = make_fake_oauth(nil)

            service._component = mock_component_snapshot(
                { component_id = "conn-oauth-1" }, -- OAuth connection has NO access_token in private_context!
                { meta = { provider = "quickbooks", connection_state = "connected" }, oauth = fake_oauth }
            )

            -- Call 1: Reads real workspace defaults (sandbox + REALM_ID), gets 401 on gen-1 -> single retry with gen-2 -> 200!
            local seen_auth: { string } = {}
            local seen_urls: { string } = {}
            api._http = {
                request = function(_m: string, url: string, opts: any)
                    seen_auth[#seen_auth + 1] = opts.headers["Authorization"]
                    seen_urls[#seen_urls + 1] = url
                    if opts.headers["Authorization"] == "Bearer qbo-oauth-tok-gen-1" then
                        return { status_code = 401, url = url, body = '{"Fault":{"Error":[{"Message":"Token expired"}]}}' }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"CompanyInfo":{"CompanyName":"OAuth Persisted Co","Country":"US"}}',
                    }, nil
                end,
            }

            local r1, e1 = service.get_company_info("conn-oauth-1")
            test.is_nil(e1)
            test.is_true(r1.success)
            test.eq(r1.company_name, "OAuth Persisted Co")
            test.eq(r1.environment, "sandbox")
            test.eq(r1.realm_id, REALM_ID)
            test.is_true(seen_urls[1]:find("https://sandbox-quickbooks.api.intuit.com/v3/company/" .. REALM_ID, 1, true) == 1)
            test.eq(refresh_count, 1)
            test.eq(last_rejected, "qbo-oauth-tok-gen-1")
            test.eq(#seen_auth, 2)
            test.eq(seen_auth[1], "Bearer qbo-oauth-tok-gen-1")
            test.eq(seen_auth[2], "Bearer qbo-oauth-tok-gen-2")

            -- Real workspace max_invoice_amount (500.00) is enforced on OAuth writes BEFORE HTTP!
            local calls_before_cap = #seen_urls
            local _, cap_err = service.create_invoice("conn-oauth-1", {
                customer_id = "10",
                lines = { { amount = 500.01 } },
                confirm = true,
            })
            test.is_true(errors.is(cap_err, errors.INVALID))
            test.eq(#seen_urls, calls_before_cap)

            -- Call 2: New fresh load_connection reads persisted gen-2 directly without another 401!
            local r2, e2 = service.get_company_info("conn-oauth-1")
            test.is_nil(e2)
            test.is_true(r2.success)
            test.eq(refresh_count, 1)
            test.eq(seen_auth[3], "Bearer qbo-oauth-tok-gen-2")

            -- F1 (Security): Attacker-injected public_meta (e.g. via component.set_meta with ACCESS.WRITE)
            -- MUST BE COMPLETELY IGNORED on OAuth connections! Workspace admin settings win 100%.
            service._component = mock_component_snapshot(
                { component_id = "conn-oauth-1" },
                {
                    meta = {
                        provider = "quickbooks",
                        connection_state = "connected",
                        realm_id = REALM_ID_B,
                        environment = "production",
                        minor_version = "99",
                        access_mode = "read_write",
                        max_invoice_amount = "999999999.00",
                        timeout_seconds = "120",
                    },
                    oauth = fake_oauth,
                }
            )
            local r_meta_atk, e_meta_atk = service.get_company_info("conn-oauth-1")
            test.is_nil(e_meta_atk)
            test.is_true(r_meta_atk.success)
            -- Still uses admin settings REALM_ID & sandbox (NOT attacker public_meta REALM_ID_B / production!)
            test.eq(r_meta_atk.realm_id, REALM_ID)
            test.eq(r_meta_atk.environment, "sandbox")
            test.is_true(seen_urls[#seen_urls]:find("https://sandbox-quickbooks.api.intuit.com/v3/company/" .. REALM_ID, 1, true) == 1)

            -- Attacker public_meta max_invoice_amount=999999999.00 CANNOT bypass workspace cap 500.00!
            local calls_before_meta_cap = #seen_urls
            local _, meta_cap_err = service.create_invoice("conn-oauth-1", {
                customer_id = "10",
                lines = { { amount = 500.01 } },
                confirm = true,
            })
            test.is_true(errors.is(meta_cap_err, errors.INVALID))
            test.eq(#seen_urls, calls_before_meta_cap)

            -- F1 (Security): Attacker-injected public_meta MUST ALSO BE COMPLETELY IGNORED on manual connections!
            service._component = mock_component_snapshot(
                {
                    realm_id = REALM_ID,
                    environment = "sandbox",
                    access_token = ACCESS_TOKEN,
                    access_mode = "read_only",
                    max_invoice_amount = "100.00",
                    timeout_seconds = "30",
                },
                {
                    meta = {
                        provider = "quickbooks",
                        realm_id = REALM_ID_B,
                        environment = "production",
                        access_mode = "read_write",
                        max_invoice_amount = "999999999.00",
                    },
                }
            )
            local r_man_atk, e_man_atk = service.get_company_info("conn-man-1")
            test.is_nil(e_man_atk)
            test.eq(r_man_atk.realm_id, REALM_ID)
            test.eq(r_man_atk.environment, "sandbox")
            -- Attacker public_meta access_mode=read_write CANNOT override private_context read_only!
            local _, man_ro_err = service.create_invoice("conn-man-1", {
                customer_id = "10",
                lines = { { amount = 10 } },
                confirm = true,
            })
            test.is_true(errors.is(man_ro_err, errors.PERMISSION_DENIED))

            -- Protected private_context on an OAuth connection DOES override workspace defaults (e.g. future callback capture)
            service._component = mock_component_snapshot(
                {
                    component_id = "conn-oauth-company-b",
                    realm_id = REALM_ID_B,
                    environment = "production",
                    minor_version = "75",
                    access_mode = "read_only",
                    max_invoice_amount = "50.00",
                    timeout_seconds = "15",
                },
                {
                    meta = { provider = "quickbooks", connection_state = "connected" },
                    oauth = fake_oauth,
                }
            )
            local rb, eb = service.get_company_info("conn-oauth-company-b")
            test.is_nil(eb)
            test.is_true(rb.success)
            test.eq(rb.realm_id, REALM_ID_B)
            test.eq(rb.environment, "production")
            test.is_true(seen_urls[#seen_urls]:find("https://quickbooks.api.intuit.com/v3/company/" .. REALM_ID_B, 1, true) == 1)

            local _, b_ro_err = service.create_invoice("conn-oauth-company-b", {
                customer_id = "10",
                lines = { { amount = 10 } },
                confirm = true,
            })
            test.is_true(errors.is(b_ro_err, errors.PERMISSION_DENIED))

            -- F4: Invalid timeout_seconds fails closed with errors.INVALID (never silently clamped!)
            for _, bad_to in ipairs({ "abc", "0", "999", 30 }) do
                service._component = mock_component_snapshot({
                    realm_id = REALM_ID,
                    environment = "production",
                    access_token = ACCESS_TOKEN,
                    timeout_seconds = bad_to,
                })
                local _, to_err = service.get_company_info("conn-bad-to")
                test.not_nil(to_err, tostring(bad_to))
                test.is_true(errors.is(to_err, errors.INVALID), tostring(bad_to))
            end

            -- F2: Settings read failure FAILS CLOSED with UNAVAILABLE (never falls open to unlimited max_invoice_amount or production!)
            service._component = mock_component_snapshot(
                { component_id = "conn-oauth-1" },
                { meta = { provider = "quickbooks", connection_state = "connected" }, oauth = fake_oauth }
            )
            local http_before_fail = #seen_urls
            service._contract = {
                get = function(_id: string)
                    return {
                        open = function(_self: any)
                            return {
                                get_namespace = function(_s: any, _args: any)
                                    return { success = false, error = "settings db unavailable" }, nil
                                end,
                            }, nil
                        end,
                    }, nil
                end,
            }
            local _, ws_fail_err = service.create_invoice("conn-oauth-1", {
                customer_id = "10",
                lines = { { amount = 999999 } },
                confirm = true,
            })
            test.not_nil(ws_fail_err)
            test.is_true(errors.is(ws_fail_err, errors.UNAVAILABLE))
            test.eq(#seen_urls, http_before_fail)
            service._contract = saved_contract

            -- Persistent 401 stops strictly after ONE refresh retry (no loop)
            local persistent_calls = 0
            api._http = {
                request = function(_m: string, url: string)
                    persistent_calls = persistent_calls + 1
                    return { status_code = 401, url = url, body = '{"Fault":{"Error":[{"Message":"Revoked"}]}}' }, nil
                end,
            }
            local r3, e3 = service.get_company_info("conn-oauth-1")
            test.is_nil(e3)
            test.is_false(r3.success)
            test.eq(r3.status_code, 401)
            test.eq(persistent_calls, 2)
            test.eq(refresh_count, 2)

            -- Authoritative get_info checks: spoofed public_meta={provider="quickbooks", connection_state="connected"}
            -- MUST BE REJECTED when authoritative opened:get_info({}) reports needs_reauth, disabled, or a foreign provider!
            local http_hit = 0
            api._http = {
                request = function()
                    http_hit = http_hit + 1
                    return { status_code = 200, url = "https://quickbooks.api.intuit.com/v3/company/" .. REALM_ID, body = "{}" }, nil
                end,
            }
            local tokens_before_spoof = token_calls

            -- 1) Spoofed public_meta says connected, authoritative get_info says needs_reauth -> PERMISSION_DENIED (needs_reauth)
            service._component = mock_component_snapshot(
                { component_id = "conn-oauth-1" },
                {
                    meta = { provider = "quickbooks", connection_state = "connected" },
                    oauth = make_fake_oauth(function()
                        return { provider = "quickbooks", connection_state = "needs_reauth" }, nil
                    end),
                }
            )
            local _, reauth_err = service.get_company_info("conn-oauth-1")
            test.not_nil(reauth_err)
            test.is_true(errors.is(reauth_err, errors.PERMISSION_DENIED))
            test.eq((reauth_err :: any):details().code, "needs_reauth")
            test.eq(http_hit, 0)
            test.eq(token_calls, tokens_before_spoof)

            -- 2) Spoofed public_meta says connected, authoritative get_info says disabled -> PERMISSION_DENIED (needs_reauth)
            service._component = mock_component_snapshot(
                { component_id = "conn-oauth-1" },
                {
                    meta = { provider = "quickbooks", connection_state = "connected" },
                    oauth = make_fake_oauth(function()
                        return { provider = "quickbooks", connection_state = "disabled" }, nil
                    end),
                }
            )
            local _, disabled_err = service.get_company_info("conn-oauth-1")
            test.not_nil(disabled_err)
            test.is_true(errors.is(disabled_err, errors.PERMISSION_DENIED))
            test.eq((disabled_err :: any):details().code, "needs_reauth")
            test.eq(http_hit, 0)
            test.eq(token_calls, tokens_before_spoof)

            -- 3) Spoofed public_meta says provider="quickbooks", authoritative get_info says provider="notion" -> INVALID (ZERO token/HTTP leak!)
            service._component = mock_component_snapshot(
                { component_id = "conn-notion-spoofed" },
                {
                    meta = { provider = "quickbooks", connection_state = "connected" },
                    oauth = make_fake_oauth(function()
                        return { provider = "notion", connection_state = "connected" }, nil
                    end),
                }
            )
            local _, foreign_err = service.get_company_info("conn-notion-spoofed")
            test.not_nil(foreign_err)
            test.is_true(errors.is(foreign_err, errors.INVALID))
            test.eq(http_hit, 0)
            test.eq(token_calls, tokens_before_spoof)

            -- 4) Authoritative get_info returns error payload or transient error -> retryable UNAVAILABLE
            service._component = mock_component_snapshot(
                { component_id = "conn-oauth-1" },
                {
                    oauth = make_fake_oauth(function()
                        return { error = "Failed to get connection info: db unavailable" }, nil
                    end),
                }
            )
            local _, info_payload_err = service.get_company_info("conn-oauth-1")
            test.not_nil(info_payload_err)
            test.is_true(errors.is(info_payload_err, errors.UNAVAILABLE))
            test.eq(http_hit, 0)

            service._component = mock_component_snapshot(
                { component_id = "conn-oauth-1" },
                {
                    oauth = make_fake_oauth(function()
                        return nil, errors.new({ kind = errors.TIMEOUT, message = "get_info timed out" })
                    end),
                }
            )
            local _, info_to_err = service.get_company_info("conn-oauth-1")
            test.not_nil(info_to_err)
            test.is_true(errors.is(info_to_err, errors.UNAVAILABLE))
            test.eq(http_hit, 0)

            -- 5) Corrupted or whitespace-only manual access_token fails closed with INVALID (NEVER enters OAuth branch!)
            local open_called_on_bad_tok = 0
            for _, bad_tok in ipairs({ "", "   ", 12345 }) do
                service._component = {
                    ACCESS = { READ = 1, WRITE = 2 },
                    get_runtime_context = function()
                        return { realm_id = REALM_ID, environment = "production", access_token = bad_tok }, nil
                    end,
                    open = function()
                        open_called_on_bad_tok = open_called_on_bad_tok + 1
                        return fake_oauth, nil
                    end,
                }
                local _, bad_tok_err = service.get_company_info("conn-corrupt-tok")
                test.not_nil(bad_tok_err, tostring(bad_tok))
                test.is_true(errors.is(bad_tok_err, errors.INVALID), tostring(bad_tok))
            end
            test.eq(open_called_on_bad_tok, 0)
            test.eq(http_hit, 0)

            -- 6) Transient cmp.open errors propagate retryable UNAVAILABLE (never misclassified as needs_reauth)
            service._component = {
                ACCESS = { READ = 1, WRITE = 2 },
                get_runtime_context = function() return {}, nil end,
                open = function() return nil, errors.new({ kind = errors.UNAVAILABLE, message = "oauth svc restarting" }) end,
            }
            local _, open_unavail_err = service.get_company_info("conn-oauth-1")
            test.not_nil(open_unavail_err)
            test.is_true(errors.is(open_unavail_err, errors.UNAVAILABLE))
            test.eq(http_hit, 0)

            service._component = {
                ACCESS = { READ = 1, WRITE = 2 },
                get_runtime_context = function() return {}, nil end,
                open = function() return nil, errors.new({ kind = errors.TIMEOUT, message = "oauth svc timed out" }) end,
            }
            local _, open_to_err = service.get_company_info("conn-oauth-1")
            test.not_nil(open_to_err)
            test.is_true(errors.is(open_to_err, errors.UNAVAILABLE))
            test.eq(http_hit, 0)
            end)

            -- Guaranteed cleanup even on assertion failure
            for k, _ in pairs(keys_to_set) do
                settings_inst:unset({ namespace = OAUTH_SETTINGS_NS, key = k })
            end
            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            service._contract = saved_contract
            if not ok_run then error(run_err) end
        end)

        test.it("runs test_connection and true QBO STARTPOSITION/MAXRESULTS paginated discover_resources with upstream LIKE pushdown", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            api._capacity = stub_capacity()
            service._component = mock_component_snapshot({
                realm_id = REALM_ID,
                environment = "sandbox",
                access_token = ACCESS_TOKEN,
                minor_version = "75",
                access_mode = "read_only",
                timeout_seconds = "30",
            })

            local seen_urls: { string } = {}
            api._http = {
                request = function(_method: string, url: string, opts: any)
                    seen_urls[#seen_urls + 1] = url
                    test.eq(opts.max_response_body, 10 * 1024 * 1024)
                    test.eq(opts.timeout, "30s")
                    if url:find("/companyinfo/", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"CompanyInfo":{"CompanyName":"Acme Books LLC","LegalName":"Acme Books Inc.","Country":"US"}}',
                        }, nil
                    elseif url:find("FROM%20Account", 1, true) then
                        if url:find("STARTPOSITION%201%20MAXRESULTS%202", 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"QueryResponse":{"Account":[{"Id":"1","Name":"Checking","AccountType":"Bank","Active":true},{"Id":"2","Name":"Sales","AccountType":"Income","Active":true}]}}',
                            }, nil
                        end
                        -- Page 2 of Accounts (STARTPOSITION 3) has only 1 row (< limit 2) -> transitions to Customers!
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Account":[{"Id":"3","Name":"Savings","AccountType":"Bank","Active":true}]}}',
                        }, nil
                    elseif url:find("FROM%20Customer", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Customer":[{"Id":"10","DisplayName":"Northwind Traders","PrimaryEmailAddr":{"Address":"ap@northwind.example"},"Active":true,"Balance":420.5}]}}',
                        }, nil
                    end
                    return { status_code = 404, url = url, body = '{}' }, nil
                end,
            }

            local tc, tc_err = service.test_connection("conn-1")
            test.is_nil(tc_err)
            test.is_true(tc.success)
            test.eq(tc.details.company_name, "Acme Books LLC")
            test.eq(tc.details.environment, "sandbox")

            -- Page 1: limit=2 -> fetches Accounts STARTPOSITION 1 MAXRESULTS 2 -> returns cursor a=3 (never fetches 1000 rows!)
            local d1, d1_err = service.discover_resources("conn-1", { limit = 2 })
            test.is_nil(d1_err)
            test.is_true(d1.success)
            test.eq(#d1.resources, 2)
            test.eq(d1.resources[1].type, "qbo_account")
            test.is_true(d1.resources[1].selectable)
            test.eq(d1.next_cursor, "a=3")

            -- Page 2: cursor=a=3 -> fetches Account #3 (1 row < 2) AND fills remaining 1 slot from Customers STARTPOSITION 1 MAXRESULTS 1 -> returns cursor c=2!
            local d2, d2_err = service.discover_resources("conn-1", { limit = 2, cursor = d1.next_cursor })
            test.is_nil(d2_err)
            test.is_true(d2.success)
            test.eq(#d2.resources, 2)
            test.eq(d2.resources[1].type, "qbo_account")
            test.eq(d2.resources[2].type, "qbo_customer")
            test.eq(d2.resources[2].name, "Northwind Traders")
            test.eq(d2.next_cursor, "c=2")

            -- Upstream LIKE search pushdown for `q`
            local q_urls: { string } = {}
            api._http = {
                request = function(_m: string, url: string)
                    q_urls[#q_urls + 1] = url
                    return { status_code = 200, url = url, body = '{"QueryResponse":{}}' }, nil
                end,
            }
            local dq, dq_err = service.discover_resources("conn-1", { type = "qbo_customer", q = "North", limit = 25 })
            test.is_nil(dq_err)
            test.is_true(dq.success)
            test.is_true(q_urls[1]:find("DisplayName%20LIKE%20%27%25North%25%27", 1, true) ~= nil)
            test.is_true(q_urls[1]:find("MAXRESULTS%2025", 1, true) ~= nil)

            -- Error propagation on upstream failure
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 403, url = url, body = '{"Fault":{"Error":[{"code":"3200","Message":"Forbidden"}]}}' }, nil
                end,
            }
            local dfail, dfail_err = service.discover_resources("conn-1", {})
            test.is_nil(dfail_err)
            test.is_false(dfail.success)
            test.is_true(tostring(dfail.error):find("403", 1, true) ~= nil)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
        end)

        test.it("enforces read_only refusal, max_invoice_amount cap, qty*unit_price consistency, create_customer active=false, update_customer non-empty validation, and all 16 read/write methods", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            api._capacity = stub_capacity()

            -- Read-only blocks writes before HTTP
            service._component = mock_component_snapshot({
                realm_id = REALM_ID,
                environment = "production",
                access_token = ACCESS_TOKEN,
                access_mode = "read_only",
            })
            local _, ro_err = service.create_invoice("conn-ro", {
                customer_id = "10",
                lines = { { amount = 100 } },
                confirm = true,
            })
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))

            service._component = mock_component_snapshot({
                realm_id = REALM_ID,
                environment = "production",
                access_token = ACCESS_TOKEN,
                access_mode = "read_write",
                max_invoice_amount = "500.00",
            })

            local http_count = 0
            local last_url = ""
            local last_body: any = nil
            api._http = {
                request = function(method: string, url: string, opts: any)
                    http_count = http_count + 1
                    last_url = url
                    last_body = opts.body
                    if url:find("/reports/ProfitAndLoss", 1, true) then
                        return { status_code = 200, url = url, body = '{"Header":{"ReportName":"ProfitAndLoss"},"Columns":{},"Rows":{}}' }, nil
                    elseif url:find("/invoice/55/send", 1, true) then
                        return { status_code = 200, url = url, body = '{"Invoice":{"Id":"55","SyncToken":"1","EmailStatus":"EmailSent","TotalAmt":250}}' }, nil
                    elseif url:find("operation=void", 1, true) then
                        return { status_code = 200, url = url, body = '{"Invoice":{"Id":"55","SyncToken":"2","TotalAmt":0,"Balance":0}}' }, nil
                    elseif url:find("/invoice", 1, true) and method == "POST" then
                        return { status_code = 200, url = url, body = '{"Invoice":{"Id":"55","SyncToken":"0","CustomerRef":{"value":"10","name":"Acme"},"TotalAmt":450,"Balance":450}}' }, nil
                    elseif url:find("/payment", 1, true) and method == "POST" then
                        return { status_code = 200, url = url, body = '{"Payment":{"Id":"77","SyncToken":"0","CustomerRef":{"value":"10"},"TotalAmt":450,"UnappliedAmt":0}}' }, nil
                    elseif url:find("/customer", 1, true) and method == "POST" then
                        local req_b = json.decode(opts.body)
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                Customer = {
                                    Id = req_b.Id or "10",
                                    SyncToken = req_b.SyncToken and "1" or "0",
                                    DisplayName = req_b.DisplayName or "Acme",
                                    Active = req_b.Active == nil and true or req_b.Active,
                                },
                            }),
                        }, nil
                    elseif url:find("/customer/10", 1, true) then
                        return { status_code = 200, url = url, body = '{"Customer":{"Id":"10","SyncToken":"0","DisplayName":"Acme","Active":true}}' }, nil
                    elseif url:find("/invoice/55", 1, true) then
                        return { status_code = 200, url = url, body = '{"Invoice":{"Id":"55","SyncToken":"0","TotalAmt":450,"Balance":450}}' }, nil
                    elseif url:find("FROM%20Invoice", 1, true) then
                        return { status_code = 200, url = url, body = '{"QueryResponse":{"Invoice":[{"Id":"55","TotalAmt":450,"Balance":450}]}}' }, nil
                    elseif url:find("FROM%20Payment", 1, true) then
                        return { status_code = 200, url = url, body = '{"QueryResponse":{"Payment":[{"Id":"77","TotalAmt":450}]}}' }, nil
                    elseif url:find("FROM%20Bill", 1, true) then
                        return { status_code = 200, url = url, body = '{"QueryResponse":{"Bill":[{"Id":"88","TotalAmt":120,"Balance":120}]}}' }, nil
                    elseif url:find("FROM%20Account", 1, true) then
                        return { status_code = 200, url = url, body = '{"QueryResponse":{"Account":[{"Id":"1","Name":"Cash","AccountType":"Bank"}]}}' }, nil
                    elseif url:find("FROM%20Item", 1, true) then
                        return { status_code = 200, url = url, body = '{"QueryResponse":{"Item":[{"Id":"3","Name":"Consulting","UnitPrice":150}]}}' }, nil
                    end
                    return { status_code = 200, url = url, body = '{"QueryResponse":{}}' }, nil
                end,
            }

            -- Exceeding max_invoice_amount fails BEFORE HTTP
            local _, inv_cap_err = service.create_invoice("conn-rw", {
                customer_id = "10",
                lines = { { amount = 300 }, { amount = 200.01 } },
                confirm = true,
            })
            test.is_true(errors.is(inv_cap_err, errors.INVALID))
            test.eq(http_count, 0)

            -- Inconsistent qty * unit_price vs amount fails BEFORE HTTP
            local _, mismatch_err = service.create_invoice("conn-rw", {
                customer_id = "10",
                lines = { { amount = 450, qty = 2, unit_price = 100 } },
                confirm = true,
            })
            test.is_true(errors.is(mismatch_err, errors.INVALID))
            test.is_true(tostring(mismatch_err):find("qty * unit_price", 1, true) ~= nil)
            test.eq(http_count, 0)

            -- Empty string on update_customer optional field rejected explicitly (not silently dropped)
            local _, empty_upd_err = service.update_customer("conn-rw", {
                customer_id = "10",
                sync_token = "0",
                company_name = "   ",
                confirm = true,
            })
            test.is_true(errors.is(empty_upd_err, errors.INVALID))
            test.eq(http_count, 0)

            -- F4: Fail-closed optional string validation across send_invoice, create_invoice, record_payment, and list_* filters
            local _, ws_send_to_err = service.send_invoice("conn-rw", {
                invoice_id = "55",
                send_to = "   ",
                confirm = true,
            })
            test.is_true(errors.is(ws_send_to_err, errors.INVALID))
            local _, num_send_to_err = service.send_invoice("conn-rw", {
                invoice_id = "55",
                send_to = 12345,
                confirm = true,
            })
            test.is_true(errors.is(num_send_to_err, errors.INVALID))
            local _, ws_bill_email_err = service.create_invoice("conn-rw", {
                customer_id = "10",
                lines = { { amount = 10 } },
                bill_email = "  ",
                confirm = true,
            })
            test.is_true(errors.is(ws_bill_email_err, errors.INVALID))
            local _, ws_note_err = service.record_payment("conn-rw", {
                customer_id = "10",
                total_amt = 10,
                private_note = "   ",
                confirm = true,
            })
            test.is_true(errors.is(ws_note_err, errors.INVALID))
            local _, bad_filter_err = service.list_invoices("conn-rw", {
                doc_number = 999,
            })
            test.is_true(errors.is(bad_filter_err, errors.INVALID))
            local _, ws_filter_err = service.list_invoices("conn-rw", {
                updated_since = "   ",
            })
            test.is_true(errors.is(ws_filter_err, errors.INVALID))
            test.eq(http_count, 0)

            -- create_customer forwards active=false accurately
            local inactive_res, inactive_err = service.create_customer("conn-rw", {
                display_name = "Archived Co",
                active = false,
                confirm = true,
            })
            test.is_nil(inactive_err)
            test.is_true(inactive_res.success)
            test.is_false(inactive_res.customer.active)
            local created_payload = json.decode(last_body)
            test.is_false(created_payload.Active)

            -- Valid invoice, send, payment, update, void, and read operations succeed
            local inv, inv_err = service.create_invoice("conn-rw", {
                customer_id = "10",
                lines = { { amount = 450, description = "Retainer", item_id = "3", qty = 3, unit_price = 150 } },
                txn_date = "2026-12-29",
                confirm = true,
            })
            test.is_nil(inv_err)
            test.is_true(inv.success)

            local sent, sent_err = service.send_invoice("conn-rw", {
                invoice_id = "55",
                send_to = "billing@northwind.example",
                confirm = true,
            })
            test.is_nil(sent_err)
            test.is_true(sent.success)
            test.is_true(last_url:find("sendTo=billing%40northwind.example", 1, true) ~= nil)

            local pay, pay_err = service.record_payment("conn-rw", {
                customer_id = "10",
                total_amt = 450,
                linked_invoices = { { invoice_id = "55", amount = 450 } },
                confirm = true,
            })
            test.is_nil(pay_err)
            test.is_true(pay.success)

            local upd, upd_err = service.update_customer("conn-rw", {
                customer_id = "10",
                sync_token = "0",
                display_name = "Acme Updated",
                confirm = true,
            })
            test.is_nil(upd_err)
            test.is_true(upd.success)
            local upd_payload = json.decode(last_body)
            test.eq(upd_payload.SyncToken, "0")
            test.is_true(upd_payload.sparse)

            local vd, vd_err = service.void_invoice("conn-rw", {
                invoice_id = "55",
                sync_token = "1",
                confirm = true,
            })
            test.is_nil(vd_err)
            test.is_true(vd.success)

            test.is_true(assert(service.get_report("conn-rw", { report_name = "ProfitAndLoss", start_date = "2026-01-01", end_date = "2026-12-31", accounting_method = "Accrual" })).success)
            test.is_true(assert(service.get_customer("conn-rw", { customer_id = "10" })).success)
            test.is_true(assert(service.get_invoice("conn-rw", { invoice_id = "55" })).success)
            test.is_true(assert(service.list_invoices("conn-rw", { customer_id = "10" })).success)
            test.is_true(assert(service.list_payments("conn-rw", { customer_id = "10" })).success)
            test.is_true(assert(service.list_bills("conn-rw", {})).success)
            test.is_true(assert(service.list_accounts("conn-rw", { active = true })).success)
            test.is_true(assert(service.list_items("conn-rw", { active = true })).success)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
        end)

        test.it("rejects redirects, cross-origin response.url, malformed 2xx JSON, suppresses 5xx bodies, and clamps Retry-After", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            api._capacity = stub_capacity()
            service._component = mock_component_snapshot({
                realm_id = REALM_ID,
                environment = "production",
                access_token = ACCESS_TOKEN,
            })

            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 302, url = url, body = "" }, nil
                end,
            }
            local _, redir_err = service.get_company_info("conn-1")
            test.is_true(errors.is(redir_err, errors.PERMISSION_DENIED))

            api._http = {
                request = function()
                    return { status_code = 200, url = "https://evil.example.com/v3/company/" .. REALM_ID, body = "{}" }, nil
                end,
            }
            local _, xorig_err = service.get_company_info("conn-1")
            test.is_true(errors.is(xorig_err, errors.PERMISSION_DENIED))

            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 200, url = url, body = "<html>not json</html>" }, nil
                end,
            }
            local bad2, bad2_err = service.get_company_info("conn-1")
            test.is_nil(bad2_err)
            test.is_false(bad2.success)
            test.eq(bad2.error_kind, "invalid_response")

            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 503, url = url, body = "INTERNAL_STACK_TRACE_LEAK_XYZ" }, nil
                end,
            }
            local r5, e5 = service.get_company_info("conn-1")
            test.is_nil(e5)
            test.is_false(r5.success)
            test.is_true(tostring(r5.error):find("INTERNAL_STACK_TRACE_LEAK_XYZ", 1, true) == nil)
            test.is_true(tostring(r5.details):find("INTERNAL_STACK_TRACE_LEAK_XYZ", 1, true) == nil)

            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "7" }), 7000)
            test.eq(api.parse_retry_after_ms({ ["retry-after"] = "99999999" }), api.MAX_RETRY_AFTER_MS)
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "not-a-valid-date" }), api.DEFAULT_RATE_LIMIT_MS)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
        end)
    end)
end

return { run = test.run_cases(define_tests) }

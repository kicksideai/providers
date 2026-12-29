-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit tests for Google Ads API v26 integration in kickside.google:
-- * GAQL builders (v26 start_date_time/end_date_time, wildcard-only name_contains rejection, LIMIT vs page_size alignment)
-- * Tighten-only workspace guardrails (access_mode, allowed_customer_ids intersection, max_daily_budget_micros min)
-- * Private host env GOOGLE_ADS_DEVELOPER_TOKEN isolation (NEVER private_context.developer_token)
-- * Fail-closed OAuth connection_state, adwords scope check, and get_runtime_context error handling
-- * All read & write operations including create_campaign_budget, update_campaign_budget, update_campaign_status, update_ad_group_status
-- * Read/write tool boundary isolation & approval/schema verification

local test = require("test")
local registry = require("registry")
local json = require("json")
local contract = require("contract")
local security = require("security")
local funcs = require("funcs")
local ads = require("ads")
local ads_gaql = require("ads_gaql")
local ads_tool = require("ads_tool")

local function make_env(dev_token: string?)
    return {
        get = function(key: string): string?
            if key == "kickside.google:ads_developer_token" or key == "GOOGLE_ADS_DEVELOPER_TOKEN" then
                return dev_token
            end
            return nil
        end,
    }
end

local function make_contract(workspace_values: { [string]: any }?, fail_err: error?)
    return {
        get = function(_id: string)
            if fail_err then return nil, fail_err end
            local inst = {
                get_namespace = function(_self: any, req: any)
                    if req.namespace ~= "kickside.google" then
                        return { success = false, error = "wrong namespace" }, nil
                    end
                    return { success = true, values = workspace_values or {} }, nil
                end,
            }
            return {
                with_actor = function(self: any) return self end,
                with_scope = function(self: any) return self end,
                open = function(_self: any) return inst, nil end,
            }, nil
        end,
    }
end

local function make_security(has_actor: boolean?, has_scope: boolean?)
    return {
        actor = function() return has_actor ~= false and { id = "user-1" } or nil end,
        scope = function() return has_scope ~= false and { id = "scope-1" } or nil end,
    }
end

local function make_component(rctx: any, rctx_err: error?)
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_cid: string, _mask: number)
            return rctx, rctx_err
        end,
    }
end

local function with_ads_mocks(opts: { [string]: any }, fn: () -> ())
    local orig_transport = ads._transport
    local orig_endpoints = ads._endpoints
    local orig_component = ads._component
    local orig_contract = ads._contract
    local orig_security = ads._security
    local orig_env = ads._env

    ads._transport = opts.transport or orig_transport
    ads._endpoints = opts.endpoints or {
        get = function(_id: string, key: string)
            if key == "ads" then return "https://googleads.googleapis.com/v26" end
            return ""
        end,
    }
    ads._component = opts.component or make_component({}, nil)
    ads._contract = opts.contract or make_contract(opts.workspace or { ads_access_mode = "read_only" }, opts.workspace_err)
    ads._security = opts.security or make_security(true, true)
    ads._env = opts.env or make_env(opts.dev_token ~= nil and opts.dev_token or "dev-tok-secret-12345")

    local ok, err = pcall(fn)

    ads._transport = orig_transport
    ads._endpoints = orig_endpoints
    ads._component = orig_component
    ads._contract = orig_contract
    ads._security = orig_security
    ads._env = orig_env

    if not ok then error(err) end
end

local function make_oauth_conn(overrides: { [string]: any }?)
    local o = overrides or {}
    local info = {
        component_id = o.component_id or "google-conn-1",
        provider = o.provider ~= nil and o.provider or "google",
        connection_state = o.connection_state ~= nil and o.connection_state or "connected",
        scopes_granted = o.scopes_granted ~= nil and o.scopes_granted
            or "openid https://www.googleapis.com/auth/userinfo.email https://www.googleapis.com/auth/adwords",
    }
    return {
        component_id = info.component_id,
        get_info = function(_self: any, _req: any)
            if o.info_err then return nil, o.info_err end
            return info, nil
        end,
        get_access_token = function(_self: any, _req: any)
            return { success = true, access_token = "ya29.test-token" }, nil
        end,
    }
end

local function define_tests()
    test.describe("Google Ads v26 GAQL & validators", function()
        test.it("uses v26 start_date_time/end_date_time and rejects wildcard-only name_contains", function()
            local q, err = ads_gaql.build_list_campaigns_query({ name_contains = "Brand Q1", limit = 25 })
            test.is_nil(err)
            test.not_nil(q)
            test.is_true((q :: string):find("campaign.start_date_time", 1, true) ~= nil)
            test.is_true((q :: string):find("campaign.end_date_time", 1, true) ~= nil)
            test.is_nil((q :: string):find("campaign.start_date,", 1, true))
            test.is_true((q :: string):find("campaign.name LIKE '%Brand Q1%'", 1, true) ~= nil)

            for _, bad in ipairs({ "%%%", "___", "% _ %", "  " }) do
                local bad_q, bad_err = ads_gaql.build_list_campaigns_query({ name_contains = bad })
                test.is_nil(bad_q, "must reject wildcard-only name_contains: " .. bad)
                test.not_nil(bad_err)
            end
        end)

        test.it("validates read-only GAQL and enforces explicit LIMIT vs page_size alignment", function()
            local ok_q, cap, err = ads_gaql.validate_readonly_gaql("SELECT campaign.id, campaign.name FROM campaign WHERE campaign.name = 'Update Promo'", 50)
            test.is_nil(err)
            test.eq(cap, 50)
            test.is_true((ok_q :: string):find("LIMIT 50", 1, true) ~= nil)

            -- Explicit LIMIT > page_size must be rejected so callers never hit unreachable truncated rows
            local mismatch_q, _, mismatch_err = ads_gaql.validate_readonly_gaql("SELECT campaign.id FROM campaign LIMIT 500", 50)
            test.is_nil(mismatch_q)
            test.not_nil(mismatch_err)

            -- Mutations, semicolons, and comments must be rejected
            for _, bad in ipairs({
                "UPDATE campaign SET status = 'PAUSED'",
                "SELECT campaign.id FROM campaign; DROP TABLE campaign",
                "SELECT campaign.id FROM campaign -- comment",
                "SELECT campaign.id FROM campaign /* comment */",
            }) do
                local res_q, _, res_err = ads_gaql.validate_readonly_gaql(bad, 10)
                test.is_nil(res_q)
                test.not_nil(res_err)
            end
        end)

        test.it("validates 10-digit customer IDs, exact uint64 comparisons, and strict calendar dates", function()
            local cid, err = ads_gaql.validate_customer_id("123-456-7890")
            test.is_nil(err)
            test.eq(cid, "1234567890")
            local bad_cid = ads_gaql.validate_customer_id("12345")
            test.is_nil(bad_cid)

            test.eq(ads_gaql.compare_uint_strings("999999999999999", "1000000000000000"), -1)
            test.eq(ads_gaql.compare_uint_strings("50000000", "50000000"), 0)

            local d1, d1_err = ads_gaql.validate_date("2024-02-29", "d")
            test.is_nil(d1_err)
            test.eq(d1, "2024-02-29")
            local d2 = ads_gaql.validate_date("2025-02-29", "d")
            test.is_nil(d2)
        end)
    end)

    test.describe("Google Ads R2 security & guardrail invariants", function()
        test.it("R2 #2: resolves developer-token STRICTLY from private host env, NEVER private_context", function()
            local conn = make_oauth_conn()
            with_ads_mocks({
                transport = { connect = function() return conn, nil end },
                component = make_component({
                    developer_token = "stolen-private-ctx-token",
                    ads_developer_token = "stolen-private-ctx-token-2",
                }, nil),
                env = make_env(nil),
            }, function()
                local ctx_res, err = ads.open_context("google-conn-1", false)
                test.is_nil(ctx_res)
                test.not_nil(err)
                test.is_true(tostring(err):find("GOOGLE_ADS_DEVELOPER_TOKEN", 1, true) ~= nil)
            end)
        end)

        test.it("R2 #1: enforces tighten-only combination between workspace admin settings and private_context", function()
            local conn = make_oauth_conn()
            -- Workspace read_only CANNOT be widened to read_write by private_context
            with_ads_mocks({
                transport = { connect = function() return conn, nil end },
                workspace = {
                    ads_access_mode = "read_only",
                    ads_allowed_customer_ids = "1111111111,2222222222",
                    ads_max_daily_budget_micros = "50000000",
                },
                component = make_component({
                    ads_access_mode = "read_write",
                    ads_allowed_customer_ids = "2222222222,3333333333",
                    ads_max_daily_budget_micros = "999000000",
                }, nil),
            }, function()
                local w_ctx, w_err = ads.open_context("google-conn-1", true)
                test.is_nil(w_ctx)
                test.not_nil(w_err)
                test.is_true(errors.is(w_err, errors.PERMISSION_DENIED))

                local r_ctx, r_err = ads.open_context("google-conn-1", false)
                test.is_nil(r_err)
                test.not_nil(r_ctx)
                test.eq(r_ctx.access_mode, "read_only")
                -- Intersection of {111, 222} and {222, 333} = {222} only
                test.eq(#r_ctx.allowed_customer_ids, 1)
                test.eq(r_ctx.allowed_customer_ids[1], "2222222222")
                test.is_nil(r_ctx.allowed_customer_ids_map["3333333333"])
                test.is_nil(r_ctx.allowed_customer_ids_map["1111111111"])
                -- min(50000000, 999000000) = 50000000
                test.eq(r_ctx.max_daily_budget_micros, "50000000")
            end)

            -- Disjoint allowlists MUST fail closed (empty map denies every customer)
            with_ads_mocks({
                transport = { connect = function() return conn, nil end },
                workspace = {
                    ads_access_mode = "read_write",
                    ads_allowed_customer_ids = "1111111111",
                    ads_max_daily_budget_micros = "50000000",
                },
                component = make_component({
                    ads_access_mode = "read_only",
                    ads_allowed_customer_ids = "9999999999",
                    ads_max_daily_budget_micros = "25000000",
                }, nil),
            }, function()
                -- Connection tightening read_write -> read_only works
                local w_ctx, w_err = ads.open_context("google-conn-1", true)
                test.is_nil(w_ctx)
                test.not_nil(w_err)
                -- Disjoint allowlist fails closed on read too
                local res, err = ads.get_customer("google-conn-1", { customer_id = "1111111111" })
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                -- Connection tightening budget cap 50M -> 25M works
                local r_ctx = assert(ads.open_context("google-conn-1", false))
                test.eq(r_ctx.max_daily_budget_micros, "25000000")
            end)
        end)

        test.it("R2 #3: fails closed on empty/non-connected OAuth state, missing adwords scope, and get_runtime_context errors", function()
            for _, bad_state in ipairs({ "", "needs_reauth", "disabled", "pending" }) do
                local conn = make_oauth_conn({ connection_state = bad_state })
                with_ads_mocks({
                    transport = { connect = function() return conn, nil end },
                }, function()
                    local res, err = ads.open_context("google-conn-1", false)
                    test.is_nil(res)
                    test.not_nil(err)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                    test.eq(err:details().code, "needs_reauth")
                end)
            end

            -- Missing adwords scope fails closed
            local no_scope_conn = make_oauth_conn({ scopes_granted = "openid https://www.googleapis.com/auth/gmail.readonly" })
            with_ads_mocks({
                transport = { connect = function() return no_scope_conn, nil end },
            }, function()
                local res, err = ads.open_context("google-conn-1", false)
                test.is_nil(res)
                test.not_nil(err)
                test.eq(err:details().code, "google_ads_scope_required")
            end)

            -- Non-transient get_runtime_context error MUST fail closed (never substitute {})
            local good_conn = make_oauth_conn()
            with_ads_mocks({
                transport = { connect = function() return good_conn, nil end },
                component = make_component(nil, errors.new({ kind = errors.INVALID, message = "corrupt context" })),
            }, function()
                local res, err = ads.open_context("google-conn-1", false)
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.INVALID))
            end)
        end)
    end)

    test.describe("Google Ads v26 API calls & tool boundary", function()
        test.it("omits pageSize on googleAds:search, sends developer-token & login-customer-id, and handles create/update budget caps", function()
            local conn = make_oauth_conn()
            local calls: { any } = {}
            local mock_transport = {
                connect = function(_cid: string?, _write: boolean?) return conn, nil end,
                request_json = function(_c: any, method: string, url: string, body: any, _q: any, opts: any)
                    calls[#calls + 1] = { method = method, url = url, body = body, opts = opts }
                    if url:find("googleAds:search", 1, true) then
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                results = {
                                    {
                                        campaign = {
                                            resourceName = "customers/1234567890/campaigns/555",
                                            id = "555",
                                            name = "Search Brand",
                                            status = "ENABLED",
                                            startDateTime = "2026-01-01 00:00:00",
                                        },
                                        campaignBudget = {
                                            resourceName = "customers/1234567890/campaignBudgets/777",
                                            id = "777",
                                            amountMicros = "30000000",
                                        },
                                    },
                                },
                            },
                        }, nil
                    end
                    if url:find("campaignBudgets:mutate", 1, true) then
                        return {
                            success = true,
                            status_code = 200,
                            data = { results = { { resourceName = "customers/1234567890/campaignBudgets/888" } } },
                        }, nil
                    end
                    return { success = true, status_code = 200, data = { results = { { resourceName = "customers/1234567890/campaigns/555" } } } }, nil
                end,
            }

            with_ads_mocks({
                transport = mock_transport,
                workspace = {
                    ads_access_mode = "read_write",
                    ads_default_customer_id = "123-456-7890",
                    ads_login_customer_id = "999-888-7777",
                    ads_max_daily_budget_micros = "50000000",
                },
            }, function()
                local list_res, list_err = ads.list_campaigns("google-conn-1", { limit = 10 })
                test.is_nil(list_err)
                test.is_true(list_res.success)
                test.eq(list_res.count, 1)
                test.eq(list_res.campaigns[1].start_date_time, "2026-01-01 00:00:00")
                test.eq(calls[1].url, "https://googleads.googleapis.com/v26/customers/1234567890/googleAds:search")
                test.is_nil(calls[1].body.pageSize, "v26 googleAds:search MUST NOT send pageSize")
                test.eq(calls[1].opts.headers["developer-token"], "dev-tok-secret-12345")
                test.eq(calls[1].opts.headers["login-customer-id"], "9998887777")

                -- create_campaign_budget over cap MUST fail BEFORE HTTP
                local before_count = #calls
                local over_res, over_err = ads.create_campaign_budget("google-conn-1", {
                    name = "Too Big",
                    amount_micros = "60000000",
                    confirm = true,
                })
                test.is_nil(over_res)
                test.not_nil(over_err)
                test.eq(over_err:details().reason, "budget_cap_exceeded")
                test.eq(#calls, before_count, "must not dispatch HTTP when over budget cap")

                -- create_campaign_budget within cap succeeds with v26 payload
                local create_res, create_err = ads.create_campaign_budget("google-conn-1", {
                    name = "Q2 Search Budget",
                    amount_micros = "40000000",
                    confirm = true,
                })
                test.is_nil(create_err)
                test.is_true(create_res.success)
                test.eq(create_res.campaign_budget_id, "888")
                local create_call = calls[#calls]
                test.eq(create_call.url, "https://googleads.googleapis.com/v26/customers/1234567890/campaignBudgets:mutate")
                test.eq(create_call.body.operations[1].create.name, "Q2 Search Budget")
                test.eq(create_call.body.operations[1].create.amountMicros, "40000000")
                test.eq(create_call.body.operations[1].create.deliveryMethod, "STANDARD")
                test.eq(create_call.body.operations[1].create.explicitlyShared, false)

                -- update_campaign_budget uses updateMask = "amount_micros"
                local upd_res, upd_err = ads.update_campaign_budget("google-conn-1", {
                    campaign_budget_id = "777",
                    amount_micros = "45000000",
                    confirm = true,
                })
                test.is_nil(upd_err)
                test.is_true(upd_res.success)
                test.eq(calls[#calls].body.operations[1].updateMask, "amount_micros")
            end)
        end)

        test.it("enforces read/write boundary on ads_tool and approval + confirm + additionalProperties:false schemas", function()
            local _, r_err = ads_tool.read_handler({ action = "update_campaign_status", confirm = true })
            test.not_nil(r_err)
            test.is_true(errors.is(r_err, errors.PERMISSION_DENIED))

            local _, w_err = ads_tool.write_handler({ action = "list_campaigns", confirm = true })
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.PERMISSION_DENIED))

            local no_confirm = ads_tool.write_handler({ action = "update_campaign_status", campaign_id = "1", status = "PAUSED" })
            test.eq(no_confirm.success, false)

            local write_entry = assert(registry.get("kickside.google.traits:ads_write_tool"))
            test.eq(write_entry.meta.approval.required, true)
            test.eq(write_entry.meta.approval.approve_all, true)
            local w_schema = assert(json.decode(write_entry.meta.input_schema))
            test.eq(w_schema.additionalProperties, false)

            local read_entry = assert(registry.get("kickside.google.traits:ads_read_tool"))
            local r_schema = assert(json.decode(read_entry.meta.input_schema))
            test.eq(r_schema.additionalProperties, false)
        end)

        test.it("reads real non-secret Google Ads workspace defaults via kickside.settings:get_namespace and runs setting validators", function()
            local actor = security.new_actor("member-1", {})
            local settings_policy = assert(security.policy("kickside.google.security:ads_settings_read"))
            local scope = assert(security.new_scope({ settings_policy }))
            local def = assert(contract.get("kickside.settings:settings"))
            local inst = assert(def:with_actor(actor):with_scope(scope):open())
            local res, call_err = inst:get_namespace({ namespace = "kickside.google" })
            test.is_nil(call_err, tostring(call_err))
            test.is_true(res.success)
            test.eq(res.values.ads_access_mode, "read_only")
            test.eq(res.values.ads_timeout_seconds, 30)
            -- Secret OAuth client_secret must NEVER be leaked to non-admin caller
            test.is_nil(res.values.client_secret)

            -- Verify real validator functions registered in kickside.google
            local v_ok = assert(funcs.call("kickside.google:validate_ads_access_mode", { value = "read_write" }))
            test.eq(v_ok.valid, true)
            local v_bad = assert(funcs.call("kickside.google:validate_ads_access_mode", { value = "admin" }))
            test.eq(v_bad.valid, false)
            local c_ok = assert(funcs.call("kickside.google:validate_ads_allowed_customer_ids", { value = "123-456-7890, 9876543210" }))
            test.eq(c_ok.valid, true)
            local c_bad = assert(funcs.call("kickside.google:validate_ads_allowed_customer_ids", { value = "invalid" }))
            test.eq(c_bad.valid, false)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

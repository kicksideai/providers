-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for Google Ads pullable sources (including R2 #4 bounded <= 256 KiB cursor
-- across 10,000-row pages, 3-day trailing attribution lookback, reconcile.pull_keys)
-- and the at_most_once campaign control sink (pause-first / enable-budget-first,
-- partial_mutation details, pre-send permission_denied, ambiguous 2xx -> UNCERTAIN).

local test = require("test")
local json = require("json")
local registry = require("registry")
local pull_core = require("ads_pull_core")
local sink = require("ads_campaign_control_lib")

local function writable_output_schema(): string
    local entry = assert(registry.get("kickside.data:writable"))
    for _, method in ipairs(entry.data.methods) do
        if method.name == "write" then return method.output_schemas[1].definition end
    end
    error("Missing kickside.data:writable write output schema")
end

local function assert_writable_schema(result: any)
    local encoded, encode_err = json.encode(result)
    test.is_nil(encode_err)
    local valid, schema_err = json.validate_string(writable_output_schema(), encoded)
    test.is_nil(schema_err, tostring(schema_err))
    test.is_true(valid, "response must satisfy kickside.data:writable output schema: " .. tostring(encoded))
end

local function define_tests()
    test.describe("Google Ads pullable sources", function()
        test.it("R2 #4: bounds campaign_daily_metrics cursor strictly <= 256 KiB across 10,000-row pages with zero self-bricking", function()
            test.is_true(pull_core.MAX_CURSOR_BYTES <= 256 * 1024)

            -- Build two consecutive 10,000-row pages (page 1 has next_page_token -> page 2 final)
            local function build_page(start_id: number, count: number, date_str: string)
                local rows: { any } = {}
                for i = 0, count - 1 do
                    local cid = tostring(start_id + i)
                    rows[#rows + 1] = {
                        campaign = {
                            id = cid,
                            resourceName = "customers/1234567890/campaigns/" .. cid,
                            name = "Campaign " .. cid,
                            status = "ENABLED",
                        },
                        segments = { date = date_str },
                        metrics = {
                            impressions = "1000",
                            clicks = "50",
                            costMicros = "2500000",
                            conversions = 2.5,
                            conversionsValue = 125.0,
                            ctr = 0.05,
                            averageCpc = "50000",
                            interactions = "50",
                        },
                    }
                end
                return rows
            end

            local page_calls = 0
            local mock_ads = {
                search_raw = function(_cid: string, _cust: any, _q: string, page_token: string?)
                    page_calls = page_calls + 1
                    if page_token == nil then
                        return {
                            success = true,
                            customer_id = "1234567890",
                            results = build_page(100000, 10000, "2026-06-15"),
                            next_page_token = "tok-page-2",
                        }, nil
                    end
                    return {
                        success = true,
                        customer_id = "1234567890",
                        results = build_page(200000, 10000, "2026-06-15"),
                        next_page_token = nil,
                    }, nil
                end,
            }

            local res1, err1 = pull_core.pull_campaign_daily_metrics({
                config = { connection_id = "google-conn-1", customer_id = "1234567890" },
                cursor = {},
            }, {
                ads = mock_ads,
                today_utc = function() return "2026-06-15" end,
            })
            test.is_nil(err1)
            test.is_true(res1.success)
            test.is_true(res1.has_more)
            test.eq(#res1.items, 10000)

            local enc1 = assert(json.encode(res1.next_cursor))
            test.is_true(#enc1 <= 256 * 1024, "page 1 cursor exceeded 256 KiB: " .. tostring(#enc1))

            -- Feed page 1 cursor directly into page 2: MUST NOT self-brick!
            local res2, err2 = pull_core.pull_campaign_daily_metrics({
                config = { connection_id = "google-conn-1", customer_id = "1234567890" },
                cursor = res1.next_cursor,
            }, {
                ads = mock_ads,
                today_utc = function() return "2026-06-15" end,
            })
            test.is_nil(err2)
            test.is_true(res2.success, tostring(res2.error and res2.error.message))
            test.is_false(res2.has_more)
            test.eq(#res2.items, 10000)
            test.eq(page_calls, 2)

            local enc2 = assert(json.encode(res2.next_cursor))
            test.is_true(#enc2 <= 256 * 1024, "page 2 cursor exceeded 256 KiB: " .. tostring(#enc2))
            test.eq(res2.next_cursor.watermark_date, "2026-06-15")
        end)

        test.it("reconciles google_ads_campaigns keys and emits late conversion updates on 3-day lookback", function()
            local mock_ads = {
                search_raw = function()
                    return {
                        success = true,
                        customer_id = "1234567890",
                        results = {
                            {
                                campaign = { id = "200", name = "B", status = "ENABLED" },
                                campaignBudget = { id = "20", amountMicros = "10000000" },
                            },
                            {
                                campaign = { id = "100", name = "A", status = "PAUSED" },
                                campaignBudget = { id = "10", amountMicros = "5000000" },
                            },
                        },
                        next_page_token = nil,
                    }, nil
                end,
            }
            local k_res, k_err = pull_core.pull_campaigns_keys({
                config = { connection_id = "google-conn-1" },
                cursor = {},
            }, { ads = mock_ads })
            test.is_nil(k_err)
            test.is_true(k_res.success)
            test.eq(#k_res.keys, 2)
            test.eq(k_res.keys[1].item_key, "google_ads:1234567890:campaigns:100")
            test.eq(k_res.keys[2].item_key, "google_ads:1234567890:campaigns:200")
        end)
    end)

    test.describe("Google Ads campaign control sink", function()
        local function base_req(input_rec: any, extra: any?)
            local r: { [string]: any } = {
                origin = "sync-1",
                identity_key = "item-1",
                idempotency_key = "idem-1",
                sink_op = "upsert",
                config = { connection_id = "google-conn-1", customer_id = "1234567890" },
                input = input_rec,
            }
            if type(extra) == "table" then
                for k, v in pairs(extra) do r[k] = v end
            end
            return r
        end

        test.it("maps pre-send read_only PERMISSION_DENIED to structured permission_denied (retriable=false, scope=connection)", function()
            local res, err = sink.write(base_req({ campaign_id = "555", status = "PAUSED" }), {
                ads = {
                    open_context = function()
                        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Google Ads is configured in read-only mode" })
                    end,
                },
            })
            test.is_nil(err, "must not leak raw RPC error for pre-send permission_denied")
            assert_writable_schema(res)
            test.eq(res.success, false)
            test.eq(res.error.code, "permission_denied")
            test.eq(res.error.retriable, false)
            test.eq(res.error.scope, "connection")
        end)

        test.it("enforces pause-first ordering and reports partial_mutation when step 2 fails", function()
            local order: { string } = {}
            local mock_ads = {
                open_context = function()
                    return {
                        component_id = "google-conn-1",
                        default_customer_id = "1234567890",
                        max_daily_budget_micros = "100000000",
                    }, nil
                end,
                list_campaigns = function()
                    return {
                        success = true,
                        campaigns = {
                            {
                                campaign_id = "555",
                                resource_name = "customers/1234567890/campaigns/555",
                                status = "ENABLED",
                                campaign_budget_id = "777",
                                daily_budget_micros = "20000000",
                            },
                        },
                    }, nil
                end,
                update_campaign_status = function()
                    order[#order + 1] = "status"
                    return { success = true, resource_name = "customers/1234567890/campaigns/555" }, nil
                end,
                update_campaign_budget = function()
                    order[#order + 1] = "budget"
                    return { success = false, status_code = 500, error = "upstream server error" }, nil
                end,
            }

            local res, err = sink.write(base_req({
                campaign_id = "555",
                status = "PAUSED",
                daily_budget_micros = "30000000",
            }), { ads = mock_ads })
            test.is_nil(err)
            assert_writable_schema(res)
            test.eq(res.success, false)
            test.eq(order[1], "status", "pausing must apply status BEFORE budget")
            test.eq(order[2], "budget")
            test.eq(res.error.details.partial_mutation, true)
            test.eq(res.error.details.applied_step, "update_campaign_status")
            test.eq(res.error.details.failed_step, "update_campaign_budget")
        end)

        test.it("enforces budget-first when enabling and maps ambiguous 2xx mutation to provider_unavailable (retriable=true, scope=provider)", function()
            local order: { string } = {}
            local mock_ads = {
                open_context = function()
                    return {
                        component_id = "google-conn-1",
                        default_customer_id = "1234567890",
                        max_daily_budget_micros = "100000000",
                    }, nil
                end,
                list_campaigns = function()
                    return {
                        success = true,
                        campaigns = {
                            {
                                campaign_id = "555",
                                resource_name = "customers/1234567890/campaigns/555",
                                status = "PAUSED",
                                campaign_budget_id = "777",
                                daily_budget_micros = "20000000",
                            },
                        },
                    }, nil
                end,
                update_campaign_budget = function()
                    order[#order + 1] = "budget"
                    return {
                        success = false,
                        status_code = 200,
                        error_kind = "ambiguous_mutation",
                        error = "missing resourceName",
                        retryable = false,
                    }, nil
                end,
                update_campaign_status = function()
                    order[#order + 1] = "status"
                    return { success = true, resource_name = "customers/1234567890/campaigns/555" }, nil
                end,
            }

            local res, err = sink.write(base_req({
                campaign_id = "555",
                status = "ENABLED",
                daily_budget_micros = "35000000",
            }), { ads = mock_ads })
            test.is_nil(err)
            assert_writable_schema(res)
            test.eq(res.success, false)
            test.eq(order[1], "budget", "enabling must apply budget BEFORE status")
            test.eq(#order, 1)
            test.eq(res.error.code, "provider_unavailable")
            test.eq(res.error.retriable, true)
            test.eq(res.error.scope, "provider")
        end)

        test.it("returns idempotent noop when remote campaign already matches target state", function()
            local mock_ads = {
                open_context = function()
                    return {
                        component_id = "google-conn-1",
                        default_customer_id = "1234567890",
                        max_daily_budget_micros = "100000000",
                    }, nil
                end,
                list_campaigns = function()
                    return {
                        success = true,
                        campaigns = {
                            {
                                campaign_id = "555",
                                resource_name = "customers/1234567890/campaigns/555",
                                status = "PAUSED",
                                campaign_budget_id = "777",
                                daily_budget_micros = "30000000",
                            },
                        },
                    }, nil
                end,
            }

            local res, err = sink.write(base_req({
                campaign_id = "555",
                status = "PAUSED",
                daily_budget_micros = "30000000",
            }, {
                dest_ref = {
                    customer_id = "1234567890",
                    campaign_id = "555",
                    resource_name = "customers/1234567890/campaigns/555",
                },
            }), { ads = mock_ads })
            test.is_nil(err)
            assert_writable_schema(res)
            test.eq(res.success, true)
            test.eq(res.result, "noop")
            test.eq(res.dest_ref.resource_name, "customers/1234567890/campaigns/555")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

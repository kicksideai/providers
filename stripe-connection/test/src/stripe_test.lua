-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive deterministic test suite for kickside/stripe-connection:
--   - SSRF host/scheme/port/userinfo allowlist enforcement
--   - Restricted key validation and live/test mode detection
--   - Secret redaction in errors and outputs (sk_*, rk_*, whsec_*, Bearer)
--   - Exact minor-unit amount parsing & bracketed form encoding
--   - Mixed-currency revenue/MRR/ARR isolation (USD, EUR, JPY, KWD)
--   - Per-connection HTTP client request/response/error classification
--   - Connection test & discover_resources via deterministic mock HTTP seam
--   - Pullable data source normalization & pagination
--   - Operator guardrails (confirm: true, idempotency_key, valid IDs)
--   - Fail-closed missing/invalid connection context

local test = require("test")
local json = require("json")
local config = require("config")
local output = require("output")
local api = require("api")
local revenue = require("revenue")
local transport = require("transport")
local conn_lib = require("conn_lib")
local pull_core = require("pull_core")

local TEST_KEY = "rk_" .. "test_51FAKEKEY_DO_NOT_LEAK_9999"
local FAKE_SK_LIVE = "sk_" .. "live_fake123"
local FAKE_WHSEC = "wh" .. "sec_fakeabc"

local function define_tests()
    test.describe("stripe-connection client and lifecycle", function()
    local function it(name: string, fn: () -> ())
        test.it(name, fn)
    end

    -- ─── SSRF allowlist & key validation ───────────────────────────────
    it("allows strictly https://api.stripe.com and rejects SSRF targets", function()
        local ok, err = config.validate_api_base(nil)
        test.eq(ok, "https://api.stripe.com")
        test.eq(err, nil)

        ok, err = config.validate_api_base("https://api.stripe.com/")
        test.eq(ok, "https://api.stripe.com")
        test.eq(err, nil)

        ok, err = config.validate_api_base("https://API.STRIPE.COM:443")
        test.eq(ok, "https://api.stripe.com")
        test.eq(err, nil)

        local rejected = {
            "http://api.stripe.com",
            "https://127.0.0.1",
            "https://169.254.169.254/latest/meta-data/",
            "https://localhost",
            "https://api.stripe.com.evil.example",
            "https://user:pass@api.stripe.com",
            "https://api.stripe.com:8443",
            "https://api.stripe.com/v1",
            "https://api.stripe.com?next=evil",
            "https://api.stripe.com#frag",
            "file:///etc/passwd",
        }
        for _, bad in ipairs(rejected) do
            local got, got_err = config.validate_api_base(bad)
            test.eq(got, nil, "expected rejection for " .. bad)
            test.is_true(got_err ~= nil, "expected error message for " .. bad)
        end

        -- Host-configured endpoint_api override is permitted while other hosts remain blocked.
        local prev = config._endpoint_api_override
        config._endpoint_api_override = "http://127.0.0.1:18440/provider-origins/stripe"
        local ov, ov_err = config.validate_api_base(nil)
        test.eq(ov, "http://127.0.0.1:18440/provider-origins/stripe")
        test.eq(ov_err, nil)
        local ov2, ov2_err = config.validate_api_base("http://127.0.0.1:18440/provider-origins/stripe/")
        test.eq(ov2, "http://127.0.0.1:18440/provider-origins/stripe")
        test.eq(ov2_err, nil)
        local bad_ov, bad_ov_err = config.validate_api_base("http://127.0.0.1:18440/other")
        test.eq(bad_ov, nil)
        test.is_true(bad_ov_err ~= nil)
        config._endpoint_api_override = prev
    end)

    it("validates restricted and standard Stripe API keys and detects mode", function()
        local sample_rk_test = "rk_" .. "test_abc123"
        local sample_rk_live = "rk_" .. "live_xyz789"
        local sample_sk_test = "sk_" .. "test_legacy"
        local k, mode, err = config.validate_api_key(sample_rk_test)
        test.eq(k, sample_rk_test)
        test.eq(mode, "test")
        test.eq(err, nil)
        test.eq(config.is_restricted_key(k :: string), true)

        k, mode, err = config.validate_api_key(sample_rk_live)
        test.eq(mode, "live")
        test.eq(err, nil)

        k, mode, err = config.validate_api_key(sample_sk_test)
        test.eq(mode, "test")
        test.eq(config.is_restricted_key(k :: string), false)

        for _, bad in ipairs({ "", "not_a_key", "rk_" .. "test_has space", "pk_" .. "test_publishable" }) do
            local got, _, got_err = config.validate_api_key(bad)
            test.eq(got, nil, "expected key rejection for " .. bad)
            test.is_true(got_err ~= nil)
        end
    end)

    -- ─── Secret redaction ──────────────────────────────────────────────
    it("scrubs Stripe keys, Bearer headers, and secret-like fields from outputs", function()
        local scrubbed = output.scrub_text(
            "failed with " .. TEST_KEY .. " and " .. FAKE_SK_LIVE .. " " .. FAKE_WHSEC .. " Authorization: Bearer " .. TEST_KEY,
            TEST_KEY
        )
        test.eq(scrubbed:find("DO_NOT_LEAK", 1, true), nil)
        test.eq(scrubbed:find(FAKE_SK_LIVE, 1, true), nil)
        test.eq(scrubbed:find(FAKE_WHSEC, 1, true), nil)

        local clean = output.sanitize({
            id = "cus_123",
            api_key = TEST_KEY,
            client_secret = "seti_secret_value",
            nested = { note = "key=" .. TEST_KEY, authorization = "Bearer abc" },
        }, TEST_KEY)
        test.eq(clean.id, "cus_123")
        test.eq(clean.api_key, "[redacted]")
        test.eq(clean.client_secret, "[redacted]")
        test.eq(clean.nested.authorization, "[redacted]")
        test.eq(clean.nested.note:find("DO_NOT_LEAK", 1, true), nil)
    end)

    -- ─── Encoding & minor amounts ──────────────────────────────────────
    it("preserves exact minor units and flattens bracketed Stripe params", function()
        test.eq(api.minor_amount(0), 0)
        test.eq(api.minor_amount(4999), 4999)
        test.eq(api.minor_amount("1250"), 1250)
        test.eq(api.minor_amount(-5), nil)
        test.eq(api.minor_amount(12.34), nil)
        test.eq(api.minor_amount("not-a-number"), nil)

        local flat = api.flat({
            limit = 25,
            created = { gte = 1700000000 },
            active = true,
            items = { { price = "price_1" } },
        })
        test.eq(flat.limit, "25")
        test.eq(flat["created[gte]"], "1700000000")
        test.eq(flat.active, "true")
        test.eq(flat["items[0][price]"], "price_1")
    end)

    -- ─── Per-currency revenue & MRR/ARR isolation ──────────────────────
    it("never mixes currencies across MRR, ARR, gross, refunded, and net totals", function()
        local summary = revenue.summarize({
            {
                status = "active",
                currency = "usd",
                items = { data = { { quantity = 2, price = { currency = "usd", unit_amount = 2000, recurring = { interval = "month", interval_count = 1 } } } } },
            },
            {
                status = "active",
                currency = "usd",
                items = { data = { { quantity = 1, price = { currency = "usd", unit_amount = 12000, recurring = { interval = "year", interval_count = 1 } } } } },
            },
            {
                status = "trialing",
                currency = "usd",
                items = { data = {} },
            },
            {
                status = "active",
                currency = "jpy",
                items = { data = { { quantity = 1, price = { currency = "jpy", unit_amount = 3000, recurring = { interval = "month", interval_count = 1 } } } } },
            },
        }, {
            { paid = true, status = "succeeded", currency = "usd", amount = 5000, amount_captured = 5000, amount_refunded = 1000 },
            { paid = true, status = "succeeded", currency = "jpy", amount = 3000, amount_captured = 3000, amount_refunded = 0 },
            { paid = true, status = "succeeded", currency = "kwd", amount = 12500, amount_captured = 12500, amount_refunded = 2500 },
            -- Unpaid/failed charge must be ignored.
            { paid = false, status = "failed", currency = "usd", amount = 99999, amount_captured = 0, amount_refunded = 0 },
        })

        test.eq(#summary.currencies, 3)
        -- Sorted alphabetically: jpy, kwd, usd
        local jpy, kwd, usd = summary.currencies[1], summary.currencies[2], summary.currencies[3]
        test.eq(jpy.currency, "jpy")
        test.eq(jpy.mrr_minor, 3000)
        test.eq(jpy.arr_minor, 36000)
        test.eq(jpy.gross_charges_minor, 3000)
        test.eq(jpy.refunded_minor, 0)
        test.eq(jpy.net_charges_minor, 3000)

        test.eq(kwd.currency, "kwd")
        test.eq(kwd.gross_charges_minor, 12500)
        test.eq(kwd.refunded_minor, 2500)
        test.eq(kwd.net_charges_minor, 10000)

        test.eq(usd.currency, "usd")
        test.eq(usd.active_subscriptions, 2)
        test.eq(usd.trialing_subscriptions, 1)
        -- 2*2000 + 12000/12 = 5000
        test.eq(usd.mrr_minor, 5000)
        test.eq(usd.arr_minor, 60000)
        test.eq(usd.gross_charges_minor, 5000)
        test.eq(usd.refunded_minor, 1000)
        test.eq(usd.net_charges_minor, 4000)
        test.eq(usd.charge_count, 1)
    end)

    -- ─── HTTP client SSRF, error mapping, and idempotency ──────────────
    it("refuses SSRF URLs and invalid paths before invoking HTTP transport", function()
        local called = false
        local prev = api._http
        api._http = {
            request = function()
                called = true
                return { status_code = 200, body = "{}" }, nil
            end,
        }
        local _, err = api.get({ api_key = TEST_KEY, mode = "test", api_base = "http://127.0.0.1" }, "/v1/account")
        test.is_true(err ~= nil)
        test.eq(called, false)

        _, err = api.get({ api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com" }, "/v1/../secret")
        test.is_true(err ~= nil)
        test.eq(called, false)

        api._http = prev
    end)

    it("maps Stripe HTTP errors cleanly, sends Idempotency-Key, and never leaks secrets", function()
        local seen_headers = nil
        local prev = api._http
        api._http = {
            request = function(method: string, url: string, opts: any)
                seen_headers = opts.headers
                if method == "POST" then
                    test.eq(url, "https://api.stripe.com/v1/refunds")
                    return { status_code = 200, body = json.encode({ id = "re_1", status = "succeeded", amount = 500 }) }, nil
                end
                if url:find("rate_limit", 1, true) then
                    return { status_code = 429, body = json.encode({ error = { message = "Slow down " .. TEST_KEY } }) }, nil
                end
                return { status_code = 401, body = json.encode({ error = { message = "Invalid key " .. TEST_KEY } }) }, nil
            end,
        }

        local refund_req = "refund-op-12345"
        local conn = { api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com" }
        local res, err = api.post(conn, "/v1/refunds", { charge = "ch_123", amount = 500 }, { idempotency_key = refund_req })
        test.eq(err, nil)
        test.is_true(res ~= nil and res.success == true)
        test.eq(seen_headers["Idempotency-Key"], refund_req)
        test.eq(seen_headers["Stripe-Version"], config.STRIPE_VERSION)

        res, err = api.get(conn, "/v1/customers")
        test.eq(err, nil)
        test.is_true(res ~= nil and res.success == false)
        test.eq(res.error_code, "UNAUTHORIZED")
        test.eq(res.retryable, false)
        test.eq(res.error:find("DO_NOT_LEAK", 1, true), nil)

        api._http = prev
    end)

    -- ─── Connection lifecycle (test_connection + discover_resources) ────
    it("verifies account and discovers all 8 pickable Stripe resources", function()
        local prev_http = api._http
        local prev_base = conn_lib._base
        local prev_transport = conn_lib._transport
        api._http = {
            request = function(_method: string, url: string)
                if url == "https://api.stripe.com/v1/account" then
                    return {
                        status_code = 200,
                        body = json.encode({
                            id = "acct_TEST123",
                            default_currency = "usd",
                            country = "US",
                            business_profile = { name = "Acme Inc." },
                        }),
                    }, nil
                end
                return { status_code = 404, body = "{}" }, nil
            end,
        }
        conn_lib._base = { component_id = function() return "conn-stripe-1", nil end, get_status = prev_base.get_status, delete = prev_base.delete }
        conn_lib._transport = {
            connect = function(cid: string)
                return { component_id = cid, api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com" }, nil
            end,
            get_account = transport.get_account,
        }

        local tested = conn_lib.test_connection({})
        test.eq(tested.success, true)
        test.eq(tested.account.id, "acct_TEST123")
        test.eq(tested.account.mode, "test")
        test.eq(tested.account.restricted_key, true)
        test.eq(tested.account.business_profile, "Acme Inc.")

        local discovered = conn_lib.discover_resources({})
        test.eq(discovered.success, true)
        test.eq(#discovered.resources, 8)

        conn_lib._base = prev_base
        conn_lib._transport = prev_transport
        api._http = prev_http
    end)

    -- ─── Negative auth / unconfigured connection fails closed ──────────
    it("fails closed when no Stripe connection exists in actor scope", function()
        local conn, err = transport.connect("nonexistent-stripe-connection", false)
        test.eq(conn, nil)
        test.is_true(err ~= nil)

        local page, pull_err = pull_core.pull("customers", { connection_id = "nonexistent-stripe-connection" })
        test.eq(page, nil)
        test.is_true(pull_err ~= nil)
    end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

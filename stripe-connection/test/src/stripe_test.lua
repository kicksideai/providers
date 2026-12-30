-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive deterministic test suite for kickside/stripe-connection:
--   - SSRF host/scheme/port/userinfo allowlist & HTTPS-only overrides (ST-6)
--   - Restricted key validation and live/test mode detection
--   - Secret redaction in errors and outputs (sk_*, rk_*, whsec_*, base64 Bearer) (ST-12)
--   - Exact minor-unit amount parsing & bracketed form encoding
--   - Mixed-currency revenue/MRR/ARR isolation, discounts, tiers, metered, amount_captured (ST-9)
--   - Idempotency-Key on POST and DELETE (ST-4)
--   - max_response_body, deadline enforcement, redirect guard, 5xx redaction, malformed 2xx JSON (ST-5)
--   - clamp_limit NaN safety (ST-7) & dual charge/payment_intent rejection (ST-8)
--   - Connection test & discover_resources without 5xx leak + selectable=true (ST-10)
--   - Full kickside.data:pullable & reconcile.pull_keys contract compliance (ST-1)
--   - Trait-bound connection_id anti-hijack enforcement (ST-2)
--   - Fail-closed missing/invalid connection context

local test = require("test")
local json = require("json")
local funcs = require("funcs")
local time = require("time")
local registry = require("registry")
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

    -- ─── SSRF allowlist & HTTPS-only override validation (ST-6) ────────
    it("allows strictly https://api.stripe.com, rejects SSRF and plain http:// overrides", function()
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

        -- ST-6: Host-configured HTTPS endpoint_api override is permitted while plain http:// & private overrides are blocked.
        local prev = config._endpoint_api_override
        config._endpoint_api_override = "https://stripe-proxy.example.com/provider-origins/stripe"
        local ov, ov_err = config.validate_api_base(nil)
        test.eq(ov, "https://stripe-proxy.example.com/provider-origins/stripe")
        test.eq(ov_err, nil)
        local ov2, ov2_err = config.validate_api_base("https://stripe-proxy.example.com/provider-origins/stripe/")
        test.eq(ov2, "https://stripe-proxy.example.com/provider-origins/stripe")
        test.eq(ov2_err, nil)
        local bad_ov, bad_ov_err = config.validate_api_base("https://stripe-proxy.example.com/other")
        test.eq(bad_ov, nil)
        test.is_true(bad_ov_err ~= nil)

        for _, unsafe_override in ipairs({
            "http://127.0.0.1:18440/provider-origins/stripe",
            "http://stripe-proxy.example.com/provider-origins/stripe",
            "https://169.254.169.254/latest/meta-data",
            "https://localhost:8443/stripe",
            "https://localhost.",
            "https://metadata.goog.",
            "https://foo.home.arpa/stripe",
            "https://foo.metadata.goog/stripe",
            "https://127.1/stripe",
            "https://169.254.43518/stripe",
            "https://0x7f.0.0.1/stripe",
            "https://0177.0.0.1/stripe",
            "https://2130706433/stripe",
            "https://user:pass@stripe-proxy.example.com",
        }) do
            config._endpoint_api_override = unsafe_override
            local rej1, rej1_err = config.validate_api_base(nil)
            test.eq(rej1, nil, "nil must reject unsafe override " .. unsafe_override)
            test.is_true(rej1_err ~= nil)
            local rej2, rej2_err = config.validate_api_base(unsafe_override)
            test.eq(rej2, nil, "explicit must reject unsafe override " .. unsafe_override)
            test.is_true(rej2_err ~= nil)
        end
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

    -- ─── Secret redaction including base64 Bearer tokens (ST-12) ───────
    it("scrubs Stripe keys, base64 Bearer headers, and secret-like fields from outputs", function()
        local scrubbed = output.scrub_text(
            "failed with " .. TEST_KEY .. " and " .. FAKE_SK_LIVE .. " " .. FAKE_WHSEC
                .. " Authorization: Bearer abc+def/ghi== trailing",
            TEST_KEY
        )
        test.eq(scrubbed:find("DO_NOT_LEAK", 1, true), nil)
        test.eq(scrubbed:find(FAKE_SK_LIVE, 1, true), nil)
        test.eq(scrubbed:find(FAKE_WHSEC, 1, true), nil)
        test.eq(scrubbed:find("abc+def/ghi==", 1, true), nil)
        test.is_true(scrubbed:find("Bearer [redacted] trailing", 1, true) ~= nil, scrubbed)

        local clean = output.sanitize({
            id = "cus_123",
            api_key = TEST_KEY,
            client_secret = "seti_secret_value",
            nested = { note = "key=" .. TEST_KEY, authorization = "Bearer abc+def/==" },
        }, TEST_KEY)
        test.eq(clean.id, "cus_123")
        test.eq(clean.api_key, "[redacted]")
        test.eq(clean.client_secret, "[redacted]")
        test.eq(clean.nested.authorization, "[redacted]")
        test.eq(clean.nested.note:find("DO_NOT_LEAK", 1, true), nil)
    end)

    -- ─── Encoding, minor amounts, clamp_limit NaN (ST-7), dual refund (ST-8)
    it("preserves exact minor units, guards clamp_limit against NaN, and rejects dual refund targets", function()
        test.eq(api.minor_amount(0), 0)
        test.eq(api.minor_amount(4999), 4999)
        test.eq(api.minor_amount("1250"), 1250)
        test.eq(api.minor_amount(-5), nil)
        test.eq(api.minor_amount(12.34), nil)
        test.eq(api.minor_amount(0 / 0), nil)
        test.eq(api.minor_amount("not-a-number"), nil)

        -- ST-7: NaN / inf must fall back to default_value instead of passing NaN to Stripe.
        test.eq(transport.clamp_limit(0 / 0, 25), 25)
        test.eq(transport.clamp_limit(math.huge, 25), 25)
        test.eq(transport.clamp_limit(-math.huge, 25), 25)
        test.eq(transport.clamp_limit(500, 25), 100)
        test.eq(transport.clamp_limit(0, 25), 1)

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

        -- ST-8: Providing both charge and payment_intent must be rejected cleanly.
        local called = false
        local prev = api._http
        api._http = {
            request = function()
                called = true
                return { status_code = 200, body = "{}" }, nil
            end,
        }
        local conn = { api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com" }
        local res, err = transport.create_refund(conn, { charge = "ch_123", payment_intent = "pi_123" }, "idem-dual-12345")
        api._http = prev
        test.eq(res, nil)
        test.is_true(err ~= nil and tostring(err):find("not both", 1, true) ~= nil, tostring(err))
        test.eq(called, false)
    end)

    -- ─── Per-currency revenue, discounts, tiers, metered, uncaptured (ST-9)
    it("isolates currencies and accurately handles discounts, unit_amount_decimal, tiers, metered, and uncaptured charges", function()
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
            -- ST-9: Uncaptured authorization (amount_captured = 0) must NOT fall back to ch.amount.
            { paid = true, status = "succeeded", captured = true, currency = "usd", amount = 7777, amount_captured = 0, amount_refunded = 0 },
            { paid = true, status = "succeeded", captured = false, currency = "usd", amount = 8888, amount_captured = 0, amount_refunded = 0 },
        })

        test.eq(#summary.currencies, 3)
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
        test.eq(usd.mrr_minor, 5000)
        test.eq(usd.arr_minor, 60000)
        test.eq(usd.gross_charges_minor, 5000)
        test.eq(usd.refunded_minor, 1000)
        test.eq(usd.net_charges_minor, 4000)

        -- ST-9: Discounts, unit_amount_decimal, graduated tiers, and metered flag.
        local advanced = revenue.summarize({
            -- 20% off on 10000/mo -> 8000/mo
            {
                status = "active",
                currency = "eur",
                discounts = { { coupon = { percent_off = 20 } } },
                items = { data = { { quantity = 1, price = { currency = "eur", unit_amount_decimal = "10000", recurring = { interval = "month", interval_count = 1 } } } } },
            },
            -- Graduated tiers: first 5 @ 100 + next 3 @ 50 = 650/mo, minus 150 amount_off = 500/mo
            {
                status = "active",
                currency = "eur",
                discount = { coupon = { amount_off = 150, currency = "eur" } },
                items = { data = { { quantity = 8, price = {
                    currency = "eur",
                    billing_scheme = "tiered",
                    tiers_mode = "graduated",
                    tiers = { { up_to = 5, unit_amount = 100 }, { up_to = nil, unit_amount = 50 } },
                    recurring = { interval = "month", interval_count = 1 },
                } } } },
            },
            -- Metered item increments unpriced_items.
            {
                status = "active",
                currency = "eur",
                items = { data = { { quantity = 1, price = { currency = "eur", recurring = { interval = "month", usage_type = "metered" } } } } },
            },
        }, {})
        test.eq(#advanced.currencies, 1)
        local eur = advanced.currencies[1]
        test.eq(eur.currency, "eur")
        test.eq(eur.mrr_minor, 8500)
        test.eq(eur.unpriced_items, 1)
        test.eq(eur.unpriced_discounts, 0)

        -- ST-9 R1: Unexpanded discount strings, strict coupon currency isolation, and mixed-interval determinism.
        local edge = revenue.summarize({
            -- Unexpanded discount ID strings must increment unpriced_discounts (never silently dropped).
            {
                status = "active",
                currency = "usd",
                discounts = { "di_unexpanded_1" },
                items = { data = { { quantity = 1, price = { currency = "usd", unit_amount = 5000, recurring = { interval = "month", interval_count = 1 } } } } },
            },
            -- Multi-currency coupon check: USD amount_off coupon must NOT reduce EUR bucket; EUR bucket stays 4000.
            {
                status = "active",
                currency = "eur",
                discounts = { { coupon = { amount_off = 1000, currency = "usd" } } },
                items = { data = { { quantity = 1, price = { currency = "eur", unit_amount = 4000, recurring = { interval = "month", interval_count = 1 } } } } },
            },
            -- Mixed-interval subscription with amount_off: deterministic monthly fallback independent of item order + flags unpriced_discounts.
            {
                status = "active",
                currency = "gbp",
                discounts = { { coupon = { amount_off = 300, currency = "gbp" } } },
                items = {
                    data = {
                        { quantity = 1, price = { currency = "gbp", unit_amount = 12000, recurring = { interval = "year", interval_count = 1 } } },
                        { quantity = 1, price = { currency = "gbp", unit_amount = 2000, recurring = { interval = "month", interval_count = 1 } } },
                    },
                },
            },
        }, {})
        -- Sorted: eur, gbp, usd
        test.eq(#edge.currencies, 3)
        test.eq(edge.currencies[1].currency, "eur")
        test.eq(edge.currencies[1].mrr_minor, 4000)
        test.eq(edge.currencies[1].unpriced_discounts, 0)
        test.eq(edge.currencies[2].currency, "gbp")
        -- 12000/12 + 2000 - 300 = 2700 regardless of item order!
        test.eq(edge.currencies[2].mrr_minor, 2700)
        test.eq(edge.currencies[2].unpriced_discounts, 1)
        test.eq(edge.currencies[3].currency, "usd")
        test.eq(edge.currencies[3].mrr_minor, 5000)
        test.eq(edge.currencies[3].unpriced_discounts, 1)
    end)

    -- ─── HTTP client SSRF, Idempotency-Key on DELETE (ST-4), deadline/body/redirect/5xx (ST-5)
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

    it("preserves Idempotency-Key on POST and DELETE, bounds body, honors deadline, blocks redirects, and redacts 5xx HTML (ST-4, ST-5)", function()
        local seen_opts: any = nil
        local seen_method: string? = nil
        local prev = api._http
        api._http = {
            request = function(method: string, url: string, opts: any)
                seen_method = method
                seen_opts = opts
                if method == "POST" then
                    test.eq(url, "https://api.stripe.com/v1/refunds")
                    return { status_code = 200, url = url, body = json.encode({ id = "re_1", status = "succeeded", amount = 500 }) }, nil
                end
                if method == "DELETE" then
                    test.eq(url, "https://api.stripe.com/v1/subscriptions/sub_123")
                    return { status_code = 200, url = url, body = json.encode({ id = "sub_123", status = "canceled" }) }, nil
                end
                if url:find("/v1/charges", 1, true) then
                    return { status_code = 502, url = url, body = "<html><body>502 Bad Gateway internal-upstream-node-7</body></html>" }, nil
                end
                if url:find("/v1/invoices", 1, true) then
                    return { status_code = 200, url = url, body = "<html>not json</html>" }, nil
                end
                if url:find("/v1/products", 1, true) then
                    return { status_code = 200, url = "https://evil.example/v1/products", body = '{"data":[]}' }, nil
                end
                return { status_code = 401, url = url, body = json.encode({ error = { message = "Invalid key " .. TEST_KEY, type = "invalid_request_error" } }) }, nil
            end,
        }

        local conn = { api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com" }

        -- POST with Idempotency-Key + max_response_body.
        local refund_req = "refund-op-12345"
        local res, err = api.post(conn, "/v1/refunds", { charge = "ch_123", amount = 500 }, { idempotency_key = refund_req })
        test.eq(err, nil)
        test.is_true(res ~= nil and res.success == true)
        test.eq(seen_opts.headers["Idempotency-Key"], refund_req)
        test.eq(seen_opts.headers["Stripe-Version"], config.STRIPE_VERSION)
        test.eq(seen_opts.max_response_body, api.MAX_RESPONSE_BODY)

        -- ST-4: DELETE (immediate subscription cancel) MUST send Idempotency-Key!
        local cancel_idem = "cancel-00000001"
        res, err = transport.cancel_subscription(conn, "sub_123", false, cancel_idem)
        test.eq(err, nil)
        test.is_true(res ~= nil and res.success == true)
        test.eq(seen_method, "DELETE")
        test.eq(seen_opts.headers["Idempotency-Key"], cancel_idem)

        -- ST-5: 401 scrubs secret.
        res, err = api.get(conn, "/v1/customers")
        test.eq(err, nil)
        test.is_true(res ~= nil and res.success == false)
        test.eq(res.error_code, "UNAUTHORIZED")
        test.eq(res.retryable, false)
        test.eq(res.error:find("DO_NOT_LEAK", 1, true), nil)

        -- ST-5: 502 HTML body MUST NOT be leaked.
        res, err = api.get(conn, "/v1/charges")
        test.eq(err, nil)
        test.is_true(res ~= nil and res.success == false)
        test.eq(res.status_code, 502)
        test.eq(res.data, nil)
        test.eq(res.error:find("internal-upstream", 1, true), nil)
        test.eq(res.error:find("<html>", 1, true), nil)

        -- ST-5: 200 non-JSON MUST fail as error, never wrap raw HTML as success.
        res, err = api.get(conn, "/v1/invoices")
        test.eq(res, nil)
        test.is_true(err ~= nil)

        -- ST-5: Off-origin redirect MUST fail closed.
        res, err = api.get(conn, "/v1/products")
        test.eq(res, nil)
        test.is_true(err ~= nil and tostring(err):find("redirected", 1, true) ~= nil, tostring(err))

        -- ST-5: Deadline in future clamps timeout; expired deadline fails fast without HTTP call.
        local future_deadline = time.now():add(5 * time.SECOND):utc():format(time.RFC3339)
        local conn_tight = { api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com", deadline = future_deadline }
        res, err = api.post(conn_tight, "/v1/refunds", { charge = "ch_123" }, { idempotency_key = "deadline-test-1" })
        test.eq(err, nil)
        local t_sec = tonumber(tostring(seen_opts.timeout):match("^(%d+)s$"))
        test.is_true(t_sec ~= nil and t_sec >= 1 and t_sec <= 5, tostring(seen_opts.timeout))

        local past_deadline = time.now():add(-2 * time.SECOND):utc():format(time.RFC3339)
        local calls_after_past = 0
        api._http = {
            request = function()
                calls_after_past = calls_after_past + 1
                return { status_code = 200, body = "{}" }, nil
            end,
        }
        res, err = api.get({ api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com", deadline = past_deadline }, "/v1/account")
        test.eq(res, nil)
        test.is_true(err ~= nil and errors.is(err, errors.TIMEOUT), tostring(err))
        test.eq(calls_after_past, 0)

        api._http = prev
    end)

    -- ─── Connection lifecycle (ST-10 + selectable=true) ────────────────
    it("verifies account, marks discovered resources selectable, and omits raw details on failure (ST-10)", function()
        local prev_http = api._http
        local prev_base = conn_lib._base
        local prev_transport = conn_lib._transport
        local fail_mode = false
        api._http = {
            request = function(_method: string, url: string)
                if fail_mode then
                    return { status_code = 502, body = "<html>502 internal</html>" }, nil
                end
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
        for _, row in ipairs(discovered.resources) do
            test.eq(row.selectable, true, row.id .. " must be selectable")
        end

        fail_mode = true
        local failed_test = conn_lib.test_connection({})
        test.eq(failed_test.success, false)
        test.eq(failed_test.details, nil)
        test.eq(failed_test.error:find("<html>", 1, true), nil)

        local failed_disc = conn_lib.discover_resources({})
        test.eq(failed_disc.success, false)
        test.eq(failed_disc.details, nil)

        conn_lib._base = prev_base
        conn_lib._transport = prev_transport
        api._http = prev_http
    end)

    -- ─── ST-1: Full kickside.data:pullable & reconcile.pull_keys conformance
    it("conforms 100% to kickside.data:pullable, reconcile.pull_keys, and paginates revenue_summary (ST-1)", function()
        local prev_http = api._http
        local prev_connect = transport.connect
        local seen_cids: { string } = {}
        transport.connect = function(cid: string?, _write: boolean?)
            seen_cids[#seen_cids + 1] = tostring(cid or "")
            return { component_id = cid, api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com" }, nil
        end

        local req_count = 0
        local seen_sub_expand: { string } = {}
        api._http = {
            request = function(_method: string, url: string, opts: any)
                req_count = req_count + 1
                if url:find("/v1/customers", 1, true) then
                    local sa = opts.query and opts.query.starting_after
                    if not sa then
                        return {
                            status_code = 200,
                            body = json.encode({
                                data = {
                                    { id = "cus_1", email = "a@example.test", created = 90 },
                                    { id = "cus_2", email = "b@example.test", created = 100 },
                                },
                                has_more = true,
                            }),
                        }, nil
                    end
                    test.eq(sa, "cus_2")
                    return {
                        status_code = 200,
                        body = json.encode({
                            data = { { id = "cus_3", email = "c@example.test", created = 1700000200 } },
                            has_more = false,
                        }),
                    }, nil
                end
                if url:find("/v1/subscriptions", 1, true) then
                    seen_sub_expand[#seen_sub_expand + 1] = tostring((opts.query and opts.query["expand[]"]) or "")
                    local sa = opts.query and opts.query.starting_after
                    if not sa then
                        return {
                            status_code = 200,
                            body = json.encode({
                                data = { { id = "sub_1", status = "active", currency = "usd", items = { data = { { quantity = 1, price = { currency = "usd", unit_amount = 1000, recurring = { interval = "month" } } } } } } },
                                has_more = true,
                            }),
                        }, nil
                    end
                    return {
                        status_code = 200,
                        body = json.encode({
                            data = { { id = "sub_2", status = "active", currency = "usd", items = { data = { { quantity = 1, price = { currency = "usd", unit_amount = 2000, recurring = { interval = "month" } } } } } } },
                            has_more = false,
                        }),
                    }, nil
                end
                if url:find("/v1/charges", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            data = { { id = "ch_1", paid = true, status = "succeeded", currency = "usd", amount = 3000, amount_captured = 3000, amount_refunded = 0 } },
                            has_more = false,
                        }),
                    }, nil
                end
                return { status_code = 401, body = json.encode({ error = { message = "Invalid API Key" } }) }, nil
            end,
        }

        -- Page 1 with cursor = nil and config.connection_id
        local p1, err1 = pull_core.pull("customers", { cursor = nil, config = { connection_id = "conn-cfg-1" }, limit = 2 })
        test.eq(err1, nil)
        test.eq(p1.success, true)
        test.eq(p1.has_more, true)
        test.eq(type(p1.next_cursor), "table")
        test.eq(p1.next_cursor.starting_after, "cus_2")
        test.eq(#p1.items, 2)
        test.eq(p1.items[1].item_key, "stripe:customers:cus_1")
        test.eq(p1.items[1].op, "upsert")
        test.is_true(type(p1.items[1].dedup_key) == "string" and p1.items[1].dedup_key ~= "")
        test.eq(p1.items[1].payload.provider, "stripe-connection")
        test.eq(p1.items[1].payload.id, "cus_1")
        test.eq(p1.items[1].occurred_at, "1970-01-01T00:01:30Z")
        -- R1: source_version must be strictly bytewise-monotonic ("90" < "100" when zero-padded!).
        test.is_true(p1.items[1].source_version < p1.items[2].source_version,
            tostring(p1.items[1].source_version) .. " must sort < " .. tostring(p1.items[2].source_version))
        test.eq(seen_cids[1], "conn-cfg-1")

        -- R1: dead req.connection_id must NOT be accepted as connection selector when config.connection_id is absent.
        local prev_cids_len = #seen_cids
        pull_core.pull("customers", { cursor = nil, connection_id = "conn-dead-top-level", config = {} })
        test.eq(seen_cids[prev_cids_len + 1], "")

        -- Page 2 with object cursor -> terminal page still has non-nil object next_cursor.
        local p2, err2 = pull_core.pull("customers", { cursor = p1.next_cursor, config = { connection_id = "conn-cfg-1" }, limit = 2 })
        test.eq(err2, nil)
        test.eq(p2.success, true)
        test.eq(p2.has_more, false)
        test.eq(type(p2.next_cursor), "table")
        test.eq(#p2.items, 1)
        test.eq(p2.items[1].item_key, "stripe:customers:cus_3")

        -- reconcile.pull_keys: must return success=true, keys, non-nil next_cursor, boolean has_more, and accept request.component_id.
        local k1, kerr1 = pull_core.pull_keys("customers", { cursor = nil, config = {}, component_id = "conn-reconcile", limit = 2 })
        test.eq(kerr1, nil)
        test.eq(k1.success, true)
        test.eq(k1.has_more, true)
        test.eq(type(k1.next_cursor), "table")
        test.eq(#k1.keys, 2)
        test.eq(k1.keys[1].item_key, "stripe:customers:cus_1")
        test.eq(seen_cids[#seen_cids], "conn-reconcile")

        local k2, kerr2 = pull_core.pull_keys("customers", { cursor = k1.next_cursor, config = {}, component_id = "conn-reconcile", limit = 2 })
        test.eq(kerr2, nil)
        test.eq(k2.success, true)
        test.eq(k2.has_more, false)
        test.eq(type(k2.next_cursor), "table")
        test.eq(#k2.keys, 1)
        test.eq(k2.keys[1].item_key, "stripe:customers:cus_3")

        -- revenue_summary paginates across both subscription pages (1000 + 2000 = 3000 MRR)
        -- AND sends expand[]=data.discounts.coupon on every subscription list page.
        local rev_page, rev_err = pull_core.pull("revenue_summary", { cursor = nil, config = { connection_id = "conn-cfg-1" } })
        test.eq(rev_err, nil)
        test.eq(rev_page.success, true)
        test.eq(rev_page.has_more, false)
        test.eq(type(rev_page.next_cursor), "table")
        test.eq(#rev_page.items, 1)
        test.eq(rev_page.items[1].item_key, "stripe:revenue_summary:usd")
        test.eq(rev_page.items[1].payload.mrr_minor, 3000)
        test.eq(rev_page.items[1].payload.subscriptions_truncated, false)
        test.eq(#seen_sub_expand, 2)
        test.eq(seen_sub_expand[1], "data.discounts.coupon")
        test.eq(seen_sub_expand[2], "data.discounts.coupon")

        -- Validate pull & error envelopes directly against the live kickside.data:pullable output schema.
        local contract_entry = assert(registry.get("kickside.data:pullable"))
        local methods = (contract_entry.data and contract_entry.data.methods) or contract_entry.methods
        local schema = json.decode(methods[1].output_schemas[1].definition)
        local allowed_top = schema.properties
        local allowed_item = schema["$defs"].DataSourceItem.properties
        local allowed_err = schema["$defs"].DataError.properties
        for k, _ in pairs(p1) do
            test.not_nil(allowed_top[k], "undeclared pullable top-level field: " .. tostring(k))
        end
        for k, _ in pairs(p1.items[1]) do
            test.not_nil(allowed_item[k], "undeclared DataSourceItem field: " .. tostring(k))
        end
        test.eq(type(p1.next_cursor), "table")
        test.eq(type(p1.has_more), "boolean")

        -- Error envelopes: provider 401 -> DataError with auth_expired=true and NO items/next_cursor/has_more.
        local err_page, err_call = pull_core.pull("invoices", { cursor = nil, config = { connection_id = "conn-cfg-1" } })
        test.eq(err_call, nil)
        test.eq(err_page.success, false)
        test.eq(err_page.error.code, "auth_expired")
        test.eq(err_page.error.auth_expired, true)
        test.eq(err_page.items, nil)
        test.eq(err_page.next_cursor, nil)
        test.eq(err_page.has_more, nil)
        for k, _ in pairs(err_page) do
            test.not_nil(allowed_top[k], "undeclared pullable error-envelope field: " .. tostring(k))
        end
        for k, _ in pairs(err_page.error) do
            test.not_nil(allowed_err[k], "undeclared DataError field: " .. tostring(k))
        end

        -- Invalid non-object cursor -> DataError.
        local bad_cur = pull_core.pull("customers", { cursor = 7, config = { connection_id = "conn-cfg-1" } })
        test.eq(bad_cur.success, false)
        test.eq(bad_cur.error.code, "invalid_request")

        -- Unknown source -> DataError.
        local bad_src = pull_core.pull("unknown_kind", { cursor = nil, config = {} })
        test.eq(bad_src.success, false)
        test.eq(bad_src.error.code, "invalid_config")

        transport.connect = prev_connect
        api._http = prev_http

        -- Bound ctx component_id takes precedence over args.connection_id and config.connection_id in pull.
        local probe_res, probe_err = funcs.new()
            :with_context({ component_id = "conn-bound-ctx" })
            :call("app:tool_ctx_probe", {
                mode = "pull_bound",
                pull_args = { cursor = nil, connection_id = "conn-hijack", config = { connection_id = "conn-hijack-cfg" } },
            })
        test.eq(probe_err, nil)
        test.eq(probe_res.seen_cid, "conn-bound-ctx")
        test.eq(probe_res.page.success, true)
    end)

    -- ─── ST-2: Trait-bound connection_id cannot be overridden by caller ─
    it("blocks callers from overriding trait-bound connection_id on reader and operator tools (ST-2)", function()
        local read_res, read_err = funcs.new()
            :with_context({ connection_id = "conn-test-mode" })
            :call("kickside.stripe_connection.traits:list_customers", { connection_id = "conn-live-mode" })
        test.eq(read_err, nil)
        test.is_true(type(read_res) == "table" and read_res.success == false)
        test.is_true(tostring(read_res.error):find("cannot be overridden", 1, true) ~= nil, tostring(read_res.error))

        local refund_res, refund_err = funcs.new()
            :with_context({ connection_id = "conn-test-mode" })
            :call("kickside.stripe_connection.traits:create_refund", {
                connection_id = "conn-live-mode",
                charge = "ch_123",
                confirm = true,
                idempotency_key = "refund-00000001",
            })
        test.eq(refund_err, nil)
        test.is_true(type(refund_res) == "table" and refund_res.success == false)
        test.is_true(tostring(refund_res.error):find("cannot be overridden", 1, true) ~= nil, tostring(refund_res.error))

        local cancel_res, cancel_err = funcs.new()
            :with_context({ connection_id = "conn-test-mode" })
            :call("kickside.stripe_connection.traits:cancel_subscription", {
                connection_id = "conn-live-mode",
                subscription_id = "sub_123",
                confirm = true,
                idempotency_key = "cancel-00000002",
            })
        test.eq(cancel_err, nil)
        test.is_true(type(cancel_res) == "table" and cancel_res.success == false)
        test.is_true(tostring(cancel_res.error):find("cannot be overridden", 1, true) ~= nil, tostring(cancel_res.error))
    end)

    -- ─── Negative auth / unconfigured connection fails closed ──────────
    it("fails closed when no Stripe connection exists in actor scope", function()
        local conn, err = transport.connect("nonexistent-stripe-connection", false)
        test.eq(conn, nil)
        test.is_true(err ~= nil)

        local page, pull_err = pull_core.pull("customers", { config = { connection_id = "nonexistent-stripe-connection" } })
        test.eq(page, nil)
        test.is_true(pull_err ~= nil)
    end)
    -- A Stripe account answering list requests the way the API filters them.
    local function with_stripe(rows: { [string]: { any } }, run: (any) -> ())
        local prev_http = api._http
        local prev_connect = transport.connect
        transport.connect = function(cid: string?, _write: boolean?)
            return { component_id = cid, api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com" }, nil
        end
        local queries: { any } = {}
        api._http = {
            request = function(_method: string, url: string, opts: any)
                local resource = url:match("/v1/([%w_]+)")
                local query: any = opts.query or {}
                queries[#queries + 1] = query
                local listed: { any } = {}
                for _, row in ipairs(rows[resource] or {}) do
                    local wanted = true
                    if resource == "subscriptions" and query.status ~= "all" then wanted = row.status ~= "canceled" end
                    if resource == "prices" then wanted = tostring(row.active) == (query.active or "true") end
                    if wanted then listed[#listed + 1] = row end
                end
                return { status_code = 200, body = json.encode({ object = "list", url = "/v1/" .. resource,
                    has_more = false, data = listed }) }, nil
            end,
        }
        run(queries)
        transport.connect = prev_connect
        api._http = prev_http
    end

    local function listed_ids(read: any, kind: string, field: string): { [string]: boolean }
        local ids: { [string]: boolean } = {}
        local cursor: any = nil
        for _ = 1, 10 do
            local page = read(kind, { cursor = cursor, config = { connection_id = "conn-1" } })
            test.is_true(page.success)
            for _, entry in ipairs(page[field]) do ids[entry.item_key] = true end
            if not page.has_more then return ids end
            cursor = page.next_cursor
        end
        error("listing does not finish")
    end

    it("starts from the beginning on a string cursor saved by an earlier release", function()
        with_stripe({ customers = { { id = "cus_1", object = "customer", created = 100 } } }, function(queries: any)
            for _, read in ipairs({ pull_core.pull, pull_core.pull_keys }) do
                local page = read("customers", { cursor = "cus_0", config = { connection_id = "conn-1" } })
                test.is_true(page.success)
                test.is_nil(queries[#queries].starting_after)
                test.eq(page.next_cursor.complete, true)
            end
        end)
    end)

    it("lists canceled subscriptions in delta and key listing", function()
        with_stripe({ subscriptions = {
            { id = "sub_on", object = "subscription", status = "active", created = 100 },
            { id = "sub_off", object = "subscription", status = "canceled", created = 90 },
        } }, function(queries: any)
            test.is_true(listed_ids(pull_core.pull_keys, "subscriptions", "keys")["stripe:subscriptions:sub_off"])
            test.is_true(listed_ids(pull_core.pull, "subscriptions", "items")["stripe:subscriptions:sub_off"])
            pull_core.pull("subscriptions", { cursor = { starting_after = "sub_on" }, config = {} })
            test.eq(queries[#queries].starting_after, "sub_on")
            test.eq(queries[#queries].status, "all")
        end)
    end)

    it("lists active and inactive prices in delta and key listing", function()
        with_stripe({ prices = {
            { id = "price_on", object = "price", active = true, created = 100 },
            { id = "price_off", object = "price", active = false, created = 90 },
        } }, function(queries: any)
            for _, read in ipairs({ { pull_core.pull_keys, "keys" }, { pull_core.pull, "items" } }) do
                local ids = listed_ids(read[1], "prices", read[2])
                test.is_true(ids["stripe:prices:price_on"])
                test.is_true(ids["stripe:prices:price_off"])
            end
            pull_core.pull("prices", { cursor = { starting_after = "price_on" }, config = {} })
            test.eq(queries[#queries].starting_after, "price_on")
            test.eq(queries[#queries].active, "true")
        end)
    end)

    it("fails the revenue summary key listing when the account read is truncated", function()
        local prev_http = api._http
        local prev_connect = transport.connect
        transport.connect = function(cid: string?, _write: boolean?)
            return { component_id = cid, api_key = TEST_KEY, mode = "test", api_base = "https://api.stripe.com" }, nil
        end
        local n = 0
        api._http = {
            request = function(_method: string, _url: string, _opts: any)
                n = n + 1
                return { status_code = 200, body = json.encode({ object = "list", has_more = true,
                    data = { { id = "ch_" .. tostring(n), currency = "usd", paid = true, status = "succeeded", amount = 100 } } }) }, nil
            end,
        }
        local keys = pull_core.pull_keys("revenue_summary", { config = { connection_id = "conn-1" } })
        local page = pull_core.pull("revenue_summary", { config = { connection_id = "conn-1" } })
        transport.connect = prev_connect
        api._http = prev_http
        test.is_false(keys.success)
        test.eq(keys.error.code, "history_unavailable")
        test.is_false(keys.error.retriable)
        test.is_nil(keys.keys)
        test.is_true(page.success)
        test.is_true(page.items[1].payload.charges_truncated)
    end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

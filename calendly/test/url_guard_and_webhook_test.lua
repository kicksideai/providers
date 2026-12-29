-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Unit tests for strict api.calendly.com URL/URI/SSRF pinning, RFC 3986
-- authority parsing, allowed_invitee_domains, prose-safe redaction, and
-- pure Calendly webhook normalization.

local test = require("test")
local funcs = require("funcs")
local json = require("json")
local url_guard = require("url_guard")

local function define_tests()
    test.describe("calendly url_guard, resource URI validation, redaction, and webhook normalizer", function()
        test.it("enforces strict HTTPS:443 api.calendly.com pinning and RFC 3986 authority parsing", function()
            local ok_u, ok_err = url_guard.validate_api_url("https://api.calendly.com/users/me")
            test.is_nil(ok_err)
            test.eq(ok_u, "https://api.calendly.com/users/me")

            local ok_443, err_443 = url_guard.validate_api_url("https://api.calendly.com" .. ":443" .. "/event_types?count=20")
            test.is_nil(err_443)
            test.eq(ok_443, "https://api.calendly.com/event_types?count=20")

            local bad_urls = {
                "http://api.calendly.com/users/me",
                "https://api.calendly.com" .. ":8443" .. "/users/me",
                "https://api.calendly.com?foo=1",
                "https://api.calendly.com#frag",
                "https://api.calendly.com%2f@evil.com/users/me",
                "https://user:pass@api.calendly.com/users/me",
                "https://api.calendly.com.evil.com/users/me",
                "https://api.calendly.com./users/me",
                "https://api.calendly.com/users/me/../other",
                "https://api.calendly.com/users/%2e%2e/me",
                "https://api.calendly.com/unknown_endpoint",
                "https://169.254.169.254/latest/meta-data",
                "https://100.100.100.200/latest/meta-data",
                "https://[::ffff:100.100.100.200]/users/me",
                "https://[::ffff:6464:64c8]/users/me",
                "https://[fd00:ec2::254]/users/me",
                "https://2130706433/users/me",
                "https://0x7f000001/users/me",
                "https://127.1/users/me",
                "https://0177.0.0.1/users/me",
                "https://metadata.google.internal/computeMetadata/v1/",
            }
            for _, u in ipairs(bad_urls) do
                local v, e = url_guard.validate_api_url(u)
                test.is_nil(v, "should reject " .. u)
                test.not_nil(e, "should error on " .. u)
            end
        end)

        test.it("strictly validates Calendly resource URIs and rejects SSRF or kind confusion", function()
            local org_u, org_id, org_err = url_guard.validate_calendly_uri("https://api.calendly.com/organizations/ORG-123", "organization")
            test.is_nil(org_err)
            test.eq(org_u, "https://api.calendly.com/organizations/ORG-123")
            test.eq(org_id, "ORG-123")

            local inv_u, inv_id, inv_err, ev_id = url_guard.validate_calendly_uri(
                "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-2",
                "invitee"
            )
            test.is_nil(inv_err)
            test.eq(inv_u, "https://api.calendly.com/scheduled_events/EV-1/invitees/INV-2")
            test.eq(inv_id, "INV-2")
            test.eq(ev_id, "EV-1")

            local bad_uris = {
                { "https://evil.com/event_types/ET-1", "event_type" },
                { "http://api.calendly.com/event_types/ET-1", "event_type" },
                { "https://api.calendly.com/users/U-1", "event_type" },
                { "https://api.calendly.com/event_types/ET-1?foo=bar", "event_type" },
                { "https://api.calendly.com/event_types/../users/U-1", "event_type" },
                { "https://api.calendly.com/event_types/ET-1/extra", "event_type" },
                { "https://169.254.169.254/organizations/ORG-1", "organization" },
                { "https://api.calendly.com/scheduled_events/EV-1/invitees/..", "invitee" },
            }
            for _, c in ipairs(bad_uris) do
                local u, _, e = url_guard.validate_calendly_uri(c[1], c[2])
                test.is_nil(u, "should reject " .. c[1])
                test.not_nil(e, "should error on " .. c[1])
            end

            local et_uri, et_uuid, et_err = url_guard.validate_calendly_id_or_uri("ET-abc_123", "event_type")
            test.is_nil(et_err)
            test.eq(et_uri, "https://api.calendly.com/event_types/ET-abc_123")
            test.eq(et_uuid, "ET-abc_123")

            -- Hardened booking_url validation: calendly.com / *.calendly.com HTTPS:443 only
            local b_ok1, b_e1 = url_guard.validate_booking_url("https://calendly.com/d/one-time-xyz")
            test.is_nil(b_e1)
            test.eq(b_ok1, "https://calendly.com/d/one-time-xyz")

            local b_ok2, b_e2 = url_guard.validate_booking_url("https://team.calendly.com" .. ":443" .. "/d/one-time-xyz")
            test.is_nil(b_e2)
            test.not_nil(b_ok2)

            for _, bad_burl in ipairs({
                "https://evil.example/phish",
                "https://notcalendly.com/d/xyz",
                "https://calendly.com.evil.com/d/xyz",
                "http://calendly.com/d/xyz",
                "https://calendly.com" .. ":abc" .. "/d/xyz",
                "https://calendly.com" .. ":99999" .. "/d/xyz",
                "https://calendly.com" .. ":8443" .. "/d/xyz",
                "https://calendly.com%2f@evil.com/d/xyz",
                "https://calendly.com%2e/d/xyz",
                "https://calendly.com/d/../escape",
                "https://169.254.169.254/d/xyz",
            }) do
                local v, e = url_guard.validate_booking_url(bad_burl)
                test.is_nil(v, "booking_url must reject: " .. bad_burl)
                test.not_nil(e, "booking_url must error on: " .. bad_burl)
            end
        end)

        test.it("validates allowed_invitee_domains, timeout_seconds, access_mode, and prose-safe redaction", function()
            local doms, d_err = url_guard.validate_allowed_invitee_domains("Acme.com, partner.org ")
            test.is_nil(d_err)
            test.eq(#doms, 2)
            test.eq(doms[1], "acme.com")
            test.eq(doms[2], "partner.org")
            test.is_true(url_guard.is_invitee_domain_allowed("alice@ACME.com", doms))
            test.is_false(url_guard.is_invitee_domain_allowed("mallory@evil.com", doms))
            test.is_false(url_guard.is_invitee_domain_allowed("spoof@sub.acme.com", doms))

            for _, bad_dom in ipairs({ "*.acme.com", "acme.com,,b.com", ".acme.com", "localhost", "bad domain.com" }) do
                local _, err = url_guard.validate_allowed_invitee_domains(bad_dom)
                test.not_nil(err, "should reject domain list: " .. bad_dom)
            end

            local t_ok, t_err = url_guard.validate_timeout_seconds("30")
            test.is_nil(t_err)
            test.eq(t_ok, 30)
            for _, bad_t in ipairs({ "4", "121", "30.5", "abc", "" }) do
                local _, err = url_guard.validate_timeout_seconds(bad_t)
                test.not_nil(err, "should reject timeout: " .. bad_t)
            end

            -- Prose-safe redaction preserves normal English while stripping tokens, headers, and JWTs
            test.eq(url_guard.redact("Basic scheduling plan works"), "Basic scheduling plan works")
            test.eq(url_guard.redact("Bearer of good news"), "Bearer of good news")
            local sample_wh = "webhook_signing_key=" .. "demo_aaaa_bbbb"
            local red = url_guard.redact(
                "Authorization: Bearer cal_demo_11111111 " .. sample_wh .. " eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiIxIn0.sig999",
                { "custom-secret-val" }
            )
            test.is_true(red:find("cal_demo_11111111", 1, true) == nil)
            test.is_true(red:find("demo_aaaa_bbbb", 1, true) == nil)
            test.is_true(red:find("eyJhbGci", 1, true) == nil)
            test.is_true(red:find("[REDACTED]", 1, true) ~= nil)
            test.is_true(red:find("[REDACTED_JWT]", 1, true) ~= nil)
        end)

        test.it("normalizes Calendly webhook payloads purely and redacts sensitive strings", function()
            local raw_payload = assert(json.encode({
                event = "invitee.created",
                created_at = "2026-04-01T10:00:00.000000Z",
                created_by = "https://api.calendly.com/users/U-1",
                payload = {
                    uri = "https://api.calendly.com/scheduled_events/EV-10/invitees/INV-20",
                    event = "https://api.calendly.com/scheduled_events/EV-10",
                    email = "lead@acme.com",
                    status = "active",
                    timezone = "America/New_York",
                    rescheduled = false,
                    scheduled_event = {
                        uri = "https://api.calendly.com/scheduled_events/EV-10",
                        name = "Basic Discovery Call",
                        event_type = "https://api.calendly.com/event_types/ET-1",
                        start_time = "2026-04-02T15:00:00Z",
                        end_time = "2026-04-02T15:30:00Z",
                    },
                    cancellation = {
                        canceled_by = "Host",
                        canceler_type = "host",
                        reason = "Authorization: Bearer leak_tok_987654",
                    },
                    questions_and_answers = {
                        { question = "Notes", answer = "Secret token inside answer", position = 0 },
                    },
                    tracking = { utm_source = "linkedin", utm_campaign = "q2-demo" },
                },
            }))

            local res, err = funcs.call("kickside.calendly.connection:normalize_webhook_payload", { payload = raw_payload })
            test.is_nil(err)
            test.is_true(res and res.success)
            local wh = res.webhook
            test.eq(wh.provider, "calendly")
            test.eq(wh.event, "invitee.created")
            test.eq(wh.event_uuid, "EV-10")
            test.eq(wh.invitee_uuid, "INV-20")
            test.eq(wh.event_name, "Basic Discovery Call")
            test.eq(wh.email_domain, "acme.com")
            test.eq(wh.questions_count, 1)
            test.eq(wh.tracking.utm_source, "linkedin")
            test.is_true(tostring(wh.cancel_reason):find("leak_tok_987654", 1, true) == nil)
            test.is_true(tostring(wh.cancel_reason):find("[REDACTED]", 1, true) ~= nil)

            local _, bad_err = funcs.call("kickside.calendly.connection:normalize_webhook_payload", {
                payload = '{"event":"unknown.event","payload":{}}',
            })
            test.not_nil(bad_err)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

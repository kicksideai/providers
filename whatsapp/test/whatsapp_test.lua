-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Transport, service, discovery, media non-disclosure, recipient allowlist,
-- fail-closed redirect/JSON/5xx/rate-limit, and deadline tests for kickside/whatsapp.

local test = require("test")
local json = require("json")
local time = require("time")
local api = require("api")
local service = require("service")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local PHONE_ID = "106540352242922"
local WABA_ID = "102290129340398"
local TEST_TOKEN = "wa-test-bearer-secret-token"

local function stub_capacity()
    return capacity_http.new({
        owner = {
            invoke = function(_cid: any, op: any) return op() end,
            record = function() return true, nil end,
        },
    })
end

local function mock_component_with(cfg: { [string]: any })
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            return cfg, nil
        end,
    }
end

local function define_tests()
    test.describe("whatsapp api transport and service", function()
        test.it("probes phone_number_id in test_connection and rejects mismatched phone IDs", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()
            service._component = mock_component_with({
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                api_version = "v22.0",
                access_mode = "read_only",
            })

            local seen_url = ""
            local seen_auth = ""
            local seen_max_body = 0
            api._http = {
                request = function(_method: string, url: string, opts: any)
                    seen_url = url
                    seen_auth = opts.headers["Authorization"]
                    seen_max_body = opts.max_response_body
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"id":"106540352242922","display_phone_number":"+1 555-019-9999","verified_name":"Acme Support","quality_rating":"GREEN"}',
                    }, nil
                end,
            }

            local res, err = service.test_connection("c1")
            test.is_nil(err)
            test.is_true(res.success)
            test.eq(res.details.phone_number_id, PHONE_ID)
            test.eq(res.details.verified_name, "Acme Support")
            test.eq(res.details.quality_rating, "GREEN")
            test.eq(seen_auth, "Bearer " .. TEST_TOKEN)
            test.eq(seen_max_body, 10 * 1024 * 1024)
            test.is_true(seen_url:find("https://graph.facebook.com/v22.0/" .. PHONE_ID, 1, true) == 1)

            -- Mismatched phone_number_id fails closed
            api._http = {
                request = function(_m: string, url: string)
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"id":"999999999999999","display_phone_number":"+1 555-000-0000"}',
                    }, nil
                end,
            }
            local bad_res, bad_err = service.test_connection("c1")
            test.is_nil(bad_err)
            test.is_false(bad_res.success)
            test.is_true(tostring(bad_res.error):find("mismatched phone_number_id", 1, true) ~= nil)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("discovers streaming paginated approved templates and WABA phone numbers with selectable=true", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()
            service._component = mock_component_with({
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                access_mode = "read_write",
            })

            api._http = {
                request = function(_m: string, url: string)
                    if url:find("/message_templates", 1, true) then
                        if url:find("after=cur_p2", 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"data":[{"id":"102","name":"welcome_msg","status":"APPROVED","category":"MARKETING","language":"en_US","components":[]}],"paging":{"cursors":{"after":"cur_end"}}}',
                            }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"data":[{"id":"101","name":"order_update","status":"APPROVED","category":"UTILITY","language":"en_US","components":[]}],"paging":{"cursors":{"after":"cur_p2"},"next":"https://graph.facebook.com/v22.0/next"}}',
                        }, nil
                    elseif url:find("/phone_numbers", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"data":[{"id":"106540352242922","display_phone_number":"+1 555-019-9999","verified_name":"Acme Support","quality_rating":"GREEN"}]}',
                        }, nil
                    end
                    return { status_code = 404, url = url, body = '{}' }, nil
                end,
            }

            -- Page 1 streams Graph template cursor directly without buffering all pages into memory
            local p1, e1 = service.discover_resources("c1", { limit = 1 })
            test.is_nil(e1)
            test.is_true(p1.success)
            test.eq(#p1.resources, 1)
            test.eq(p1.resources[1].type, "whatsapp_template")
            test.eq(p1.resources[1].id, "101")
            test.is_true(p1.resources[1].selectable)
            test.eq(p1.next_cursor, "t:cur_p2")

            -- Page 2 finishes templates and transitions cursor cleanly to phone numbers ("p:")
            local p2, e2 = service.discover_resources("c1", { limit = 1, cursor = p1.next_cursor })
            test.is_nil(e2)
            test.is_true(p2.success)
            test.eq(#p2.resources, 1)
            test.eq(p2.resources[1].type, "whatsapp_template")
            test.eq(p2.resources[1].id, "102")
            test.is_true(p2.resources[1].selectable)
            test.eq(p2.next_cursor, "p:")

            -- Page 3 streams WABA phone numbers and terminates with nil next_cursor
            local p3, e3 = service.discover_resources("c1", { limit = 1, cursor = p2.next_cursor })
            test.is_nil(e3)
            test.is_true(p3.success)
            test.eq(#p3.resources, 1)
            test.eq(p3.resources[1].type, "whatsapp_phone_number")
            test.is_true(p3.resources[1].selectable)
            test.is_nil(p3.next_cursor)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("reads phone profile, templates, and sanitized media metadata without leaking raw download URLs", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()
            service._component = mock_component_with({
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
            })

            api._http = {
                request = function(_m: string, url: string)
                    if url:find("/whatsapp_business_profile", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"data":[{"about":"24/7 Support","email":"help@example.com","vertical":"OTHER"}]}',
                        }, nil
                    elseif url:find("/" .. PHONE_ID, 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"id":"106540352242922","display_phone_number":"+1 555-019-9999","verified_name":"Acme Support","quality_rating":"GREEN"}',
                        }, nil
                    elseif url:find("/99887766", 1, true) then
                        -- Even if upstream injects a sensitive download url, service MUST strip it
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"id":"99887766","messaging_product":"whatsapp","mime_type":"image/jpeg","sha256":"abc123","file_size":4096,"url":"https://lookaside.fbsbx.com/secret-temp-download?access_token=' .. TEST_TOKEN .. '"}',
                        }, nil
                    elseif url:find("/message_templates", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"data":[{"id":"101","name":"order_update","status":"APPROVED","category":"UTILITY","language":"en_US","components":[{"type":"BODY","text":"Order {{1}}"}]}]}',
                        }, nil
                    end
                    return { status_code = 404, url = url, body = '{}' }, nil
                end,
            }

            local prof, pe = service.get_phone_profile("c1")
            test.is_nil(pe)
            test.is_true(prof.success)
            test.eq(prof.phone_number.id, PHONE_ID)
            test.eq(prof.business_profile.about, "24/7 Support")

            local tmpl, te = service.get_template("c1", { name = "order_update", language = "en_US" })
            test.is_nil(te)
            test.is_true(tmpl.success)
            test.eq(tmpl.template.id, "101")

            local media, me = service.get_media_metadata("c1", { media_id = "99887766" })
            test.is_nil(me)
            test.is_true(media.success)
            test.eq(media.media.id, "99887766")
            test.eq(media.media.mime_type, "image/jpeg")
            test.eq(media.media.file_size, 4096)
            test.is_nil(media.media.url)
            local encoded = json.encode(media)
            test.is_true(tostring(encoded):find("lookaside.fbsbx.com", 1, true) == nil)
            test.is_true(tostring(encoded):find(TEST_TOKEN, 1, true) == nil)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("enforces E.164 allowlists, body bounds, media URL SSRF guards, and read_write on outbound writes", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()
            service._component = mock_component_with({
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                access_mode = "read_write",
                allowed_recipient_prefixes = "+1415, 447700900",
            })

            local sent_bodies: { any } = {}
            api._http = {
                request = function(_m: string, url: string, opts: any)
                    sent_bodies[#sent_bodies + 1] = json.decode(opts.body)
                    local decoded = sent_bodies[#sent_bodies]
                    if decoded.status == "read" then
                        return { status_code = 200, url = url, body = '{"success":true}' }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"messaging_product":"whatsapp","messages":[{"id":"wamid.sent123"}]}',
                    }, nil
                end,
            }

            -- Allowed recipient text send
            local t_res, t_err = service.send_text("c1", {
                to = "+14155550199",
                body = "Your order shipped!",
                reply_to_wamid = "wamid.in1",
                confirm = true,
            })
            test.is_nil(t_err)
            test.is_true(t_res.success)
            test.eq(t_res.to, "14155550199")
            test.eq(t_res.wamid, "wamid.sent123")
            test.eq(sent_bodies[1].context.message_id, "wamid.in1")

            -- Disallowed prefix refused with PERMISSION_DENIED
            local _, dis_err = service.send_text("c1", {
                to = "+12125550199",
                body = "Blocked",
                confirm = true,
            })
            test.not_nil(dis_err)
            test.is_true(errors.is(dis_err, errors.PERMISSION_DENIED))

            -- Over-length body (> 4096 chars) rejected
            local _, long_err = service.send_text("c1", {
                to = "14155550199",
                body = string.rep("a", 4097),
                confirm = true,
            })
            test.not_nil(long_err)
            test.is_true(errors.is(long_err, errors.INVALID))

            -- Template send with validated components
            local tm_res, tm_err = service.send_template("c1", {
                to = "447700900123",
                template_name = "order_update",
                language_code = "en_US",
                components = {
                    { type = "body", parameters = { { type = "text", text = "#1042" } } },
                },
                confirm = true,
            })
            test.is_nil(tm_err)
            test.is_true(tm_res.success)
            test.eq(tm_res.template_name, "order_update")

            -- Template with SSRF private link rejected
            local _, tm_ssrf = service.send_template("c1", {
                to = "447700900123",
                template_name = "invoice_pdf",
                language_code = "en_US",
                components = {
                    { type = "header", parameters = { { type = "document", document = { link = "https://169.254.169.254/latest/meta-data" } } } },
                },
                confirm = true,
            })
            test.not_nil(tm_ssrf)
            test.is_true(errors.is(tm_ssrf, errors.INVALID))

            -- Template document.filename traversal/control characters rejected consistently with send_media
            local _, tm_bad_fn = service.send_template("c1", {
                to = "447700900123",
                template_name = "invoice_pdf",
                language_code = "en_US",
                components = {
                    { type = "header", parameters = { { type = "document", document = { id = "12345", filename = "../secret.pdf" } } } },
                },
                confirm = true,
            })
            test.not_nil(tm_bad_fn)
            test.is_true(errors.is(tm_bad_fn, errors.INVALID))

            -- Media send with public HTTPS link accepted; private link, XOR, & non-string media_id rejected
            local md_res, md_err = service.send_media("c1", {
                to = "14155550199",
                media_type = "document",
                link = "https://cdn.example.com/files/report.pdf",
                filename = "report.pdf",
                caption = "Monthly report",
                confirm = true,
            })
            test.is_nil(md_err)
            test.is_true(md_res.success)

            local _, md_ssrf = service.send_media("c1", {
                to = "14155550199",
                media_type = "image",
                link = "https://10.0.0.5/internal.png",
                confirm = true,
            })
            test.not_nil(md_ssrf)
            test.is_true(errors.is(md_ssrf, errors.INVALID))

            local _, md_xor = service.send_media("c1", {
                to = "14155550199",
                media_type = "image",
                media_id = "12345",
                link = "https://cdn.example.com/a.png",
                confirm = true,
            })
            test.not_nil(md_xor)
            test.is_true(errors.is(md_xor, errors.INVALID))

            -- Non-string media_id alongside link MUST fail instead of being silently dropped
            local _, md_non_str = service.send_media("c1", {
                to = "14155550199",
                media_type = "image",
                media_id = 12345,
                link = "https://cdn.example.com/a.png",
                confirm = true,
            })
            test.not_nil(md_non_str)
            test.is_true(errors.is(md_non_str, errors.INVALID))

            -- Non-string template_id in get_template rejected cleanly
            local _, gt_non_str = service.get_template("c1", { template_id = 101, name = "order_update" })
            test.not_nil(gt_non_str)
            test.is_true(errors.is(gt_non_str, errors.INVALID))

            -- Mark read
            local mr_res, mr_err = service.mark_read("c1", { wamid = "wamid.in1", confirm = true })
            test.is_nil(mr_err)
            test.is_true(mr_res.success)
            test.eq(mr_res.status, "read")

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("sends coupon_code parameters and reports a write that may have happened as non-retryable", function()
            local saved_http, saved_cap, saved_cmp, saved_ep = api._http, api._capacity, service._component, url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()
            local cfg = {
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                access_mode = "read_write",
            }
            service._component = mock_component_with(cfg)
            local sent: any = nil
            api._http = {
                request = function(_m: string, url: string, opts: any)
                    sent = json.decode(opts.body)
                    return { status_code = 200, url = url, body = '{"messaging_product":"whatsapp","messages":[{"id":"wamid.c1"}]}' }, nil
                end,
            }
            local coupon, coupon_err = service.send_template("c1", {
                to = "447700900123",
                template_name = "coupon_offer",
                language_code = "en_US",
                components = {
                    { type = "button", sub_type = "copy_code", index = 0, parameters = { { type = "coupon_code", coupon_code = "25OFF" } } },
                },
                confirm = true,
            })

            api._http = {
                request = function()
                    return nil, errors.new({ kind = errors.TIMEOUT, message = "request timed out" })
                end,
            }
            local _, post_err = api.send_message(cfg, { type = "text" })
            local _, get_err = api.get_phone_number(cfg)

            local replies = { { status_code = 502, body = "" }, { status_code = 200, body = "" }, { status_code = 200, body = "{}" } }
            local results: { any } = {}
            for _, reply in ipairs(replies) do
                api._http = {
                    request = function(_m: string, url: string)
                        return { status_code = reply.status_code, url = url, body = reply.body }, nil
                    end,
                }
                results[#results + 1] = service.send_text("c1", { to = "447700900123", body = "hi", confirm = true })
            end
            api._http, api._capacity, service._component, url_guard._endpoints = saved_http, saved_cap, saved_cmp, saved_ep

            test.is_nil(coupon_err)
            test.is_true(coupon.success)
            test.eq(sent.template.components[1].parameters[1].coupon_code, "25OFF")
            test.eq(post_err:retryable(), false)
            test.eq(get_err:retryable(), true)
            for _, res in ipairs(results) do
                test.eq(res.retryable, false)
            end
        end)

        test.it("fails closed on redirects, cross-origin response.url, malformed 2xx JSON, 5xx bodies, Meta rate limits, and elapsed deadlines", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            local conn = {
                component_id = "c1",
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                app_secret = "app-secret-999",
                api_version = "v22.0",
                timeout_seconds = 30,
            }

            -- Cross-origin redirect refused
            api._http = {
                request = function()
                    return { status_code = 200, url = "https://evil.example.com/v22.0/123", body = '{}' }, nil
                end,
            }
            local _, x_err = api.get_phone_number(conn)
            test.is_true(errors.is(x_err, errors.PERMISSION_DENIED))

            -- Same-origin path escape outside /v<major>.<minor>/ refused
            api._http = {
                request = function()
                    return { status_code = 200, url = "https://graph.facebook.com/me", body = '{}' }, nil
                end,
            }
            local _, esc_err = api.get_phone_number(conn)
            test.is_true(errors.is(esc_err, errors.PERMISSION_DENIED))

            -- Missing response.url refused
            api._http = {
                request = function()
                    return { status_code = 200, body = '{}' }, nil
                end,
            }
            local _, m_err = api.get_phone_number(conn)
            test.is_true(errors.is(m_err, errors.PERMISSION_DENIED))

            -- 302 redirect refused
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 302, url = url, body = '' }, nil
                end,
            }
            local _, r_err = api.get_phone_number(conn)
            test.is_true(errors.is(r_err, errors.PERMISSION_DENIED))

            -- Malformed 2xx JSON fails closed
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 200, url = url, body = '<html>not json</html>' }, nil
                end,
            }
            local mal, mal_err = api.get_phone_number(conn)
            test.is_nil(mal_err)
            test.is_false(mal.success)
            test.eq(mal.error_kind, "invalid_response")

            -- 5xx completely suppresses raw body
            api._http = {
                request = function(_m: string, url: string)
                    return { status_code = 502, url = url, body = "SECRET_INTERNAL_TRACE " .. TEST_TOKEN }, nil
                end,
            }
            local e5, e5_err = api.get_phone_number(conn)
            test.is_nil(e5_err)
            test.is_false(e5.success)
            test.is_true(tostring(e5.error):find("SECRET_INTERNAL_TRACE", 1, true) == nil)
            test.is_true(tostring(e5.details):find(TEST_TOKEN, 1, true) == nil)

            -- Meta 429 + invalid Retry-After safely pcall-guarded (never crashes)
            api._http = {
                request = function(_m: string, url: string)
                    return {
                        status_code = 429,
                        url = url,
                        headers = { ["Retry-After"] = "not-a-valid-date-or-number" },
                        body = '{"error":{"message":"Rate limit hit ' .. TEST_TOKEN .. '","code":130429}}',
                    }, nil
                end,
            }
            local rl, rl_err = api.get_phone_number(conn)
            test.is_nil(rl_err)
            test.is_false(rl.success)
            test.eq(rl.error_kind, "rate_limited")
            test.eq(rl.retry_after_ms, 1000)
            test.is_true(tostring(rl.error):find(TEST_TOKEN, 1, true) == nil)

            -- Elapsed conn.deadline refused without HTTP call
            local past = time.now():add(-60 * time.SECOND):format(time.RFC3339)
            local conn_expired = {
                component_id = "c1",
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                deadline = past,
            }
            local _, dl_err = api.get_phone_number(conn_expired)
            test.not_nil(dl_err)
            test.is_true(errors.is(dl_err, errors.UNAVAILABLE))

            api._http = saved_http
            api._capacity = saved_cap
            url_guard._endpoints = saved_ep
        end)
    end)
end

return { run = test.run_cases(define_tests) }

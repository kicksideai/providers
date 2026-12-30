-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for kickside.whatsapp.client:webhook: constant-time X-Hub-Signature-256
-- HMAC-SHA256 verification, Meta GET subscribe challenge handshake, and defensive
-- webhook payload normalization for inbound messages and delivery status updates.

local test = require("test")
local crypto = require("crypto")
local webhook = require("webhook")

local function define_tests()
    test.describe("whatsapp webhook verification and normalization", function()
        test.it("verifies Meta X-Hub-Signature-256 HMAC-SHA256 in constant time", function()
            local app_secret = "meta-test-app-secret-value"
            local body = '{"object":"whatsapp_business_account","entry":[]}'
            local digest = crypto.hmac.sha256(app_secret, body)
            test.eq(#digest, 64)

            local ok1, err1 = webhook.verify_signature(body, "sha256=" .. digest, app_secret)
            test.is_true(ok1, tostring(err1))
            test.is_nil(err1)

            -- Uppercase hex also accepted
            local ok_up, err_up = webhook.verify_signature(body, "sha256=" .. string.upper(digest), app_secret)
            test.is_true(ok_up, tostring(err_up))

            -- Tampered body rejected
            local ok_tamp, err_tamp = webhook.verify_signature(body .. " ", "sha256=" .. digest, app_secret)
            test.is_false(ok_tamp)
            test.not_nil(err_tamp)

            -- Wrong secret rejected
            local ok_ws, err_ws = webhook.verify_signature(body, "sha256=" .. digest, "wrong-secret")
            test.is_false(ok_ws)
            test.not_nil(err_ws)

            -- Malformed headers rejected (sha1, missing prefix, short hex, empty)
            for _, bad_sig in ipairs({ "", digest, "sha1=" .. digest, "sha256=deadbeef", "sha256=" .. string.rep("z", 64) }) do
                local ok_b, err_b = webhook.verify_signature(body, bad_sig, app_secret)
                test.is_false(ok_b, "expected reject for " .. bad_sig)
                test.not_nil(err_b)
            end

            -- Constant-time equality checks
            test.is_true(webhook.constant_time_eq("abc123", "abc123"))
            test.is_false(webhook.constant_time_eq("abc123", "abc124"))
            test.is_false(webhook.constant_time_eq("abc123", "abc12"))
            test.is_false(webhook.constant_time_eq(nil, "abc"))
        end)

        test.it("verifies Meta GET webhook challenge handshake in constant time", function()
            local expected = "verify-token-demo-98765"
            local ch, err = webhook.verify_challenge("subscribe", expected, "1158201444", expected)
            test.is_nil(err)
            test.eq(ch, "1158201444")

            local bad_mode, e_mode = webhook.verify_challenge("unsubscribe", expected, "1158201444", expected)
            test.is_nil(bad_mode)
            test.not_nil(e_mode)

            local bad_tok, e_tok = webhook.verify_challenge("subscribe", "wrong-token", "1158201444", expected)
            test.is_nil(bad_tok)
            test.not_nil(e_tok)

            local bad_ch, e_ch = webhook.verify_challenge("subscribe", expected, "line1\nline2", expected)
            test.is_nil(bad_ch)
            test.not_nil(e_ch)

            local empty_exp, e_exp = webhook.verify_challenge("subscribe", expected, "1158201444", "")
            test.is_nil(empty_exp)
            test.not_nil(e_exp)
        end)

        test.it("normalizes inbound messages and delivery statuses while safely guarding malformed inputs", function()
            local payload = {
                object = "whatsapp_business_account",
                entry = {
                    {
                        id = "102290129340398",
                        changes = {
                            {
                                field = "messages",
                                value = {
                                    messaging_product = "whatsapp",
                                    metadata = {
                                        display_phone_number = "+1 555-019-9999",
                                        phone_number_id = "106540352242922",
                                    },
                                    contacts = {
                                        { wa_id = "14155550199", profile = { name = "Alice Example" } },
                                        "malformed-contact-string",
                                    },
                                    messages = {
                                        {
                                            id = "wamid.text1",
                                            from = "14155550199",
                                            timestamp = "1735488000",
                                            type = "text",
                                            text = { body = "Hello WhatsApp!" },
                                            context = { id = "wamid.prev0" },
                                        },
                                        {
                                            id = "wamid.img1",
                                            from = "14155550199",
                                            timestamp = "1735488010",
                                            type = "image",
                                            image = { id = "99887766", mime_type = "image/jpeg", caption = "Receipt photo" },
                                        },
                                        {
                                            id = "wamid.doc1",
                                            from = "14155550199",
                                            timestamp = "1735488020",
                                            type = "document",
                                            document = { id = "55443322", mime_type = "application/pdf", filename = "invoice.pdf", caption = "Q4 Invoice" },
                                        },
                                        {
                                            id = "wamid.inter1",
                                            from = "14155550199",
                                            timestamp = "1735488030",
                                            type = "interactive",
                                            interactive = { type = "button_reply", button_reply = { id = "btn_yes", title = "Confirm" } },
                                        },
                                        "malformed-message-entry",
                                        { from = "14155550199" }, -- missing id -> skipped safely
                                    },
                                    statuses = {
                                        {
                                            id = "wamid.out1",
                                            recipient_id = "14155550199",
                                            status = "delivered",
                                            timestamp = "1735488040",
                                            conversation = { id = "conv_123" },
                                            pricing = { category = "utility" },
                                        },
                                        {
                                            id = "wamid.out2",
                                            recipient_id = "14155550199",
                                            status = "failed",
                                            timestamp = "1735488050",
                                            errors = {
                                                { code = 131047, title = "Re-engagement message", error_data = { details = "More than 24 hours have passed" } },
                                            },
                                        },
                                        42, -- malformed status -> skipped safely
                                    },
                                },
                            },
                            { field = "account_alerts", value = {} }, -- non-messages field ignored
                            "malformed-change",
                        },
                    },
                },
            }

            local res = webhook.normalize_webhook_payload(payload)
            test.is_true(res.success)
            test.eq(res.messages_count, 4)
            test.eq(res.statuses_count, 2)

            local m1 = res.messages[1]
            test.eq(m1.wamid, "wamid.text1")
            test.eq(m1.from, "14155550199")
            test.eq(m1.contact_name, "Alice Example")
            test.eq(m1.phone_number_id, "106540352242922")
            test.eq(m1.type, "text")
            test.eq(m1.text, "Hello WhatsApp!")
            test.eq(m1.reply_to_wamid, "wamid.prev0")

            local m2 = res.messages[2]
            test.eq(m2.type, "image")
            test.eq(m2.media_id, "99887766")
            test.eq(m2.caption, "Receipt photo")

            local m3 = res.messages[3]
            test.eq(m3.type, "document")
            test.eq(m3.media_id, "55443322")
            test.eq(m3.filename, "invoice.pdf")
            test.eq(m3.caption, "Q4 Invoice")

            local m4 = res.messages[4]
            test.eq(m4.type, "interactive")
            test.eq(m4.text, "Confirm")

            local s1 = res.statuses[1]
            test.eq(s1.wamid, "wamid.out1")
            test.eq(s1.status, "delivered")
            test.eq(s1.conversation_id, "conv_123")
            test.eq(s1.pricing_category, "utility")

            local s2 = res.statuses[2]
            test.eq(s2.wamid, "wamid.out2")
            test.eq(s2.status, "failed")
            test.eq(#s2.errors, 1)
            test.eq(s2.errors[1].code, 131047)

            -- Malformed top-level payloads fail cleanly without throwing
            local bad1 = webhook.normalize_webhook_payload("not-a-table")
            test.is_false(bad1.success)
            local bad2 = webhook.normalize_webhook_payload({ object = "instagram", entry = {} })
            test.is_false(bad2.success)
        end)
        test.it("delivers messages whose sender is given by a business-scoped user id", function()
            local result = webhook.normalize_webhook_payload({
                object = "whatsapp_business_account",
                entry = { { id = "102290129340398", changes = { {
                    field = "messages",
                    value = {
                        messaging_product = "whatsapp",
                        metadata = { display_phone_number = "15550783881", phone_number_id = "106540352242922" },
                        contacts = { {
                            profile = { name = "Sheena Nelson", username = "realsheenanelson" },
                            user_id = "US.13491208655302741918",
                        } },
                        messages = { {
                            from_user_id = "US.13491208655302741918",
                            id = "wamid.bsuid1",
                            timestamp = "1749416383",
                            type = "text",
                            text = { body = "Does it come in another color?" },
                        } },
                    },
                } } } },
            })
            test.eq(result.messages_count, 1)
            test.eq(result.messages[1].from_user_id, "US.13491208655302741918")
            test.eq(result.messages[1].contact_name, "Sheena Nelson")
            test.is_nil(result.messages[1].from)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

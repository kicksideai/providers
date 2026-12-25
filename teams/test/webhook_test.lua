-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for Bot Framework JWT claim checks, tenant allowlisting, constant-time
-- comparison, mention stripping, DM/channel normalization, and dedup.

local test = require("test")
local json = require("json")
local base64 = require("base64")
local time = require("time")
local webhook = require("webhook")

local function b64url(s: string): string
    local enc = base64.encode(s) :: string
    return (enc:gsub("%+", "-"):gsub("/", "_"):gsub("=+$", ""))
end

local function make_jwt(claims: any): string
    return b64url(json.encode({ alg = "RS256", typ = "JWT" }))
        .. "." .. b64url(json.encode(claims))
        .. "." .. b64url("sig-placeholder")
end

local function define_tests()
    test.describe("teams webhook verification & normalization", function()
        test.it("validates Bot Framework JWT claims and rejects bad issuer, audience, expiry, or serviceurl", function()
            local now = time.now():unix()
            local good = make_jwt({
                iss = "https://api.botframework.com",
                aud = "app-123",
                exp = now + 600,
                nbf = now - 10,
                serviceurl = "https://smba.trafficmanager.net/amer/",
            })
            local claims, err = webhook.validate_bearer_claims("Bearer " .. good, "app-123", now)
            test.is_nil(err)
            test.eq(claims.aud, "app-123")

            local _, miss = webhook.validate_bearer_claims(nil, "app-123", now)
            test.not_nil(miss)

            local bad_iss = make_jwt({ iss = "https://evil.example", aud = "app-123", exp = now + 600 })
            local _, ie = webhook.validate_bearer_claims("Bearer " .. bad_iss, "app-123", now)
            test.not_nil(ie)

            local bad_aud = make_jwt({ iss = "https://api.botframework.com", aud = "other-app", exp = now + 600 })
            local _, ae = webhook.validate_bearer_claims("Bearer " .. bad_aud, "app-123", now)
            test.not_nil(ae)

            local expired = make_jwt({ iss = "https://api.botframework.com", aud = "app-123", exp = now - 5 })
            local _, ee = webhook.validate_bearer_claims("Bearer " .. expired, "app-123", now)
            test.not_nil(ee)

            local bad_svc = make_jwt({ iss = "https://api.botframework.com", aud = "app-123", exp = now + 600, serviceurl = "https://169.254.169.254" })
            local _, se = webhook.validate_bearer_claims("Bearer " .. bad_svc, "app-123", now)
            test.not_nil(se)
        end)

        test.it("supports constant-time shared secret comparison", function()
            test.is_true(webhook.constant_time_eq("secret-abc", "secret-abc"))
            test.is_false(webhook.constant_time_eq("secret-abc", "secret-abd"))
            test.is_false(webhook.constant_time_eq("secret-abc", "short"))
        end)

        test.it("normalizes channel @mentions, DMs, thread replies, ignores bot-self & duplicates", function()
            webhook.reset_dedup()
            local ch_act = {
                type = "message",
                id = "act-1",
                serviceUrl = "https://smba.trafficmanager.net/amer/",
                from = { id = "user-1", name = "Alice" },
                recipient = { id = "bot-1", name = "KickSide" },
                conversation = { id = "19:chan@thread.tacv2", conversationType = "channel", tenantId = "t-1" },
                replyToId = "root-99",
                text = "<at>KickSide</at> summarize the Q4 report",
                entities = {
                    { type = "mention", text = "<at>KickSide</at>", mentioned = { id = "bot-1" } },
                },
            }
            local env, is_dm, err = webhook.normalize_activity(ch_act, { component_id = "conn-1", allowed_tenants = "t-1, t-2" })
            test.is_nil(err)
            test.is_false(is_dm)
            test.eq(env.provider, "teams")
            test.eq(env.text, "summarize the Q4 report")
            test.eq(env.thread_ts, "root-99")
            test.eq(env.external_display_name, "Alice")

            -- duplicate ignored
            local dup, _, d_err = webhook.normalize_activity(ch_act, { component_id = "conn-1" })
            test.is_nil(d_err)
            test.is_true(dup.ignored)
            test.eq(dup.reason, "duplicate_activity")

            -- DM recognized
            local dm_act = {
                type = "message",
                id = "act-2",
                serviceUrl = "https://smba.trafficmanager.net/emea",
                from = { id = "user-2", name = "Bob" },
                recipient = { id = "bot-1" },
                conversation = { id = "a:dm-1", conversationType = "personal", tenantId = "t-1" },
                text = "hello bot",
            }
            local dm_env, dm_flag, dm_err = webhook.normalize_activity(dm_act, { component_id = "conn-1", allowed_tenants = "t-1" })
            test.is_nil(dm_err)
            test.is_true(dm_flag)
            test.eq(dm_env.text, "hello bot")

            -- disallowed tenant rejected
            local bad_t = {
                type = "message",
                id = "act-3",
                serviceUrl = "https://smba.trafficmanager.net/amer",
                from = { id = "user-3" },
                recipient = { id = "bot-1" },
                conversation = { id = "a:dm-2", conversationType = "personal", tenantId = "evil-tenant" },
                text = "hi",
            }
            local _, _, bt_err = webhook.normalize_activity(bad_t, { allowed_tenants = "t-1" })
            test.not_nil(bt_err)
            test.eq(bt_err:kind(), errors.PERMISSION_DENIED)

            -- bot self message ignored
            local self_act = {
                type = "message",
                id = "act-4",
                serviceUrl = "https://smba.trafficmanager.net/amer",
                from = { id = "bot-1" },
                recipient = { id = "bot-1" },
                conversation = { id = "19:chan@thread.tacv2" },
                text = "echo",
            }
            local self_env, _, s_err = webhook.normalize_activity(self_act, {})
            test.is_nil(s_err)
            test.is_true(self_env.ignored)
            test.eq(self_env.reason, "bot_self")

            -- non-message activity ignored
            local typing = { type = "typing", id = "act-5" }
            local ty_env, _, ty_err = webhook.normalize_activity(typing, {})
            test.is_nil(ty_err)
            test.is_true(ty_env.ignored)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

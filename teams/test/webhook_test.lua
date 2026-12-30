-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for Bot Framework RS256 JWKS cryptographic verification, mandatory
-- audience enforcement, tenant allowlisting, constant-time secret comparison,
-- mention stripping, DM/channel normalization, and dedup.

local test = require("test")
local json = require("json")
local base64 = require("base64")
local crypto = require("crypto")
local time = require("time")
local registry = require("registry")
local security = require("security")
local webhook = require("webhook")
local jwk = require("jwk")

-- Throwaway RSA-2048 test keypair fixture (never used in production).
local PEM_BEGIN = "-----BEGIN " .. "RSA PRIVATE KEY-----"
local PEM_END = "-----END " .. "RSA PRIVATE KEY-----"
local TEST_PRIVATE_PEM = table.concat({
    PEM_BEGIN,
    "MIIEowIBAAKCAQEAtScB7idg2HV7z8lzxgUkVC7krsc6spvTfby2y1pLbB/GROiX",
    "FMX/ZrTiCfy69h7PhP+uXbzw7+aDnK5SyQ8gwvWnxQt3vUQ1cTLqZmgSzsjxjfM3",
    "BjnNfZaFd1oXIp0cPsJJBzLj7Kzohm/vW/Vf5DrfoUU1HvFDwyvnK6/6eVJhUbQa",
    "frtMNsyRfSgRyNr6pMc0y9xkRCao+NnesVunjEs021ZOWXAM09ZJo8tB+f75DXTR",
    "9RdosiiZecqrsp4R9FYQfpcemb8ruTFnta4OaHq0HCy1zsTN2XeVn67FB2bm3lAI",
    "k2ijhiPiGN5+9J1ps2YfKO8ktaeNOYDgeWizFQIDAQABAoIBABe7losm6Y8yRRhB",
    "4kMNJWdKBXfIbi48MAcHFEOr/rmZqBYbCsAT+JPyGrMIQ04/VxyriqKJQF+Nqax7",
    "QilJLBeeq24rRHKtXvsHmqHz/JLOzKa2OH0+UWeksrOiP+mu/6ZROdQRnL7DIGuM",
    "eqVnjjqOZAHy2TTGkwQc2lpk4cHHCn6fzJgV8Y6/NJeoP/U2GFgKwpG0eLzbxB4o",
    "VIs2trWpT9T2wYSQOqElyf+KSQWUEaQAIO4178H0fVkuBuqX7vJNedkEDUCKYSMQ",
    "tkO/hujVetZnQMewFM5kLisIkaNebw8BZ+qIDtQW37ZkCjiX/GTH4Y73lGGsTtgL",
    "1BYFKkECgYEA7MusQbsUI5OG7uTzbb5YdjAlfvQcaWdzNE6lCP4LgN/v5uVVB020",
    "dLmC02ap8OOzmax89zqcgLVAZyl6K+lJxt2cVa/H4kiLFiTm7oY1hXX0JTw5Stqc",
    "HPybgpjmSj6h3cY2UDKICSOepLkOID181b0+U7MDPTwHRrvbkHd3mpkCgYEAw9gT",
    "UcLNVXXejRnwjXTkRHdmxpXinObxUxgnhBPwYmnOh1GVB/m7Qqs4HcPUjbyik+mX",
    "hWKOhqv6pMHfUJlcHmrahdcKrkGXQwkOBswwmWUgaxlfrJSaVavfVl/Z7oggYQIk",
    "XesqJfqXQScrxHz63HN+Xskxg50lawjdx7GFRd0CgYEAqlA/wDMvY/s7BN5Vm+xZ",
    "MgClJ2+qc8F9YfTizNn0KihnI3p1MsCX95BqYWSo/GK6DeC7LRLR99zlyo1Rmv27",
    "G7bPN+4rZTzqFO5Lzulm22wgQxvS1VzxBgRGUaNpl6L+x0VGUV5W68Pb2fxkBZpU",
    "DGOFzaumu8dOMHjzji/vLZkCgYAqz3L5rnGgOtHZWlBBO8oiRU+MHXuZ/MnH9kG9",
    "F3a2rJZe8jB3u9l5a2Aq8YHnMdMALlHW8IJjYfi6Rz7/qWZ/p6/5Ddbh3KiqGLKe",
    "Pchp37dEchl96kYKcDWz9eP3xn39drBob12ZS7wAnAVvQDq+Mejv418VfCaPzTJd",
    "0qplaQKBgFJ1u3pOfOF4BerC27JAsRhniSWsABmQpU/l5wSlIT3CQHpMkn1LbW6C",
    "sJ85AaokrwY8XS3+n5fZmikwDUMCo283+UoJtPMlDjsWGTl/3TjfGzSZRbtjsQZ9",
    "yRFcSrnL3d3IDakZ+nPQ+Q8dOkN4aDGsdm7itTSpghSvr3pnspRK",
    PEM_END,
}, "\n")

local TEST_RSA_N = "tScB7idg2HV7z8lzxgUkVC7krsc6spvTfby2y1pLbB_GROiXFMX_ZrTiCfy69h7PhP-uXbzw7-aDnK5SyQ8gwvWnxQt3vUQ1cTLqZmgSzsjxjfM3BjnNfZaFd1oXIp0cPsJJBzLj7Kzohm_vW_Vf5DrfoUU1HvFDwyvnK6_6eVJhUbQafrtMNsyRfSgRyNr6pMc0y9xkRCao-NnesVunjEs021ZOWXAM09ZJo8tB-f75DXTR9RdosiiZecqrsp4R9FYQfpcemb8ruTFnta4OaHq0HCy1zsTN2XeVn67FB2bm3lAIk2ijhiPiGN5-9J1ps2YfKO8ktaeNOYDgeWizFQ"

local function b64url(s: string): string
    local enc = base64.encode(s) :: string
    return (enc:gsub("%+", "-"):gsub("/", "_"):gsub("=+$", ""))
end

local function make_unsigned_jwt(claims: any, alg: string?): string
    return b64url(json.encode({ alg = alg or "RS256", typ = "JWT", kid = "test-kid-1" }))
        .. "." .. b64url(json.encode(claims))
        .. "." .. b64url("forged-signature-bytes")
end

local function sign_rs256_jwt(claims: any, kid: string?): string
    local payload: { [string]: any } = {}
    for k, v in pairs(claims) do payload[k] = v end
    if kid ~= "" then
        payload._header = { alg = "RS256", typ = "JWT", kid = kid or "test-kid-1" }
    end
    local tok, err = crypto.jwt.encode(payload, TEST_PRIVATE_PEM, "RS256")
    assert(not err and type(tok) == "string", "jwt encode failed: " .. tostring(err))
    return tok :: string
end

local function with_jwks(keys: { any }, fn: () -> ())
    local orig = webhook._jwk._http
    webhook._jwk.clear_cache()
    webhook._jwk._http = {
        request = function(_method: string, _url: string, _opts: any)
            return { status_code = 200, body = json.encode({ keys = keys }) }, nil
        end,
    }
    local ok, err = pcall(fn)
    webhook._jwk._http = orig
    webhook._jwk.clear_cache()
    if not ok then error(err) end
end

local function define_tests()
    test.describe("teams webhook verification & normalization", function()
        test.it("verifies RS256 JWKS signatures and rejects forged, unsigned, alg=none, wrong-aud, or untrusted JWTs", function()
            local now = time.now():unix()
            local jwks_keys = {
                { kty = "RSA", use = "sig", alg = "RS256", kid = "test-kid-1", n = TEST_RSA_N, e = "AQAB" },
            }
            with_jwks(jwks_keys, function()
                local good = sign_rs256_jwt({
                    iss = "https://api.botframework.com",
                    aud = "app-123",
                    exp = now + 600,
                    nbf = now - 10,
                    serviceurl = "https://smba.trafficmanager.net/amer/",
                })
                local claims, matched, err = webhook.verify_bearer_token("Bearer " .. good, { ["app-123"] = { component_id = "conn-1" } }, {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.is_nil(err, tostring(err))
                test.eq(claims.aud, "app-123")
                test.eq(matched.component_id, "conn-1")

                -- Forged / unsigned JWT with valid iss/aud/exp MUST be rejected
                local forged = make_unsigned_jwt({
                    iss = "https://api.botframework.com",
                    aud = "app-123",
                    exp = now + 600,
                    serviceurl = "https://smba.trafficmanager.net/amer",
                })
                local c_forged, _, e_forged = webhook.verify_bearer_token("Bearer " .. forged, "app-123", {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.is_nil(c_forged)
                test.not_nil(e_forged)
                test.eq(e_forged:details().code, "unauthenticated")

                -- alg=none token MUST be rejected
                local none_tok = make_unsigned_jwt({
                    iss = "https://api.botframework.com",
                    aud = "app-123",
                    exp = now + 600,
                }, "none")
                local _, _, e_none = webhook.verify_bearer_token("Bearer " .. none_tok, "app-123", {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.not_nil(e_none)
                test.eq(e_none:details().code, "unauthenticated")

                -- Tampered RS256 signature MUST be rejected
                local tampered = good .. "x"
                local _, _, e_tamp = webhook.verify_bearer_token("Bearer " .. tampered, "app-123", {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.not_nil(e_tamp)
                test.eq(e_tamp:details().code, "unauthenticated")

                -- Missing expected_app_id MUST fail closed (mandatory aud check)
                local _, _, e_no_aud = webhook.verify_bearer_token("Bearer " .. good, nil, {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.not_nil(e_no_aud)
                test.eq(e_no_aud:kind(), errors.PERMISSION_DENIED)

                -- Missing Authorization header
                local _, _, miss = webhook.verify_bearer_token(nil, "app-123", { now_unix = now })
                test.not_nil(miss)

                -- Valid signature with untrusted issuer -> PERMISSION_DENIED
                local bad_iss = sign_rs256_jwt({ iss = "https://evil.example", aud = "app-123", exp = now + 600 })
                local _, _, ie = webhook.verify_bearer_token("Bearer " .. bad_iss, "app-123", {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.not_nil(ie)
                test.eq(ie:kind(), errors.PERMISSION_DENIED)

                -- Valid signature with wrong audience -> PERMISSION_DENIED
                local bad_aud = sign_rs256_jwt({ iss = "https://api.botframework.com", aud = "other-app", exp = now + 600 })
                local _, _, ae = webhook.verify_bearer_token("Bearer " .. bad_aud, "app-123", {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.not_nil(ae)
                test.eq(ae:kind(), errors.PERMISSION_DENIED)

                -- Valid signature but expired -> unauthenticated
                local expired = sign_rs256_jwt({ iss = "https://api.botframework.com", aud = "app-123", exp = now - 5 })
                local _, _, ee = webhook.verify_bearer_token("Bearer " .. expired, "app-123", {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.not_nil(ee)
                test.eq(ee:details().code, "unauthenticated")

                -- Valid signature with missing kid header -> unauthenticated
                local no_kid = sign_rs256_jwt({
                    iss = "https://api.botframework.com",
                    aud = "app-123",
                    exp = now + 600,
                }, "")
                local _, _, e_no_kid = webhook.verify_bearer_token("Bearer " .. no_kid, "app-123", {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.not_nil(e_no_kid)
                test.eq(e_no_kid:details().code, "unauthenticated")

                -- Valid signature with wildcard trafficmanager.net serviceurl -> PERMISSION_DENIED
                local bad_svc = sign_rs256_jwt({
                    iss = "https://api.botframework.com",
                    aud = "app-123",
                    exp = now + 600,
                    serviceurl = "https://example-customer.trafficmanager.net/amer",
                })
                local _, _, se = webhook.verify_bearer_token("Bearer " .. bad_svc, "app-123", {
                    now_unix = now,
                    jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                })
                test.not_nil(se)
                test.eq(se:kind(), errors.PERMISSION_DENIED)
            end)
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

            -- claims.serviceurl vs activity.serviceUrl binding enforced
            local mismatch_act = {
                type = "message",
                id = "act-mismatch-1",
                serviceUrl = "https://smba.trafficmanager.net/emea",
                from = { id = "user-5" },
                recipient = { id = "bot-1" },
                conversation = { id = "a:dm-5", conversationType = "personal", tenantId = "t-1" },
                text = "hello",
            }
            local _, _, mm_err = webhook.normalize_activity(mismatch_act, {
                expected_service_url = "https://smba.trafficmanager.net/amer/",
            })
            test.not_nil(mm_err)
            test.eq(mm_err:kind(), errors.PERMISSION_DENIED)

            -- Failed validation must NOT pollute the dedup ring buffer: same activity id
            -- with matching serviceUrl must still be accepted cleanly.
            test.is_false(webhook.is_seen("act-mismatch-1"))
            local valid_same_id = {
                type = "message",
                id = "act-mismatch-1",
                serviceUrl = "https://smba.trafficmanager.net/amer",
                from = { id = "user-5" },
                recipient = { id = "bot-1" },
                conversation = { id = "a:dm-5", conversationType = "personal", tenantId = "t-1" },
                text = "hello",
            }
            local ok_env, _, ok_err = webhook.normalize_activity(valid_same_id, {
                expected_service_url = "https://smba.trafficmanager.net/amer/",
            })
            test.is_nil(ok_err)
            test.eq(ok_env.external_message_id, "act-mismatch-1")
            test.is_true(webhook.is_seen("act-mismatch-1"))
        end)

        test.it("declares a least-privilege system actor and JWKS HTTPS egress policy for the public webhook", function()
            local entry, err = registry.get("kickside.teams.webhook:webhook")
            test.is_nil(err)
            test.not_nil(entry)
            local sec = (entry :: any).data and (entry :: any).data.security or {}
            test.eq(type(sec.actor), "table")
            test.eq(sec.actor.id, "system:kickside.teams.webhook")

            local attached: { [string]: boolean } = {}
            for _, p in ipairs(sec.policies or {}) do
                attached[tostring(p)] = true
            end
            test.is_true(attached["kickside.teams.security:webhook_runtime"] == true)
            test.is_true(attached["kickside.teams.security:webhook_db_access"] == true)
            test.is_true(attached["kickside.teams.security:webhook_jwks_egress"] == true)
            test.is_true(attached["kickside.teams.security:webhook_dispatch_inbound"] == true)
            test.is_true(attached["kickside.teams.security:secret_list_dispatch"] == true)
            test.is_true(attached["kickside.teams.security:secret_context_read"] == true)
            test.is_true(attached["kickside.teams.security:deny_private_http"] == true)
            test.is_true(attached["kickside.teams.security:deny_plain_http"] == true)

            local actor = security.new_actor("system:kickside.teams.webhook", {})
            local egress_pol, p_err = security.policy("kickside.teams.security:webhook_jwks_egress")
            test.is_nil(p_err)
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://login.botframework.com/v1/.well-known/keys"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://evil.example.com/keys"), "undefined")
            local deny_plain, dp_err = security.policy("kickside.teams.security:deny_plain_http")
            test.is_nil(dp_err)
            test.eq(deny_plain:evaluate(actor, "http_client.request", "http://login.botframework.com/v1/.well-known/keys"), "deny")
            local deny_priv, dv_err = security.policy("kickside.teams.security:deny_private_http")
            test.is_nil(dv_err)
            test.eq(deny_priv:evaluate(actor, "http_client.private_ip", "169.254.169.254"), "deny")
        end)

        test.it("paginates past 100 Teams connections and fails closed with 409 CONFLICT on duplicate app_id", function()
            local orig_cmp = webhook._component
            local pages_requested = 0
            webhook._component = {
                list_runtime_context = function(filter: any)
                    pages_requested = pages_requested + 1
                    test.eq(filter.limit, 100)
                    test.eq(filter.order_by.field, "component_id")
                    test.eq(filter.order_by.direction, "ASC")
                    local rows: { any } = {}
                    if not filter.after_component_id then
                        for i = 1, 100 do
                            rows[#rows + 1] = {
                                component_id = string.format("conn-%03d", i),
                                private_context = { app_id = (i == 50) and "dup-app-id" or ("app-" .. tostring(i)) },
                            }
                        end
                    else
                        test.eq(filter.after_component_id, "conn-100")
                        rows[1] = { component_id = "conn-101", private_context = { app_id = "app-101" } }
                        rows[2] = { component_id = "conn-102", private_context = { app_id = "DUP-APP-ID" } }
                    end
                    return rows, nil
                end,
            }

            local now = time.now():unix()
            local jwks_keys = {
                { kty = "RSA", use = "sig", alg = "RS256", kid = "test-kid-1", n = TEST_RSA_N, e = "AQAB" },
            }
            local ok, test_err = pcall(function()
                local by_app, load_err = webhook.load_connections_by_app_id()
                test.is_nil(load_err)
                test.eq(pages_requested, 2)
                test.eq(by_app["app-101"].component_id, "conn-101")
                test.is_true(by_app["dup-app-id"].duplicate == true)

                with_jwks(jwks_keys, function()
                    local dup_jwt = sign_rs256_jwt({
                        iss = "https://api.botframework.com",
                        aud = "dup-app-id",
                        exp = now + 600,
                    })
                    local c, m, err = webhook.verify_bearer_token("Bearer " .. dup_jwt, by_app, {
                        now_unix = now,
                        jwks_uri = "https://login.botframework.com/v1/.well-known/keys",
                    })
                    test.is_nil(c)
                    test.is_nil(m)
                    test.not_nil(err)
                    test.is_true(errors.is(err, errors.CONFLICT))

                    local status_seen: number? = nil
                    local body_seen: any = nil
                    local req = {
                        header = function(_self: any, name: string): string?
                            if name == "Authorization" then return "Bearer " .. dup_jwt end
                            return nil
                        end,
                    }
                    local res = {
                        set_content_type = function() end,
                        set_status = function(_self: any, code: number) status_seen = code end,
                        write_json = function(_self: any, payload: any) body_seen = payload end,
                    }
                    webhook.handle_http_request(req, res)
                    test.eq(status_seen, 409)
                    test.is_false(body_seen.success)
                    test.eq(body_seen.error, "Conflict", "unauthenticated webhook error must not leak internal details")
                end)
            end)
            webhook._component = orig_cmp
            if not ok then error(test_err) end
        end)

        test.it("acknowledges without a dispatcher, returns 502 on a failed receive, enforces claims.serviceurl binding, and keeps errors generic", function()
            local orig_cmp = webhook._component
            local orig_contract = webhook._contract
            webhook.reset_dedup()
            webhook._component = {
                list_runtime_context = function()
                    return {
                        {
                            component_id = "conn-1",
                            private_context = { app_id = "app-live-1", allowed_tenants = "t-1" },
                        },
                    }, nil
                end,
            }
            local now = time.now():unix()
            local jwks_keys = {
                { kty = "RSA", use = "sig", alg = "RS256", kid = "test-kid-1", n = TEST_RSA_N, e = "AQAB" },
            }
            local ok, test_err = pcall(function()
                with_jwks(jwks_keys, function()
                    local jwt_tok = sign_rs256_jwt({
                        iss = "https://api.botframework.com",
                        aud = "app-live-1",
                        exp = now + 600,
                        serviceurl = "https://smba.trafficmanager.net/amer/",
                    })

                    local function invoke(auth_header: string?, body_tbl: any): (number?, any)
                        local status_seen: number? = nil
                        local body_seen: any = nil
                        local req = {
                            header = function(_self: any, name: string): string?
                                if name == "Authorization" then return auth_header end
                                return nil
                            end,
                            body_json = function() return body_tbl, nil end,
                        }
                        local res = {
                            set_content_type = function() end,
                            set_status = function(_self: any, code: number) status_seen = code end,
                            write_json = function(_self: any, payload: any) body_seen = payload end,
                        }
                        webhook.handle_http_request(req, res)
                        return status_seen, body_seen
                    end

                    -- 1. Unauthenticated caller receives generic error, never internal auth_err text
                    local s_unauth, b_unauth = invoke("Bearer bad.tok.sig", {})
                    test.eq(s_unauth, 401)
                    test.eq(b_unauth.error, "Unauthorized")

                    -- 2. Mismatched claims.serviceurl vs activity.serviceUrl -> 403 generic error
                    local s_mm, b_mm = invoke("Bearer " .. jwt_tok, {
                        type = "message",
                        id = "act-http-1",
                        serviceUrl = "https://smba.trafficmanager.net/emea",
                        from = { id = "u1" },
                        recipient = { id = "b1" },
                        conversation = { id = "a:dm-1", conversationType = "personal", tenantId = "t-1" },
                        text = "hi",
                    })
                    test.eq(s_mm, 403)
                    test.eq(b_mm.error, "Forbidden")
                    test.is_false(webhook.is_seen("act-http-1"))

                    -- 3. No installed dispatcher acknowledges the activity
                    webhook._contract = {
                        get = function() return nil, "no dm receiver" end,
                    }
                    local good_act = {
                        type = "message",
                        id = "act-http-2",
                        serviceUrl = "https://smba.trafficmanager.net/amer",
                        from = { id = "u1" },
                        recipient = { id = "b1" },
                        conversation = { id = "a:dm-1", conversationType = "personal", tenantId = "t-1" },
                        text = "hi",
                    }
                    local s_none, b_none = invoke("Bearer " .. jwt_tok, good_act)
                    test.eq(s_none, 200)
                    test.is_true(b_none.success)
                    test.is_false(b_none.dispatched)

                    -- 4. A failed receive answers 502 and its retry is accepted
                    local received = 0
                    local failing = true
                    webhook._contract = {
                        get = function()
                            return {
                                open = function()
                                    return {
                                        receive = function()
                                            if failing then return nil, "receiver failed" end
                                            received = received + 1
                                            return true, nil
                                        end,
                                    }, nil
                                end,
                            }, nil
                        end,
                    }
                    good_act.id = "act-http-3"
                    local s_fail, b_fail = invoke("Bearer " .. jwt_tok, good_act)
                    test.eq(s_fail, 502)
                    test.is_false(b_fail.success)
                    test.is_false(webhook.is_seen("act-http-3"))
                    failing = false
                    local s_ok, b_ok = invoke("Bearer " .. jwt_tok, good_act)
                    test.eq(s_ok, 200)
                    test.is_true(b_ok.dispatched)
                    test.eq(received, 1)
                    test.is_true(webhook.is_seen("act-http-3"))
                end)
            end)
            webhook._component = orig_cmp
            webhook._contract = orig_contract
            if not ok then error(test_err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }

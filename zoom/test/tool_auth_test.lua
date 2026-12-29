-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Mandatory negative-auth, multi-user ACL isolation, OAuth 2.0 PKCE S256
-- granular scope verification, settings read_access + validate_func audit,
-- create_policy.validate_private_context, secret-isolated webhook verification
-- + replay window + endpoint.url_validation + pure normalizer, exact-ID policy
-- evaluation, zero wildcards, zero tool shadowing, live narrow-scope OAuth &
-- capacity_http.wrap execution, settings_read denying list_settings.endpoint,
-- confirm=true guardrails, and pipe-table-free docs verification.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local crypto = require("crypto")
local funcs = require("funcs")
local json = require("json")
local security = require("security")
local time = require("time")
local uuid = require("uuid")
local component = require("component")
local create_policy = require("create_policy")
local oauth_repo = require("oauth_repo")

local function has_pipe_table(md: string): boolean
    local lines: { string } = {}
    for line in (md .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = line
    end
    local fenced = false
    for i = 1, #lines - 1 do
        local line = lines[i]
        if line:match("^%s*```") or line:match("^%s*~~~") then
            fenced = not fenced
        elseif not fenced and line:match("^%s*|.*|%s*$") and lines[i + 1]:match("^%s*|%s*:?%-+%s*:?|") then
            return true
        end
    end
    return false
end

local function define_tests()
    test.describe("zoom OAuth descriptor, settings, secret-isolated webhooks, narrow-scope policies, capacity_http.wrap, and ACL isolation", function()
        test.it("declares Zoom OAuth 2.0 PKCE S256 with granular scopes, admin-only secret settings, and validate_func on EVERY setting", function()
            local oauth_prov = assert(registry.get("kickside.zoom.oauth:provider"))
            test.eq(oauth_prov.meta.oauth_provider, "zoom")
            test.eq(oauth_prov.meta.group, "Meetings")
            test.eq(oauth_prov.meta.component.icon, "tabler:video")
            test.eq(oauth_prov.data.component_contract_id, "kickside.oauth:oauth_connection")
            test.eq(oauth_prov.data.connector_contract.implementation_id, "kickside.oauth:base_connector")
            local cv = oauth_prov.data.connector_contract.context_values
            test.eq(cv.oauth_authorization_endpoint, "https://zoom.us/oauth/authorize")
            test.eq(cv.oauth_token_endpoint, "https://zoom.us/oauth/token")
            test.is_true(cv.oauth_use_pkce)
            test.eq(cv.oauth_pkce_method, "S256")
            test.eq(cv.oauth_token_auth_method, "client_secret_basic")
            test.eq(cv.oauth_token_body_encoding, "form")

            -- Granular scopes ONLY (3+ colon-separated segments, zero deprecated 2-segment classic scopes,
            -- and explicitly FORBID non-existent user-level 'user:read:list_users' without ':admin'!)
            local expected_default_scopes = {
                ["user:read:user"] = true,
                ["meeting:read:list_meetings"] = true,
                ["meeting:read:meeting"] = true,
                ["meeting:read:list_past_participants"] = true,
                ["cloud_recording:read:list_user_recordings"] = true,
                ["cloud_recording:read:recording"] = true,
                ["webinar:read:list_webinars"] = true,
            }
            test.eq(#oauth_prov.data.default_scopes, 7)
            for _, sc in ipairs(oauth_prov.data.default_scopes) do
                test.is_true(tostring(sc):match("^[a-z_]+:[a-z_]+:[a-z_]+") ~= nil, "must be granular scope: " .. tostring(sc))
                test.is_true(sc ~= "user:read:list_users", "non-existent user:read:list_users MUST NOT be in default_scopes")
                test.is_true(expected_default_scopes[sc] == true, "unexpected default scope: " .. tostring(sc))
            end
            local has_admin_list_users = false
            for _, asc in ipairs(oauth_prov.data.available_scopes) do
                test.is_true(asc.scope ~= "user:read:list_users", "non-existent user:read:list_users MUST NOT be in available_scopes")
                if asc.scope == "user:read:list_users:admin" then has_admin_list_users = true end
            end
            test.is_true(has_admin_list_users, "user:read:list_users:admin must be declared in available_scopes")

            -- read_access: admin ONLY on secret settings; NEVER on non-secret policy settings!
            for _, secret_s in ipairs({
                "kickside.zoom.oauth:setting_client_id",
                "kickside.zoom.oauth:setting_client_secret",
                "kickside.zoom.oauth:setting_webhook_secret_token",
            }) do
                local e = assert(registry.get(secret_s), secret_s)
                test.eq(e.data.value_type, "secret", secret_s)
                test.eq(e.data.read_access, "admin", secret_s)
                test.not_nil(e.data.validate_func, secret_s .. " must declare validate_func")
            end
            test.is_true(assert(registry.get("kickside.zoom.oauth:client_secret")).meta.private)

            for _, pub_s in ipairs({
                "kickside.zoom.oauth:setting_access_mode",
                "kickside.zoom.oauth:setting_allowed_host_domains",
                "kickside.zoom.oauth:setting_default_user_id",
                "kickside.zoom.oauth:setting_timeout_seconds",
            }) do
                local e = assert(registry.get(pub_s), pub_s)
                test.is_nil(e.data.read_access, pub_s .. " MUST NOT declare read_access: admin")
                test.not_nil(e.data.validate_func, pub_s .. " must declare validate_func")
            end

            -- Validate EVERY setting validator (good + bad)
            local validator_cases = {
                { fn = "validate_client_id", good = "zoom_cid_123", bad = "bad\nnewline" },
                { fn = "validate_client_secret", good = "zoom_csec_123", bad = "bad\0null" },
                { fn = "validate_webhook_secret_token", good = "whsec_tok_123", bad = "bad\r\nline" },
                { fn = "validate_access_mode", good = "read_only", bad = "admin" },
                { fn = "validate_allowed_host_domains", good = "acme.com, partner.org", bad = "acme..com" },
                { fn = "validate_default_user_id", good = "me", bad = "../escape" },
                { fn = "validate_timeout_seconds", good = "30", bad = "3" },
            }
            for _, vc in ipairs(validator_cases) do
                local ok_v, ok_err = funcs.call("kickside.zoom.oauth:" .. vc.fn, { value = vc.good })
                test.is_nil(ok_err, vc.fn)
                test.is_true(ok_v.valid, vc.fn .. " good")
                local bad_v, bad_err = funcs.call("kickside.zoom.oauth:" .. vc.fn, { value = vc.bad })
                test.is_nil(bad_err, vc.fn)
                test.is_false(bad_v.valid, vc.fn .. " bad")
            end
        end)

        test.it("declares manual connection metadata, secret_fields, pure lifecycle/normalizer, and secret-isolated webhook verification", function()
            local binding = assert(registry.get("kickside.zoom.connection:connection"))
            test.eq(binding.meta.provider, "zoom")
            test.eq(binding.meta.group, "Meetings")
            test.eq(binding.meta.icon, "tabler:video")
            test.eq(binding.meta.read_access, "admin")
            test.eq(#binding.meta.secret_fields, 2)

            local secret_names = {}
            for _, sf in ipairs(binding.meta.secret_fields) do
                test.eq(sf.type, "string")
                secret_names[sf.path[1]] = true
            end
            test.is_true(secret_names["access_token"])
            test.is_true(secret_names["webhook_secret_token"])

            for _, f in ipairs(binding.meta.credential_schema.fields) do
                test.is_true(f.type ~= "number", "field " .. tostring(f.key) .. " must not use type: number")
            end

            local valid_err = create_policy.validate_private_context(binding, {
                access_token = "zoom-valid-token",
                default_user_id = "me",
                access_mode = "read_only",
                allowed_host_domains = "acme.com",
                webhook_secret_token = "whsec_test_123",
                timeout_seconds = "30",
            })
            test.is_nil(valid_err, tostring(valid_err))

            local extra_err = create_policy.validate_private_context(binding, {
                access_token = "zoom-valid-token",
                undeclared_field = "nope",
            })
            test.not_nil(extra_err)

            test.eq(#binding.data.contracts, 4)
            for _, c in ipairs(binding.data.contracts) do
                test.eq(#c.context_required, 1, c.contract)
                test.eq(c.context_required[1], "component_id", c.contract)
            end

            -- Pure lifecycle + pure webhook normalizer: zero service import, zero policies
            for _, id in ipairs({
                "kickside.zoom.connection:get_status",
                "kickside.zoom.connection:delete",
                "kickside.zoom.connection:normalize_webhook_payload",
            }) do
                local fn = assert(registry.get(id), id)
                local imports = fn.data and fn.data.imports or {}
                test.is_nil(imports.service, id .. " must not import service")
                local sec = fn.data and fn.data.security
                test.is_nil(sec and sec.policies, id .. " must not attach policies")
            end

            -- Secret-isolated webhook handlers: ZERO HTTP egress policies, HAVE split settings_admin_read + settings_secret_get + minimal oauth_info_read (NO component_oauth_read / NO get_access_token!)
            for _, id in ipairs({
                "kickside.zoom.connection:verify_webhook_signature",
                "kickside.zoom.connection:create_url_validation_response",
            }) do
                local fn = assert(registry.get(id), id)
                local pols = fn.data and fn.data.security and fn.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_true(has["kickside.zoom.security:settings_admin_read"], id .. " must attach settings_admin_read")
                test.is_true(has["kickside.zoom.security:settings_secret_get"], id .. " must attach settings_secret_get")
                test.is_true(has["kickside.zoom.security:oauth_info_read"], id .. " must attach minimal oauth_info_read")
                test.is_nil(has["kickside.zoom.security:component_oauth_read"], id .. " MUST NOT attach component_oauth_read (no get_access_token or query)")
                test.is_nil(has["kickside.zoom.security:provider_http_egress_policy"], id .. " MUST NOT have HTTP egress policy")
                test.is_nil(has["kickside.zoom.security:deny_private_http"], id .. " MUST NOT need HTTP policies")
            end
        end)

        test.it("verifies live webhook HMAC-SHA256 signatures, replay window, endpoint.url_validation encryptedToken, and pure payload normalization", function()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local wh_secret = "zoom_webhook_secret_demo_key"
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.zoom.connection:connection",
                meta = { class = "connection", provider = "zoom", title = "Webhook Test Zoom", connection_state = "connected" },
                private_context = {
                    access_token = "zoom-tok-wh",
                    webhook_secret_token = wh_secret,
                    access_mode = "read_only",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local client_def = assert(contract.get("kickside.zoom:client"))
            local client_inst, oerr = client_def:open("kickside.zoom.connection:connection", { component_id = conn_id })
            test.is_nil(oerr)

            local body = '{"event":"recording.completed","event_ts":1710000000000,"payload":{"account_id":"acc1","download_token":"SHOULD_BE_STRIPPED","object":{"id":81234567890,"uuid":"rec-u1","topic":"Standup","password":"secret","recording_files":[{"id":"rf1","file_type":"TRANSCRIPT","recording_type":"audio_transcript","status":"completed"}]}}}'
            local now_ts = math.floor(time.now():unix_nano() / 1000000000)
            local sig = "v0=" .. crypto.hmac.sha256(wh_secret, "v0:" .. tostring(now_ts) .. ":" .. body):lower()

            -- Valid signature inside replay window
            local v_ok, v_err = client_inst:verify_webhook_signature({
                raw_body = body,
                signature = sig,
                timestamp = tostring(now_ts),
                max_age_seconds = 300,
            })
            test.is_nil(v_err)
            test.is_true(v_ok.success)
            test.is_true(v_ok.valid)
            test.eq(v_ok.reason, "ok")

            -- Tampered signature rejected
            local v_bad, vb_err = client_inst:verify_webhook_signature({
                raw_body = body,
                signature = "v0=" .. string.rep("0", 64),
                timestamp = tostring(now_ts),
            })
            test.is_nil(vb_err)
            test.is_true(v_bad.success)
            test.is_false(v_bad.valid)
            test.eq(v_bad.reason, "signature_mismatch")

            -- Stale timestamp outside replay window rejected!
            local stale_ts = now_ts - 600
            local stale_sig = "v0=" .. crypto.hmac.sha256(wh_secret, "v0:" .. tostring(stale_ts) .. ":" .. body):lower()
            local v_stale, vs_err = client_inst:verify_webhook_signature({
                raw_body = body,
                signature = stale_sig,
                timestamp = tostring(stale_ts),
                max_age_seconds = 300,
            })
            test.is_nil(vs_err)
            test.is_true(v_stale.success)
            test.is_false(v_stale.valid)
            test.eq(v_stale.reason, "timestamp_out_of_window")

            -- endpoint.url_validation encryptedToken helper
            local sample_plain = "zoom-url-validation-sample"
            local chal, ch_err = client_inst:create_url_validation_response({ plain_token = sample_plain })
            test.is_nil(ch_err)
            test.is_true(chal.success)
            test.eq(chal.plainToken, sample_plain)
            test.eq(chal.encryptedToken, crypto.hmac.sha256(wh_secret, sample_plain):lower())

            -- Security regression (Finding 1 - R2): cross-protocol HMAC-SHA256 signing oracle MUST be rejected!
            -- Passing a webhook signing preimage 'v0:<ts>:<json>' as plain_token MUST fail closed with INVALID.
            local oracle_res, oracle_err = client_inst:create_url_validation_response({
                plain_token = 'v0:1767032243:{"event":"meeting.ended"}',
            })
            test.is_nil(oracle_res)
            test.is_true(errors.is(oracle_err, errors.INVALID), "signing-oracle payload with colons/JSON MUST be rejected with INVALID")

            -- Pure metadata-only normalizer strips download_token & password
            local norm, nerr = client_inst:normalize_webhook_payload({ raw_body = body })
            test.is_nil(nerr)
            test.is_true(norm.success)
            test.eq(norm.event, "recording.completed")
            test.eq(norm.resource.id, "81234567890")
            test.eq(#norm.resource.recording_files, 1)
            local norm_json = json.encode(norm)
            test.is_true(norm_json:find("SHOULD_BE_STRIPPED", 1, true) == nil)

            -- End-to-end live OAuth webhook verification reading webhook_secret_token from
            -- kickside.settings:settings via split settings_admin_read + settings_secret_get
            -- under a narrow-scope non-admin actor (NO app:user wildcard)!
            local settings_def = assert(contract.get("kickside.settings:settings"))
            local settings_inst = assert((settings_def :: any):open())
            local oauth_wh_secret = "zoom_oauth_workspace_wh_secret_demo"
            local ok_oauth_wh, oauth_wh_err = pcall(function()
                local sr, serr = settings_inst:set({
                    namespace = "kickside.zoom.oauth",
                    key = "webhook_secret_token",
                    value = oauth_wh_secret,
                })
                test.is_nil(serr)
                test.is_true(sr and sr.success, tostring(sr and sr.error))

                local oauth_conn_id = uuid.v4()
                local oreg = svc:register({
                    component_id = oauth_conn_id,
                    impl_id = "kickside.oauth:oauth_connection",
                    meta = { class = "connection", provider = "zoom", title = "Live OAuth Zoom", connection_state = "connected" },
                    private_context = {},
                })
                test.is_true(oreg.success, tostring(oreg.error))

                local created_oauth, oc_err = oauth_repo.create_connection(oauth_conn_id, {
                    provider = "zoom",
                    connection_name = "Live OAuth Zoom",
                    tokens = { access_token = "zoom-oauth-live-tok", token_type = "Bearer" },
                })
                test.is_nil(oc_err, tostring(oc_err))
                test.not_nil(created_oauth)

                local narrow_wh_uid = uuid.v7()
                local grant_wh = svc:grant_subtree({
                    root_component_id = oauth_conn_id,
                    subject = { subject_id = narrow_wh_uid, subject_type = "user" },
                    access_mask = component.ACCESS.READ,
                })
                test.is_true(grant_wh.success, tostring(grant_wh.error))

                local ma_pol = assert(security.policy("kickside.zoom.security:module_access"))
                local mr_pol = assert(security.policy("kickside.zoom.security:module_runtime"))
                local oauth_ma = assert(security.policy("kickside.oauth.security:module_access"))
                local oauth_mr = assert(security.policy("kickside.oauth.security:module_runtime"))
                local db_pol = assert(security.policy("app:db_only"))
                local narrow_wh_scope = assert(security.new_scope({ ma_pol, mr_pol, oauth_ma, oauth_mr, db_pol }))
                local narrow_wh_exec = funcs.new()
                    :with_actor(security.new_actor(narrow_wh_uid, {}))
                    :with_scope(narrow_wh_scope)
                    :with_context({ component_id = oauth_conn_id })

                local oauth_sig = "v0=" .. crypto.hmac.sha256(oauth_wh_secret, "v0:" .. tostring(now_ts) .. ":" .. body):lower()
                local ov_ok, ov_err = narrow_wh_exec:call("kickside.zoom.connection:verify_webhook_signature", {
                    raw_body = body,
                    signature = oauth_sig,
                    timestamp = tostring(now_ts),
                })
                test.is_nil(ov_err, "OAuth verify_webhook_signature err: " .. tostring(ov_err))
                test.is_true(ov_ok and ov_ok.success and ov_ok.valid, "OAuth verify_webhook_signature must validate via settings_admin_read + settings_secret_get")

                local ochal, och_err = narrow_wh_exec:call("kickside.zoom.connection:create_url_validation_response", {
                    plain_token = "zoom-oauth-validation-sample",
                })
                test.is_nil(och_err, "OAuth create_url_validation_response err: " .. tostring(och_err))
                test.is_true(ochal and ochal.success)
                test.eq(ochal.encryptedToken, crypto.hmac.sha256(oauth_wh_secret, "zoom-oauth-validation-sample"):lower())
            end)
            settings_inst:unset({ namespace = "kickside.zoom.oauth", key = "webhook_secret_token" })
            if not ok_oauth_wh then error(oauth_wh_err) end
        end)

        test.it("evaluates exact-ID policies, zero wildcards, zero tool shadowing, settings_read denying list_settings.endpoint, AND live narrow-scope capacity_http.wrap", function()
            local actor = security.new_actor("zoom-policy-audit-actor", {})

            for _, pol_id in ipairs({
                "kickside.zoom.security:module_access",
                "kickside.zoom.security:module_runtime",
                "kickside.zoom.security:reader_tools",
                "kickside.zoom.security:scheduler_tools",
                "kickside.zoom.security:operator_tools",
                "kickside.zoom.security:settings_read",
                "kickside.zoom.security:settings_admin_read",
                "kickside.zoom.security:settings_secret_get",
                "kickside.zoom.security:oauth_info_read",
                "kickside.zoom.security:component_oauth_read",
            }) do
                local decl = assert(registry.get(pol_id), pol_id)
                local resources = decl.data.policy.resources
                test.is_true(#resources > 0)
                for _, res in ipairs(resources) do
                    test.is_true(tostring(res):find("*", 1, true) == nil, "wildcard not allowed in " .. pol_id .. ": " .. tostring(res))
                end
            end

            -- Verify minimal oauth_info_read policy grants get_info & get_access_context, NEVER get_access_token or query!
            local oir_pol = assert(security.policy("kickside.zoom.security:oauth_info_read"))
            test.eq(oir_pol:evaluate(actor, "contract.call", "get_info"), "allow")
            test.eq(oir_pol:evaluate(actor, "contract.call", "get_access_context"), "allow")
            test.eq(oir_pol:evaluate(actor, "contract.call", "get_access_token"), "undefined")
            test.eq(oir_pol:evaluate(actor, "contract.call", "query"), "undefined")
            test.eq(oir_pol:evaluate(actor, "funcs.call", "kickside.component.binding:query_components_func"), "undefined")

            -- Verify split settings_admin_read & settings_secret_get have ZERO action/resource cross-product
            local sar_pol = assert(security.policy("kickside.zoom.security:settings_admin_read"))
            local ssg_pol = assert(security.policy("kickside.zoom.security:settings_secret_get"))
            test.eq(sar_pol:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "allow")
            test.eq(sar_pol:evaluate(actor, "contract.call", "get"), "undefined")
            test.eq(sar_pol:evaluate(actor, "contract.call", "kickside.settings.api:list_settings.endpoint"), "undefined")
            test.eq(ssg_pol:evaluate(actor, "contract.call", "get"), "allow")
            test.eq(ssg_pol:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "undefined")
            test.eq(ssg_pol:evaluate(actor, "access", "get"), "undefined")

            -- Verify module_access does NOT shadow tools or expose secret settings
            local ma_pol = assert(security.policy("kickside.zoom.security:module_access"))
            local mr_pol = assert(security.policy("kickside.zoom.security:module_runtime"))
            test.eq(ma_pol:evaluate(actor, "contract.open", "kickside.zoom:client"), "allow")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.zoom.oauth:setting_access_mode"), "allow")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.zoom.oauth:setting_client_secret"), "undefined")
            test.eq(ma_pol:evaluate(actor, "registry.get", "kickside.zoom.oauth:setting_webhook_secret_token"), "undefined")
            test.eq(ma_pol:evaluate(actor, "funcs.call", "kickside.zoom.traits:list_meetings_tool"), "undefined")
            test.eq(mr_pol:evaluate(actor, "funcs.call", "kickside.zoom.traits:list_meetings_tool"), "undefined")

            -- Split tool policies
            local reader_pol = assert(security.policy("kickside.zoom.security:reader_tools"))
            local sched_pol = assert(security.policy("kickside.zoom.security:scheduler_tools"))
            local op_pol = assert(security.policy("kickside.zoom.security:operator_tools"))
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.zoom.traits:get_recording_tool"), "allow")
            test.eq(reader_pol:evaluate(actor, "funcs.call", "kickside.zoom.traits:create_meeting_tool"), "undefined")
            test.eq(sched_pol:evaluate(actor, "funcs.call", "kickside.zoom.traits:create_meeting_tool"), "allow")
            test.eq(sched_pol:evaluate(actor, "funcs.call", "kickside.zoom.traits:delete_meeting_tool"), "undefined")
            test.eq(op_pol:evaluate(actor, "funcs.call", "kickside.zoom.traits:delete_meeting_tool"), "allow")

            -- provider_http_egress_policy pins strictly to https://api.zoom.us(:443)?/v2/
            local egress_pol = assert(security.policy("kickside.zoom.security:provider_http_egress_policy"))
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.zoom.us/v2/users/me"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.zoom.us:443/v2/users/me/recordings?from=2026-05-01&to=2026-05-30"), "allow")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://zoom.us/oauth/token"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.zoom.us/v1/users/me"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.zoom.us:8443/v2/users/me"), "undefined")
            test.eq(egress_pol:evaluate(actor, "http_client.request", "https://api.zoom.us.evil.com/v2/users/me"), "undefined")

            -- settings_read denies kickside.settings.api:list_settings.endpoint AND returns only non-secret defaults!
            local sr_pol = assert(security.policy("kickside.zoom.security:settings_read"))
            test.eq(sr_pol:evaluate(actor, "access", "kickside.settings.api:list_settings.endpoint"), "undefined")
            local lp_scope = assert(security.new_scope({ sr_pol }))
            local lp_def = assert(contract.get("kickside.settings:settings"))
            local lp_inst = assert((lp_def :: any):with_actor(actor):with_scope(lp_scope):open())
            local lp_res, lp_err = lp_inst:get_namespace({ namespace = "kickside.zoom.oauth" })
            test.is_nil(lp_err)
            test.is_true(lp_res and lp_res.success)
            test.eq(lp_res.values.access_mode, "read_only")
            test.eq(lp_res.values.default_user_id, "me")
            test.is_nil(lp_res.values.client_id)
            test.is_nil(lp_res.values.client_secret)
            test.is_nil(lp_res.values.webhook_secret_token)

            -- Live narrow-scope OAuth & capacity_http.wrap execution under ONLY component_oauth_read + db_only!
            local co_pol = assert(security.policy("kickside.zoom.security:component_oauth_read"))
            test.eq(co_pol:evaluate(actor, "contract.call", "query"), "allow")
            test.eq(co_pol:evaluate(actor, "funcs.call", "kickside.component.binding:query_components_func"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.call", "get_info"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.call", "get_access_token"), "allow")
            test.eq(co_pol:evaluate(actor, "contract.call", "delete"), "undefined")

            -- Register a real connection owned by narrow_actor and run capacity_http.wrap under narrow scope!
            local narrow_actor_id = uuid.v7()
            local narrow_actor = security.new_actor(narrow_actor_id, {})
            local svc = assert(component.get_service())
            local cap_conn_id = uuid.v4()
            local reg = svc:register({
                component_id = cap_conn_id,
                impl_id = "kickside.zoom.connection:connection",
                meta = { class = "connection", provider = "zoom", title = "Narrow Cap Test", connection_state = "connected" },
                private_context = { access_token = "zoom-cap-tok" },
            })
            test.is_true(reg.success, tostring(reg.error))
            local grant = svc:grant_subtree({
                root_component_id = cap_conn_id,
                subject = { subject_id = narrow_actor_id, subject_type = "user" },
                access_mask = component.ACCESS.READ,
            })
            test.is_true(grant.success, tostring(grant.error))

            local db_only_pol = assert(security.policy("app:db_only"))
            local narrow_scope = assert(security.new_scope({ co_pol, db_only_pol }))

            -- 1) Live narrow-scope component_service:get_access_context
            local cs_def = assert(contract.get("kickside.component:component_service"))
            local cs_inst, cs_open_err = (cs_def :: any):with_actor(narrow_actor):with_scope(narrow_scope):open()
            test.is_nil(cs_open_err, "cs_open_err: " .. tostring(cs_open_err))
            local ac_res, ac_err = cs_inst:get_access_context({
                component_id = cap_conn_id,
                access_mask = component.ACCESS.READ,
                include_context = false,
            })
            test.is_nil(ac_err, "ac_err: " .. tostring(ac_err))
            test.is_true(ac_res and ac_res.success, "ac_res failed: " .. tostring(ac_res and ac_res.error))

            -- 2) Live narrow-scope component_service:query (used by capacity_http.wrap!)
            local q_res, q_err = cs_inst:query({
                component_ids = { cap_conn_id },
                meta = { class = "connection" },
                include = { meta = true },
                limit = 1,
            })
            test.is_nil(q_err, "q_err: " .. tostring(q_err))
            test.is_true(q_res and q_res.success, "q_res failed: " .. tostring(q_res and q_res.error))
            test.eq(#q_res.components, 1)

            -- 3) REAL narrow-scope capacity_http.wrap execution via app:narrow_capacity_probe
            --    (NO app:user wildcard — runs strictly with component_oauth_read + app:db_only!)
            local probe_exec = funcs.new()
                :with_actor(narrow_actor)
                :with_scope(narrow_scope)
            local wres, werr = probe_exec:call("app:narrow_capacity_probe", { component_id = cap_conn_id })
            test.is_nil(werr, "narrow capacity_http.wrap err: " .. tostring(werr))
            test.is_true(wres and wres.success, "narrow capacity_http.wrap failed: " .. tostring(wres and wres.error))
            test.eq(wres.echoed, cap_conn_id)

            -- Verify HTTP 429 under narrow scope records capacity floor & triggers capacity-scoped RATE_LIMITED on next call!
            local r429, e429 = probe_exec:call("app:narrow_capacity_probe", {
                component_id = cap_conn_id,
                simulate_429 = true,
                retry_after_ms = 5000,
            })
            test.is_nil(e429, "narrow 429 record err: " .. tostring(e429))
            test.is_false(r429 and r429.success)
            test.eq(r429.status_code, 429)

            local r_wait, e_wait = probe_exec:call("app:narrow_capacity_probe", { component_id = cap_conn_id })
            test.is_nil(r_wait)
            test.is_true(errors.is(e_wait, errors.RATE_LIMITED), "subsequent narrow-scope call MUST fail with capacity RATE_LIMITED")
            local wdet = e_wait and e_wait:details()
            test.eq(type(wdet) == "table" and wdet.scope or nil, "capacity")
            test.eq(type(wdet) == "table" and wdet.code or nil, "connection_capacity_wait")

            -- Verify EVERY HTTP handler, tool, source, and sink NEVER attaches settings_admin_read OR settings_secret_get!
            local non_webhook_entries = {
                "kickside.zoom.connection:test_connection",
                "kickside.zoom.connection:discover_resources",
                "kickside.zoom.connection:get_user",
                "kickside.zoom.connection:list_users",
                "kickside.zoom.connection:list_meetings",
                "kickside.zoom.connection:get_meeting",
                "kickside.zoom.connection:list_recordings",
                "kickside.zoom.connection:get_recording",
                "kickside.zoom.connection:list_past_participants",
                "kickside.zoom.connection:list_webinars",
                "kickside.zoom.connection:create_meeting",
                "kickside.zoom.connection:update_meeting",
                "kickside.zoom.connection:delete_meeting",
                "kickside.zoom.connection:add_meeting_registrant",
                "kickside.zoom.traits:get_user_tool",
                "kickside.zoom.traits:list_users_tool",
                "kickside.zoom.traits:list_meetings_tool",
                "kickside.zoom.traits:get_meeting_tool",
                "kickside.zoom.traits:list_recordings_tool",
                "kickside.zoom.traits:get_recording_tool",
                "kickside.zoom.traits:list_past_participants_tool",
                "kickside.zoom.traits:list_webinars_tool",
                "kickside.zoom.traits:create_meeting_tool",
                "kickside.zoom.traits:update_meeting_tool",
                "kickside.zoom.traits:delete_meeting_tool",
                "kickside.zoom.traits:add_meeting_registrant_tool",
                "kickside.zoom.source:pull_meetings",
                "kickside.zoom.source:pull_recordings",
                "kickside.zoom.source:pull_users",
                "kickside.zoom.source:pull_meetings_keys",
                "kickside.zoom.source:pull_recordings_keys",
                "kickside.zoom.source:pull_users_keys",
                "kickside.zoom.sink:write_meeting",
            }
            for _, fn_id in ipairs(non_webhook_entries) do
                local fn_entry = assert(registry.get(fn_id), fn_id)
                local pols = fn_entry.data and fn_entry.data.security and fn_entry.data.security.policies or {}
                local has = {}
                for _, p in ipairs(pols) do has[p] = true end
                test.is_nil(has["kickside.zoom.security:settings_admin_read"], fn_id .. " MUST NEVER attach settings_admin_read")
                test.is_nil(has["kickside.zoom.security:settings_secret_get"], fn_id .. " MUST NEVER attach settings_secret_get")
                test.is_true(has["kickside.zoom.security:provider_http_egress_policy"], fn_id .. " missing egress policy")
                test.is_true(has["kickside.zoom.security:settings_read"], fn_id .. " missing settings_read")
                test.is_true(has["kickside.zoom.security:component_oauth_read"], fn_id .. " missing component_oauth_read")
            end
        end)

        test.it("verifies tools, traits, presets, confirm=true guardrails, multi-user ACL isolation, and pipe-table-free docs", function()
            test.eq(#assert(registry.get("kickside.zoom.traits:zoom_reader")).data.tools, 8)
            test.eq(#assert(registry.get("kickside.zoom.traits:zoom_scheduler")).data.tools, 11)
            test.eq(#assert(registry.get("kickside.zoom.traits:zoom_operator")).data.tools, 12)
            test.eq(#assert(registry.get("kickside.zoom.traits:preset.reader")).meta.tool_ids, 8)
            test.eq(#assert(registry.get("kickside.zoom.traits:preset.scheduler")).meta.tool_ids, 11)
            test.eq(#assert(registry.get("kickside.zoom.traits:preset.operator")).meta.tool_ids, 12)

            for _, doc_id in ipairs({
                "kickside.zoom.docs:pages.setup",
                "kickside.zoom.docs:pages.safety_model",
                "kickside.zoom.docs:pages.meetings_recordings_and_webhooks",
            }) do
                local doc = assert(registry.get(doc_id), doc_id)
                test.eq(doc.meta.type, "wippy.documentation.page")
                test.eq(doc.data.document_kind, "guide")
                test.eq(doc.data.status, "stable")
                test.is_true(type(doc.data.content) == "string" and #doc.data.content > 100, doc_id)
                test.is_false(has_pipe_table(doc.data.content), "GFM pipe table not allowed in " .. doc_id)
            end

            -- confirm=true required on all 4 write tools
            local scope = assert(security.named_scope("app:user"))
            local exec = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)
            local write_cases = {
                { "kickside.zoom.traits:create_meeting_tool", { connection_id = uuid.v4(), topic = "Test" } },
                { "kickside.zoom.traits:update_meeting_tool", { connection_id = uuid.v4(), meeting_id = "81234567890", topic = "New" } },
                { "kickside.zoom.traits:delete_meeting_tool", { connection_id = uuid.v4(), meeting_id = "81234567890" } },
                { "kickside.zoom.traits:add_meeting_registrant_tool", { connection_id = uuid.v4(), meeting_id = "81234567890", email = "a@b.com", first_name = "A" } },
            }
            for _, c in ipairs(write_cases) do
                local r, e = exec:call(c[1], c[2])
                test.is_nil(e, c[1])
                test.is_false(r.success, c[1])
                test.is_true(tostring(r.error):find("confirm: true", 1, true) ~= nil, c[1])
            end

            -- Unauthenticated denial & stranger NOT_FOUND hiding
            local unauth = funcs.new():with_scope(assert(security.new_scope({})))
            local _, u_err = unauth:call("kickside.zoom.traits:get_user_tool", { connection_id = uuid.v4() })
            test.not_nil(u_err)

            local svc = assert(component.get_service())
            local cid = uuid.v4()
            local secret_tok = "zoom-owner-secret-token-demo"
            local reg = svc:register({
                component_id = cid,
                impl_id = "kickside.zoom.connection:connection",
                meta = { class = "connection", provider = "zoom", title = "Owner Zoom", connection_state = "connected" },
                private_context = { access_token = secret_tok, access_mode = "read_only" },
            })
            test.is_true(reg.success, tostring(reg.error))

            local stranger = funcs.new():with_actor(security.new_actor(uuid.v7(), {})):with_scope(scope)
            local _, f_err = stranger:call("kickside.zoom.traits:list_meetings_tool", { connection_id = cid })
            test.is_true(errors.is(f_err, errors.NOT_FOUND))
            test.is_true(tostring(f_err):find(secret_tok, 1, true) == nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

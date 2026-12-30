-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive offline mocked tests for Vercel REST API service:
-- test_connection (user + team_id), discover_resources, all 8 reads, hard env-var
-- value stripping, all 5 approval/confirm-gated writes, read_only enforcement,
-- allowed_project_ids enforcement, 5xx body redaction, redirect refusal, and
-- constant-time HMAC-SHA1 webhook signature verification.

local test = require("test")
local hash = require("hash")
local json = require("json")
local api = require("api")
local service = require("service")

local function with_mocks(cfg: any, http_fn: (string, string, any) -> (any?, error?), fn: ({ number }) -> ())
    local orig_cmp = service._component
    local orig_http = api._http
    local seen_access: { number } = {}
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        get_runtime_context = function(_id: string, access: number)
            seen_access[#seen_access + 1] = access
            return cfg, nil
        end,
    }
    api._http = { request = http_fn }
    local ok, err = pcall(fn, seen_access)
    service._component = orig_cmp
    api._http = orig_http
    if not ok then error(err) end
end

local function define_tests()
    local stub_token = "vcp_" .. "stubVercelToken00001111"
    local stub_webhook_secret = "test-webhook-secret"

    test.describe("vercel REST service", function()
        test.it("verifies user and team_id on test_connection and discovers filtered projects", function()
            local cfg = {
                token = stub_token,
                team_id = "team_acme123",
                access_mode = "read_only",
                allowed_project_ids = "prj_web, docs-site",
                webhook_secret = stub_webhook_secret,
                timeout_seconds = 20,
            }
            local calls = {}
            with_mocks(cfg, function(method, url, opts)
                calls[#calls + 1] = { method = method, url = url, timeout = opts.timeout }
                test.eq(opts.headers.Authorization, "Bearer " .. stub_token)
                test.eq(opts.timeout, "20s")
                if url == "https://api.vercel.com/v2/user" then
                    return {
                        status_code = 200,
                        body = json.encode({
                            user = { id = "usr_1", username = "alice", email = "alice@acme.io", name = "Alice" },
                        }),
                    }, nil
                elseif url == "https://api.vercel.com/v2/teams/team_acme123" then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "team_acme123", slug = "acme", name = "Acme Corp" }),
                    }, nil
                elseif url:find("/v10/projects", 1, true) then
                    test.is_true(url:find("teamId=team_acme123", 1, true) ~= nil)
                    return {
                        status_code = 200,
                        body = json.encode({
                            projects = {
                                { id = "prj_web", name = "web-prod", framework = "nextjs", updatedAt = 1730000000000 },
                                { id = "prj_docs", name = "docs-site", framework = "astro", updatedAt = 1730000001000 },
                                { id = "prj_hidden", name = "secret-admin", framework = "nextjs", updatedAt = 1730000002000 },
                            },
                            pagination = { count = 3, next = nil },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(tc.user.username, "alice")
                test.eq(tc.team.slug, "acme")
                test.eq(tc.access_mode, "read_only")
                test.is_true(tc.project_scoped)
                test.is_true(tc.webhook_configured)

                local disc, d_err = service.discover_resources("conn-1")
                test.is_nil(d_err)
                test.is_true(disc.success)
                test.eq(#disc.resources, 2)
                test.eq(disc.resources[1].id, "prj_web")
                test.eq(disc.resources[2].name, "docs-site")
            end)
        end)

        test.it("strips ALL env var values unconditionally and filters target client-side on list_env_vars", function()
            local cfg = {
                token = stub_token,
                team_id = "team_acme123",
                access_mode = "read_only",
            }
            local leaked_secrets = {
                "PLAIN_VAL_NEVER_SHOW_111",
                "ENC_DB_PASS_NEVER_SHOW_222",
                "SENSITIVE_API_KEY_NEVER_SHOW_333",
                "SECRET_JWT_SIGNING_KEY_444",
            }
            with_mocks(cfg, function(method, url)
                test.eq(method, "GET")
                test.is_true(url:find("/v9/projects/prj_web/env", 1, true) ~= nil)
                -- Must NOT send deprecated decrypt=false or unsupported target query params
                test.is_true(url:find("decrypt=", 1, true) == nil)
                test.is_true(url:find("target=", 1, true) == nil)
                return {
                    status_code = 200,
                    body = json.encode({
                        envs = {
                            { id = "env_1", key = "PUBLIC_HOST", value = leaked_secrets[1], type = "plain", target = { "production" }, updatedAt = 1730000010000, decrypted = true },
                            { id = "env_2", key = "DATABASE_URL", value = leaked_secrets[2], type = "encrypted", target = { "production", "preview" }, updatedAt = 1730000020000 },
                            { id = "env_3", key = "PREVIEW_FLAG", value = leaked_secrets[3], type = "sensitive", target = { "preview" }, updatedAt = 1730000030000 },
                            { id = "env_4", key = "DEV_JWT_SECRET", value = leaked_secrets[4], type = "secret", target = { "development" }, updatedAt = 1730000040000 },
                        },
                    }),
                }, nil
            end, function()
                local res, err = service.list_env_vars("conn-1", { project_id = "prj_web" })
                test.is_nil(err)
                test.is_true(res.success)
                test.is_true(res.values_redacted)
                test.eq(#res.env_vars, 4)

                local allowed_keys = { id = true, key = true, type = true, target = true, updatedAt = true }
                for _, ev in ipairs(res.env_vars) do
                    test.is_nil(ev.value)
                    test.is_nil(ev.decrypted)
                    for k, _ in pairs(ev) do
                        test.is_true(allowed_keys[k], "unexpected env var metadata key: " .. tostring(k))
                    end
                end
                local encoded = assert(json.encode(res))
                for _, s in ipairs(leaked_secrets) do
                    test.is_true(encoded:find(s, 1, true) == nil, "secret leaked in list_env_vars output: " .. s)
                end

                -- git_branch with missing target or non-preview target in list_env_vars must be rejected with INVALID
                local bad_lb_nil, bad_lb_nil_err = service.list_env_vars("conn-1", {
                    project_id = "prj_web",
                    git_branch = "feat/demo",
                })
                test.is_nil(bad_lb_nil)
                test.eq(bad_lb_nil_err:kind(), errors.INVALID)

                local bad_lb, bad_lb_err = service.list_env_vars("conn-1", {
                    project_id = "prj_web",
                    target = "production",
                    git_branch = "feat/demo",
                })
                test.is_nil(bad_lb)
                test.eq(bad_lb_err:kind(), errors.INVALID)

                -- Client-side target="production" filter excludes preview-only and development-only vars
                local prod_res, prod_err = service.list_env_vars("conn-1", { project_id = "prj_web", target = "production" })
                test.is_nil(prod_err)
                test.is_true(prod_res.success)
                test.eq(#prod_res.env_vars, 2)
                test.eq(prod_res.env_vars[1].key, "PUBLIC_HOST")
                test.eq(prod_res.env_vars[2].key, "DATABASE_URL")
                local prod_encoded = assert(json.encode(prod_res))
                for _, s in ipairs(leaked_secrets) do
                    test.is_true(prod_encoded:find(s, 1, true) == nil)
                end
            end)
        end)

        test.it("reads project, deployments, deployment details, bounded events, and domains while enforcing allowed_project_ids", function()
            local cfg = {
                token = stub_token,
                team_id = "team_acme123",
                access_mode = "read_only",
                allowed_project_ids = "prj_web",
            }
            with_mocks(cfg, function(method, url)
                test.eq(method, "GET")
                if url:find("/v9/projects/prj_web/domains", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            domains = { { name = "app.acme.io", projectId = "prj_web", verified = true } },
                        }),
                    }, nil
                elseif url:find("/v9/projects/prj_web", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "prj_web", name = "web-prod", framework = "nextjs" }),
                    }, nil
                elseif url:find("/v6/deployments", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            deployments = {
                                { uid = "dpl_ok1", name = "web-prod", projectId = "prj_web", readyState = "READY", target = "production", createdAt = 1730000100000 },
                                { uid = "dpl_other", name = "other-app", projectId = "prj_other", readyState = "READY", target = "production", createdAt = 1730000090000 },
                            },
                        }),
                    }, nil
                elseif url:find("/v13/deployments/dpl_ok1", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "dpl_ok1", name = "web-prod", projectId = "prj_web", readyState = "READY", target = "production" }),
                    }, nil
                elseif url:find("/v13/deployments/dpl_other", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "dpl_other", name = "other-app", projectId = "prj_other", readyState = "READY", target = "production" }),
                    }, nil
                elseif url:find("/v13/deployments/my-app-preview.vercel.app", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "dpl_pinned_42", name = "web-prod", projectId = "prj_web", readyState = "READY", target = "preview" }),
                    }, nil
                elseif url:find("/v13/deployments/alias-no-id.vercel.app", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({ name = "web-prod", projectId = "prj_web", readyState = "READY", target = "preview" }),
                    }, nil
                elseif url:find("/v3/deployments/dpl_pinned_42/events", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            { id = "ev_pin", type = "stdout", text = "Pinned build event", created = 1730000100200 },
                        }),
                    }, nil
                elseif url:find("/v3/deployments/dpl_ok1/events", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            { id = "ev_1", type = "stdout", text = "Build succeeded with Bearer " .. stub_token, created = 1730000100100 },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local prj, p_err = service.get_project("conn-1", { project_id = "prj_web" })
                test.is_nil(p_err)
                test.eq(prj.project.name, "web-prod")

                local denied_prj, dp_err = service.get_project("conn-1", { project_id = "prj_other" })
                test.is_nil(denied_prj)
                test.eq(dp_err:kind(), errors.PERMISSION_DENIED)

                local deps, l_err = service.list_deployments("conn-1", {})
                test.is_nil(l_err)
                test.eq(#deps.deployments, 1)
                test.eq(deps.deployments[1].id, "dpl_ok1")
                -- Public list_deployments must NEVER expose unfiltered raw_count or raw_max_created_ms
                test.is_nil(deps.raw_count)
                test.is_nil(deps.raw_max_created_ms)

                local denied_dep, dd_err = service.get_deployment("conn-1", { deployment_id = "dpl_other" })
                test.is_nil(denied_dep)
                test.eq(dd_err:kind(), errors.PERMISSION_DENIED)

                local evs, e_err = service.get_deployment_events("conn-1", { deployment_id = "dpl_ok1" })
                test.is_nil(e_err)
                test.eq(#evs.events, 1)
                test.is_true(evs.events[1].text:find(stub_token, 1, true) == nil)
                test.is_true(evs.events[1].text:find("[REDACTED]", 1, true) ~= nil)

                -- Mutable hostname alias must pin resolved immutable deployment.id (dpl_pinned_42) for /events
                local pin_evs, pin_err = service.get_deployment_events("conn-1", { deployment_id = "my-app-preview.vercel.app" })
                test.is_nil(pin_err)
                test.eq(pin_evs.deployment_id, "dpl_pinned_42")
                test.eq(#pin_evs.events, 1)
                test.eq(pin_evs.events[1].text, "Pinned build event")

                -- Fail closed when allowlist is active and resolved deployment has empty id (never fall back to mutable alias)
                local no_id_evs, no_id_err = service.get_deployment_events("conn-1", { deployment_id = "alias-no-id.vercel.app" })
                test.is_nil(no_id_err)
                test.is_false(no_id_evs.success)
                test.eq(no_id_evs.error_code, "invalid_response")
                test.is_true(no_id_evs.retryable)

                -- Account-wide list_domains denied when allowlist is active
                local denied_dom, ddom_err = service.list_domains("conn-1", {})
                test.is_nil(denied_dom)
                test.eq(ddom_err:kind(), errors.PERMISSION_DENIED)

                local doms, dom_err = service.list_domains("conn-1", { project_id = "prj_web" })
                test.is_nil(dom_err)
                test.eq(doms.domains[1].name, "app.acme.io")
            end)
        end)

        test.it("refuses all 5 writes on read_only connections with zero HTTP calls", function()
            for _, mode in ipairs({ "read_only", nil }) do
                local cfg = { token = stub_token, access_mode = mode }
                local http_called = false
                with_mocks(cfg, function()
                    http_called = true
                    return { status_code = 200, body = "{}" }, nil
                end, function()
                    local r1, e1 = service.redeploy("conn-1", { deployment_id = "dpl_1", name = "web" })
                    test.is_nil(r1)
                    test.eq(e1:kind(), errors.PERMISSION_DENIED)

                    local r2, e2 = service.promote_deployment("conn-1", { project_id = "prj_web", deployment_id = "dpl_1", confirm = true })
                    test.is_nil(r2)
                    test.eq(e2:kind(), errors.PERMISSION_DENIED)

                    local r3, e3 = service.rollback_deployment("conn-1", { project_id = "prj_web", deployment_id = "dpl_1", confirm = true })
                    test.is_nil(r3)
                    test.eq(e3:kind(), errors.PERMISSION_DENIED)

                    local r4, e4 = service.cancel_deployment("conn-1", { deployment_id = "dpl_1" })
                    test.is_nil(r4)
                    test.eq(e4:kind(), errors.PERMISSION_DENIED)

                    local r5, e5 = service.upsert_env_var("conn-1", { project_id = "prj_web", key = "FOO", value = "bar", confirm = true })
                    test.is_nil(r5)
                    test.eq(e5:kind(), errors.PERMISSION_DENIED)

                    test.is_false(http_called)
                end)
            end
        end)

        test.it("enforces confirm=true, authoritative project/deployment allowlists, and WRITE ACL on mutations without echoing secrets", function()
            local cfg = {
                token = stub_token,
                team_id = "team_acme123",
                access_mode = "read_write",
                allowed_project_ids = "prj_web",
            }
            local env_secret_val = "test-env-value-000"
            with_mocks(cfg, function(method, url, opts)
                if method == "GET" and url:find("/v9/projects/web-prod", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "prj_web", name = "web-prod", framework = "nextjs" }) }, nil
                elseif method == "GET" and url:find("/v13/deployments/dpl_old", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "dpl_old", name = "web-prod", projectId = "prj_web" }) }, nil
                elseif method == "GET" and url:find("/v13/deployments/dpl_new", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "dpl_new", name = "web-prod", projectId = "prj_web" }) }, nil
                elseif method == "GET" and url:find("/v13/deployments/dpl_spoof", 1, true) then
                    -- Mutable deployment.name tries to spoof allowed project ID/name while real projectId is foreign
                    return { status_code = 200, body = json.encode({ id = "dpl_spoof", name = "prj_web", projectId = "prj_evil" }) }, nil
                elseif method == "GET" and url:find("/v13/deployments/dpl_other", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "dpl_other", name = "other-app", projectId = "prj_other" }) }, nil
                elseif method == "POST" and url:find("/v13/deployments", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "dpl_new", name = "web-prod", projectId = "prj_web", readyState = "BUILDING" }) }, nil
                elseif method == "POST" and url:find("/v10/projects/prj_web/promote/dpl_new", 1, true) then
                    return { status_code = 201, body = "{}" }, nil
                elseif method == "POST" and url:find("/v9/projects/prj_web/rollback/dpl_old", 1, true) then
                    return { status_code = 201, body = "{}" }, nil
                elseif method == "PATCH" and url:find("/v12/deployments/dpl_old/cancel", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "dpl_old", name = "web-prod", projectId = "prj_web", readyState = "CANCELED" }) }, nil
                elseif method == "POST" and url:find("/v10/projects/prj_web/env", 1, true) then
                    test.is_true(url:find("upsert=true", 1, true) ~= nil)
                    local sent = json.decode(opts.body)
                    test.eq(sent.key, "STRIPE_WEBHOOK_SECRET")
                    test.eq(sent.value, env_secret_val)
                    return {
                        status_code = 200,
                        body = json.encode({
                            created = {
                                id = "env_99",
                                key = "STRIPE_WEBHOOK_SECRET",
                                value = env_secret_val,
                                type = "encrypted",
                                target = { "production" },
                                updatedAt = 1730000500000,
                            },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected: " .. method .. " " .. url })
            end, function(seen_access)
                -- Missing confirm=true must fail with INVALID
                local p_no, pe_no = service.promote_deployment("conn-1", { project_id = "prj_web", deployment_id = "dpl_new" })
                test.is_nil(p_no)
                test.eq(pe_no:kind(), errors.INVALID)

                local rb_no, rbe_no = service.rollback_deployment("conn-1", { project_id = "prj_web", deployment_id = "dpl_old", confirm = false })
                test.is_nil(rb_no)
                test.eq(rbe_no:kind(), errors.INVALID)

                local u_no, ue_no = service.upsert_env_var("conn-1", { project_id = "prj_web", key = "STRIPE_WEBHOOK_SECRET", value = env_secret_val })
                test.is_nil(u_no)
                test.eq(ue_no:kind(), errors.INVALID)

                -- Disallowed project must fail with PERMISSION_DENIED
                local p_forb, pe_forb = service.promote_deployment("conn-1", { project_id = "prj_other", deployment_id = "dpl_new", confirm = true })
                test.is_nil(p_forb)
                test.eq(pe_forb:kind(), errors.PERMISSION_DENIED)

                -- Deployment belonging to another project (or spoofing name == allowed project ID) must fail on promote & rollback
                local p_spoof, pe_spoof = service.promote_deployment("conn-1", { project_id = "prj_web", deployment_id = "dpl_spoof", confirm = true })
                test.is_nil(p_spoof)
                test.eq(pe_spoof:kind(), errors.PERMISSION_DENIED)

                local rb_other, rbe_other = service.rollback_deployment("conn-1", { project_id = "prj_web", deployment_id = "dpl_other", confirm = true })
                test.is_nil(rb_other)
                test.eq(rbe_other:kind(), errors.PERMISSION_DENIED)

                -- Also verify spoofed name is blocked on get_deployment
                local gd_spoof, gde_spoof = service.get_deployment("conn-1", { deployment_id = "dpl_spoof" })
                test.is_nil(gd_spoof)
                test.eq(gde_spoof:kind(), errors.PERMISSION_DENIED)

                -- Project name resolves consistently to allowed prj_web ID on promote
                local pr_by_name, prn_err = service.promote_deployment("conn-1", { project_id = "web-prod", deployment_id = "dpl_new", confirm = true })
                test.is_nil(prn_err)
                test.is_true(pr_by_name.promoted)
                test.eq(pr_by_name.project_id, "prj_web")

                -- Valid writes succeed
                local rd, rd_err = service.redeploy("conn-1", { deployment_id = "dpl_old", target = "production" })
                test.is_nil(rd_err)
                test.eq(rd.deployment.id, "dpl_new")

                local pr, pr_err = service.promote_deployment("conn-1", { project_id = "prj_web", deployment_id = "dpl_new", confirm = true })
                test.is_nil(pr_err)
                test.is_true(pr.promoted)

                local rb, rb_err = service.rollback_deployment("conn-1", { project_id = "prj_web", deployment_id = "dpl_old", confirm = true })
                test.is_nil(rb_err)
                test.is_true(rb.rolled_back)

                local cn, cn_err = service.cancel_deployment("conn-1", { deployment_id = "dpl_old" })
                test.is_nil(cn_err)
                test.is_true(cn.canceled)

                -- Deprecated env var type "secret" must be rejected with INVALID
                local dep_sec, dep_sec_err = service.upsert_env_var("conn-1", {
                    project_id = "prj_web",
                    key = "OLD_KEY",
                    value = env_secret_val,
                    type = "secret",
                    target = { "production" },
                    confirm = true,
                })
                test.is_nil(dep_sec)
                test.eq(dep_sec_err:kind(), errors.INVALID)

                -- Explicit empty target={} array must be rejected with INVALID (not defaulted to preview)
                local empty_t, empty_t_err = service.upsert_env_var("conn-1", {
                    project_id = "prj_web",
                    key = "EMPTY_TARGET_KEY",
                    value = env_secret_val,
                    type = "encrypted",
                    target = {},
                    confirm = true,
                })
                test.is_nil(empty_t)
                test.eq(empty_t_err:kind(), errors.INVALID)

                -- Non-string env var type (123, true, {}) must be rejected with INVALID
                for _, bad_type in ipairs({ 123, true, {} }) do
                    local bt, bt_err = service.upsert_env_var("conn-1", {
                        project_id = "prj_web",
                        key = "BAD_TYPE_KEY",
                        value = env_secret_val,
                        type = bad_type,
                        target = { "production" },
                        confirm = true,
                    })
                    test.is_nil(bt)
                    test.eq(bt_err:kind(), errors.INVALID)
                end

                -- git_branch with multi-target {"preview","production"} must be rejected with INVALID (preview-only)
                local bad_br_multi, bad_br_multi_err = service.upsert_env_var("conn-1", {
                    project_id = "prj_web",
                    key = "BRANCH_KEY",
                    value = env_secret_val,
                    type = "encrypted",
                    target = { "preview", "production" },
                    git_branch = "feat/demo",
                    confirm = true,
                })
                test.is_nil(bad_br_multi)
                test.eq(bad_br_multi_err:kind(), errors.INVALID)

                -- git_branch without "preview" target must be rejected with INVALID
                local bad_br, bad_br_err = service.upsert_env_var("conn-1", {
                    project_id = "prj_web",
                    key = "BRANCH_KEY",
                    value = env_secret_val,
                    type = "encrypted",
                    target = { "production" },
                    git_branch = "feat/demo",
                    confirm = true,
                })
                test.is_nil(bad_br)
                test.eq(bad_br_err:kind(), errors.INVALID)

                local up, up_err = service.upsert_env_var("conn-1", {
                    project_id = "prj_web",
                    key = "STRIPE_WEBHOOK_SECRET",
                    value = env_secret_val,
                    type = "encrypted",
                    target = { "production" },
                    confirm = true,
                })
                test.is_nil(up_err)
                test.is_true(up.upserted)
                test.is_nil(up.env_var.value)
                local encoded = assert(json.encode(up))
                test.is_true(encoded:find(env_secret_val, 1, true) == nil, "upsert_env_var must never echo secret value")

                local saw_write = false
                for _, mask in ipairs(seen_access) do
                    if mask == service._component.ACCESS.WRITE then saw_write = true end
                end
                test.is_true(saw_write)
            end)

            -- Even when allowed_project_ids is unset, cross-project deployment_id mismatch must be rejected on promote AND redeploy
            with_mocks({ token = stub_token, access_mode = "read_write" }, function(method, url)
                if method == "GET" and url:find("/v13/deployments/dpl_other", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "dpl_other", name = "other-app", projectId = "prj_other" }) }, nil
                elseif method == "GET" and url:find("/v9/projects/prj_web", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "prj_web", name = "web-prod" }) }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected: " .. method .. " " .. url })
            end, function()
                local mm, mme = service.promote_deployment("conn-1", { project_id = "prj_web", deployment_id = "dpl_other", confirm = true })
                test.is_nil(mm)
                test.eq(mme:kind(), errors.PERMISSION_DENIED)

                local rd_mm, rd_mme = service.redeploy("conn-1", { project_id = "prj_web", deployment_id = "dpl_other", name = "web-prod" })
                test.is_nil(rd_mm)
                test.eq(rd_mme:kind(), errors.PERMISSION_DENIED)
            end)

            -- Redeploy with allowed_project_ids containing two projects must reject mixing dpl from prj_a with project_id = prj_b
            -- and must reject forging a.name = "prj_forbidden" when allowed_project_ids = "prj_a"
            with_mocks({ token = stub_token, access_mode = "read_write", allowed_project_ids = "prj_a, prj_b" }, function(method, url)
                if method == "GET" and url:find("/v13/deployments/dpl_a1", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "dpl_a1", name = "app-a", projectId = "prj_a" }) }, nil
                elseif method == "GET" and url:find("/v9/projects/prj_b", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "prj_b", name = "app-b" }) }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected: " .. method .. " " .. url })
            end, function()
                local mix, mix_err = service.redeploy("conn-1", { project_id = "prj_b", deployment_id = "dpl_a1" })
                test.is_nil(mix)
                test.eq(mix_err:kind(), errors.PERMISSION_DENIED)

                local forge, forge_err = service.redeploy("conn-1", { deployment_id = "dpl_a1", name = "prj_forbidden" })
                test.is_nil(forge)
                test.eq(forge_err:kind(), errors.PERMISSION_DENIED)

                local bad_name, bad_name_err = service.redeploy("conn-1", { deployment_id = "dpl_a1", name = "../evil" })
                test.is_nil(bad_name)
                test.eq(bad_name_err:kind(), errors.INVALID)
            end)
        end)

        test.it("redacts 5xx upstream bodies and refuses 3xx / cross-origin redirects", function()
            local cfg = { token = stub_token, access_mode = "read_only" }
            with_mocks(cfg, function(_method, url)
                if url:find("/v2/user", 1, true) then
                    return {
                        status_code = 502,
                        body = "<html>internal crash Bearer " .. stub_token .. " secret_internal_trace</html>",
                    }, nil
                elseif url:find("/v9/projects/prj_redir", 1, true) then
                    return { status_code = 302, body = "" }, nil
                elseif url:find("/v9/projects/prj_xorigin", 1, true) then
                    return { status_code = 200, url = "https://evil.example.com/v9/projects", body = "{}" }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local fail502, e502 = service.get_user("conn-1")
                test.is_nil(e502)
                test.is_false(fail502.success)
                test.eq(fail502.status_code, 502)
                test.eq(fail502.details, "[5xx response body redacted]")
                test.is_true(tostring(fail502.error):find("secret_internal_trace", 1, true) == nil)
                test.is_true(tostring(fail502.error):find(stub_token, 1, true) == nil)

                local r302, e302 = service.get_project("conn-1", { project_id = "prj_redir" })
                test.is_nil(r302)
                test.eq(e302:kind(), errors.PERMISSION_DENIED)

                local rx, ex = service.get_project("conn-1", { project_id = "prj_xorigin" })
                test.is_nil(rx)
                test.eq(ex:kind(), errors.PERMISSION_DENIED)
            end)
        end)

        test.it("fails closed on malformed 2xx JSON and propagates non-404 get_project failures (429/503) under name allowlists", function()
            -- Malformed 200 HTML/proxy body, empty 200, 204 "", 200 null, and wrong-shape {} 200 must fail closed across all non-list endpoints
            for _, bad_reply in ipairs({
                { status_code = 200, body = "<html>502 proxy html masquerading as 200</html>" },
                { status_code = 200, body = "" },
                { status_code = 204, body = "" },
                { status_code = 200, body = "null" },
                { status_code = 200, body = "{}" },
            }) do
                with_mocks({ token = stub_token, access_mode = "read_write" }, function()
                    return bad_reply, nil
                end, function()
                    local bad_ld, e1 = service.list_deployments("conn-1", {})
                    test.is_nil(e1)
                    test.is_false(bad_ld.success)
                    test.eq(bad_ld.error_code, "invalid_response")
                    test.is_true(bad_ld.retryable)

                    local bad_tc, e2 = service.test_connection("conn-1")
                    test.is_nil(e2)
                    test.is_false(bad_tc.success)
                    test.eq(bad_tc.error_code, "invalid_response")
                    test.is_true(bad_tc.retryable)

                    local bad_u, e3 = service.get_user("conn-1")
                    test.is_nil(e3)
                    test.is_false(bad_u.success)
                    test.eq(bad_u.error_code, "invalid_response")

                    local bad_p, e4 = service.get_project("conn-1", { project_id = "prj_web" })
                    test.is_nil(e4)
                    test.is_false(bad_p.success)
                    test.eq(bad_p.error_code, "invalid_response")

                    local bad_d, e5 = service.get_deployment("conn-1", { deployment_id = "dpl_1" })
                    test.is_nil(e5)
                    test.is_false(bad_d.success)
                    test.eq(bad_d.error_code, "invalid_response")

                    local bad_rd, e6 = service.redeploy("conn-1", { deployment_id = "dpl_1", name = "web-prod" })
                    test.is_nil(e6)
                    test.is_false(bad_rd.success)
                    test.eq(bad_rd.error_code, "invalid_response")

                    local bad_up, e7 = service.upsert_env_var("conn-1", {
                        project_id = "prj_web",
                        key = "API_KEY",
                        value = "secret_val",
                        confirm = true,
                    })
                    test.is_nil(e7)
                    test.is_false(bad_up.success)
                    test.eq(bad_up.error_code, "invalid_response")
                end)
            end

            -- check_project_ref_allowed must propagate invalid_response on 200 {} (never misclassify as PERMISSION_DENIED)
            with_mocks({ token = stub_token, access_mode = "read_only", allowed_project_ids = "web-prod" }, function()
                return { status_code = 200, body = "{}" }, nil
            end, function()
                local gp, gp_err = service.get_project("conn-1", { project_id = "prj_web" })
                test.is_nil(gp_err)
                test.is_false(gp.success)
                test.eq(gp.error_code, "invalid_response")
            end)

            -- Object-wrapped list error {"deployments":{"error":"oops"}} must fail closed with invalid_response (never return empty array)
            with_mocks({ token = stub_token, access_mode = "read_only" }, function()
                return { status_code = 200, body = '{"deployments":{"error":"oops"}}' }, nil
            end, function()
                local bad, err = service.list_deployments("conn-1", {})
                test.is_nil(err)
                test.is_false(bad.success)
                test.eq(bad.error_code, "invalid_response")
                test.is_true(bad.retryable)
            end)

            -- get_deployment_events must reject non-array JSON object {"error":{}} with invalid_response
            with_mocks({ token = stub_token, access_mode = "read_only" }, function()
                return { status_code = 200, body = '{"error":{"code":"internal"}}' }, nil
            end, function()
                local ev, ev_err = service.get_deployment_events("conn-1", { deployment_id = "dpl_1" })
                test.is_nil(ev_err)
                test.is_false(ev.success)
                test.eq(ev.error_code, "invalid_response")
                test.is_true(ev.retryable)
            end)

            -- test_connection with team_id must fail closed when get_team returns 200 {}
            with_mocks({ token = stub_token, team_id = "team_acme123", access_mode = "read_only" }, function(_method, url)
                if url:find("/v2/user", 1, true) then
                    return { status_code = 200, body = json.encode({ user = { id = "usr_1", username = "alice" } }) }, nil
                end
                return { status_code = 200, body = "{}" }, nil
            end, function()
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_false(tc.success)
                test.eq(tc.error_code, "invalid_response")
            end)

            -- Non-404 get_project failure (429 and 503) under name-based allowed_project_ids must propagate cleanly
            for _, tc in ipairs({
                { status = 429, kind = "rate_limited", body = '{"error":{"code":"rate_limited","message":"Too many requests"}}' },
                { status = 503, kind = "server_error", body = "service unavailable" },
            }) do
                local cfg = { token = stub_token, access_mode = "read_only", allowed_project_ids = "web-prod" }
                with_mocks(cfg, function(_method, url)
                    if url:find("/v6/deployments", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({
                                deployments = {
                                    { uid = "dpl_1", name = "web-prod", projectId = "prj_web", readyState = "READY", createdAt = 1730000100000 },
                                },
                            }),
                        }, nil
                    elseif url:find("/v9/projects/prj_web", 1, true) then
                        return { status_code = tc.status, headers = { ["Retry-After"] = "4" }, body = tc.body }, nil
                    elseif url:find("/v13/deployments/dpl_1", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({ id = "dpl_1", name = "web-prod", projectId = "prj_web", readyState = "READY" }),
                        }, nil
                    end
                    return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
                end, function()
                    local gp, gp_err = service.get_project("conn-1", { project_id = "prj_web" })
                    test.is_nil(gp_err)
                    test.is_false(gp.success)
                    test.eq(gp.status_code, tc.status)
                    test.eq(gp.error_kind, tc.kind)

                    local ld, ld_err = service.list_deployments("conn-1", {})
                    test.is_nil(ld_err)
                    test.is_false(ld.success)
                    test.eq(ld.status_code, tc.status)
                    test.eq(ld.error_kind, tc.kind)

                    local gd, gd_err = service.get_deployment("conn-1", { deployment_id = "dpl_1" })
                    test.is_nil(gd_err)
                    test.is_false(gd.success)
                    test.eq(gd.status_code, tc.status)
                    test.eq(gd.error_kind, tc.kind)
                end)
            end
        end)

        test.it("verifies Vercel webhook x-vercel-signature with constant-time HMAC-SHA1", function()
            local cfg = {
                token = stub_token,
                webhook_secret = stub_webhook_secret,
                access_mode = "read_only",
            }
            local payload = '{"type":"deployment.error","payload":{"deployment":{"id":"dpl_123"}}}'
            local good_sig = assert(hash.hmac_sha1(payload, stub_webhook_secret))

            with_mocks(cfg, function()
                error("verify_webhook_signature must not make outbound HTTP calls")
            end, function()
                local ok_res, ok_err = service.verify_webhook_signature("conn-1", {
                    payload = payload,
                    signature = good_sig,
                })
                test.is_nil(ok_err)
                test.is_true(ok_res.success)
                test.is_true(ok_res.valid)
                test.eq(ok_res.algorithm, "hmac-sha1")

                -- Case-insensitive hex signature accepted
                local up_res, up_err = service.verify_webhook_signature("conn-1", {
                    payload = payload,
                    x_vercel_signature = good_sig:upper(),
                })
                test.is_nil(up_err)
                test.is_true(up_res.valid)

                -- Tampered payload rejected
                local bad_res, bad_err = service.verify_webhook_signature("conn-1", {
                    payload = payload .. " ",
                    signature = good_sig,
                })
                test.is_nil(bad_err)
                test.is_false(bad_res.valid)

                -- Malformed/wrong-length signature rejected cleanly
                local short_res, short_err = service.verify_webhook_signature("conn-1", {
                    payload = payload,
                    signature = "not-a-valid-sha1",
                })
                test.is_nil(short_err)
                test.is_false(short_res.valid)

                -- Secret never leaked in result
                local enc = assert(json.encode(ok_res))
                test.is_true(enc:find(stub_webhook_secret, 1, true) == nil)
            end)

            -- Missing webhook_secret returns INVALID
            with_mocks({ token = stub_token, access_mode = "read_only" }, function()
                return { status_code = 200, body = "{}" }, nil
            end, function()
                local miss, m_err = service.verify_webhook_signature("conn-1", {
                    payload = payload,
                    signature = good_sig,
                })
                test.is_nil(miss)
                test.eq(m_err:kind(), errors.INVALID)
            end)
        end)

        test.it("redeploys a deployment to the source deployment's target", function()
            local cfg = { token = stub_token, access_mode = "read_write" }
            local targets = { dpl_prod = "production", dpl_stage = "staging" }
            local posted = {}
            with_mocks(cfg, function(method, url, opts)
                if method == "GET" then
                    local id = url:match("/v13/deployments/([%w_]+)")
                    return { status_code = 200, body = json.encode({ id = id, name = "web", projectId = "prj_web", target = targets[id] }) }, nil
                end
                posted[#posted + 1] = json.decode(opts.body)
                return { status_code = 200, body = json.encode({ id = "dpl_new", name = "web", projectId = "prj_web" }) }, nil
            end, function()
                assert(service.redeploy("conn-1", { deployment_id = "dpl_prod" }))
                assert(service.redeploy("conn-1", { deployment_id = "dpl_stage", name = "web" }))
                assert(service.redeploy("conn-1", { deployment_id = "dpl_preview" }))
                assert(service.redeploy("conn-1", { deployment_id = "dpl_prod", target = "preview" }))
                test.eq(posted[1].target, "production")
                test.eq(posted[2].target, "staging")
                test.is_nil(posted[3].target)
                test.eq(posted[4].target, "preview")
            end)
        end)

        test.it("flags deployment events cut at the limit", function()
            local available = 3
            with_mocks({ token = stub_token, access_mode = "read_only" }, function(_method, url)
                local events = {}
                for i = 1, math.min(available, tonumber(url:match("limit=(%d+)"))) do
                    events[i] = { type = "stdout", created = 1730000000000 + i, text = "line " .. i }
                end
                return { status_code = 200, body = json.encode(events) }, nil
            end, function()
                local cut = assert(service.get_deployment_events("conn-1", { deployment_id = "dpl_1", limit = 2 }))
                test.eq(#cut.events, 2)
                test.is_true(cut.truncated)
                local whole = assert(service.get_deployment_events("conn-1", { deployment_id = "dpl_1", limit = 3 }))
                test.eq(#whole.events, 3)
                test.is_nil(whole.truncated)
            end)
        end)

        test.it("discovers projects from every page of the continuation token", function()
            with_mocks({ token = stub_token, access_mode = "read_only" }, function(_method, url)
                test.not_nil(url:find("/v10/projects", 1, true))
                local second = url:find("from=JBSWY3DPEHPK3PXP", 1, true) ~= nil
                return {
                    status_code = 200,
                    body = json.encode({
                        projects = { { id = second and "prj_two" or "prj_one", name = second and "two" or "one" } },
                        pagination = { count = 1, next = (not second) and "JBSWY3DPEHPK3PXP" or nil },
                    }),
                }, nil
            end, function()
                local disc, err = service.discover_resources("conn-1")
                test.is_nil(err)
                test.eq(#disc.resources, 2)
                test.eq(disc.resources[2].id, "prj_two")
                local page = assert(service.list_projects("conn-1", {}))
                test.eq(page.next_from, "JBSWY3DPEHPK3PXP")
            end)
        end)

        test.it("reports an environment variable rejected in the failed list", function()
            local secret = "rejected-secret-value"
            with_mocks({ token = stub_token, access_mode = "read_write" }, function()
                return {
                    status_code = 201,
                    body = json.encode({
                        created = json.decode("[]"),
                        failed = { { error = { code = "ENV_CONFLICT", message = "Variable rejected: " .. secret, key = "API_URL" } } },
                    }),
                }, nil
            end, function()
                local res, err = service.upsert_env_var("conn-1", { project_id = "prj_web", key = "API_URL", value = secret, confirm = true })
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.error_code, "ENV_CONFLICT")
                test.is_false(res.retryable)
                test.not_nil(res.error:find("Variable rejected", 1, true))
                test.is_nil(res.error:find(secret, 1, true))
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

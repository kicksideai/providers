-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Live integration test for volatile Wippy registry overlay + RAM env.storage.memory
-- projection with ZERO plaintext secrets in the registry and ZERO durable history commits:
--   1. Default project_storage_entry is false (opt-in); READ-only test_connection
--      and discover_resources never mutate registry/overlay.
--   2. Syncing projects into volatile registry.overlay("kickside.s3:projection") +
--      env.storage.memory (versioned ${env:...} placeholders); ZERO durable registry versions
--      created; ZERO plaintext secrets anywhere in config.aws or env.variable entries.
--   3. Live cloudstorage.get(projected_id):presigned_get_url(...) succeeds before
--      AND after credential rotation (verifying new key is embedded in signature, old
--      versioned env pair is wiped/removed, and failed rotations never corrupt live v1 keys).
--   4. Collision with another connection's projected_entry_name is refused cleanly.
--   5. Real least-privilege tests: runs reconciler + LOCAL hub + event subscriptions under
--      ONLY projection_writer policies AND wake_reconcilers under ONLY projection_wake*
--      policies (ZERO app:user!).
--   6. Invalidating a projected connection (errors.INVALID, e.g. STS session_token)
--      prunes its stale projected entries, while transient errors preserve them.
--   7. Real kickside.component:component tests for ACCESS.ADMIN refusal and
--      ACCESS.DELETE-only cleanup + missing-component idempotency.

local test = require("test")
local channel = require("channel")
local registry = require("registry")
local cloudstorage = require("cloudstorage")
local contract = require("contract")
local env = require("env")
local funcs = require("funcs")
local json = require("json")
local security = require("security")
local time = require("time")
local uuid = require("uuid")
local component = require("component")
local projection = require("projection")
local reconciler = require("reconciler")
local service = require("service")
local api = require("api")

local function define_tests()
    test.describe("s3 volatile overlay + env.storage.memory projection", function()
        test.it("projects zero-plaintext ${env:...} entries into volatile overlay with zero history commits, opens via cloudstorage.get, rotates keys, blocks collisions, and cleans up on delete", function()
            local svc = assert(component.get_service())
            local slug = "r2-uploads-" .. uuid.v4():sub(1, 8)
            local expected_s3_id = "kickside.s3.projected:" .. slug
            local expected_aws_id = "kickside.s3.projected:" .. slug .. ".aws"

            local conn_a = uuid.v4()
            local ak_v1 = "R2PROJKEY0001ALPHA"
            local sk_v1 = "R2ProjSecret0001ValueAlpha"
            local fp_v1 = assert(projection.credential_fingerprint(ak_v1, sk_v1))
            local env_v1 = assert(projection.credential_env_targets(slug, fp_v1))
            local expected_ak_id = env_v1.ak_env_id
            local expected_sk_id = env_v1.sk_env_id
            local reg_a = svc:register({
                component_id = conn_a,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "R2 Uploads" },
                private_context = {
                    provider_preset = "cloudflare_r2",
                    endpoint_url = "https://proj123.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "kickside-uploads-prod",
                    access_key_id = ak_v1,
                    secret_access_key = sk_v1,
                    path_style = true,
                    access_mode = "read_only",
                    project_storage_entry = true,
                    projected_entry_name = slug,
                },
            })
            test.is_true(reg_a.success, tostring(reg_a.error))

            -- READ-only test_connection & discover_resources must NEVER mutate overlay/registry,
            -- even when the connection has project_storage_entry = true!
            local ro_slug = "r2-ro-" .. uuid.v4():sub(1, 8)
            local ro_s3_id = "kickside.s3.projected:" .. ro_slug
            local ro_aws_id = "kickside.s3.projected:" .. ro_slug .. ".aws"
            local orig_svc_cmp = service._component
            local orig_http = api._http
            service._component = {
                ACCESS = component.ACCESS,
                get_runtime_context = function()
                    return {
                        provider_preset = "cloudflare_r2",
                        endpoint_url = "https://proj123.r2.cloudflarestorage.com",
                        region = "auto",
                        default_bucket = "kickside-uploads-prod",
                        access_key_id = ak_v1,
                        secret_access_key = sk_v1,
                        path_style = true,
                        access_mode = "read_only",
                        project_storage_entry = true,
                        projected_entry_name = ro_slug,
                    }, nil
                end,
            }
            api._http = {
                request = function()
                    return {
                        status_code = 200,
                        headers = {},
                        body = "<ListBucketResult><Name>kickside-uploads-prod</Name><Prefix/><KeyCount>0</KeyCount><IsTruncated>false</IsTruncated></ListBucketResult>",
                    }, nil
                end,
            }
            local tc_res, tc_err = service.test_connection("ro-conn-check")
            local dr_res, dr_err = service.discover_resources("ro-conn-check")
            service._component = orig_svc_cmp
            api._http = orig_http
            test.is_nil(tc_err, tostring(tc_err))
            test.is_true(tc_res.success)
            test.eq(tc_res.projected_entry_id, ro_s3_id)
            test.is_nil(dr_err, tostring(dr_err))
            test.is_true(dr_res.success)
            test.is_nil(registry.get(ro_s3_id), "test_connection/discover_resources must NOT mutate registry")
            test.is_nil(registry.get(ro_aws_id), "test_connection/discover_resources must NOT mutate registry")

            local client_def = assert(contract.get("kickside.s3:client"))
            local client_a = assert(client_def:open("kickside.s3.connection:connection", { component_id = conn_a }))

            -- Project into volatile overlay + env.storage.memory (idempotent if wake_reconcilers already ran).
            local synced, s_err = client_a:sync_projected_storage({})
            test.is_nil(s_err, tostring(s_err))
            test.is_true(synced.success)
            test.is_true(synced.projected)
            test.eq(synced.entry_id, expected_s3_id)
            test.eq(synced.aws_entry_id, expected_aws_id)

            -- Verify projected entries are purely in volatile overlay, NEVER in durable registry history!
            local versions_after_sync = assert(registry.versions())
            for _, ver in ipairs(versions_after_sync) do
                local vid = ver:id()
                if type(vid) == "number" and vid > 0 then
                    local hist_snap = assert(registry.snapshot_at(vid))
                    local dur_s3, _ = hist_snap:get(expected_s3_id)
                    local dur_aws, _ = hist_snap:get(expected_aws_id)
                    local dur_ak, _ = hist_snap:get(expected_ak_id)
                    local dur_sk, _ = hist_snap:get(expected_sk_id)
                    test.is_nil(dur_s3, "cloudstorage.s3 must NEVER be committed to durable registry history")
                    test.is_nil(dur_aws, "config.aws must NEVER be committed to durable registry history")
                    test.is_nil(dur_ak, "env.variable (.ak) must NEVER be committed to durable registry history")
                    test.is_nil(dur_sk, "env.variable (.sk) must NEVER be committed to durable registry history")
                end
            end

            -- Second sync is idempotent.
            local synced2, s2_err = client_a:sync_projected_storage({})
            test.is_nil(s2_err)
            test.is_true(synced2.projected)
            test.is_false(synced2.changed)

            -- Inspect via get_projected_entry without leaking secrets.
            local info, i_err = client_a:get_projected_entry({})
            test.is_nil(i_err)
            test.is_true(info.exists)
            test.eq(info.entry_id, expected_s3_id)
            test.eq(info.bucket, "kickside-uploads-prod")

            -- CRITICAL: Verify ZERO plaintext secrets and ZERO deprecated *_env fields in config.aws!
            local aws_entry, ae_err = registry.get(expected_aws_id)
            test.is_nil(ae_err)
            test.eq(aws_entry.kind, "config.aws")
            test.is_true(aws_entry.meta.private)
            test.eq(aws_entry.meta.projected_by, "kickside.s3")
            test.eq(aws_entry.meta.connection_id, conn_a)
            test.eq(aws_entry.data.access_key_id, "${env:" .. env_v1.ak_var .. "}")
            test.eq(aws_entry.data.secret_access_key, "${env:" .. env_v1.sk_var .. "}")
            test.is_nil(aws_entry.data.access_key_id_env)
            test.is_nil(aws_entry.data.secret_access_key_env)

            local serialized_aws = assert(json.encode(aws_entry))
            test.is_true(serialized_aws:find(ak_v1, 1, true) == nil, "plaintext access_key_id must NEVER appear in config.aws")
            test.is_true(serialized_aws:find(sk_v1, 1, true) == nil, "plaintext secret_access_key must NEVER appear in config.aws")

            local ak_entry = assert(registry.get(expected_ak_id))
            local sk_entry = assert(registry.get(expected_sk_id))
            test.eq(ak_entry.kind, "env.variable")
            test.eq(sk_entry.kind, "env.variable")
            test.eq(ak_entry.data.variable, env_v1.ak_var)
            test.eq(sk_entry.data.variable, env_v1.sk_var)
            test.is_true(ak_entry.meta.private)
            test.is_true(sk_entry.meta.private)
            test.eq(ak_entry.data.storage, "kickside.s3.projection:secret_store")
            test.eq(sk_entry.data.storage, "kickside.s3.projection:secret_store")
            test.is_true(assert(json.encode(ak_entry)):find(ak_v1, 1, true) == nil)
            test.is_true(assert(json.encode(sk_entry)):find(sk_v1, 1, true) == nil)

            -- Verify cloudstorage.s3 entry is discoverable via registry.find.
            local found, f_err = registry.find({ [".kind"] = "cloudstorage.s3" })
            test.is_nil(f_err)
            local matched = false
            for _, entry in ipairs(found or {}) do
                if entry.id == expected_s3_id then
                    matched = true
                    test.eq(entry.data.config, expected_aws_id)
                    test.eq(entry.data.bucket, "kickside-uploads-prod")
                    test.eq(entry.data.endpoint, "https://proj123.r2.cloudflarestorage.com")
                end
            end
            test.is_true(matched, "expected projected cloudstorage.s3 entry to be discoverable")

            -- REAL native Wippy cloudstorage.get() + presigned_get_url() using RAM-backed ${env:...} placeholders!
            local storage, cs_err = cloudstorage.get(expected_s3_id)
            test.is_nil(cs_err, tostring(cs_err))
            local url_v1, p_err = storage:presigned_get_url("test/file.txt", { expiration = 300 })
            test.is_nil(p_err, tostring(p_err))
            test.is_true(url_v1:find("https://proj123.r2.cloudflarestorage.com/kickside-uploads-prod/test/file.txt", 1, true) ~= nil, url_v1)
            test.is_true(url_v1:find(ak_v1, 1, true) ~= nil, "presigned URL should be signed with v1 access key from RAM env")
            storage:release()

            -- Credential rotation: rotate keys in kickside.component (encrypted DB store) and sync,
            -- verifying new versioned <fp2> pair is active, old <fp1> pair is wiped & removed, and cloudstorage.get signs with v2!
            local ak_v2 = "R2PROJKEY0002BETA"
            local sk_v2 = "R2ProjSecret0002RotatedBeta"
            local fp_v2 = assert(projection.credential_fingerprint(ak_v2, sk_v2))
            local env_v2 = assert(projection.credential_env_targets(slug, fp_v2))
            local upd = svc:update({
                component_id = conn_a,
                commands = {
                    {
                        type = "PATCH_CONTEXT",
                        payload = {
                            component_id = conn_a,
                            patch = {},
                            secret_changes = {
                                { path = { "access_key_id" }, value = ak_v2 },
                                { path = { "secret_access_key" }, value = sk_v2 },
                            },
                        },
                    },
                },
            })
            test.is_true(upd.success, tostring(upd.error))
            local rotated, rot_err = client_a:sync_projected_storage({})
            test.is_nil(rot_err, tostring(rot_err))
            test.is_true(rotated.projected)
            local aws_after = assert(registry.get(expected_aws_id))
            test.neq(aws_after.meta.secret_fingerprint, aws_entry.meta.secret_fingerprint)
            test.eq(aws_after.data.access_key_id, "${env:" .. env_v2.ak_var .. "}")
            test.eq(aws_after.data.secret_access_key, "${env:" .. env_v2.sk_var .. "}")
            test.not_nil(registry.get(env_v2.ak_env_id))
            test.not_nil(registry.get(env_v2.sk_env_id))
            test.is_nil(registry.get(env_v1.ak_env_id), "superseded v1 .ak entry must be removed after rotation")
            test.is_nil(registry.get(env_v1.sk_env_id), "superseded v1 .sk entry must be removed after rotation")
            test.is_true(assert(json.encode(aws_after)):find(ak_v2, 1, true) == nil)
            test.is_true(assert(json.encode(aws_after)):find(sk_v2, 1, true) == nil)

            local storage_v2, cs2_err = cloudstorage.get(expected_s3_id)
            test.is_nil(cs2_err, tostring(cs2_err))
            local url_v2, p2_err = storage_v2:presigned_get_url("test/file.txt", { expiration = 300 })
            test.is_nil(p2_err, tostring(p2_err))
            test.is_true(url_v2:find(ak_v2, 1, true) ~= nil, "presigned URL should reflect rotated v2 access key")
            storage_v2:release()

            -- Verify rotated entries still do NOT appear in ANY durable registry history version!
            local versions_after_rot = assert(registry.versions())
            for _, ver in ipairs(versions_after_rot) do
                local vid = ver:id()
                if type(vid) == "number" and vid > 0 then
                    local hist_snap_rot = assert(registry.snapshot_at(vid))
                    local dur_rot_s3, _ = hist_snap_rot:get(expected_s3_id)
                    local dur_rot_aws, _ = hist_snap_rot:get(expected_aws_id)
                    local dur_rot_ak, _ = hist_snap_rot:get(env_v2.ak_env_id)
                    local dur_rot_sk, _ = hist_snap_rot:get(env_v2.sk_env_id)
                    test.is_nil(dur_rot_s3, "rotated cloudstorage.s3 must NEVER appear in durable registry history")
                    test.is_nil(dur_rot_aws, "rotated config.aws must NEVER appear in durable registry history")
                    test.is_nil(dur_rot_ak, "rotated env.variable (.ak) must NEVER appear in durable registry history")
                    test.is_nil(dur_rot_sk, "rotated env.variable (.sk) must NEVER appear in durable registry history")
                end
            end

            -- Collision protection: a DIFFERENT connection requesting the same slug is rejected.
            local conn_b = uuid.v4()
            local reg_b = svc:register({
                component_id = conn_b,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Conflicting R2" },
                private_context = {
                    endpoint_url = "https://other999.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "other-bucket",
                    access_key_id = "R2OTHERKEY0002",
                    secret_access_key = "R2OtherSecret0002Value",
                    path_style = true,
                    project_storage_entry = true,
                    projected_entry_name = slug,
                },
            })
            test.is_true(reg_b.success, tostring(reg_b.error))
            local client_b = assert(client_def:open("kickside.s3.connection:connection", { component_id = conn_b }))
            local col_res, col_err = client_b:sync_projected_storage({})
            test.is_nil(col_res)
            test.not_nil(col_err)
            test.is_true(tostring(col_err):find("already owned", 1, true) ~= nil, tostring(col_err))

            -- Removing conn_b (after marking deleting_at matching real component deletion) must NOT delete conn_a's projected entries.
            svc:delete({ component_id = conn_b })
            local rem_b, rb_err = projection.remove_connection(conn_b)
            test.is_nil(rb_err, tostring(rb_err))
            test.eq(#rem_b.deleted_ids, 0, "rem_b deleted unexpected ids: " .. table.concat(rem_b.deleted_ids, ","))
            test.not_nil(registry.get(expected_s3_id))

            -- Deleting conn_a via kickside.component + kickside.contract:deletable removes ALL 4 projected entries cleanly.
            svc:delete({ component_id = conn_a })
            local del_def = assert(contract.get("kickside.contract:deletable"))
            local del_inst = assert(del_def:open("kickside.s3.connection:connection", { component_id = conn_a }))
            local del_res, d_err = del_inst:delete({})
            test.is_nil(d_err, tostring(d_err))
            test.not_nil(del_res)
            test.is_nil(registry.get(expected_s3_id))
            test.is_nil(registry.get(expected_aws_id))
            test.is_nil(registry.get(env_v2.ak_env_id))
            test.is_nil(registry.get(env_v2.sk_env_id))

            -- Verify durable registry history still contains ZERO projected entries after delete!
            local versions_after_del = assert(registry.versions())
            for _, ver in ipairs(versions_after_del) do
                local vid = ver:id()
                if type(vid) == "number" and vid > 0 then
                    local hist_snap_del = assert(registry.snapshot_at(vid))
                    local dur_del_s3, _ = hist_snap_del:get(expected_s3_id)
                    test.is_nil(dur_del_s3)
                end
            end
        end)

        test.it("isolates foo-bar vs foo_bar RAM env vars via SHA-256 so deleting one never overwrites or wipes the other", function()
            local svc = assert(component.get_service())
            local cid_dash = uuid.v4()
            local cid_under = uuid.v4()
            local base = "iso" .. uuid.v4():sub(1, 6)
            local slug_dash = base .. "-bar"
            local slug_under = base .. "_bar"

            local fp_dash = assert(projection.credential_fingerprint("KEYDASH1111", "SecretDash1111Value"))
            local fp_under = assert(projection.credential_fingerprint("KEYUNDER2222", "SecretUnder2222Value"))
            local vars_dash = assert(projection.credential_env_targets(slug_dash, fp_dash))
            local vars_under = assert(projection.credential_env_targets(slug_under, fp_under))
            test.neq(vars_dash.ak_var, vars_under.ak_var)
            test.neq(vars_dash.sk_var, vars_under.sk_var)

            local cfg_dash = {
                endpoint_url = "https://dash.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "dash-bucket",
                access_key_id = "KEYDASH1111",
                secret_access_key = "SecretDash1111Value",
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = slug_dash,
            }
            local cfg_under = {
                endpoint_url = "https://under.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "under-bucket",
                access_key_id = "KEYUNDER2222",
                secret_access_key = "SecretUnder2222Value",
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = slug_under,
            }
            test.is_true(svc:register({
                component_id = cid_dash,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Dash R2" },
                private_context = cfg_dash,
            }).success)
            test.is_true(svc:register({
                component_id = cid_under,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Under R2" },
                private_context = cfg_under,
            }).success)

            local r1, e1 = projection.sync_connection(cid_dash, cfg_dash)
            test.is_nil(e1, tostring(e1))
            test.is_true(r1.projected)

            local r2, e2 = projection.sync_connection(cid_under, cfg_under)
            test.is_nil(e2, tostring(e2))
            test.is_true(r2.projected)

            -- Both sign independently with their own distinct keys!
            local st_dash = assert(cloudstorage.get(r1.entry_id))
            local u_dash = assert(st_dash:presigned_get_url("a.txt", { expiration = 300 }))
            test.is_true(u_dash:find("KEYDASH1111", 1, true) ~= nil, u_dash)
            st_dash:release()

            local st_under = assert(cloudstorage.get(r2.entry_id))
            local u_under = assert(st_under:presigned_get_url("b.txt", { expiration = 300 }))
            test.is_true(u_under:find("KEYUNDER2222", 1, true) ~= nil, u_under)
            st_under:release()

            -- Deleting slug_under via component delete + deletable leaves slug_dash 100% intact and signing!
            svc:delete({ component_id = cid_under })
            local del_def = assert(contract.get("kickside.contract:deletable"))
            local del_u = assert(del_def:open("kickside.s3.connection:connection", { component_id = cid_under }))
            assert(del_u:delete({}))

            local st_dash2 = assert(cloudstorage.get(r1.entry_id))
            local u_dash2 = assert(st_dash2:presigned_get_url("a.txt", { expiration = 300 }))
            test.is_true(u_dash2:find("KEYDASH1111", 1, true) ~= nil, "deleting foo_bar must never wipe foo-bar")
            st_dash2:release()

            svc:delete({ component_id = cid_dash })
            local del_d = assert(del_def:open("kickside.s3.connection:connection", { component_id = cid_dash }))
            assert(del_d:delete({}))
        end)

        test.it("uses stateless versioned <fp16> pairs so failed remove, sk write, config.aws apply, or live re-sync never corrupts live v1 credentials", function()
            local svc = assert(component.get_service())
            local cid = uuid.v4()
            local slug = "r2-rb-" .. uuid.v4():sub(1, 8)
            local cfg_v1 = {
                endpoint_url = "https://rb.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "rb-bucket",
                access_key_id = "KEYRBV1ORIG",
                secret_access_key = "SecretRbV1OrigValue",
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = slug,
            }
            local fp_v1 = assert(projection.credential_fingerprint(cfg_v1.access_key_id, cfg_v1.secret_access_key))
            local env_v1 = assert(projection.credential_env_targets(slug, fp_v1))
            test.is_true(svc:register({
                component_id = cid,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Rollback R2" },
                private_context = cfg_v1,
            }).success)
            local r1 = assert(projection.sync_connection(cid, cfg_v1))
            test.eq(assert(env.get(env_v1.ak_var)), "KEYRBV1ORIG")
            test.eq(assert(env.get(env_v1.sk_var)), "SecretRbV1OrigValue")

            -- 1. Simulate Phase A overlay changes:apply() failure during remove_connection -> v1 RAM MUST NOT be wiped!
            local orig_reg = projection._registry
            projection._registry = {
                overlay = function(owner: string)
                    local real_ov, err = orig_reg.overlay(owner)
                    if not real_ov then return nil, err end
                    return {
                        get = function(_, id) return real_ov:get(id) end,
                        find = function(_, f) return real_ov:find(f) end,
                        changes = function(_)
                            return {
                                delete = function() end,
                                apply = function()
                                    return nil, errors.new({ kind = errors.UNAVAILABLE, message = "simulated overlay apply failure" })
                                end,
                            }
                        end,
                    }, nil
                end,
            }
            local ok_rem, err_rem = pcall(function()
                local rem_res, r_err = projection.remove_connection(cid, cfg_v1)
                test.is_nil(rem_res)
                test.not_nil(r_err)
                test.eq(assert(env.get(env_v1.ak_var)), "KEYRBV1ORIG", "RAM ak must NOT be wiped when overlay apply fails")
                test.eq(assert(env.get(env_v1.sk_var)), "SecretRbV1OrigValue", "RAM sk must NOT be wiped when overlay apply fails")
            end)
            projection._registry = orig_reg
            if not ok_rem then error(err_rem) end

            -- 2. Simulate Step 2 (sk write failure) during rotation to v2 -> staged v2 pair cleaned up,
            --    live v1 RAM & cloudstorage.get() remain 100% uncorrupted (stateless, zero last_ak_by_var)!
            local cfg_v2_sk_fail = {
                endpoint_url = "https://rb.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "rb-bucket",
                access_key_id = "KEYRBV2NEW",
                secret_access_key = "test-secret-v2-0002",
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = slug,
            }
            local fp_v2_sk = assert(projection.credential_fingerprint(cfg_v2_sk_fail.access_key_id, cfg_v2_sk_fail.secret_access_key))
            local env_v2_sk = assert(projection.credential_env_targets(slug, fp_v2_sk))
            local orig_env = projection._env
            projection._env = {
                set = function(k: string, v: string)
                    if k == env_v2_sk.sk_var and v == "test-secret-v2-0002" then
                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "simulated sk set failure" })
                    end
                    return orig_env.set(k, v)
                end,
            }
            local ok_rot, err_rot = pcall(function()
                local rot_res, rot_err = projection.sync_connection(cid, cfg_v2_sk_fail)
                test.is_nil(rot_res)
                test.not_nil(rot_err)
                test.is_nil(registry.get(env_v2_sk.ak_env_id), "failed v2 staged .ak entry must be cleaned up")
                test.is_nil(registry.get(env_v2_sk.sk_env_id), "failed v2 staged .sk entry must be cleaned up")
                test.eq(assert(env.get(env_v1.ak_var)), "KEYRBV1ORIG", "live v1 ak must be untouched")
                test.eq(assert(env.get(env_v1.sk_var)), "SecretRbV1OrigValue", "live v1 sk must be untouched")
                local st_v1 = assert(cloudstorage.get(r1.entry_id))
                local u_v1 = assert(st_v1:presigned_get_url("check.txt", { expiration = 300 }))
                test.is_true(u_v1:find("KEYRBV1ORIG", 1, true) ~= nil, "live v1 cloudstorage must still sign with v1")
                st_v1:release()
            end)
            projection._env = orig_env
            if not ok_rot then error(err_rot) end

            -- 3. Simulate Step 3 (config.aws apply failure) during rotation to v3 -> staged v3 pair cleaned up,
            --    live v1 RAM & cloudstorage.get() remain 100% uncorrupted!
            local cfg_v3_aws_fail = {
                endpoint_url = "https://rb.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "rb-bucket",
                access_key_id = "KEYRBV3NEW",
                secret_access_key = "test-secret-v3-0003",
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = slug,
            }
            local fp_v3 = assert(projection.credential_fingerprint(cfg_v3_aws_fail.access_key_id, cfg_v3_aws_fail.secret_access_key))
            local env_v3 = assert(projection.credential_env_targets(slug, fp_v3))
            projection._registry = {
                overlay = function(owner: string)
                    local real_ov, err = orig_reg.overlay(owner)
                    if not real_ov then return nil, err end
                    return {
                        get = function(_, id) return real_ov:get(id) end,
                        find = function(_, f) return real_ov:find(f) end,
                        changes = function(_)
                            local real_ch = real_ov:changes()
                            local touches_aws = false
                            return {
                                create = function(_, e)
                                    if e and e.kind == "config.aws" then touches_aws = true end
                                    real_ch:create(e)
                                end,
                                update = function(_, e)
                                    if e and e.kind == "config.aws" then touches_aws = true end
                                    real_ch:update(e)
                                end,
                                delete = function(_, id) real_ch:delete(id) end,
                                apply = function(_)
                                    if touches_aws then
                                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "simulated config.aws apply failure" })
                                    end
                                    return real_ch:apply()
                                end,
                            }
                        end,
                    }, nil
                end,
            }
            local ok_v3, err_v3 = pcall(function()
                local rot3, err3 = projection.sync_connection(cid, cfg_v3_aws_fail)
                test.is_nil(rot3)
                test.not_nil(err3)
                test.is_nil(registry.get(env_v3.ak_env_id), "failed v3 staged .ak entry must be cleaned up")
                test.is_nil(registry.get(env_v3.sk_env_id), "failed v3 staged .sk entry must be cleaned up")
                test.eq(assert(env.get(env_v1.ak_var)), "KEYRBV1ORIG", "live v1 ak must remain untouched")
                test.eq(assert(env.get(env_v1.sk_var)), "SecretRbV1OrigValue", "live v1 sk must remain untouched")
                local st_v1 = assert(cloudstorage.get(r1.entry_id))
                local u_v1 = assert(st_v1:presigned_get_url("check2.txt", { expiration = 300 }))
                test.is_true(u_v1:find("KEYRBV1ORIG", 1, true) ~= nil, "live v1 cloudstorage must still sign with v1 after Step 3 failure")
                st_v1:release()
            end)
            projection._registry = orig_reg
            if not ok_v3 then error(err_v3) end

            -- 4. Simulate transient errors.UNAVAILABLE on sk_var during a RE-SYNC of already-live v1
            --    (created_new_envs == false) -> MUST preserve error kind UNAVAILABLE (not PERMISSION_DENIED)
            --    and MUST NEVER wipe live v1 ak_var!
            local orig_env2 = projection._env
            projection._env = {
                set = function(k: string, v: string)
                    if k == env_v1.sk_var then
                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "transient env store busy" })
                    end
                    return orig_env2.set(k, v)
                end,
            }
            local ok_resync, err_resync = pcall(function()
                local rs_res, rs_err = projection.sync_connection(cid, cfg_v1)
                test.is_nil(rs_res)
                test.not_nil(rs_err)
                test.is_true(errors.is(rs_err, errors.UNAVAILABLE), "transient env.set failure must preserve UNAVAILABLE kind: " .. tostring(rs_err))
                test.is_false(errors.is(rs_err, errors.PERMISSION_DENIED), "must not mask UNAVAILABLE as PERMISSION_DENIED")
                test.eq(assert(env.get(env_v1.ak_var)), "KEYRBV1ORIG", "re-sync sk failure must NEVER wipe live v1 ak_var")
                test.eq(assert(env.get(env_v1.sk_var)), "SecretRbV1OrigValue", "live v1 sk_var must remain intact")
                local st_v1 = assert(cloudstorage.get(r1.entry_id))
                local u_v1 = assert(st_v1:presigned_get_url("check3.txt", { expiration = 300 }))
                test.is_true(u_v1:find("KEYRBV1ORIG", 1, true) ~= nil, "live v1 cloudstorage must still sign with v1 after transient re-sync error")
                st_v1:release()
            end)
            projection._env = orig_env2
            if not ok_resync then error(err_resync) end

            -- 5. Simulate concurrent promotion race: Worker A stages v4, then BEFORE Worker A's Step 3
            --    fails, Worker B promotes v4 live! Worker A's cleanup_staged_env_pair MUST see v4 is
            --    already promoted and skip cleanup completely, leaving v4 RAM + overlay + signing intact!
            local cfg_v4_race = {
                endpoint_url = "https://rb.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "rb-bucket",
                access_key_id = "KEYRBV4RACE",
                secret_access_key = "SecretRbV4RaceValue",
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = slug,
            }
            local fp_v4 = assert(projection.credential_fingerprint(cfg_v4_race.access_key_id, cfg_v4_race.secret_access_key))
            local env_v4 = assert(projection.credential_env_targets(slug, fp_v4))
            local worker_b_promoted = false
            projection._registry = {
                overlay = function(owner: string)
                    local real_ov, err = orig_reg.overlay(owner)
                    if not real_ov then return nil, err end
                    return {
                        get = function(_, id) return real_ov:get(id) end,
                        find = function(_, f) return real_ov:find(f) end,
                        changes = function(_)
                            local real_ch = real_ov:changes()
                            local touches_aws = false
                            return {
                                create = function(_, e)
                                    if e and e.kind == "config.aws" then touches_aws = true end
                                    real_ch:create(e)
                                end,
                                update = function(_, e)
                                    if e and e.kind == "config.aws" then touches_aws = true end
                                    real_ch:update(e)
                                end,
                                delete = function(_, id) real_ch:delete(id) end,
                                apply = function(_)
                                    if touches_aws and not worker_b_promoted then
                                        worker_b_promoted = true
                                        -- Worker B concurrently updates DB + promotes v4 live through the single-writer actor!
                                        local saved_reg = projection._registry
                                        projection._registry = orig_reg
                                        test.is_true(svc:update({
                                            component_id = cid,
                                            commands = {
                                                {
                                                    type = "PATCH_CONTEXT",
                                                    payload = {
                                                        component_id = cid,
                                                        patch = {},
                                                        secret_changes = {
                                                            { path = { "access_key_id" }, value = cfg_v4_race.access_key_id },
                                                            { path = { "secret_access_key" }, value = cfg_v4_race.secret_access_key },
                                                        },
                                                    },
                                                },
                                            },
                                        }).success)
                                        local b_res, b_err = projection.sync_connection(cid, cfg_v4_race)
                                        projection._registry = saved_reg
                                        test.is_nil(b_err, tostring(b_err))
                                        test.is_true(b_res.projected)
                                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "simulated worker A Step 3 failure after worker B promoted v4" })
                                    end
                                    return real_ch:apply()
                                end,
                            }
                        end,
                    }, nil
                end,
            }
            local ok_v4, err_v4 = pcall(function()
                local a_res, a_err = projection.sync_connection(cid, cfg_v4_race)
                test.is_nil(a_res)
                test.not_nil(a_err)
                test.is_true(worker_b_promoted)
                -- Worker A's cleanup MUST have skipped wiping/deleting v4 because Worker B promoted it!
                test.not_nil(registry.get(env_v4.ak_env_id), "concurrently promoted v4 .ak must NOT be deleted")
                test.not_nil(registry.get(env_v4.sk_env_id), "concurrently promoted v4 .sk must NOT be deleted")
                test.eq(assert(env.get(env_v4.ak_var)), "KEYRBV4RACE", "concurrently promoted v4 ak_var must NOT be wiped")
                test.eq(assert(env.get(env_v4.sk_var)), "SecretRbV4RaceValue", "concurrently promoted v4 sk_var must NOT be wiped")
                local st_v4 = assert(cloudstorage.get(r1.entry_id))
                local u_v4 = assert(st_v4:presigned_get_url("check4.txt", { expiration = 300 }))
                test.is_true(u_v4:find("KEYRBV4RACE", 1, true) ~= nil, "concurrently promoted v4 cloudstorage must keep signing with v4")
                st_v4:release()
            end)
            projection._registry = orig_reg
            if not ok_v4 then error(err_v4) end

            -- Clean removal wipes RAM and deletes all 4 entries (mark deleting_at first matching production!).
            svc:delete({ component_id = cid })
            local del_def = assert(contract.get("kickside.contract:deletable"))
            local del_inst = assert(del_def:open("kickside.s3.connection:connection", { component_id = cid }))
            assert(del_inst:delete({}))
            test.is_nil(registry.get(r1.entry_id))
            test.is_nil(registry.get(r1.aws_entry_id))
            test.is_nil(registry.get(env_v1.ak_env_id))
            test.is_nil(registry.get(env_v1.sk_env_id))
            test.is_nil(registry.get(env_v4.ak_env_id))
            test.is_nil(registry.get(env_v4.sk_env_id))
        end)

        test.it("serializes concurrent sync, DB key rotation, reconcile, and delete through the single-writer LOCAL actor with zero live-dependency or env-missing races", function()
            local svc = assert(component.get_service())
            local cid = uuid.v4()
            local slug = "r2-conc-" .. uuid.v4():sub(1, 8)
            local s3_id = "kickside.s3.projected:" .. slug
            local base_cfg = {
                endpoint_url = "https://conc.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "conc-bucket",
                access_key_id = "KEYCONC0000",
                secret_access_key = "test-secret-conc-0000",
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = slug,
            }
            test.is_true(svc:register({
                component_id = cid,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Conc R2" },
                private_context = base_cfg,
            }).success)

            local client_def = assert(contract.get("kickside.s3:client"))
            local client = assert(client_def:open("kickside.s3.connection:connection", { component_id = cid }))
            assert(client:sync_projected_storage({}))

            -- Also register a transient peer connection that gets created/synced/deleted concurrently!
            local peer_cid = uuid.v4()
            local peer_slug = "r2-peer-" .. uuid.v4():sub(1, 8)
            test.is_true(svc:register({
                component_id = peer_cid,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Peer R2" },
                private_context = {
                    endpoint_url = "https://peer.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "peer-bucket",
                    access_key_id = "KEYPEER0001",
                    secret_access_key = "test-secret-peer-0001",
                    path_style = true,
                    project_storage_entry = true,
                    projected_entry_name = peer_slug,
                },
            }).success)

            local done = channel.new(6)
            local failures: { string } = {}
            local function record_err(label: string, err: any)
                if err ~= nil then
                    failures[#failures + 1] = label .. ": " .. tostring(err)
                end
            end

            -- Coroutine 1 & 2: Rapidly rotate credentials in DB + sync_projected_storage
            for w = 1, 2 do
                coroutine.spawn(function()
                    for iter = 1, 4 do
                        local ak = "KEYCONC" .. tostring(w) .. "00" .. tostring(iter)
                        local sk = "test-secret-conc-" .. tostring(w) .. "-" .. tostring(iter)
                        local upd = svc:update({
                            component_id = cid,
                            commands = {
                                {
                                    type = "PATCH_CONTEXT",
                                    payload = {
                                        component_id = cid,
                                        patch = {},
                                        secret_changes = {
                                            { path = { "access_key_id" }, value = ak },
                                            { path = { "secret_access_key" }, value = sk },
                                        },
                                    },
                                },
                            },
                        })
                        if not upd.success then
                            record_err("update", upd.error)
                        else
                            local _, s_err = client:sync_projected_storage({})
                            record_err("sync_w" .. tostring(w), s_err)
                        end
                    end
                    done:send(true)
                end)
            end

            -- Coroutine 3 & 4: Hammer reconcile_once() concurrently while rotations are in flight
            for r = 1, 2 do
                coroutine.spawn(function()
                    for _ = 1, 5 do
                        local stats, r_err = reconciler.reconcile_once()
                        record_err("reconcile_" .. tostring(r), r_err)
                        if stats and stats.sync_errors > 0 then
                            record_err("reconcile_sync_errors_" .. tostring(r), stats.last_error or "sync_errors > 0")
                        end
                    end
                    done:send(true)
                end)
            end

            -- Coroutine 5: Sync & delete peer connection concurrently (real svc:delete + deletable teardown)
            coroutine.spawn(function()
                local peer_client = assert(client_def:open("kickside.s3.connection:connection", { component_id = peer_cid }))
                local _, ps_err = peer_client:sync_projected_storage({})
                record_err("peer_sync", ps_err)
                local svc_del = svc:delete({ component_id = peer_cid })
                if not svc_del or not svc_del.success then
                    record_err("peer_svc_delete", svc_del and svc_del.error or "svc:delete failed")
                end
                local del_def_p = assert(contract.get("kickside.contract:deletable"))
                local _, pd_err = del_def_p:open("kickside.s3.connection:connection", { component_id = peer_cid }):delete({})
                record_err("peer_delete", pd_err)
                done:send(true)
            end)

            -- Coroutine 6: Repeatedly acquire cloudstorage.get() + sign presigned URLs under live rotation!
            coroutine.spawn(function()
                for _ = 1, 6 do
                    local st, cs_err = cloudstorage.get(s3_id)
                    if cs_err or not st then
                        record_err("cloudstorage_get", cs_err)
                    else
                        local url, p_err = st:presigned_get_url("concurrent.txt", { expiration = 300 })
                        if p_err or type(url) ~= "string" or url:find("KEYCONC", 1, true) == nil then
                            record_err("presign", p_err or ("unexpected url: " .. tostring(url)))
                        end
                        st:release()
                    end
                end
                done:send(true)
            end)

            for _ = 1, 6 do
                done:receive()
            end

            test.eq(#failures, 0, "concurrent projection races observed: " .. table.concat(failures, " | "))

            -- Final state must be completely converged and signing with the EXACT latest DB key!
            local final_stats, fs_err = reconciler.reconcile_once()
            test.is_nil(fs_err, tostring(fs_err))
            test.eq(final_stats.sync_errors, 0, tostring(final_stats.last_error))
            local latest_rctx, rctx_err = component.get_runtime_context(cid, component.ACCESS.READ)
            test.is_nil(rctx_err, tostring(rctx_err))
            local latest_db_ak = tostring(latest_rctx.access_key_id or "")
            test.is_true(latest_db_ak:find("KEYCONC", 1, true) ~= nil, latest_db_ak)
            local st_final = assert(cloudstorage.get(s3_id))
            local u_final = assert(st_final:presigned_get_url("final.txt", { expiration = 300 }))
            test.is_true(u_final:find(latest_db_ak, 1, true) ~= nil, "expected exact latest DB key " .. latest_db_ak .. " in " .. u_final)
            st_final:release()
            test.is_nil(registry.get("kickside.s3.projected:" .. peer_slug))

            svc:delete({ component_id = cid })
            local del_def_c = assert(contract.get("kickside.contract:deletable"))
            assert(del_def_c:open("kickside.s3.connection:connection", { component_id = cid }):delete({}))
            test.is_nil(registry.get(s3_id))
        end)

        test.it("enforces DB-authoritative actor RPC: zero secrets over IPC, ignores stale sync, blocks post-delete sync and spoofed live remove", function()
            -- D3: verify no public prune_orphans bypass of actor serialization.
            test.is_nil(projection.prune_orphans, "public prune_orphans must not bypass actor serialization")

            local svc = assert(component.get_service())
            local cid = uuid.v4()
            local slug = "r2-dba-" .. uuid.v4():sub(1, 8)
            local s3_id = "kickside.s3.projected:" .. slug
            local ak_v1 = "KEYDBAUTH0001"
            local sk_v1 = "dummy-dbauth-0001"
            local ak_v2 = "KEYDBAUTH0002"
            local sk_v2 = "dummy-dbauth-0002"

            test.is_true(svc:register({
                component_id = cid,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "DB Auth R2" },
                private_context = {
                    endpoint_url = "https://dbauth.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "dbauth-bucket",
                    access_key_id = ak_v1,
                    secret_access_key = sk_v1,
                    path_style = true,
                    project_storage_entry = true,
                    projected_entry_name = slug,
                },
            }).success)

            -- (c1) Intercept dispatch_request IPC payload to prove ZERO cfg/secrets cross IPC!
            local seen_payloads: { any } = {}
            local orig_funcs = projection._funcs
            projection._funcs = {
                call = function(fn_id: string, payload: any)
                    seen_payloads[#seen_payloads + 1] = payload
                    return orig_funcs.call(fn_id, payload)
                end,
            }
            local ok_ipc, err_ipc = pcall(function()
                local s_res, s_err = projection.sync_connection(cid, {
                    access_key_id = "SHOULD_NEVER_SEND",
                    secret_access_key = "should-never-send",
                })
                test.is_nil(s_err, tostring(s_err))
                test.is_true(s_res.projected)
                test.eq(#seen_payloads, 1)
                test.eq(seen_payloads[1].op, "sync")
                test.eq(seen_payloads[1].component_id, cid)
                test.is_nil(seen_payloads[1].cfg)
                test.is_nil(seen_payloads[1].access_key_id)
                test.is_nil(seen_payloads[1].secret_access_key)
                test.is_nil(seen_payloads[1].projected_entry_name)
            end)
            projection._funcs = orig_funcs
            if not ok_ipc then error(err_ipc) end

            -- (c2) Calling dispatch_request directly with cfg/secret fields MUST be rejected with INVALID!
            local bad_disp, bad_disp_err = funcs.call("kickside.s3.projection:dispatch_request", {
                op = "sync",
                component_id = cid,
                request_id = uuid.v4(),
                reply_pid = tostring(process.pid()),
                reply_topic = "test.never",
                cfg = { secret_access_key = "forbidden" },
            })
            test.is_nil(bad_disp)
            test.not_nil(bad_disp_err)
            test.is_true(errors.is(bad_disp_err, errors.INVALID), tostring(bad_disp_err))

            -- (a) Rotate DB to v2, then send a stale sync request (even passing stale v1 cfg) ->
            --     actor MUST read authoritative DB and project v2 (NEVER reverting to v1)!
            test.is_true(svc:update({
                component_id = cid,
                commands = {
                    {
                        type = "PATCH_CONTEXT",
                        payload = {
                            component_id = cid,
                            patch = {},
                            secret_changes = {
                                { path = { "access_key_id" }, value = ak_v2 },
                                { path = { "secret_access_key" }, value = sk_v2 },
                            },
                        },
                    },
                },
            }).success)
            local late_res, late_err = projection.sync_connection(cid, {
                endpoint_url = "https://dbauth.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "dbauth-bucket",
                access_key_id = ak_v1,
                secret_access_key = sk_v1,
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = slug,
            })
            test.is_nil(late_err, tostring(late_err))
            test.is_true(late_res.projected)
            local st_v2 = assert(cloudstorage.get(s3_id))
            local u_v2 = assert(st_v2:presigned_get_url("dbauth.txt", { expiration = 300 }))
            test.is_true(u_v2:find(ak_v2, 1, true) ~= nil, "actor must project authoritative v2, got: " .. u_v2)
            test.is_true(u_v2:find(ak_v1, 1, true) == nil, "stale v1 must never be projected")
            st_v2:release()

            -- (d) Spoofed remove on an active, non-deleting, opted-in connection MUST be refused!
            local spoof_rem, spoof_err = projection.remove_connection(cid)
            test.is_nil(spoof_rem)
            test.not_nil(spoof_err)
            test.is_true(errors.is(spoof_err, errors.PERMISSION_DENIED), "spoofed live remove must be refused: " .. tostring(spoof_err))
            test.not_nil(registry.get(s3_id), "live projected entry must survive spoofed remove")

            -- (b) After svc:delete (deleting_at ~= nil), a late sync request MUST NOT re-project
            --     and MUST prune any leftover projected entries!
            svc:delete({ component_id = cid })
            local post_del_sync, pds_err = projection.sync_connection(cid)
            test.is_nil(pds_err, tostring(pds_err))
            test.is_false(post_del_sync.projected)
            test.is_nil(registry.get(s3_id), "late sync after svc:delete must prune, never re-project")
            test.is_nil(registry.get("kickside.s3.projected:" .. slug .. ".aws"))
        end)

        test.it("executes node-local reconciler + LOCAL hub + event subscriptions + wake_reconcilers under ONLY least-privilege policies (ZERO app:user)", function()
            local svc = assert(component.get_service())
            local slug = "r2-lp-" .. uuid.v4():sub(1, 8)
            local expected_s3_id = "kickside.s3.projected:" .. slug
            local expected_aws_id = "kickside.s3.projected:" .. slug .. ".aws"
            local lp_fp = assert(projection.credential_fingerprint("R2LPKEY0001", "R2LpSecret0001Value"))
            local lp_env = assert(projection.credential_env_targets(slug, lp_fp))
            local expected_ak_id = lp_env.ak_env_id
            local expected_sk_id = lp_env.sk_env_id

            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Least Priv R2" },
                private_context = {
                    provider_preset = "cloudflare_r2",
                    endpoint_url = "https://lp123.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "lp-bucket",
                    access_key_id = "R2LPKEY0001",
                    secret_access_key = "R2LpSecret0001Value",
                    path_style = true,
                    project_storage_entry = true,
                    projected_entry_name = slug,
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            -- Build a strict least-privilege scope containing ONLY kickside.s3.security:projection_writer
            -- policies (including projection_writer_reply!) — ZERO app:user wildcard!
            local lp_scope = assert(security.new_scope({
                assert(security.policy("kickside.s3.security:projection_writer_overlay")),
                assert(security.policy("kickside.s3.security:projection_writer_entries")),
                assert(security.policy("kickside.s3.security:projection_writer_endpoints")),
                assert(security.policy("kickside.s3.security:projection_writer_db")),
                assert(security.policy("kickside.s3.security:projection_writer_env")),
                assert(security.policy("kickside.s3.security:projection_writer_hub")),
                assert(security.policy("kickside.s3.security:projection_writer_events")),
                assert(security.policy("kickside.s3.security:projection_writer_reply")),
                assert(security.policy("kickside.s3.security:projection_writer_component")),
                assert(security.policy("kickside.s3.security:projection_writer_secrets")),
                assert(security.policy("app:allow_lp_probe")),
            }))

            local lp_reply_topic = "s3.lp.reply." .. uuid.v4()
            local lp_reply_ch = process.listen(lp_reply_topic)
            local res, err = funcs.new()
                :with_actor(security.new_actor("system:s3-reconciler-test", {}))
                :with_scope(lp_scope)
                :call("app:least_priv_reconcile_probe", {
                    reply_pid = tostring(process.pid()),
                    reply_topic = lp_reply_topic,
                })
            test.is_nil(err, tostring(err))
            test.is_true(res.registered)
            test.is_true(res.subscribed)
            test.is_true(res.replied)
            test.is_true(res.stats.projected >= 1)
            local got_reply = lp_reply_ch:receive()
            process.unlisten(lp_reply_ch)
            test.is_true(type(got_reply) == "table" and got_reply.replied == true)

            -- Also exercise live sync_projected_storage RPC through the actor under ONLY real
            -- module_access + module_runtime + projection_admin + minimal test host component read
            -- (ZERO app:user and ZERO borrowed service_only projection_writer_* policies!).
            local admin_lp_scope = assert(security.new_scope({
                assert(security.policy("kickside.s3.security:module_access")),
                assert(security.policy("kickside.s3.security:module_runtime")),
                assert(security.policy("kickside.s3.security:projection_admin")),
                assert(security.policy("app:test_host_component_config")),
                assert(security.policy("app:test_host_component_db")),
            }))
            local lp_sync_res, lp_sync_err = funcs.new()
                :with_actor(security.actor())
                :with_scope(admin_lp_scope)
                :with_context({ component_id = conn_id })
                :call("kickside.s3.connection:sync_projected_storage", {})
            test.is_nil(lp_sync_err, tostring(lp_sync_err))
            test.is_true(lp_sync_res.projected)

            -- Also prove kickside.s3.connection:get_projected_entry works under a stripped
            -- reader scope containing ONLY module_access + module_runtime + minimal test host
            -- component read (ZERO app:user, ZERO projection_admin, ZERO projection_writer_*!).
            local reader_lp_scope = assert(security.new_scope({
                assert(security.policy("kickside.s3.security:module_access")),
                assert(security.policy("kickside.s3.security:module_runtime")),
                assert(security.policy("app:test_host_component_config")),
                assert(security.policy("app:test_host_component_db")),
            }))
            local lp_get_res, lp_get_err = funcs.new()
                :with_actor(security.actor())
                :with_scope(reader_lp_scope)
                :with_context({ component_id = conn_id })
                :call("kickside.s3.connection:get_projected_entry", {})
            test.is_nil(lp_get_err, tostring(lp_get_err))
            test.is_true(lp_get_res and lp_get_res.success)
            test.is_true(lp_get_res.projected)
            test.is_true(lp_get_res.exists)
            test.eq(lp_get_res.entry_id, expected_s3_id)
            test.eq(lp_get_res.bucket, "lp-bucket")

            -- Verify kickside.s3.projection:wake_reconcilers succeeds under a stripped scope containing
            -- ONLY projection_wake*, plus allow_wake_reconcilers (ZERO wildcard app:user!).
            local wake_scope = assert(security.new_scope({
                assert(security.policy("kickside.s3.security:projection_wake")),
                assert(security.policy("kickside.s3.security:projection_wake_local")),
                assert(security.policy("kickside.s3.security:projection_wake_send")),
                assert(security.policy("app:allow_wake_reconcilers")),
            }))
            local wake_res, wake_err = funcs.new()
                :with_actor(security.new_actor("system:s3-wake-test", {}))
                :with_scope(wake_scope)
                :call("kickside.s3.projection:wake_reconcilers", {
                    projection = { body = { worker_config = { hub_name = reconciler.HUB_NAME } } },
                    range = { to_seq = 42 },
                })
            test.is_nil(wake_err, tostring(wake_err))
            test.eq(wake_res.last_seq, 42)

            test.not_nil(registry.get(expected_s3_id))
            test.not_nil(registry.get(expected_aws_id))
            test.not_nil(registry.get(expected_ak_id))
            test.not_nil(registry.get(expected_sk_id))

            svc:delete({ component_id = conn_id })
            local del_def = assert(contract.get("kickside.contract:deletable"))
            local del_inst = assert(del_def:open("kickside.s3.connection:connection", { component_id = conn_id }))
            assert(del_inst:delete({}))
            test.is_nil(registry.get(expected_s3_id))
            test.is_nil(registry.get(expected_aws_id))
            test.is_nil(registry.get(expected_ak_id))
            test.is_nil(registry.get(expected_sk_id))
        end)

        test.it("fails closed on STS session_token and path_style=false when projecting", function()
            local svc = assert(component.get_service())
            local cid_sts = uuid.v4()
            test.is_true(svc:register({
                component_id = cid_sts,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "STS Blocked R2" },
                private_context = {
                    endpoint_url = "https://s3.us-east-1.amazonaws.com",
                    region = "us-east-1",
                    default_bucket = "sts-bucket",
                    access_key_id = "ASIAEXAMPLE000000001",
                    secret_access_key = "dummy-sts-0001",
                    session_token = "temporary-sts-session-token",
                    path_style = true,
                    project_storage_entry = true,
                    projected_entry_name = "sts-blocked",
                },
            }).success)
            local res_sts, err_sts = projection.sync_connection(cid_sts)
            svc:delete({ component_id = cid_sts })
            test.is_nil(res_sts)
            test.not_nil(err_sts)
            test.is_true(errors.is(err_sts, errors.INVALID))
            test.is_true(tostring(err_sts):find("session_token", 1, true) ~= nil)

            local cid_vh = uuid.v4()
            test.is_true(svc:register({
                component_id = cid_vh,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "VH Blocked R2" },
                private_context = {
                    endpoint_url = "https://s3.us-east-1.amazonaws.com",
                    region = "us-east-1",
                    default_bucket = "vh-bucket",
                    access_key_id = "AKIAEXAMPLE000000001",
                    secret_access_key = "dummy-perm-0001",
                    path_style = false,
                    project_storage_entry = true,
                    projected_entry_name = "vh-blocked",
                },
            }).success)
            local res_vh, err_vh = projection.sync_connection(cid_vh)
            svc:delete({ component_id = cid_vh })
            test.is_nil(res_vh)
            test.not_nil(err_vh)
            test.is_true(errors.is(err_vh, errors.INVALID))
            test.is_true(tostring(err_vh):find("path-style", 1, true) ~= nil)
        end)

        test.it("reconciles with zero drift, paginates ASC, preserves on transient errors, and prunes both orphans and INVALID-config entries", function()
            local svc = assert(component.get_service())
            local slug = "r2-boot-" .. uuid.v4():sub(1, 8)
            local expected_s3_id = "kickside.s3.projected:" .. slug
            local expected_aws_id = "kickside.s3.projected:" .. slug .. ".aws"

            local conn_id = uuid.v4()
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Boot Reconcile R2" },
                private_context = {
                    provider_preset = "cloudflare_r2",
                    endpoint_url = "https://boot123.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "boot-bucket",
                    access_key_id = "R2BOOTKEY0001",
                    secret_access_key = "R2BootSecret0001Value",
                    path_style = true,
                    project_storage_entry = true,
                    projected_entry_name = slug,
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local client_def = assert(contract.get("kickside.s3:client"))
            local client = assert(client_def:open("kickside.s3.connection:connection", { component_id = conn_id }))
            local first_sync, fs_err = client:sync_projected_storage({})
            test.is_nil(fs_err, tostring(fs_err))
            test.is_true(first_sync.projected)
            local title_after_sync = assert(registry.get(expected_s3_id)).meta.title

            -- Register & project a live connection, then mark it deleted in DB so the REAL
            -- single-writer LOCAL reconciler actor prunes all 4 orphaned entries with zero drift!
            local orphan_cid = uuid.v4()
            local orphan_slug = "r2-orphan-" .. uuid.v4():sub(1, 8)
            local orphan_s3_id = "kickside.s3.projected:" .. orphan_slug
            local orphan_aws_id = "kickside.s3.projected:" .. orphan_slug .. ".aws"
            local orphan_cfg = {
                endpoint_url = "https://orphan123.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "orphan-bucket",
                access_key_id = "R2ORPHAN0001",
                secret_access_key = "dummy-secret-0001",
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = orphan_slug,
            }
            test.is_true(svc:register({
                component_id = orphan_cid,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Orphan R2" },
                private_context = orphan_cfg,
            }).success)
            assert(projection.sync_connection(orphan_cid))
            test.not_nil(registry.get(orphan_s3_id))
            svc:delete({ component_id = orphan_cid })

            local stats, r_err = reconciler.reconcile_once()
            test.is_nil(r_err, tostring(r_err))
            test.eq(stats.sync_errors, 0, tostring(stats.last_error))
            test.is_true(stats.projected >= 1)
            test.eq(assert(registry.get(expected_s3_id)).meta.title, title_after_sync)
            test.is_nil(registry.get(orphan_s3_id))
            test.is_nil(registry.get(orphan_aws_id))

            -- Test errors.INVALID pruning through the REAL single-writer LOCAL actor:
            -- if an existing projected connection is updated to STS session_token in DB,
            -- reconciler MUST NOT protect it and MUST prune its stale entries!
            local invalid_cid = uuid.v4()
            local invalid_slug = "r2-inv-" .. uuid.v4():sub(1, 8)
            local invalid_s3_id = "kickside.s3.projected:" .. invalid_slug
            local inv_cfg = {
                endpoint_url = "https://inv123.r2.cloudflarestorage.com",
                region = "auto",
                default_bucket = "inv-bucket",
                access_key_id = "R2INVKEY0001",
                secret_access_key = "R2InvSecret0001",
                path_style = true,
                project_storage_entry = true,
                projected_entry_name = invalid_slug,
            }
            test.is_true(svc:register({
                component_id = invalid_cid,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "Invalid R2" },
                private_context = inv_cfg,
            }).success)
            assert(projection.sync_connection(invalid_cid))
            test.not_nil(registry.get(invalid_s3_id))

            local inv_upd = svc:update({
                component_id = invalid_cid,
                commands = {
                    {
                        type = "PATCH_CONTEXT",
                        payload = {
                            component_id = invalid_cid,
                            patch = {},
                            secret_changes = {
                                { path = { "session_token" }, value = "sts-now-invalid" },
                            },
                        },
                    },
                },
            })
            test.is_true(inv_upd.success, tostring(inv_upd.error))

            local inv_stats, ie = reconciler.reconcile_once()
            test.is_nil(ie, tostring(ie))
            test.eq(inv_stats.sync_errors, 0)
            test.is_nil(registry.get(invalid_s3_id), "stale projected entry for INVALID config must be pruned")
            test.not_nil(registry.get(expected_s3_id), "valid connection must remain projected")
            svc:delete({ component_id = invalid_cid })

            local orig_cmp = reconciler._component
            local orig_proj = reconciler._projection
            local orig_page_size = reconciler.PAGE_SIZE

            -- Multi-page pagination ordering + transient sync error protection unit test:
            local seen_filters: { any } = {}
            local synced_ids: { string } = {}
            local prune_called = false

            reconciler.PAGE_SIZE = 1
            reconciler._component = {
                list_runtime_context = function(filter: any)
                    seen_filters[#seen_filters + 1] = filter
                    if not filter.after_component_id then
                        return {
                            { component_id = "c-001", private_context = { project_storage_entry = true } },
                        }, nil
                    elseif filter.after_component_id == "c-001" then
                        return {
                            { component_id = "c-002", private_context = { project_storage_entry = true } },
                        }, nil
                    end
                    return {}, nil
                end,
            }
            reconciler._projection = {
                sync_connection = function(cid: string, _cfg: any)
                    synced_ids[#synced_ids + 1] = cid
                    if cid == "c-002" then
                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "transient registry busy" })
                    end
                    return { projected = true }, nil
                end,
                prune_orphans = function(_active: any)
                    prune_called = true
                    return { deleted_ids = {} }, nil
                end,
            }

            local page_ok, page_err = pcall(function()
                local p_stats, p_err = reconciler.reconcile_once()
                test.is_nil(p_err)
                test.eq(#seen_filters, 3)
                test.eq(seen_filters[1].order_by.field, "component_id")
                test.eq(seen_filters[1].order_by.direction, "ASC")
                test.eq(seen_filters[2].after_component_id, "c-001")
                test.eq(seen_filters[3].after_component_id, "c-002")
                test.eq(#synced_ids, 2)
                test.eq(p_stats.projected, 1)
                test.eq(p_stats.sync_errors, 1)
                test.is_false(prune_called, "prune_orphans must be skipped when any transient sync error occurs")
            end)

            reconciler._component = orig_cmp
            reconciler._projection = orig_proj
            reconciler.PAGE_SIZE = orig_page_size
            if not page_ok then error(page_err) end

            -- Clean up live connection (mark deleting_at first matching production!).
            svc:delete({ component_id = conn_id })
            local del_def = assert(contract.get("kickside.contract:deletable"))
            local del_inst = assert(del_def:open("kickside.s3.connection:connection", { component_id = conn_id }))
            assert(del_inst:delete({}))
            test.is_nil(registry.get(expected_s3_id))
            test.is_nil(registry.get(expected_aws_id))
        end)

        test.it("enforces ACCESS.ADMIN on sync_projected_storage and ACCESS.DELETE on remove_projection against REAL kickside.component", function()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local slug = "r2-acl-" .. uuid.v4():sub(1, 8)
            local writer_id = uuid.v7()
            local deleter_id = uuid.v7()
            -- Grant deleter_id ACCESS.DELETE = 4 directly (zero WRITE=2, zero ADMIN=8) via grant_subtree!
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "ACL R2" },
                private_context = {
                    endpoint_url = "https://acl123.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "acl-bucket",
                    access_key_id = "R2ACLKEY0001",
                    secret_access_key = "R2AclSecret0001Value",
                    path_style = true,
                    project_storage_entry = true,
                    projected_entry_name = slug,
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local g_write = svc:grant_subtree({
                root_component_id = conn_id,
                subject = { subject_id = writer_id, subject_type = "user" },
                access_mask = component.ACCESS.READ + component.ACCESS.WRITE,
            })
            test.is_true(g_write.success, tostring(g_write.error))
            local g_del = svc:grant_subtree({
                root_component_id = conn_id,
                subject = { subject_id = deleter_id, subject_type = "user" },
                access_mask = component.ACCESS.DELETE,
            })
            test.is_true(g_del.success, tostring(g_del.error))

            local scope = assert(security.new_scope({ assert(security.policy("app:user")) }))
            local writer_exec = funcs.new():with_actor(security.new_actor(writer_id, {})):with_scope(scope)

            -- Non-admin WRITE-only user MUST be refused sync_projected_storage with PERMISSION_DENIED!
            local w_res, w_err = writer_exec:with_context({ component_id = conn_id }):call("kickside.s3.connection:sync_projected_storage", {})
            test.is_nil(w_res)
            test.not_nil(w_err)
            test.is_true(errors.is(w_err, errors.PERMISSION_DENIED), "WRITE-only user must receive PERMISSION_DENIED: " .. tostring(w_err))

            -- Owner (with ADMIN) projects successfully.
            local client_def = assert(contract.get("kickside.s3:client"))
            local owner_client = assert(client_def:open("kickside.s3.connection:connection", { component_id = conn_id }))
            local proj_res, proj_err = owner_client:sync_projected_storage({})
            test.is_nil(proj_err, tostring(proj_err))
            test.is_true(proj_res.projected)
            test.not_nil(registry.get("kickside.s3.projected:" .. slug))

            -- Regular user WITHOUT ACCESS.DELETE (writer_id has READ + WRITE only) MUST be refused deletable:delete!
            local del_def = assert(contract.get("kickside.contract:deletable"))
            local writer_del_inst = assert(del_def:with_actor(security.new_actor(writer_id, {})):with_scope(scope):open("kickside.s3.connection:connection", { component_id = conn_id }))
            local wd_res, wd_err = writer_del_inst:delete({})
            test.is_nil(wd_res)
            test.not_nil(wd_err)
            test.is_true(errors.is(wd_err, errors.PERMISSION_DENIED), "WRITE-only user must be denied deletable:delete: " .. tostring(wd_err))
            test.not_nil(registry.get("kickside.s3.projected:" .. slug))

            -- DELETE-only user (ACCESS.DELETE = 4, zero READ=1, zero WRITE=2, zero ADMIN=8) CAN cleanly delete!
            -- In production, component delete sets deleting_at first (requiring ACCESS.DELETE), then calls deletable:delete.
            local svc_def = assert(contract.get("kickside.component:component_service"))
            local deleter_svc = assert(svc_def:with_actor(security.new_actor(deleter_id, {})):with_scope(scope):open())
            local svc_del_res = deleter_svc:delete({ component_id = conn_id })
            test.is_true(svc_del_res.success, tostring(svc_del_res.error))
            local del_inst = assert(del_def:with_actor(security.new_actor(deleter_id, {})):with_scope(scope):open("kickside.s3.connection:connection", { component_id = conn_id }))
            local del_res, del_err = del_inst:delete({})
            test.is_nil(del_err, tostring(del_err))
            test.not_nil(del_res)
            local acl_fp = assert(projection.credential_fingerprint("R2ACLKEY0001", "R2AclSecret0001Value"))
            local acl_env = assert(projection.credential_env_targets(slug, acl_fp))
            test.is_nil(registry.get("kickside.s3.projected:" .. slug))
            test.is_nil(registry.get("kickside.s3.projected:" .. slug .. ".aws"))
            test.is_nil(registry.get(acl_env.ak_env_id))
            test.is_nil(registry.get(acl_env.sk_env_id))

            -- Verify calling delete on an unknown/unauthorized component fails closed with PERMISSION_DENIED.
            local missing_del, missing_err = del_def:open("kickside.s3.connection:connection", { component_id = uuid.v4() }):delete({})
            test.is_nil(missing_del)
            test.not_nil(missing_err)
            test.is_true(errors.is(missing_err, errors.PERMISSION_DENIED))
        end)

        test.it("supports kickside.component:delete_worker (system:kickside.component.retention) and nil-actor teardown while refusing live non-deleting connections", function()
            local svc = assert(component.get_service())
            local client_def = assert(contract.get("kickside.s3:client"))
            local del_def = assert(contract.get("kickside.contract:deletable"))

            -- Production delete_worker actor: system:kickside.component.retention (NO component ACCESS.DELETE grant!)
            local worker_scope = assert(security.new_scope({
                assert(security.policy("kickside.s3.security:module_access")),
                assert(security.policy("kickside.s3.security:module_runtime")),
            }))
            local worker_actor = security.new_actor("system:kickside.component.retention", {})

            local cid1 = uuid.v4()
            local slug1 = "r2-dw-" .. uuid.v4():sub(1, 8)
            local fp1 = assert(projection.credential_fingerprint("R2DWKEY0001", "dummy-dw-0001"))
            local env1 = assert(projection.credential_env_targets(slug1, fp1))
            test.is_true(svc:register({
                component_id = cid1,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "DeleteWorker R2" },
                private_context = {
                    endpoint_url = "https://dw123.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "dw-bucket",
                    access_key_id = "R2DWKEY0001",
                    secret_access_key = "dummy-dw-0001",
                    path_style = true,
                    project_storage_entry = true,
                    projected_entry_name = slug1,
                },
            }).success)
            assert(assert(client_def:open("kickside.s3.connection:connection", { component_id = cid1 })):sync_projected_storage({}))
            test.not_nil(registry.get("kickside.s3.projected:" .. slug1))

            -- Calling deletable:delete as delete_worker on a LIVE non-deleting connection MUST still be refused!
            local live_dw_inst = assert(del_def:with_actor(worker_actor):with_scope(worker_scope):open("kickside.s3.connection:connection", { component_id = cid1 }))
            local live_dw_res, live_dw_err = live_dw_inst:delete({})
            test.is_nil(live_dw_res)
            test.not_nil(live_dw_err)
            test.is_true(errors.is(live_dw_err, errors.PERMISSION_DENIED), "delete_worker on live non-deleting conn must be refused: " .. tostring(live_dw_err))
            test.not_nil(registry.get("kickside.s3.projected:" .. slug1), "live projected entry must survive premature delete_worker call")

            -- After begin_delete sets deleting_at, delete_worker cleans up ALL 4 projected entries cleanly!
            test.is_true(svc:delete({ component_id = cid1 }).success)
            local dw_res, dw_err = live_dw_inst:delete({})
            test.is_nil(dw_err, tostring(dw_err))
            test.is_true(dw_res and dw_res.success)
            test.is_nil(registry.get("kickside.s3.projected:" .. slug1))
            test.is_nil(registry.get("kickside.s3.projected:" .. slug1 .. ".aws"))
            test.is_nil(registry.get(env1.ak_env_id))
            test.is_nil(registry.get(env1.sk_env_id))

            -- 2. Trusted nil-actor system teardown ("opened without an actor" in teardown.lua):
            --    runs in boot-started app:nil_actor_teardown_service (security.actor() == nil,
            --    ONLY module_access + module_runtime, ZERO app:user, ZERO ACCESS.DELETE).
            local cid2 = uuid.v4()
            local slug2 = "r2-nil-" .. uuid.v4():sub(1, 8)
            local fp2 = assert(projection.credential_fingerprint("R2NILKEY0002", "dummy-nil-0002"))
            local env2 = assert(projection.credential_env_targets(slug2, fp2))
            test.is_true(svc:register({
                component_id = cid2,
                impl_id = "kickside.s3.connection:connection",
                meta = { class = "connection", provider = "s3", title = "NilActor R2" },
                private_context = {
                    endpoint_url = "https://nil123.r2.cloudflarestorage.com",
                    region = "auto",
                    default_bucket = "nil-bucket",
                    access_key_id = "R2NILKEY0002",
                    secret_access_key = "dummy-nil-0002",
                    path_style = true,
                    project_storage_entry = true,
                    projected_entry_name = slug2,
                },
            }).success)
            assert(assert(client_def:open("kickside.s3.connection:connection", { component_id = cid2 })):sync_projected_storage({}))
            test.not_nil(registry.get("kickside.s3.projected:" .. slug2))

            local function run_nil_actor_delete(target_cid: string): any
                local rtopic = "s3.nil.del." .. uuid.v4()
                local rch = process.listen(rtopic)
                local wpid, werr = process.registry.lookup("app.s3.test.nil_actor_teardown", process.registry.LOCAL)
                test.is_nil(werr, tostring(werr))
                test.not_nil(wpid)
                local ok_s, s_err = process.send(wpid, "delete", {
                    component_id = target_cid,
                    reply_pid = tostring(process.pid()),
                    reply_topic = rtopic,
                })
                test.is_nil(s_err, tostring(s_err))
                test.is_true(ok_s)
                local timer = time.after("5s")
                local sel = channel.select({
                    rch:case_receive(),
                    timer:case_receive(),
                })
                process.unlisten(rch)
                test.eq(sel.channel, rch, "timed out waiting for nil_actor_teardown_worker reply")
                return sel.value
            end

            -- Nil-actor teardown on LIVE non-deleting connection MUST still be refused!
            local nil_live = run_nil_actor_delete(cid2)
            test.is_false(nil_live.ok, "nil-actor delete on live conn must be refused: " .. tostring(nil_live.err))
            test.eq(nil_live.err_kind, errors.PERMISSION_DENIED, tostring(nil_live.err))
            test.not_nil(registry.get("kickside.s3.projected:" .. slug2))

            -- After begin_delete sets deleting_at, nil-actor teardown cleans up ALL 4 entries cleanly!
            test.is_true(svc:delete({ component_id = cid2 }).success)
            local nil_del = run_nil_actor_delete(cid2)
            test.is_true(nil_del.ok, tostring(nil_del.err))
            test.is_true(nil_del.res and nil_del.res.success)
            test.is_nil(registry.get("kickside.s3.projected:" .. slug2))
            test.is_nil(registry.get("kickside.s3.projected:" .. slug2 .. ".aws"))
            test.is_nil(registry.get(env2.ak_env_id))
            test.is_nil(registry.get(env2.sk_env_id))

            -- 3. Malformed / throwing actor:id() MUST fail closed with PERMISSION_DENIED
            --    (never silently treated as nil-actor trusted teardown!).
            local orig_sec = service._security
            local fail_ok, fail_err = pcall(function()
                service._security = {
                    actor = function()
                        return { id = function() error("corrupt actor") end }
                    end,
                }
                local bad_res, bad_err = service.remove_projection(cid1)
                test.is_nil(bad_res)
                test.not_nil(bad_err)
                test.is_true(errors.is(bad_err, errors.PERMISSION_DENIED), "throwing actor:id() must fail closed: " .. tostring(bad_err))

                service._security = {
                    actor = function()
                        return { id = function() return 12345 end }
                    end,
                }
                local nonstr_res, nonstr_err = service.remove_projection(cid1)
                test.is_nil(nonstr_res)
                test.not_nil(nonstr_err)
                test.is_true(errors.is(nonstr_err, errors.PERMISSION_DENIED), "non-string actor:id() must fail closed: " .. tostring(nonstr_err))
            end)
            service._security = orig_sec
            if not fail_ok then error(fail_err) end
        end)

        test.it("validates projected_entry_name slug rules and defaults project_storage_entry to false", function()
            local def_target = assert(projection.resolve_target("conn-123", {}))
            test.is_false(def_target.enabled)

            test.eq(assert(projection.validate_slug("r2-uploads_01")), "r2-uploads_01")
            test.is_nil(projection.validate_slug("a"))
            test.is_nil(projection.validate_slug("UpperCase"))
            test.is_nil(projection.validate_slug("-leading-dash"))
            test.is_nil(projection.validate_slug("bad/slash"))
            test.is_nil(projection.validate_slug("bad:colon"))
        end)
    end)
end

return { run = test.run_cases(define_tests) }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for kickside.vercel.source:deployments (kickside.data:pullable binding,
-- kickside.automation.port metadata, multi-poll state transitions, internal
-- pagination across filtered-out pages with retry_after_ms, non-vacuous
-- backfill_since filtering, reconcile pull_keys, and DataError taxonomy).

local test = require("test")
local json = require("json")
local registry = require("registry")
local api = require("api")
local service = require("service")
local pull_core = require("pull_core")

local function with_mocks(cfg: any, http_fn: (string, string, any) -> (any?, error?), fn: () -> ())
    local orig_cmp = service._component
    local orig_http = api._http
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        get_runtime_context = function(_id: string, _access: number)
            return cfg, nil
        end,
    }
    api._http = { request = http_fn }
    local ok, err = pcall(fn)
    service._component = orig_cmp
    api._http = orig_http
    if not ok then error(err) end
end

local function define_tests()
    local stub_token = "vcp_" .. "stubSourceToken00001111"

    test.describe("vercel deployments pullable source", function()
        test.it("registers deployments_source (kickside.data:pullable) and deployments automation port", function()
            local binding = assert(registry.get("kickside.vercel.source:deployments_source"))
            test.eq(binding.meta.provider, "vercel")
            test.eq(binding.meta.group, "Infrastructure")
            test.eq(binding.meta.icon, "tabler:rocket")
            local contracts = binding.data and binding.data.contracts or binding.contracts
            test.eq(contracts[1].contract, "kickside.data:pullable")

            local port = assert(registry.get("kickside.vercel.source:deployments"))
            test.eq(port.meta.type, "kickside.automation.port")
            test.eq(port.data.binding, "kickside.vercel.source:deployments_source")
            test.eq(port.data.reconcile.pull_keys, "kickside.vercel.source:pull_deployments_keys")
            local schema = assert(json.decode(port.data.output_schema))
            test.eq(schema.properties.provider.const, "vercel")
        end)

        test.it("paginates deployments, genuinely filters backfill_since straddling records, and returns reconcile pull_keys", function()
            local cfg = {
                token = stub_token,
                team_id = "team_acme123",
                access_mode = "read_only",
                allowed_project_ids = "prj_web",
            }
            local page_calls = 0
            with_mocks(cfg, function(method, url)
                test.eq(method, "GET")
                test.is_true(url:find("/v6/deployments", 1, true) ~= nil)
                page_calls = page_calls + 1
                if url:find("until=1730000150000", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            deployments = {
                                {
                                    uid = "dpl_01",
                                    name = "web-prod",
                                    projectId = "prj_web",
                                    url = "web-prod-01.vercel.app",
                                    readyState = "ERROR",
                                    target = "production",
                                    createdAt = 1730000100000,
                                    errorCode = "BUILD_FAILED",
                                    meta = { githubCommitRef = "main", githubCommitSha = "aaa111" },
                                },
                            },
                            pagination = { count = 1, next = nil },
                        }),
                    }, nil
                end
                return {
                    status_code = 200,
                    body = json.encode({
                        deployments = {
                            {
                                uid = "dpl_02",
                                name = "web-prod",
                                projectId = "prj_web",
                                url = "web-prod-02.vercel.app",
                                readyState = "READY",
                                target = "production",
                                createdAt = 1730000200000,
                                ready = 1730000230000,
                                creator = { username = "alice" },
                                meta = { githubCommitRef = "main", githubCommitSha = "bbb222" },
                            },
                            {
                                uid = "dpl_other_proj",
                                name = "hidden-app",
                                projectId = "prj_hidden",
                                readyState = "READY",
                                target = "production",
                                createdAt = 1730000190000,
                            },
                        },
                        pagination = { count = 2, next = 1730000150000 },
                    }),
                }, nil
            end, function()
                local p1, e1 = pull_core.pull({
                    cursor = nil,
                    limit = 2,
                    config = { connection_id = "conn-1", target = "production" },
                })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.is_true(p1.has_more)
                test.eq(#p1.items, 1)
                test.eq(p1.items[1].item_key, "vercel:deployment:dpl_02")
                test.eq(p1.items[1].op, "upsert")
                test.eq(p1.items[1].payload.provider, "vercel")
                test.eq(p1.items[1].payload.git_sha, "bbb222")
                test.eq(p1.next_cursor.until_ts, 1730000150000)

                local p2, e2 = pull_core.pull({
                    cursor = p1.next_cursor,
                    limit = 2,
                    config = { connection_id = "conn-1", target = "production" },
                })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.is_false(p2.has_more)
                test.eq(#p2.items, 1)
                test.eq(p2.items[1].item_key, "vercel:deployment:dpl_01")
                test.eq(p2.items[1].payload.state, "ERROR")
                test.eq(p2.items[1].payload.error_code, "BUILD_FAILED")
                test.eq(p2.next_cursor.high_water_ms, 1730000200000)

                -- Reconcile pull_keys returns { item_key, dedup_key } without items
                local kp, ke = pull_core.pull_keys({
                    cursor = nil,
                    limit = 2,
                    config = { connection_id = "conn-1" },
                })
                test.is_nil(ke)
                test.is_true(kp.success)
                test.is_nil(kp.items)
                test.eq(#kp.keys, 1)
                test.eq(kp.keys[1].item_key, "vercel:deployment:dpl_02")
                test.is_true(#kp.keys[1].dedup_key > #kp.keys[1].item_key)
                test.is_true(page_calls >= 3)
            end)

            -- Non-vacuous backfill_since test: mock two allowed deployments straddling
            -- 2024-10-27T00:00:00Z (1729987200000 ms) and prove older is excluded while newer is emitted.
            with_mocks(cfg, function()
                return {
                    status_code = 200,
                    body = json.encode({
                        deployments = {
                            {
                                uid = "dpl_after",
                                name = "web-prod",
                                projectId = "prj_web",
                                readyState = "READY",
                                target = "production",
                                createdAt = 1730000200000, -- 2024-10-27T03:36:40Z (strictly after)
                            },
                            {
                                uid = "dpl_before",
                                name = "web-prod",
                                projectId = "prj_web",
                                readyState = "READY",
                                target = "production",
                                createdAt = 1729900000000, -- 2024-10-25T23:46:40Z (strictly before)
                            },
                        },
                        pagination = { count = 2, next = 1729890000000 },
                    }),
                }, nil
            end, function()
                local bf, bfe = pull_core.pull({
                    cursor = nil,
                    limit = 10,
                    config = {
                        connection_id = "conn-1",
                        backfill_since = "2024-10-27T00:00:00Z",
                    },
                })
                test.is_nil(bfe)
                test.is_true(bf.success)
                test.eq(#bf.items, 1)
                test.eq(bf.items[1].payload.id, "dpl_after")
                -- next_until (1729890000000) predates backfill_since, so pagination stops cleanly
                test.is_false(bf.has_more)
            end)
        end)

        test.it("tracks non-terminal deployments across polls and re-emits BUILDING -> READY/ERROR transitions even after newer deployments", function()
            local cfg = {
                token = stub_token,
                access_mode = "read_only",
                allowed_project_ids = "prj_web",
            }
            local poll_round = 1
            with_mocks(cfg, function(method, url)
                test.eq(method, "GET")
                if poll_round == 1 and url:find("/v6/deployments", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            deployments = {
                                {
                                    uid = "dpl_build_1",
                                    name = "web-prod",
                                    projectId = "prj_web",
                                    readyState = "BUILDING",
                                    target = "production",
                                    createdAt = 1730000100000,
                                    buildingAt = 1730000105000,
                                },
                            },
                            pagination = { count = 1, next = nil },
                        }),
                    }, nil
                elseif poll_round == 2 and url:find("/v13/deployments/dpl_build_1", 1, true) then
                    -- Original deployment transitioned BUILDING -> ERROR after high_water_ms moved on
                    return {
                        status_code = 200,
                        body = json.encode({
                            id = "dpl_build_1",
                            name = "web-prod",
                            projectId = "prj_web",
                            readyState = "ERROR",
                            target = "production",
                            createdAt = 1730000100000,
                            buildingAt = 1730000105000,
                            errorCode = "BUILD_FAILED",
                        }),
                    }, nil
                elseif poll_round == 2 and url:find("/v6/deployments", 1, true) then
                    -- Vercel since= uses high_water - 1 so same-millisecond deployments are never skipped
                    test.is_true(url:find("since=1730000099999", 1, true) ~= nil)
                    return {
                        status_code = 200,
                        body = json.encode({
                            deployments = {
                                {
                                    uid = "dpl_newer_2",
                                    name = "web-prod",
                                    projectId = "prj_web",
                                    readyState = "READY",
                                    target = "production",
                                    createdAt = 1730000200000,
                                    ready = 1730000220000,
                                },
                            },
                            pagination = { count = 1, next = nil },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local p1, e1 = pull_core.pull({
                    cursor = nil,
                    limit = 10,
                    config = { connection_id = "conn-1", target = "production" },
                })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(#p1.items, 1)
                test.eq(p1.items[1].payload.id, "dpl_build_1")
                test.eq(p1.items[1].payload.state, "BUILDING")
                test.not_nil(p1.next_cursor.pending)
                test.eq(#p1.next_cursor.pending, 1)
                test.eq(p1.next_cursor.pending[1].id, "dpl_build_1")

                poll_round = 2
                local p2, e2 = pull_core.pull({
                    cursor = p1.next_cursor,
                    limit = 10,
                    config = { connection_id = "conn-1", target = "production" },
                })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.eq(#p2.items, 2)
                -- First item is re-emitted transitioned deployment; second is the newly created deployment
                test.eq(p2.items[1].payload.id, "dpl_build_1")
                test.eq(p2.items[1].payload.state, "ERROR")
                test.eq(p2.items[1].payload.error_code, "BUILD_FAILED")
                test.is_true(p2.items[1].dedup_key ~= p1.items[1].dedup_key)
                test.is_true(p2.items[1].source_version > p1.items[1].source_version)
                test.eq(p2.items[2].payload.id, "dpl_newer_2")
                test.eq(p2.items[2].payload.state, "READY")
                -- Terminal transition removed dpl_build_1 from pending
                test.is_nil(p2.next_cursor.pending)
            end)
        end)

        test.it("continues scanning across pages completely filtered out by allowed_project_ids and sets retry_after_ms at bounded cap", function()
            local cfg = {
                token = stub_token,
                access_mode = "read_only",
                allowed_project_ids = "prj_web",
            }
            -- Page 1 is 100% filtered out (prj_hidden); Page 2 has matching prj_web row
            local calls = 0
            with_mocks(cfg, function(_method, url)
                calls = calls + 1
                if url:find("until=1730000100000", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            deployments = {
                                { uid = "dpl_match_p2", name = "web-prod", projectId = "prj_web", readyState = "READY", createdAt = 1730000090000 },
                            },
                            pagination = { count = 1, next = nil },
                        }),
                    }, nil
                end
                return {
                    status_code = 200,
                    body = json.encode({
                        deployments = {
                            { uid = "dpl_hidden_p1", name = "other", projectId = "prj_hidden", readyState = "READY", createdAt = 1730000110000 },
                        },
                        pagination = { count = 1, next = 1730000100000 },
                    }),
                }, nil
            end, function()
                local res, err = pull_core.pull({
                    cursor = nil,
                    limit = 10,
                    config = { connection_id = "conn-1" },
                })
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(calls, 2)
                test.eq(#res.items, 1)
                test.eq(res.items[1].payload.id, "dpl_match_p2")
                test.is_false(res.has_more)
            end)

            -- Bounded internal page cap (5 pages) with all rows filtered out -> has_more=true, items={}, retry_after_ms >= 0
            local cap_calls = 0
            with_mocks(cfg, function()
                cap_calls = cap_calls + 1
                return {
                    status_code = 200,
                    body = json.encode({
                        deployments = {
                            { uid = "dpl_hidden_" .. tostring(cap_calls), name = "other", projectId = "prj_hidden", readyState = "READY", createdAt = 1730001000000 - cap_calls * 1000 },
                        },
                        pagination = { count = 1, next = 1730001000000 - cap_calls * 1000 },
                    }),
                }, nil
            end, function()
                local res, err = pull_core.pull({
                    cursor = nil,
                    limit = 10,
                    config = { connection_id = "conn-1" },
                })
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(cap_calls, 5)
                test.eq(#res.items, 0)
                test.is_true(res.has_more)
                test.not_nil(res.retry_after_ms)
                test.is_true(res.retry_after_ms >= 0)
                test.eq(res.next_cursor.until_ts, 1730001000000 - 5000)
            end)
        end)

        test.it("returns structured DataError envelopes on invalid config, missing connection (not_found), 401, 429, and 503", function()
            local bad_cfg, bc_err = pull_core.pull({ cursor = nil, limit = 10, config = {} })
            test.is_nil(bc_err)
            test.is_false(bad_cfg.success)
            test.eq(bad_cfg.error.code, "invalid_config")
            test.is_false(bad_cfg.error.auth_expired)
            test.is_nil(bad_cfg.items)

            -- errors.NOT_FOUND from load_connection must map to not_found with auth_expired=false (never auth_expired)
            local orig_cmp = service._component
            service._component = {
                ACCESS = orig_cmp.ACCESS,
                get_runtime_context = function()
                    return nil, errors.new({ kind = errors.NOT_FOUND, message = "component missing" })
                end,
            }
            local nf_ok, nf_err = pcall(function()
                local nf, err = pull_core.pull({ cursor = nil, limit = 10, config = { connection_id = "conn-missing" } })
                test.is_nil(err)
                test.is_false(nf.success)
                test.eq(nf.error.code, "not_found")
                test.is_false(nf.error.retriable)
                test.is_false(nf.error.auth_expired)
            end)
            service._component = orig_cmp
            if not nf_ok then error(nf_err) end

            local cfg = { token = stub_token, access_mode = "read_only" }
            with_mocks(cfg, function()
                return { status_code = 429, headers = { ["Retry-After"] = "7" }, body = '{"error":{"code":"rate_limited","message":"Too many requests"}}' }, nil
            end, function()
                local rl, rle = pull_core.pull({ cursor = nil, limit = 10, config = { connection_id = "conn-1" } })
                test.is_nil(rle)
                test.is_false(rl.success)
                test.eq(rl.error.code, "rate_limited")
                test.is_true(rl.error.retriable)
                test.eq(rl.error.retry_after_ms, 7000)
                test.is_nil(rl.retry_after_ms)
            end)

            -- Huge Retry-After header must be clamped to 300000 ms
            with_mocks(cfg, function()
                return { status_code = 429, headers = { ["Retry-After"] = "999999" }, body = '{"error":{"code":"rate_limited","message":"Too many requests"}}' }, nil
            end, function()
                local rl, rle = pull_core.pull({ cursor = nil, limit = 10, config = { connection_id = "conn-1" } })
                test.is_nil(rle)
                test.is_false(rl.success)
                test.eq(rl.error.retry_after_ms, 300000)
            end)

            with_mocks(cfg, function()
                return { status_code = 401, body = '{"error":{"code":"forbidden","message":"Invalid token"}}' }, nil
            end, function()
                local unauth, ue = pull_core.pull({ cursor = nil, limit = 10, config = { connection_id = "conn-1" } })
                test.is_nil(ue)
                test.is_false(unauth.success)
                test.eq(unauth.error.code, "auth_expired")
                test.is_true(unauth.error.auth_expired)
            end)

            with_mocks(cfg, function()
                return { status_code = 503, body = "internal outage " .. stub_token }, nil
            end, function()
                local down, de = pull_core.pull({ cursor = nil, limit = 10, config = { connection_id = "conn-1" } })
                test.is_nil(de)
                test.is_false(down.success)
                test.eq(down.error.code, "provider_unavailable")
                test.is_true(down.error.retriable)
                test.is_true(tostring(down.error.message):find(stub_token, 1, true) == nil)
            end)
        end)

        test.it("short-circuits prev_pending polling on 429/401, retains newest 50 pending builds, forwards req.deadline, and omits occurred_at when created_at missing", function()
            local cfg = { token = stub_token, access_mode = "read_only" }
            local five_pending = {
                { id = "dpl_p1", state = "BUILDING" },
                { id = "dpl_p2", state = "BUILDING" },
                { id = "dpl_p3", state = "BUILDING" },
                { id = "dpl_p4", state = "BUILDING" },
                { id = "dpl_p5", state = "BUILDING" },
            }

            -- 429 short-circuit: must stop after 1 HTTP call
            local calls_429 = 0
            with_mocks(cfg, function()
                calls_429 = calls_429 + 1
                return { status_code = 429, headers = { ["Retry-After"] = "5" }, body = '{"error":{"code":"rate_limited","message":"Slow down"}}' }, nil
            end, function()
                local res, err = pull_core.pull({
                    cursor = { high_water_ms = 1730000100000, pending = five_pending },
                    limit = 10,
                    config = { connection_id = "conn-1" },
                })
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(calls_429, 1)
                test.eq(res.error.code, "rate_limited")
                test.eq(res.error.retry_after_ms, 5000)
            end)

            -- 401 short-circuit: must stop after 1 HTTP call
            local calls_401 = 0
            with_mocks(cfg, function()
                calls_401 = calls_401 + 1
                return { status_code = 401, body = '{"error":{"code":"forbidden","message":"Revoked"}}' }, nil
            end, function()
                local res, err = pull_core.pull({
                    cursor = { high_water_ms = 1730000100000, pending = five_pending },
                    limit = 10,
                    config = { connection_id = "conn-1" },
                })
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(calls_401, 1)
                test.eq(res.error.code, "auth_expired")
                test.is_true(res.error.auth_expired)
            end)

            -- >50 pending eviction: seed 50 old BUILDING builds, poll returns 3 new BUILDING builds -> retains newest 50
            local fifty_old = {}
            for i = 1, 50 do
                fifty_old[i] = { id = string.format("dpl_old_%02d", i), state = "BUILDING" }
            end
            with_mocks(cfg, function(_method, url)
                if url:find("/v13/deployments/", 1, true) then
                    local id = url:match("/v13/deployments/([^%?]+)")
                    return {
                        status_code = 200,
                        body = json.encode({ id = id, name = "web-prod", projectId = "prj_web", readyState = "BUILDING", createdAt = 1730000000000 }),
                    }, nil
                end
                return {
                    status_code = 200,
                    body = json.encode({
                        deployments = {
                            { uid = "dpl_new_3", name = "web-prod", projectId = "prj_web", readyState = "BUILDING", createdAt = 1730000300000 },
                            { uid = "dpl_new_2", name = "web-prod", projectId = "prj_web", readyState = "BUILDING", createdAt = 1730000200000 },
                            { uid = "dpl_new_1", name = "web-prod", projectId = "prj_web", readyState = "BUILDING", createdAt = 1730000100000 },
                        },
                        pagination = { count = 3, next = nil },
                    }),
                }, nil
            end, function()
                local res, err = pull_core.pull({
                    cursor = { high_water_ms = 1730000050000, pending = fifty_old },
                    limit = 10,
                    config = { connection_id = "conn-1" },
                })
                test.is_nil(err)
                test.is_true(res.success)
                test.not_nil(res.next_cursor.pending)
                test.eq(#res.next_cursor.pending, 50)
                test.eq(res.next_cursor.pending[1].id, "dpl_new_3")
                test.eq(res.next_cursor.pending[2].id, "dpl_new_2")
                test.eq(res.next_cursor.pending[3].id, "dpl_new_1")
                test.eq(res.next_cursor.pending[4].id, "dpl_old_01")
                test.eq(res.next_cursor.pending[50].id, "dpl_old_47")
            end)

            -- req.deadline forwarding in pull_keys (and pull)
            local seen_deadlines = {}
            local fake_svc = {
                list_deployments = function(_cid, _args, dl)
                    seen_deadlines[#seen_deadlines + 1] = dl
                    return { success = true, deployments = {}, next_until = nil }, nil
                end,
            }
            local dl_res, dl_err = pull_core.pull_keys({
                cursor = nil,
                limit = 10,
                deadline = "2030-01-01T00:00:00Z",
                config = { connection_id = "conn-1" },
            }, nil, { service = fake_svc })
            test.is_nil(dl_err)
            test.is_true(dl_res.success)
            test.eq(seen_deadlines[1], "2030-01-01T00:00:00Z")

            -- Deterministic item_from: missing/0 created_at omits occurred_at instead of calling time.now()
            local item_no_ts = pull_core.item_from({ id = "dpl_nots", name = "web", state = "READY" })
            test.is_nil(item_no_ts.occurred_at)
        end)

        test.it("filters config.state=ERROR client-side so BUILDING deployments are tracked in pending and emitted on later transition", function()
            local cfg = {
                token = stub_token,
                access_mode = "read_only",
                allowed_project_ids = "prj_web",
            }
            local poll_round = 1
            with_mocks(cfg, function(method, url)
                test.eq(method, "GET")
                -- Must NEVER send state= upstream when config.state is set
                test.is_true(url:find("state=", 1, true) == nil, "state filter must be applied client-side, not upstream: " .. url)
                if poll_round == 1 and url:find("/v6/deployments", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            deployments = {
                                { uid = "dpl_a", name = "web-prod", projectId = "prj_web", readyState = "BUILDING", target = "production", createdAt = 1730000100000 },
                            },
                            pagination = { count = 1, next = nil },
                        }),
                    }, nil
                elseif poll_round == 2 and url:find("/v13/deployments/dpl_a", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "dpl_a", name = "web-prod", projectId = "prj_web", readyState = "BUILDING", target = "production", createdAt = 1730000100000 }),
                    }, nil
                elseif poll_round == 2 and url:find("/v6/deployments", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            deployments = {
                                { uid = "dpl_b", name = "web-prod", projectId = "prj_web", readyState = "ERROR", target = "production", createdAt = 1730000102000, errorCode = "BUILD_ERR_B" },
                            },
                            pagination = { count = 1, next = nil },
                        }),
                    }, nil
                elseif poll_round == 3 and url:find("/v13/deployments/dpl_a", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "dpl_a", name = "web-prod", projectId = "prj_web", readyState = "ERROR", target = "production", createdAt = 1730000100000, errorCode = "BUILD_ERR_A" }),
                    }, nil
                elseif poll_round == 3 and url:find("/v6/deployments", 1, true) then
                    test.is_true(url:find("since=1730000101999", 1, true) ~= nil)
                    return {
                        status_code = 200,
                        body = json.encode({ deployments = {}, pagination = { count = 0, next = nil } }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local p1, e1 = pull_core.pull({
                    cursor = nil,
                    limit = 10,
                    config = { connection_id = "conn-1", target = "production", state = "ERROR" },
                })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(#p1.items, 0)
                test.eq(p1.next_cursor.high_water_ms, 1730000100000)
                test.not_nil(p1.next_cursor.pending)
                test.eq(#p1.next_cursor.pending, 1)
                test.eq(p1.next_cursor.pending[1].id, "dpl_a")

                poll_round = 2
                local p2, e2 = pull_core.pull({
                    cursor = p1.next_cursor,
                    limit = 10,
                    config = { connection_id = "conn-1", target = "production", state = "ERROR" },
                })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.eq(#p2.items, 1)
                test.eq(p2.items[1].payload.id, "dpl_b")
                test.eq(p2.items[1].payload.state, "ERROR")
                test.eq(p2.next_cursor.high_water_ms, 1730000102000)
                test.not_nil(p2.next_cursor.pending)
                test.eq(p2.next_cursor.pending[1].id, "dpl_a")

                poll_round = 3
                local p3, e3 = pull_core.pull({
                    cursor = p2.next_cursor,
                    limit = 10,
                    config = { connection_id = "conn-1", target = "production", state = "ERROR" },
                })
                test.is_nil(e3)
                test.is_true(p3.success)
                test.eq(#p3.items, 1)
                test.eq(p3.items[1].payload.id, "dpl_a")
                test.eq(p3.items[1].payload.state, "ERROR")
                test.eq(p3.items[1].payload.error_code, "BUILD_ERR_A")
                test.is_nil(p3.next_cursor.pending)
            end)
        end)

        test.it("enforces monotonic source_version, config.project_id on prev_pending, req.component_id fallback, malformed 2xx fail-closed, and get_project 429/503 propagation", function()
            -- Strictly monotonic source_version across standard Vercel lifecycle:
            -- QUEUED -> BLOCKED -> INITIALIZING -> BUILDING -> CANCELED -> ERROR -> READY -> UNKNOWN_FUTURE
            local v_queued = pull_core.item_from({ id = "dpl_m", name = "web", state = "QUEUED", created_at = 100 }).source_version
            local v_blocked = pull_core.item_from({ id = "dpl_m", name = "web", state = "BLOCKED", created_at = 100 }).source_version
            local v_init = pull_core.item_from({ id = "dpl_m", name = "web", state = "INITIALIZING", created_at = 100 }).source_version
            local v_building = pull_core.item_from({ id = "dpl_m", name = "web", state = "BUILDING", created_at = 100, building_at = 105 }).source_version
            local v_canceled = pull_core.item_from({ id = "dpl_m", name = "web", state = "CANCELED", created_at = 100, ready_at = 0 }).source_version
            local v_error = pull_core.item_from({ id = "dpl_m", name = "web", state = "ERROR", created_at = 100 }).source_version
            local v_ready = pull_core.item_from({ id = "dpl_m", name = "web", state = "READY", created_at = 100, ready_at = 120 }).source_version
            local v_future = pull_core.item_from({ id = "dpl_m", name = "web", state = "FUTURE_STATE", created_at = 100 }).source_version
            test.is_true(v_blocked > v_queued)
            test.is_true(v_init > v_blocked)
            test.is_true(v_building > v_init)
            test.is_true(v_canceled > v_building, "CANCELED must sort after BUILDING: " .. v_canceled .. " vs " .. v_building)
            test.is_true(v_error > v_canceled)
            test.is_true(v_ready > v_error)
            test.is_true(v_future > v_ready)

            -- Malformed 200 HTML, empty 200, wrong-shape {} 200, and object-wrapped {"deployments":{"error":"oops"}}
            -- all fail closed with retriable provider_unavailable (never empty reconcile keys!)
            for _, bad_reply in ipairs({
                { status_code = 200, body = "<html>proxy error</html>" },
                { status_code = 200, body = "" },
                { status_code = 200, body = "{}" },
                { status_code = 200, body = '{"deployments":{"error":"oops"}}' },
            }) do
                with_mocks({ token = stub_token, access_mode = "read_only" }, function()
                    return bad_reply, nil
                end, function()
                    local kp, ke = pull_core.pull_keys({ cursor = nil, limit = 10, config = { connection_id = "conn-1" } })
                    test.is_nil(ke)
                    test.is_false(kp.success)
                    test.eq(kp.error.code, "provider_unavailable")
                    test.is_true(kp.error.retriable)
                end)
            end

            -- config.state="BLOCKED" is accepted and rows missing both id & uid are skipped cleanly
            with_mocks({ token = stub_token, access_mode = "read_only" }, function()
                return {
                    status_code = 200,
                    body = json.encode({
                        deployments = {
                            { name = "orphan-no-id", projectId = "prj_web", readyState = "BLOCKED", createdAt = 1730000105000 },
                            { uid = "dpl_blocked_1", name = "web-prod", projectId = "prj_web", readyState = "BLOCKED", createdAt = 1730000100000 },
                        },
                        pagination = { count = 2, next = nil },
                    }),
                }, nil
            end, function()
                local bres, berr = pull_core.pull({ cursor = nil, limit = 10, config = { connection_id = "conn-1", state = "BLOCKED" } })
                test.is_nil(berr)
                test.is_true(bres.success)
                test.eq(#bres.items, 1)
                test.eq(bres.items[1].item_key, "vercel:deployment:dpl_blocked_1")
                test.eq(bres.items[1].payload.state, "BLOCKED")
            end)

            -- Invalid config.target must fail upfront with invalid_config and 0 HTTP calls even when cursor.pending is non-empty
            local target_calls = 0
            local target_svc = {
                get_deployment = function()
                    target_calls = target_calls + 1
                    return { success = true, deployment = {} }, nil
                end,
                list_deployments = function()
                    target_calls = target_calls + 1
                    return { success = true, deployments = {} }, nil
                end,
            }
            local bad_target_res, bad_target_err = pull_core.pull({
                cursor = { high_water_ms = 1730000100000, pending = { { id = "dpl_1", state = "BUILDING" } } },
                limit = 10,
                config = { connection_id = "conn-1", target = "staging" },
            }, nil, { service = target_svc })
            test.is_nil(bad_target_err)
            test.is_false(bad_target_res.success)
            test.eq(bad_target_res.error.code, "invalid_config")
            test.eq(target_calls, 0)

            -- Per-deployment transient UNAVAILABLE in prev_pending (when deadline is NOT elapsed) must NOT abort poll or starve list_deployments
            local hiccup_get_calls = 0
            local hiccup_list_calls = 0
            local hiccup_svc = {
                get_deployment = function(_cid, args)
                    hiccup_get_calls = hiccup_get_calls + 1
                    if args.deployment_id == "dpl_hiccup" then
                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "transient timeout", retryable = true })
                    end
                    return {
                        success = true,
                        deployment = { id = "dpl_ok", name = "web", project_id = "prj_web", state = "READY", created_at = 1730000100000 },
                    }, nil
                end,
                list_deployments = function()
                    hiccup_list_calls = hiccup_list_calls + 1
                    return {
                        success = true,
                        deployments = {
                            { id = "dpl_fresh", name = "web", project_id = "prj_web", state = "READY", created_at = 1730000200000 },
                        },
                        next_until = nil,
                    }, nil
                end,
            }
            local hiccup_res, hiccup_err = pull_core.pull({
                cursor = {
                    high_water_ms = 1730000100000,
                    pending = {
                        { id = "dpl_hiccup", state = "BUILDING" },
                        { id = "dpl_ok", state = "BUILDING" },
                    },
                },
                limit = 10,
                deadline = "2099-01-01T00:00:00Z",
                config = { connection_id = "conn-1" },
            }, nil, { service = hiccup_svc })
            test.is_nil(hiccup_err)
            test.is_true(hiccup_res.success)
            test.eq(hiccup_get_calls, 2)
            test.eq(hiccup_list_calls, 1)
            test.eq(#hiccup_res.items, 2)
            test.not_nil(hiccup_res.next_cursor.pending)
            test.eq(#hiccup_res.next_cursor.pending, 1)
            test.eq(hiccup_res.next_cursor.pending[1].id, "dpl_hiccup")

            -- Deadline expiry in prev_pending short-circuits immediately when deadline has elapsed
            local past_calls = 0
            local past_svc = {
                get_deployment = function()
                    past_calls = past_calls + 1
                    return { success = true, deployment = {} }, nil
                end,
                list_deployments = function()
                    past_calls = past_calls + 1
                    return { success = true, deployments = {} }, nil
                end,
            }
            local past_res, past_err = pull_core.pull({
                cursor = { high_water_ms = 1730000100000, pending = { { id = "dpl_1", state = "BUILDING" } } },
                limit = 10,
                deadline = "2020-01-01T00:00:00Z",
                config = { connection_id = "conn-1" },
            }, nil, { service = past_svc })
            test.is_nil(past_err)
            test.is_false(past_res.success)
            test.eq(past_calls, 0)
            test.eq(past_res.error.code, "provider_unavailable")
            test.is_true(past_res.error.retriable)

            -- get_project 429/503 under name-based allowed_project_ids propagates rate_limited / provider_unavailable (never drops pending or wipes keys)
            for _, tc in ipairs({
                { status = 429, expected_code = "rate_limited", body = '{"error":{"code":"rate_limited","message":"Slow down"}}' },
                { status = 503, expected_code = "provider_unavailable", body = "outage" },
            }) do
                with_mocks({ token = stub_token, access_mode = "read_only", allowed_project_ids = "web-prod" }, function(_method, url)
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
                        return { status_code = tc.status, headers = { ["Retry-After"] = "3" }, body = tc.body }, nil
                    end
                    return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
                end, function()
                    local res, err = pull_core.pull_keys({ cursor = nil, limit = 10, config = { connection_id = "conn-1" } })
                    test.is_nil(err)
                    test.is_false(res.success)
                    test.eq(res.error.code, tc.expected_code)
                    test.is_true(res.error.retriable)
                end)
            end

            -- config.project_id filter applied to prev_pending re-polls (drops non-matching deployments from pending & items)
            with_mocks({ token = stub_token, access_mode = "read_only" }, function(_method, url)
                if url:find("/v13/deployments/dpl_foreign_proj", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "dpl_foreign_proj", name = "other-app", projectId = "prj_other", readyState = "READY", createdAt = 1730000100000 }),
                    }, nil
                elseif url:find("/v13/deployments/dpl_keep_proj", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "dpl_keep_proj", name = "web-prod", projectId = "prj_web", readyState = "READY", createdAt = 1730000100000 }),
                    }, nil
                elseif url:find("/v6/deployments", 1, true) then
                    return { status_code = 200, body = json.encode({ deployments = {}, pagination = { count = 0, next = nil } }) }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local res, err = pull_core.pull({
                    cursor = {
                        high_water_ms = 1730000100000,
                        pending = {
                            { id = "dpl_foreign_proj", state = "BUILDING" },
                            { id = "dpl_keep_proj", state = "BUILDING" },
                        },
                    },
                    limit = 10,
                    component_id = "conn-from-req",
                    config = { project_id = "prj_web" },
                })
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(#res.items, 1)
                test.eq(res.items[1].payload.id, "dpl_keep_proj")
                test.is_nil(res.next_cursor.pending)
            end)

            -- prev_pending with 200 {} or empty-state deployment payload must keep entry intact in pending (never emit empty key or UNKNOWN)
            with_mocks({ token = stub_token, access_mode = "read_only" }, function(_method, url)
                if url:find("/v13/deployments/dpl_malformed", 1, true) then
                    return { status_code = 200, body = "{}" }, nil
                elseif url:find("/v13/deployments/dpl_no_state", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "dpl_no_state", name = "web-prod", projectId = "prj_web" }) }, nil
                elseif url:find("/v6/deployments", 1, true) then
                    return { status_code = 200, body = json.encode({ deployments = {}, pagination = { count = 0, next = nil } }) }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local res, err = pull_core.pull({
                    cursor = {
                        high_water_ms = 1730000100000,
                        pending = {
                            { id = "dpl_malformed", state = "BUILDING" },
                            { id = "dpl_no_state", state = "BUILDING" },
                        },
                    },
                    limit = 10,
                    config = { connection_id = "conn-1" },
                })
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(#res.items, 0)
                test.not_nil(res.next_cursor.pending)
                test.eq(#res.next_cursor.pending, 2)
                test.eq(res.next_cursor.pending[1].id, "dpl_malformed")
                test.eq(res.next_cursor.pending[2].id, "dpl_no_state")
            end)

            -- backfill_since floor: when cursor == nil and page returns ONLY rows strictly older than backfill_since,
            -- next_cursor.high_water_ms must stay >= backfill_ms (never pinned backward)
            with_mocks({ token = stub_token, access_mode = "read_only" }, function()
                return {
                    status_code = 200,
                    body = json.encode({
                        deployments = {
                            { uid = "dpl_ancient_1", name = "web-prod", projectId = "prj_web", readyState = "READY", createdAt = 1729900000000 },
                            { uid = "dpl_ancient_2", name = "web-prod", projectId = "prj_web", readyState = "READY", createdAt = 1729800000000 },
                        },
                        pagination = { count = 2, next = nil },
                    }),
                }, nil
            end, function()
                local backfill_ms = 1729987200000 -- 2024-10-27T00:00:00Z
                local res, err = pull_core.pull({
                    cursor = nil,
                    limit = 10,
                    config = { connection_id = "conn-1", backfill_since = "2024-10-27T00:00:00Z" },
                })
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(#res.items, 0)
                test.is_true(res.next_cursor.high_water_ms >= backfill_ms)
                test.eq(res.next_cursor.high_water_ms, backfill_ms)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

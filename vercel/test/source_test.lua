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
                    -- Vercel since= filters by createdAt, so only the newer deployment appears here
                    test.is_true(url:find("since=1730000100000", 1, true) ~= nil)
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
                test.eq(rl.retry_after_ms, 7000)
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
    end)
end

return { run = test.run_cases(define_tests) }

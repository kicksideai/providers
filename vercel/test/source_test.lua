-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for kickside.vercel.source:deployments (kickside.data:pullable binding,
-- kickside.automation.port metadata, pagination, backfill_since, pull_keys, and
-- DataError taxonomy).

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

        test.it("paginates deployments, honors backfill_since, and returns reconcile pull_keys", function()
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

                -- Backfill filtering excludes older records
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
                test.is_true(page_calls >= 4)
            end)
        end)

        test.it("returns structured DataError envelopes on invalid config, 401, 429, and 500", function()
            local bad_cfg, bc_err = pull_core.pull({ cursor = nil, limit = 10, config = {} })
            test.is_nil(bc_err)
            test.is_false(bad_cfg.success)
            test.eq(bad_cfg.error.code, "invalid_config")
            test.is_nil(bad_cfg.items)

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

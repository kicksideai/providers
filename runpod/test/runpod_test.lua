-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Offline mocked tests for RunPod REST API v2, GraphQL GPU catalog fallback,
-- read_only enforcement, max_hourly_usd cost guardrail, test_connection,
-- discover_resources, all 10 operations, and secret redaction.

local test = require("test")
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
    local stub_key = "rpa_" .. "stubOfflineKey00001111"

    test.describe("runpod REST v2 service", function()
        test.it("tests connection and discovers pods, endpoints, templates, and volumes", function()
            local cfg = {
                api_key = stub_key,
                access_mode = "read_only",
                default_cloud_type = "SECURE",
                default_datacenter_id = "US-TX-3",
                max_hourly_usd = 0.65,
                timeout_seconds = 25,
            }
            local calls = {}
            with_mocks(cfg, function(method, url, opts)
                calls[#calls + 1] = { method = method, url = url, auth = opts.headers.Authorization, timeout = opts.timeout }
                test.eq(method, "GET")
                test.eq(opts.headers.Authorization, "Bearer " .. stub_key)
                test.eq(opts.timeout, "25s")
                if url:find("/v2/pods", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            pods = {
                                {
                                    id = "pod-01",
                                    name = "train-node",
                                    desiredStatus = "RUNNING",
                                    costPerHr = 0.44,
                                    dataCenterId = "US-TX-3",
                                    gpu = { id = "NVIDIA GeForce RTX 4090", count = 1 },
                                    runtime = { uptimeInSeconds = 1200 },
                                },
                            },
                            pagination = { hasNextPage = false, nextCursor = nil },
                        }),
                    }, nil
                elseif url:find("/v2/serverless", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            endpoints = {
                                { id = "ep-01", name = "embed-api", templateId = "tpl-01", type = "QUEUE", workers = { min = 0, max = 3, active = 1 } },
                            },
                        }),
                    }, nil
                elseif url:find("/v2/templates", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            templates = {
                                { id = "tpl-01", name = "PyTorch 2.4", imageName = "runpod/pytorch:2.4", containerDiskInGb = 30, volumeInGb = 50 },
                            },
                        }),
                    }, nil
                elseif url:find("/v2/network-volumes", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            networkVolumes = {
                                { id = "nv-01", name = "datasets", size = 100, dataCenterId = "US-TX-3", storageTier = "STANDARD" },
                            },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(tc.access_mode, "read_only")
                test.eq(tc.pod_count, 1)

                local disc, d_err = service.discover_resources("conn-1")
                test.is_nil(d_err)
                test.is_true(disc.success)
                test.eq(#disc.resources, 4)

                local ep, ep_err = service.list_endpoints("conn-1", {})
                test.is_nil(ep_err)
                test.eq(ep.endpoints[1].workers_max, 3)

                local tpl, tpl_err = service.list_templates("conn-1", {})
                test.is_nil(tpl_err)
                test.eq(tpl.templates[1].image, "runpod/pytorch:2.4")

                local nv, nv_err = service.list_network_volumes("conn-1", {})
                test.is_nil(nv_err)
                test.eq(nv.network_volumes[1].size_gb, 100)
            end)
        end)

        test.it("reads single pod details and falls back to GraphQL when v2 GPU catalog returns 404", function()
            local cfg = { api_key = stub_key, access_mode = "read_only" }
            local hit_graphql = false
            with_mocks(cfg, function(method, url)
                if method == "GET" and url == "https://api.runpod.io/v2/pods/pod-abc" then
                    return {
                        status_code = 200,
                        body = json.encode({
                            id = "pod-abc",
                            name = "eval-box",
                            desiredStatus = "EXITED",
                            costPerHr = 0.0,
                            disk = 40,
                            ports = { "8888/http" },
                            gpu = { id = "NVIDIA RTX A6000", count = 1 },
                        }),
                    }, nil
                elseif method == "GET" and url:find("/v2/catalog/gpus", 1, true) then
                    return { status_code = 404, body = "{}" }, nil
                elseif method == "POST" and url == "https://api.runpod.io/graphql" then
                    hit_graphql = true
                    return {
                        status_code = 200,
                        body = json.encode({
                            data = {
                                gpuTypes = {
                                    {
                                        id = "NVIDIA RTX A6000",
                                        displayName = "RTX A6000",
                                        memoryInGb = 48,
                                        securePrice = 0.59,
                                        communityPrice = 0.33,
                                        lowestPrice = { minimumBidPrice = 0.25, uninterruptablePrice = 0.33 },
                                    },
                                },
                            },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local pod, p_err = service.get_pod("conn-1", { pod_id = "pod-abc" })
                test.is_nil(p_err)
                test.eq(pod.pod.id, "pod-abc")
                test.eq(pod.pod.container_disk_gb, 40)

                local gpus, g_err = service.list_gpu_types("conn-1", { count = 1 })
                test.is_nil(g_err)
                test.is_true(hit_graphql)
                test.eq(gpus.source, "graphql")
                test.eq(gpus.gpu_types[1].memory_gb, 48)
                test.eq(gpus.gpu_types[1].community_price, 0.33)
            end)
        end)

        test.it("refuses all mutating calls with PERMISSION_DENIED when access_mode is read_only or unset", function()
            for _, mode in ipairs({ "read_only", nil }) do
                local cfg = { api_key = stub_key, access_mode = mode }
                local http_called = false
                with_mocks(cfg, function()
                    http_called = true
                    return { status_code = 200, body = "{}" }, nil
                end, function()
                    local c, c_err = service.create_pod("conn-1", { name = "p", image = "img:1", gpu_type_id = "RTX-4090" })
                    test.is_nil(c)
                    test.eq(c_err:kind(), errors.PERMISSION_DENIED)

                    local s, s_err = service.start_pod("conn-1", { pod_id = "pod-1" })
                    test.is_nil(s)
                    test.eq(s_err:kind(), errors.PERMISSION_DENIED)

                    local st, st_err = service.stop_pod("conn-1", { pod_id = "pod-1" })
                    test.is_nil(st)
                    test.eq(st_err:kind(), errors.PERMISSION_DENIED)

                    local t, t_err = service.terminate_pod("conn-1", { pod_id = "pod-1" })
                    test.is_nil(t)
                    test.eq(t_err:kind(), errors.PERMISSION_DENIED)

                    test.is_false(http_called)
                end)
            end
        end)

        test.it("enforces max_hourly_usd ceiling on create_pod using supplied rate or catalog lookup", function()
            local cfg = {
                api_key = stub_key,
                access_mode = "read_write",
                default_cloud_type = "SECURE",
                max_hourly_usd = 0.65,
            }
            with_mocks(cfg, function(method, url)
                if method == "GET" and url:find("/v2/catalog/gpus", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            gpuTypes = {
                                { id = "NVIDIA H100 80GB HBM3", displayName = "H100 SXM", memoryInGb = 80, securePrice = 2.69, communityPrice = 1.99 },
                                { id = "NVIDIA RTX A5000", displayName = "RTX A5000", memoryInGb = 24, securePrice = 0.27, communityPrice = 0.16 },
                            },
                        }),
                    }, nil
                elseif method == "POST" and url == "https://api.runpod.io/v2/pods" then
                    return { status_code = 201, body = json.encode({ id = "pod-new", name = "cheap-box", desiredStatus = "RUNNING" }) }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                -- Explicit supplied rate over cap -> rejected
                local r1, e1 = service.create_pod("conn-1", {
                    name = "expensive",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA RTX A5000",
                    gpu_count = 3,
                    hourly_rate_usd = 0.27,
                })
                test.is_nil(r1)
                test.not_nil(e1)
                test.eq(e1:kind(), errors.INVALID)
                test.is_true(tostring(e1):find("max_hourly_usd", 1, true) ~= nil)

                -- Catalog price over cap -> rejected
                local r2, e2 = service.create_pod("conn-1", {
                    name = "h100-box",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA H100 80GB HBM3",
                })
                test.is_nil(r2)
                test.not_nil(e2)
                test.eq(e2:kind(), errors.INVALID)

                -- Within cap -> succeeds
                local r3, e3 = service.create_pod("conn-1", {
                    name = "cheap-box",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA RTX A5000",
                    ports = { "8888/http" },
                })
                test.is_nil(e3)
                test.is_true(r3.success)
                test.eq(r3.pod.id, "pod-new")
            end)
        end)

        test.it("runs start, stop (with billing note), and terminate using WRITE access and redacts errors", function()
            local cfg = { api_key = stub_key, access_mode = "read_write", max_hourly_usd = 1.0 }
            local seen = {}
            with_mocks(cfg, function(method, url)
                seen[#seen + 1] = method .. " " .. url
                if url:find("/pods/pod-99/start", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "pod-99", desiredStatus = "RUNNING" }) }, nil
                elseif url:find("/pods/pod-99/stop", 1, true) then
                    return { status_code = 200, body = json.encode({ id = "pod-99", desiredStatus = "EXITED" }) }, nil
                elseif method == "DELETE" and url == "https://api.runpod.io/v2/pods/pod-99" then
                    return { status_code = 204, body = "" }, nil
                elseif method == "DELETE" and url == "https://api.runpod.io/v2/pods/pod-err" then
                    return { status_code = 500, body = "boom Bearer " .. stub_key }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function(seen_access)
                local st, st_err = service.start_pod("conn-1", { pod_id = "pod-99" })
                test.is_nil(st_err)
                test.is_true(st.success)

                local sp, sp_err = service.stop_pod("conn-1", { pod_id = "pod-99" })
                test.is_nil(sp_err)
                test.is_true(sp.success)
                test.is_true(tostring(sp.billing_note):find("volume disk fees", 1, true) ~= nil)

                local tr, tr_err = service.terminate_pod("conn-1", { pod_id = "pod-99" })
                test.is_nil(tr_err)
                test.is_true(tr.terminated)

                local fail, f_err = service.terminate_pod("conn-1", { pod_id = "pod-err" })
                test.is_nil(f_err)
                test.is_false(fail.success)
                test.is_true(tostring(fail.error):find(stub_key, 1, true) == nil)
                test.is_true(tostring(fail.details):find(stub_key, 1, true) == nil)
                test.is_true(tostring(fail.details):find("[REDACTED]", 1, true) ~= nil)

                local saw_write = false
                for _, m in ipairs(seen_access) do
                    if m == service._component.ACCESS.WRITE then saw_write = true end
                end
                test.is_true(saw_write)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

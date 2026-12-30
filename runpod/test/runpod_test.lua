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
    api._http = {
        request = function(method: string, url: string, opts: any)
            local reply, err = http_fn(method, url, opts)
            if type(reply) == "table" then
                if reply.url == false then
                    reply.url = nil
                elseif reply.url == nil then
                    reply.url = url
                end
            end
            return reply, err
        end,
    }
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
                                    status = "RUNNING",
                                    cost = 0.44,
                                    dataCenterId = "US-TX-3",
                                    gpu = { id = "NVIDIA GeForce RTX 4090", count = 1 },
                                    runtime = { uptime = 1200 },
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
                                { id = "tpl-01", name = "PyTorch 2.4", image = "runpod/pytorch:2.4", disk = 30, mounts = { persistent = { size = 50, path = "/workspace" } } },
                            },
                        }),
                    }, nil
                elseif url:find("/v2/network-volumes", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            networkVolumes = {
                                { id = "nv-01", name = "datasets", size = 100, dataCenter = "US-TX-3", type = "STANDARD" },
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
                test.eq(nv.network_volumes[1].datacenter_id, "US-TX-3")
                test.eq(nv.network_volumes[1].storage_tier, "STANDARD")
                test.eq(tpl.templates[1].container_disk_gb, 30)
                test.eq(tpl.templates[1].volume_gb, 50)

                local pods, p_err = service.list_pods("conn-1", {})
                test.is_nil(p_err)
                test.eq(pods.pods[1].status, "RUNNING")
                test.eq(pods.pods[1].cost_per_hr, 0.44)
                test.eq(pods.pods[1].uptime_seconds, 1200)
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
                            status = "EXITED",
                            cost = 0.0,
                            cloud = "SECURE",
                            mounts = { network = { { volumeId = "nv-01", path = "/workspace" } } },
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
                test.eq(pod.pod.status, "EXITED")
                test.eq(pod.pod.cloud_type, "SECURE")
                test.eq(pod.pod.network_volume_id, "nv-01")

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

        test.it("lists GPU types with prices and pod availability from the v2 catalog", function()
            local cfg = { api_key = stub_key, access_mode = "read_only", default_cloud_type = "COMMUNITY" }
            local query: string? = nil
            with_mocks(cfg, function(_method, url)
                query = url:match("^https://api%.runpod%.io/v2/catalog/gpus%??(.*)$")
                if not query then
                    return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
                end
                local with_stock = (query :: string):find("include=AVAILABILITY", 1, true) ~= nil
                return {
                    status_code = 200,
                    body = json.encode({
                        gpus = {
                            {
                                id = "NVIDIA GeForce RTX 4090", name = "RTX 4090", memory = 24,
                                price = { secure = 0.69, community = 0.34 },
                                availability = with_stock and "LOW" or nil,
                            },
                            {
                                id = "NVIDIA RTX A6000", name = "RTX A6000", memory = 48,
                                price = { secure = 0.59, community = 0.33 },
                                availability = with_stock and "NONE" or nil,
                            },
                        },
                    }),
                }, nil
            end, function()
                local res, err = service.list_gpu_types("conn-1", { count = 2 })
                test.is_nil(err)
                test.eq(query, "cloud=COMMUNITY&count=2&include=AVAILABILITY&product=POD")
                test.eq(res.source, "rest_v2")
                test.eq(#res.gpu_types, 2)
                local first = res.gpu_types[1]
                test.eq(first.display_name, "RTX 4090")
                test.eq(first.memory_gb, 24)
                test.eq(first.secure_price, 0.69)
                test.eq(first.community_price, 0.34)
                test.eq(first.stock_status, "LOW")
                test.is_true(first.available)
                test.is_false(res.gpu_types[2].available)

                local plain, p_err = service.list_gpu_types("conn-1", { count = 2, include_availability = false })
                test.is_nil(p_err)
                test.eq(query, "")
                test.is_nil(plain.gpu_types[1].available)
                test.eq(plain.gpu_types[1].secure_price, 0.69)
            end)
        end)

        test.it("enforces max_hourly_usd strictly from authoritative catalog, ignoring caller hourly_rate_usd and failing closed on unknown/unavailable price", function()
            local cfg = {
                api_key = stub_key,
                access_mode = "read_write",
                default_cloud_type = "SECURE",
                default_datacenter_id = "US-TX-3",
                max_hourly_usd = "0.65",
            }
            local post_calls = 0
            local last_payload: any = nil
            with_mocks(cfg, function(method, url, opts)
                if method == "GET" and url:find("/v2/catalog/gpus", 1, true) then
                    test.eq(url, "https://api.runpod.io/v2/catalog/gpus")
                    return {
                        status_code = 200,
                        body = json.encode({
                            gpus = {
                                { id = "NVIDIA H100 80GB HBM3", name = "H100 SXM", memory = 80, price = { secure = 2.69, community = 1.99 } },
                                { id = "NVIDIA RTX A5000", name = "RTX A5000", memory = 24, price = { secure = 0.27, community = 0.16 } },
                                { id = "NO-PRICE-GPU", name = "No Price", memory = 24 },
                                {
                                    id = "LOWEST-ONLY-GPU",
                                    name = "Lowest Only",
                                    memory = 48,
                                    lowestPrice = { uninterruptablePrice = 0.15, minimumBidPrice = 0.10 },
                                },
                            },
                        }),
                    }, nil
                elseif method == "POST" and url == "https://api.runpod.io/v2/pods" then
                    post_calls = post_calls + 1
                    last_payload = json.decode(opts.body)
                    return { status_code = 201, body = json.encode({ id = "pod-new", name = "cheap-box", status = "PROVISIONING" }) }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                -- Spoofed caller hourly_rate_usd = 0.01 MUST be ignored (8x H100 must be blocked)
                local r_spoof, e_spoof = service.create_pod("conn-1", {
                    name = "spoofed-h100",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA H100 80GB HBM3",
                    gpu_count = 8,
                    hourly_rate_usd = 0.01,
                })
                test.is_nil(r_spoof)
                test.not_nil(e_spoof)
                test.eq(e_spoof:kind(), errors.INVALID)
                test.is_true(tostring(e_spoof):find("max_hourly_usd", 1, true) ~= nil)
                test.eq(post_calls, 0)

                -- Multi-GPU total exceeding cap (3 * 0.27 = 0.81 > 0.65) -> rejected
                local r1, e1 = service.create_pod("conn-1", {
                    name = "expensive",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA RTX A5000",
                    gpu_count = 3,
                })
                test.is_nil(r1)
                test.not_nil(e1)
                test.eq(e1:kind(), errors.INVALID)
                test.is_true(tostring(e1):find("max_hourly_usd", 1, true) ~= nil)
                test.eq(post_calls, 0)

                -- Unknown GPU ID not in catalog -> fail closed
                local r_unk, e_unk = service.create_pod("conn-1", {
                    name = "unknown-gpu",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA B200 UNKNOWN",
                    hourly_rate_usd = 0.01,
                })
                test.is_nil(r_unk)
                test.not_nil(e_unk)
                test.eq(e_unk:kind(), errors.INVALID)
                test.eq(post_calls, 0)

                -- GPU in catalog with missing price -> fail closed
                local r_np, e_np = service.create_pod("conn-1", {
                    name = "no-price-gpu",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NO-PRICE-GPU",
                })
                test.is_nil(r_np)
                test.not_nil(e_np)
                test.eq(e_np:kind(), errors.INVALID)
                test.eq(post_calls, 0)

                -- GPU missing securePrice/communityPrice MUST NOT fall back to unqualified lowestPrice
                for _, tier in ipairs({ "SECURE", "COMMUNITY" }) do
                    local r_lo, e_lo = service.create_pod("conn-1", {
                        name = "lowest-fallback-attempt",
                        image = "runpod/pytorch:2.4",
                        gpu_type_id = "LOWEST-ONLY-GPU",
                        cloud_type = tier,
                    })
                    test.is_nil(r_lo)
                    test.not_nil(e_lo)
                    test.eq(e_lo:kind(), errors.INVALID)
                    test.eq(post_calls, 0)
                end

                -- Within cap (1 * 0.27 <= 0.65) -> succeeds, and empty datacenter_id preserves default_datacenter_id
                local r3, e3 = service.create_pod("conn-1", {
                    name = "cheap-box",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA RTX A5000",
                    datacenter_id = "  ",
                    ports = { "8888/http" },
                })
                test.is_nil(e3)
                test.is_true(r3.success)
                test.eq(r3.pod.id, "pod-new")
                test.eq(last_payload.dataCenterIds[1], "US-TX-3")
                test.eq(last_payload.cloud, "SECURE")
                test.is_nil(last_payload.mounts)
                test.eq(post_calls, 1)

                local r4, e4 = service.create_pod("conn-1", {
                    name = "with-disk",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA RTX A5000",
                    volume_gb = 50,
                })
                test.is_nil(e4)
                test.is_true(r4.success)
                test.eq(last_payload.mounts.persistent.size, 50)
                test.eq(last_payload.mounts.persistent.path, "/workspace")

                local r5, e5 = service.create_pod("conn-1", {
                    name = "with-network-volume",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA RTX A5000",
                    network_volume_id = "nv-01",
                })
                test.is_nil(e5)
                test.is_true(r5.success)
                test.eq(last_payload.mounts.network[1].volumeId, "nv-01")
                test.eq(last_payload.mounts.network[1].path, "/workspace")
            end)

            -- Catalog 500 failure -> fail closed (never allow unbounded spend)
            local post_on_err = 0
            with_mocks(cfg, function(method, url)
                if method == "GET" and url:find("/v2/catalog/gpus", 1, true) then
                    return { status_code = 500, body = "internal outage" }, nil
                elseif method == "POST" and url == "https://api.runpod.io/v2/pods" then
                    post_on_err = post_on_err + 1
                    return { status_code = 201, body = "{}" }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local r_cat, e_cat = service.create_pod("conn-1", {
                    name = "cat-fail",
                    image = "runpod/pytorch:2.4",
                    gpu_type_id = "NVIDIA RTX A5000",
                    hourly_rate_usd = 0.01,
                })
                test.is_nil(r_cat)
                test.not_nil(e_cat)
                test.eq(e_cat:kind(), errors.UNAVAILABLE)
                test.eq(post_on_err, 0)
            end)
        end)

        test.it("fails closed on invalid max_hourly_usd config and rejects NaN/Inf/invalid create_pod inputs", function()
            for _, bad_cap in ipairs({ "0", "-1", "abc", 0, -0.5, 0 / 0, math.huge }) do
                local cfg = { api_key = stub_key, access_mode = "read_write", max_hourly_usd = bad_cap }
                local http_called = false
                with_mocks(cfg, function()
                    http_called = true
                    return { status_code = 200, body = "{}" }, nil
                end, function()
                    local r, e = service.create_pod("conn-1", {
                        name = "p",
                        image = "runpod/pytorch:2.4",
                        gpu_type_id = "NVIDIA RTX A5000",
                    })
                    test.is_nil(r)
                    test.not_nil(e)
                    test.eq(e:kind(), errors.INVALID)
                    test.is_false(http_called)
                end)
            end

            local valid_cfg = { api_key = stub_key, access_mode = "read_write", max_hourly_usd = "1.0" }
            local http_called = false
            with_mocks(valid_cfg, function()
                http_called = true
                return { status_code = 200, body = "{}" }, nil
            end, function()
                local nan = 0 / 0
                for _, bad_args in ipairs({
                    { name = "p", image = "img:1", gpu_type_id = "gpu", gpu_count = nan },
                    { name = "p", image = "img:1", gpu_type_id = "gpu", gpu_count = math.huge },
                    { name = "p", image = "img:1", gpu_type_id = "gpu", gpu_count = 1.5 },
                    { name = "p", image = "img:1", gpu_type_id = "gpu", container_disk_gb = nan },
                    { name = "p", image = "img:1", gpu_type_id = "gpu", volume_gb = nan },
                    { name = "p", image = "img:1", gpu_type_id = "gpu", cloud_type = "INVALID" },
                    { name = "p", image = "img:1", gpu_type_id = "gpu", ports = "8888/http" },
                    { name = "p", image = "img:1", gpu_type_id = "gpu", datacenter_id = 123 },
                    { name = "p", image = "img:1", gpu_type_id = "gpu", network_volume_id = 123 },
                }) do
                    local r, e = service.create_pod("conn-1", bad_args)
                    test.is_nil(r)
                    test.not_nil(e)
                    test.eq(e:kind(), errors.INVALID)
                end
                local lg, lg_err = service.list_gpu_types("conn-1", { count = nan })
                test.is_nil(lg)
                test.not_nil(lg_err)
                test.eq(lg_err:kind(), errors.INVALID)
                test.is_false(http_called)
            end)

            -- Invalid env entries must be rejected
            with_mocks(valid_cfg, function(method, url)
                if method == "GET" and url:find("/v2/catalog/gpus", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            gpus = {
                                { id = "NVIDIA RTX A5000", name = "RTX A5000", memory = 24, price = { secure = 0.27 } },
                            },
                        }),
                    }, nil
                end
                return { status_code = 201, body = "{}" }, nil
            end, function()
                local r_ev, e_ev = service.create_pod("conn-1", {
                    name = "bad-env",
                    image = "img:1",
                    gpu_type_id = "NVIDIA RTX A5000",
                    env = { BAD = 123 },
                })
                test.is_nil(r_ev)
                test.not_nil(e_ev)
                test.eq(e_ev:kind(), errors.INVALID)

                local r_ek, e_ek = service.create_pod("conn-1", {
                    name = "bad-env-key",
                    image = "img:1",
                    gpu_type_id = "NVIDIA RTX A5000",
                    env = { ["A=B"] = "1" },
                })
                test.is_nil(r_ek)
                test.not_nil(e_ek)
                test.eq(e_ek:kind(), errors.INVALID)
            end)
        end)

        test.it("answers from a reply that carries no final URL and reports a 3xx as an API error", function()
            local cfg = { api_key = stub_key, access_mode = "read_write", max_hourly_usd = "1.0" }

            with_mocks(cfg, function()
                return { status_code = 200, url = false, body = json.encode({ pods = { { id = "pod-1" } } }) }, nil
            end, function()
                local r, e = service.list_pods("conn-1", {})
                test.is_nil(e)
                test.eq(r.pods[1].id, "pod-1")
            end)

            with_mocks(cfg, function()
                return { status_code = 302, body = "" }, nil
            end, function()
                local r, e = service.list_pods("conn-1", {})
                test.is_nil(e)
                test.is_false(r.success)
                test.eq(r.error, "RunPod API error (HTTP 302)")
            end)
        end)

        test.it("requests the configured endpoint_api origin over plain http and on a private host", function()
            local cfg = { api_key = stub_key, access_mode = "read_only" }
            for _, origin in ipairs({ "http://10.0.0.5:8080/runpod", "https://192.168.1.20", "http://runpod-proxy.internal:9000" }) do
                local saved = api._endpoints
                api._endpoints = { get = function() return origin .. "/" end }
                local seen: string? = nil
                with_mocks(cfg, function(_method, url)
                    seen = url
                    return { status_code = 200, body = json.encode({ pods = {} }) }, nil
                end, function()
                    local r, e = service.list_pods("conn-1", {})
                    api._endpoints = saved
                    test.is_nil(e)
                    test.is_true(r.success)
                    test.eq(seen, origin .. "/v2/pods")
                end)
                api._endpoints = saved
            end
        end)

        test.it("reads, stops, starts, and terminates pods when the stored max_hourly_usd is unreadable", function()
            for _, bad_cap in ipairs({ "abc", "0", -1, "$0.65" }) do
                local cfg = { api_key = stub_key, access_mode = "read_write", max_hourly_usd = bad_cap }
                local posts = 0
                with_mocks(cfg, function(method)
                    if method == "POST" then posts = posts + 1 end
                    return { status_code = 200, body = json.encode({ id = "pod-1", pods = {} }) }, nil
                end, function()
                    local tc, tc_err = service.test_connection("conn-1")
                    test.is_nil(tc_err)
                    test.is_true(tc.success)
                    test.is_nil(tc.max_hourly_usd)

                    for _, call in ipairs({ service.get_pod, service.stop_pod, service.start_pod, service.terminate_pod }) do
                        local r, e = call("conn-1", { pod_id = "pod-1" })
                        test.is_nil(e)
                        test.is_true(r.success)
                    end

                    local before = posts
                    local created, c_err = service.create_pod("conn-1", { name = "p", image = "img:1", gpu_type_id = "gpu" })
                    test.is_nil(created)
                    test.eq(c_err:kind(), errors.INVALID)
                    test.is_true(tostring(c_err):find("max_hourly_usd", 1, true) ~= nil)
                    test.eq(posts, before)
                end)
            end
        end)

        test.it("discovers the lists a restricted key may read and names the refused ones", function()
            local cfg = { api_key = stub_key, access_mode = "read_only" }
            local bodies = {
                ["/v2/pods"] = { pods = { { id = "pod-1", name = "p1" } } },
                ["/v2/serverless"] = { endpoints = { { id = "ep-1", name = "e1" } } },
                ["/v2/templates"] = { templates = { { id = "tpl-1", name = "t1" } } },
                ["/v2/network-volumes"] = { networkVolumes = { { id = "nv-1", name = "v1" } } },
            }
            local kinds = {
                ["/v2/pods"] = "runpod_pod",
                ["/v2/serverless"] = "runpod_endpoint",
                ["/v2/templates"] = "runpod_template",
                ["/v2/network-volumes"] = "runpod_network_volume",
            }
            local function replier(refused: { [string]: boolean })
                return function(_method: string, url: string)
                    for path, body in pairs(bodies) do
                        if url:find(path, 1, true) then
                            if refused[path] then
                                return { status_code = 403, body = json.encode({ error = "forbidden" }) }, nil
                            end
                            return { status_code = 200, body = json.encode(body) }, nil
                        end
                    end
                    return { status_code = 404, body = "{}" }, nil
                end
            end

            for path, kind in pairs(kinds) do
                with_mocks(cfg, replier({ [path] = true }), function()
                    local disc, err = service.discover_resources("conn-1")
                    test.is_nil(err)
                    test.is_true(disc.success)
                    test.eq(#disc.resources, 3)
                    for _, row in ipairs(disc.resources) do test.neq(row.type, kind) end
                    test.eq(#disc.unavailable, 1)
                    test.eq(disc.unavailable[1].type, kind)
                    test.eq(disc.unavailable[1].status_code, 403)
                    test.is_true(tostring(disc.unavailable[1].error):find("forbidden", 1, true) ~= nil)
                end)
            end

            with_mocks(cfg, replier({}), function()
                local disc = service.discover_resources("conn-1")
                test.eq(#disc.resources, 4)
                test.is_nil(disc.unavailable)
            end)

            local all = {}
            for path in pairs(kinds) do all[path] = true end
            with_mocks(cfg, replier(all), function()
                local disc, err = service.discover_resources("conn-1")
                test.is_nil(err)
                test.is_false(disc.success)
                test.eq(disc.status_code, 403)
            end)
        end)

        test.it("validates resource IDs and redacts credentials", function()
            test.eq(api.validate_id("pod_abc-123_XYZ", "pod_id"), "pod_abc-123_XYZ")
            for _, bad in ipairs({ "", "../admin", "pod/123", "pod?x=1", "pod#frag", "pod with space", "pod%2f123", string.rep("a", 65) }) do
                local out, id_err = api.validate_id(bad, "pod_id")
                test.is_nil(out, "must reject id: " .. bad)
                test.eq(id_err:kind(), errors.INVALID)
            end

            local fake_key = "rpa_" .. "test0000FAKE1234567890"
            local custom_key = "custom-secret-" .. "99887766"
            local b64_tok = "abc+def/ghi=="
            local raw = "auth failed: BEARER " .. b64_tok .. " and Bearer " .. fake_key .. " and key=" .. custom_key .. " extra=rpa_anotherFAKEtoken99\nAuthorization: Basic Zm9vOmJhcg=="
            local clean = api.redact(raw, { custom_key })
            for _, secret in ipairs({ fake_key, custom_key, b64_tok, "Zm9vOmJhcg==", "rpa_anotherFAKEtoken99" }) do
                test.is_true(clean:find(secret, 1, true) == nil)
            end
            test.is_true(clean:find("[REDACTED]", 1, true) ~= nil)
            local ml = api.redact("Authorization:\nnext_line_kept", {})
            test.is_true(ml:find("next_line_kept", 1, true) ~= nil, "redaction must not cross newlines: " .. ml)
        end)

        test.it("fails closed on malformed 200 JSON and avoids raw 5xx upstream bodies", function()
            local cfg = { api_key = stub_key, access_mode = "read_write", max_hourly_usd = "1.0" }

            -- HTTP 200 with malformed HTML/JSON -> UNAVAILABLE (never silent empty list)
            with_mocks(cfg, function(_method, _url, opts)
                test.eq(opts.max_response_body, api.MAX_RESPONSE_BYTES)
                test.eq(opts.timeout, "30s")
                return { status_code = 200, body = "<html>bad gateway proxy</html>" }, nil
            end, function()
                local r, e = service.list_pods("conn-1", {})
                test.is_nil(r)
                test.not_nil(e)
                test.eq(e:kind(), errors.UNAVAILABLE)
            end)

            -- 4xx JSON error redacts token; 5xx raw body is never echoed
            with_mocks(cfg, function(_method, url)
                if url:find("/pods/pod-401", 1, true) then
                    return { status_code = 401, body = json.encode({ error = "invalid Bearer " .. stub_key }) }, nil
                elseif url:find("/pods/pod-502", 1, true) then
                    return { status_code = 502, body = "<html>secret internal stacktrace Bearer " .. stub_key .. "</html>" }, nil
                end
                return { status_code = 404, body = "{}" }, nil
            end, function()
                local r401, e401 = service.get_pod("conn-1", { pod_id = "pod-401" })
                test.is_nil(e401)
                test.is_false(r401.success)
                test.is_true(tostring(r401.error):find(stub_key, 1, true) == nil)
                test.is_true(tostring(r401.error):find("[REDACTED]", 1, true) ~= nil)
                test.is_nil(r401.details)

                local r502, e502 = service.get_pod("conn-1", { pod_id = "pod-502" })
                test.is_nil(e502)
                test.is_false(r502.success)
                test.eq(r502.error, "RunPod API error (HTTP 502)")
                test.is_nil(r502.details)
            end)
        end)

        test.it("follows next_cursor pagination in discover_resources", function()
            local cfg = { api_key = stub_key, access_mode = "read_only" }
            with_mocks(cfg, function(_method, url)
                if url:find("/v2/pods", 1, true) then
                    if url:find("cursor=p2", 1, true) then
                        return { status_code = 200, body = json.encode({ pods = { { id = "pod-2", name = "p2" } } }) }, nil
                    end
                    return {
                        status_code = 200,
                        body = json.encode({
                            pods = { { id = "pod-1", name = "p1" } },
                            pagination = { hasNextPage = true, nextCursor = "p2" },
                        }),
                    }, nil
                elseif url:find("/v2/serverless", 1, true) then
                    return { status_code = 200, body = json.encode({ endpoints = {} }) }, nil
                elseif url:find("/v2/templates", 1, true) then
                    return { status_code = 200, body = json.encode({ templates = {} }) }, nil
                elseif url:find("/v2/network-volumes", 1, true) then
                    return { status_code = 200, body = json.encode({ networkVolumes = {} }) }, nil
                end
                return { status_code = 404, body = "{}" }, nil
            end, function()
                local disc, err = service.discover_resources("conn-1")
                test.is_nil(err)
                test.is_true(disc.success)
                test.eq(#disc.resources, 2)
                test.eq(disc.resources[1].id, "pod-1")
                test.eq(disc.resources[2].id, "pod-2")
            end)
        end)

        test.it("runs start, stop (with billing note), and terminate using WRITE access and avoids raw 5xx bodies", function()
            local cfg = { api_key = stub_key, access_mode = "read_write", max_hourly_usd = "1.0" }
            local seen = {}
            with_mocks(cfg, function(method, url, opts)
                seen[#seen + 1] = method .. " " .. url
                if method == "POST" and url == "https://api.runpod.io/v2/pods/pod-99/action" then
                    local status = ({ start = "RUNNING", stop = "EXITED" })[json.decode(opts.body).action]
                    return { status_code = 200, body = json.encode({ id = "pod-99", status = status }) }, nil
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
                test.eq(st.pod.status, "RUNNING")

                local sp, sp_err = service.stop_pod("conn-1", { pod_id = "pod-99" })
                test.is_nil(sp_err)
                test.is_true(sp.success)
                test.eq(sp.pod.status, "EXITED")
                test.is_true(tostring(sp.billing_note):find("volume disk fees", 1, true) ~= nil)

                local tr, tr_err = service.terminate_pod("conn-1", { pod_id = "pod-99" })
                test.is_nil(tr_err)
                test.is_true(tr.terminated)

                local fail, f_err = service.terminate_pod("conn-1", { pod_id = "pod-err" })
                test.is_nil(f_err)
                test.is_false(fail.success)
                test.eq(fail.error, "RunPod API error (HTTP 500)")
                test.is_true(tostring(fail.error):find("boom", 1, true) == nil)
                test.is_true(tostring(fail.error):find(stub_key, 1, true) == nil)
                test.is_nil(fail.details)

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

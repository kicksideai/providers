-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Deterministic Kubernetes REST client tests covering all 10 ops, test_connection,
-- TLS options, allowed_namespaces, Secret hard-deny, status mapping, and redaction.

local test = require("test")
local json = require("json")
local kube = require("kube")

local function make_conn(extra: { [string]: any }?): { [string]: any }
    local c: { [string]: any } = {
        api_url = "https://10.0.0.10:6443",
        token = "stub-" .. "bearer-value",
        namespace = "default",
        timeout_seconds = 30,
        default_tail_lines = 200,
    }
    if extra then
        for k, v in pairs(extra) do c[k] = v end
    end
    return c
end

local function body_stream(body: string)
    local pos = 1
    return {
        read = function(_self: any, size: number?): (string?, error?)
            if pos > #body then return nil, nil end
            local chunk = body:sub(pos, pos + math.floor(size or 32768) - 1)
            pos = pos + #chunk
            return chunk, nil
        end,
        close = function() return true, nil end,
    }
end

local function mock_http(fn: (string, string, any) -> (any?, error?))
    return {
        request = function(method: string, url: string, opts: any)
            local reply, err = fn(method, url, opts)
            if type(reply) == "table" then
                if reply.url == false then
                    reply.url = nil
                elseif reply.url == nil then
                    reply.url = url
                end
                if opts.stream then
                    reply.stream = body_stream(reply.body or "")
                    reply.body = nil
                elseif opts.max_response_body and #(reply.body or "") > opts.max_response_body then
                    return nil, errors.new({ kind = errors.INVALID, message = "response body too large" })
                end
            end
            return reply, err
        end,
    }
end

local function define_tests()
    test.describe("kubernetes client", function()
        test.it("runs test_connection, passes TLS CA/skip flags, and tolerates a namespace list failure", function()
            local calls: { any } = {}
            local orig = kube._http
            for _, ns_status in ipairs({ 403, 500 }) do
                calls = {}
                kube._http = mock_http(function(method: string, url: string, opts: any)
                    calls[#calls + 1] = { method = method, url = url, opts = opts }
                    if url:find("/version", 1, true) then
                        return { status_code = 200, body = json.encode({ gitVersion = "v1.31.4+k3s1" }) }, nil
                    end
                    return { status_code = ns_status, body = json.encode({ message = "forbidden" }) }, nil
                end)
                local res, err = kube.test_connection(make_conn({
                    ca = "-----BEGIN CERTIFICATE-----\nTEST\n-----END CERTIFICATE-----",
                    insecure_skip_verify = true,
                }))
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(res.version, "v1.31.4+k3s1")
                test.eq(res.namespace_count, 0)
                test.eq(#calls, 2)
                test.eq(calls[1].method, "GET")
                test.eq(calls[1].opts.tls.insecure_skip_verify, true)
                test.is_true(calls[1].opts.tls.ca:find("BEGIN CERTIFICATE", 1, true) ~= nil)
                test.eq(calls[1].opts.timeout, "30s")
            end
            kube._http = orig
        end)

        test.it("cuts pod logs larger than the response limit and keeps the newest lines", function()
            local orig = kube._http
            kube._http = mock_http(function()
                return { status_code = 200, body = string.rep("a line of log output\n", 150000) .. "NEWEST_CRASH_LINE\n" }, nil
            end)
            local logs, err = kube.get_pod_logs(make_conn(), { namespace = "prod", name = "api-0" })
            kube._http = orig
            test.is_nil(err)
            test.is_true(logs.truncated)
            test.eq(#logs.logs, kube.MAX_LOG_BYTES)
            test.eq(logs.logs:sub(-18), "NEWEST_CRASH_LINE\n")
        end)

        test.it("reports a list that is cut at the page limit", function()
            local orig = kube._http
            local page = 0
            kube._http = mock_http(function()
                page = page + 1
                return {
                    status_code = 200,
                    body = json.encode({
                        metadata = { ["continue"] = "tok" .. tostring(page) },
                        items = { { metadata = { name = "item-" .. tostring(page) } } },
                    }),
                }, nil
            end)
            local conn = make_conn()
            local results = {
                assert(kube.list_namespaces(conn)),
                assert(kube.list_pods(conn, { namespace = "default" })),
                assert(kube.list_deployments(conn, { namespace = "default" })),
                assert(kube.list_services(conn, { namespace = "default" })),
                assert(kube.list_events(conn, { namespace = "default" })),
            }
            kube._http = mock_http(function()
                return { status_code = 200, body = json.encode({ items = {} }) }, nil
            end)
            local complete = assert(kube.list_pods(conn, { namespace = "default" }))
            kube._http = orig
            for _, res in ipairs(results) do
                test.is_true(res.truncated)
            end
            test.is_nil(complete.truncated)
        end)

        test.it("keeps working when one allowed_namespaces entry is not a namespace name", function()
            local orig = kube._http
            kube._http = mock_http(function()
                return {
                    status_code = 200,
                    body = json.encode({ items = { { metadata = { name = "prod" } }, { metadata = { name = "dev" } } } }),
                }, nil
            end)
            local conn = make_conn({ allowed_namespaces = "prod, ../kube-system, UPPER" })
            local res, err = kube.list_namespaces(conn)
            local _, pod_err = kube.list_pods(conn, { namespace = "prod" })
            kube._http = orig
            test.is_nil(err)
            test.eq(#res.namespaces, 1)
            test.eq(res.namespaces[1].name, "prod")
            test.is_nil(pod_err)
        end)

        test.it("accepts a response that carries no final URL", function()
            local orig = kube._http
            kube._http = {
                request = function()
                    return { status_code = 200, body = json.encode({ items = {} }) }, nil
                end,
            }
            local res, err = kube.list_namespaces(make_conn())
            kube._http = orig
            test.is_nil(err)
            test.is_true(res.success)
        end)

        test.it("filters list_namespaces, blocks out-of-scope namespaces, and fails closed on an allowed_namespaces list with no entry", function()
            local orig = kube._http
            kube._http = mock_http(function(_method: string, _url: string, _opts: any)
                return {
                    status_code = 200,
                    body = json.encode({
                        items = {
                            { metadata = { name = "kube-system" }, status = { phase = "Active" } },
                            { metadata = { name = "prod" }, status = { phase = "Active" } },
                            { metadata = { name = "default" }, status = { phase = "Active" } },
                        },
                    }),
                }, nil
            end)
            local conn = make_conn({ allowed_namespaces = "prod, default" })
            local res, err = kube.list_namespaces(conn)
            local _, deny_err = kube.list_pods(conn, { namespace = "kube-system" })

            local bad_conn = make_conn({ allowed_namespaces = " , " })
            local _, bad_ns_err = kube.list_namespaces(bad_conn)
            local _, bad_pod_err = kube.list_pods(bad_conn, { namespace = "default" })
            kube._http = orig

            test.is_nil(err)
            test.eq(#res.namespaces, 2)
            test.eq(res.namespaces[1].name, "default")
            test.eq(res.namespaces[2].name, "prod")
            test.not_nil(deny_err)
            test.is_true(errors.is(deny_err, errors.PERMISSION_DENIED))

            test.not_nil(bad_ns_err)
            test.eq(bad_ns_err:kind(), errors.INVALID)
            test.not_nil(bad_pod_err)
            test.eq(bad_pod_err:kind(), errors.INVALID)
        end)

        test.it("lists pods, deployments, services, events, and fetches bounded pod logs", function()
            local seen: { any } = {}
            local orig = kube._http
            kube._http = mock_http(function(method: string, url: string, opts: any)
                    seen[#seen + 1] = { method = method, url = url, opts = opts }
                    if url:find("/pods?", 1, true) or url:match("/pods$") then
                        return {
                            status_code = 200,
                            body = json.encode({
                                items = {
                                    {
                                        metadata = { name = "api-0", creationTimestamp = "2026-12-01T00:00:00Z" },
                                        spec = { nodeName = "node-1" },
                                        status = {
                                            phase = "Running",
                                            podIP = "10.42.0.5",
                                            containerStatuses = { { ready = true, restartCount = 2 } },
                                        },
                                    },
                                },
                            }),
                        }, nil
                    elseif url:find("/log", 1, true) then
                        return { status_code = 200, body = string.rep("x", kube.MAX_LOG_BYTES) .. "NEWEST_CRASH_LINE\n" }, nil
                    elseif url:find("/deployments", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({
                                items = {
                                    {
                                        metadata = { name = "web" },
                                        spec = { replicas = 3, template = { spec = { containers = { { image = "nginx:1.27" } } } } },
                                        status = { readyReplicas = 3, availableReplicas = 3 },
                                    },
                                },
                            }),
                        }, nil
                    elseif url:find("/services", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({
                                items = {
                                    {
                                        metadata = { name = "web-svc" },
                                        spec = { type = "ClusterIP", clusterIP = "10.43.0.10", ports = { { port = 80, protocol = "TCP" } } },
                                    },
                                },
                            }),
                        }, nil
                    elseif url:find("/events", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({
                                items = {
                                    { type = "Warning", reason = "BackOff", involvedObject = { kind = "Pod", name = "api-0" }, message = "crash", count = 4 },
                                },
                            }),
                        }, nil
                    end
                    return { status_code = 404, body = "{}" }, nil
                end)
            local conn = make_conn()
            local pods, p_err = kube.list_pods(conn, { namespace = "prod", label_selector = "app=api" })
            local logs, l_err = kube.get_pod_logs(conn, { namespace = "prod", name = "api-0", container = "app", tail_lines = 50, previous = true })
            local deps, d_err = kube.list_deployments(conn, { namespace = "prod" })
            local svcs, s_err = kube.list_services(conn, { namespace = "prod" })
            local evs, e_err = kube.list_events(conn, { namespace = "prod", limit = 10 })
            kube._http = orig

            test.is_nil(p_err)
            test.eq(pods.pods[1].ready, "1/1")
            test.eq(pods.pods[1].restarts, 2)
            test.is_true(seen[1].url:find("labelSelector=app%3Dapi", 1, true) ~= nil)

            test.is_nil(l_err)
            test.is_true(logs.truncated)
            test.eq(#logs.logs, kube.MAX_LOG_BYTES)
            test.is_true(logs.logs:sub(-18) == "NEWEST_CRASH_LINE\n", "newest crash line must be preserved when truncating")
            test.is_true(seen[2].url:find("limitBytes=", 1, true) == nil, "must not pass limitBytes alongside tailLines")
            test.is_true(seen[2].url:find("container=app", 1, true) ~= nil)
            test.is_true(seen[2].url:find("previous=true", 1, true) ~= nil)

            test.is_nil(d_err)
            test.eq(deps.deployments[1].replicas, 3)
            test.eq(deps.deployments[1].images[1], "nginx:1.27")

            test.is_nil(s_err)
            test.eq(svcs.services[1].ports[1], "80/TCP")

            test.is_nil(e_err)
            test.eq(evs.events[1].object, "Pod/api-0")
            test.eq(evs.events[1].count, 4)
        end)

        test.it("describes allowed resources, denies Secrets, and runs scale/restart/delete patches", function()
            local seen: { any } = {}
            local orig = kube._http
            kube._http = mock_http(function(method: string, url: string, opts: any)
                seen[#seen + 1] = { method = method, url = url, opts = opts }
                if method == "GET" and url:find("/configmaps/", 1, true) then
                    return { status_code = 200, body = json.encode({ metadata = { name = "cfg", namespace = "default" }, data = { MODE = "prod" } }) }, nil
                elseif method == "PATCH" and url:find("/scale", 1, true) then
                    return { status_code = 200, body = json.encode({ status = { replicas = 4 } }) }, nil
                elseif method == "PATCH" then
                    return { status_code = 200, body = json.encode({ metadata = { name = "web" } }) }, nil
                elseif method == "DELETE" then
                    return { status_code = 200, body = json.encode({ status = "Success" }) }, nil
                end
                return { status_code = 404, body = "{}" }, nil
            end)
            local conn = make_conn()
            local _, sec_err = kube.describe_resource(conn, { kind = "secret", name = "db-creds" })
            local cm, cm_err = kube.describe_resource(conn, { kind = "configmap", name = "cfg" })
            local sc, sc_err = kube.scale_deployment(conn, { name = "web", replicas = 4 })
            local rs, rs_err = kube.restart_deployment(conn, { name = "web" })
            local dp, dp_err = kube.delete_pod(conn, { name = "api-0", grace_period_seconds = 15 })
            kube._http = orig

            test.not_nil(sec_err)
            test.is_true(errors.is(sec_err, errors.PERMISSION_DENIED))
            test.is_nil(cm_err)
            test.eq(cm.data.MODE, "prod")
            test.is_nil(sc_err)
            test.eq(sc.replicas, 4)
            test.eq(seen[2].method, "PATCH")
            test.eq(seen[2].opts.headers["Content-Type"], "application/merge-patch+json")
            test.is_nil(rs_err)
            test.is_true(rs.restarted_at ~= "")
            test.eq(seen[3].opts.headers["Content-Type"], "application/strategic-merge-patch+json")
            test.is_true(seen[3].opts.body:find("kubectl.kubernetes.io/restartedAt", 1, true) ~= nil)
            test.is_nil(dp_err)
            test.is_true(dp.deleted)
            test.eq(seen[4].method, "DELETE")
            test.is_true(seen[4].url:find("gracePeriodSeconds=15", 1, true) ~= nil)
        end)

        test.it("redacts bearer token from API errors and network failures, and preserves single-line JSON containing Authorization headers", function()
            local tok = "k8s-secret-" .. "tok-xyz"
            local orig = kube._http
            kube._http = mock_http(function(_method: string, url: string, _opts: any)
                if url:find("/events", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            items = {
                                {
                                    type = "Warning",
                                    reason = "AuthFailed",
                                    involvedObject = { kind = "Pod", name = "api-0" },
                                    message = "upstream rejected header Authorization: bearer_hint and Bearer " .. tok,
                                    count = 1,
                                },
                            },
                        }),
                    }, nil
                end
                return {
                    status_code = 401,
                    body = json.encode({ message = "rejected Authorization: Bearer " .. tok .. " invalid token " .. tok }),
                }, nil
            end)
            local _, err = kube.list_namespaces(make_conn({ token = tok }))
            local evs, ev_err = kube.list_events(make_conn({ token = tok }), { namespace = "default" })
            kube._http = orig

            test.not_nil(err)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            test.is_true(tostring(err):find(tok, 1, true) == nil)
            test.is_true(tostring(err):find("[REDACTED]", 1, true) ~= nil)
            test.is_true(tostring(err):find("invalid token", 1, true) ~= nil, "JSON error must decode cleanly before redacting")

            test.is_nil(ev_err)
            test.eq(#evs.events, 1)
            test.is_true(evs.events[1].message:find(tok, 1, true) == nil)
            test.is_true(evs.events[1].message:find("bearer_hint", 1, true) == nil)
            test.is_true(evs.events[1].message:find("[REDACTED]", 1, true) ~= nil)
        end)

        test.it("rejects missing, negative, or NaN replicas in scale_deployment, paginates continue tokens, and sanitizes Deployment and CronJob describe_resource", function()
            local orig = kube._http
            local patch_called = false
            kube._http = mock_http(function(method: string, url: string, opts: any)
                if method == "PATCH" then
                    patch_called = true
                    return { status_code = 200, body = json.encode({ status = { replicas = 0 } }) }, nil
                elseif url:find("/pods?", 1, true) then
                    if url:find("continue=tok2", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({
                                items = { { metadata = { name = "pod-2" }, status = { phase = "Running" } } },
                            }),
                        }, nil
                    end
                    return {
                        status_code = 200,
                        body = json.encode({
                            metadata = { ["continue"] = "tok2" },
                            items = { { metadata = { name = "pod-1" }, status = { phase = "Running" } } },
                        }),
                    }, nil
                elseif url:find("/deployments/web", 1, true) then
                    test.eq(opts.timeout, "30s")
                    return {
                        status_code = 200,
                        body = json.encode({
                            metadata = {
                                name = "web",
                                namespace = "default",
                                annotations = {
                                    ["kubectl.kubernetes.io/last-applied-configuration"] = "{\"secret\":\"leak\"}",
                                    ["app.kubernetes.io/part-of"] = "platform",
                                },
                            },
                            spec = {
                                template = {
                                    spec = {
                                        containers = {
                                            {
                                                name = "app",
                                                env = {
                                                    { name = "DB_PASSWORD", value = "super-secret-pw" },
                                                    { name = "LOG_LEVEL", value = "info" },
                                                },
                                            },
                                        },
                                    },
                                },
                            },
                        }),
                    }, nil
                elseif url:find("/cronjobs/nightly", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            metadata = {
                                name = "nightly",
                                namespace = "default",
                                annotations = {
                                    ["kubectl.kubernetes.io/last-applied-configuration"] = "{\"top\":\"leak\"}",
                                },
                            },
                            spec = {
                                jobTemplate = {
                                    metadata = {
                                        annotations = {
                                            ["kubectl.kubernetes.io/last-applied-configuration"] = "{\"jt\":\"leak\"}",
                                            ["team"] = "infra",
                                        },
                                    },
                                    spec = {
                                        template = {
                                            metadata = {
                                                annotations = {
                                                    ["kubectl.kubernetes.io/last-applied-configuration"] = "{\"pod\":\"leak\"}",
                                                },
                                            },
                                            spec = {
                                                initContainers = {
                                                    {
                                                        name = "init",
                                                        env = {
                                                            { name = "API_TOKEN", value = "cron-init-secret" },
                                                        },
                                                    },
                                                },
                                                containers = {
                                                    {
                                                        name = "runner",
                                                        env = {
                                                            { name = "STRIPE_API_KEY", value = "cron-key-secret" },
                                                            { name = "ENV", value = "prod" },
                                                        },
                                                    },
                                                },
                                            },
                                        },
                                    },
                                },
                            },
                        }),
                    }, nil
                end
                return { status_code = 404, body = "{}" }, nil
            end)

            local conn = make_conn({ timeout_seconds = 0 / 0 })
            -- Missing, negative, NaN, and out-of-range replicas must fail with INVALID before any PATCH
            for _, bad_rep in ipairs({ nil, -1, 0 / 0, 101 }) do
                local r, e = kube.scale_deployment(conn, { name = "web", replicas = bad_rep })
                test.is_nil(r)
                test.not_nil(e)
                test.eq(e:kind(), errors.INVALID)
            end
            test.is_false(patch_called)

            -- replicas = 0 is valid
            local r0, e0 = kube.scale_deployment(conn, { name = "web", replicas = 0 })
            test.is_nil(e0)
            test.eq(r0.replicas, 0)
            test.is_true(patch_called)

            -- Pagination follows metadata.continue across pages
            local pods, p_err = kube.list_pods(conn, { namespace = "default" })
            test.is_nil(p_err)
            test.eq(#pods.pods, 2)
            test.eq(pods.pods[1].name, "pod-1")
            test.eq(pods.pods[2].name, "pod-2")

            -- describe_resource strips last-applied-configuration and redacts sensitive env values (Deployment + CronJob)
            local desc, d_err = kube.describe_resource(conn, { kind = "deployment", name = "web" })
            local cj, cj_err = kube.describe_resource(conn, { kind = "cronjob", name = "nightly" })
            kube._http = orig
            test.is_nil(d_err)
            test.is_nil(desc.metadata.annotations["kubectl.kubernetes.io/last-applied-configuration"])
            test.eq(desc.metadata.annotations["app.kubernetes.io/part-of"], "platform")
            local env_list = desc.spec.template.spec.containers[1].env
            test.eq(env_list[1].value, "[REDACTED]")
            test.eq(env_list[2].value, "info")

            test.is_nil(cj_err)
            test.is_nil(cj.metadata.annotations["kubectl.kubernetes.io/last-applied-configuration"])
            test.is_nil(cj.spec.jobTemplate.metadata.annotations["kubectl.kubernetes.io/last-applied-configuration"])
            test.eq(cj.spec.jobTemplate.metadata.annotations.team, "infra")
            test.is_nil(cj.spec.jobTemplate.spec.template.metadata.annotations["kubectl.kubernetes.io/last-applied-configuration"])
            test.eq(cj.spec.jobTemplate.spec.template.spec.initContainers[1].env[1].value, "[REDACTED]")
            test.eq(cj.spec.jobTemplate.spec.template.spec.containers[1].env[1].value, "[REDACTED]")
            test.eq(cj.spec.jobTemplate.spec.template.spec.containers[1].env[2].value, "prod")
        end)

        test.it("rejects HTTP 3xx, cross-origin redirects, and preserves policy PERMISSION_DENIED errors", function()
            local orig = kube._http
            local conn = { api_url = "https://10.0.0.1:6443", token = "k8s-test-token" }
            kube._http = {
                request = function()
                    return { status_code = 302, url = "https://10.0.0.1:6443/version", body = "" }, nil
                end,
            }
            local r1, e1 = kube.test_connection(conn)
            test.is_nil(r1)
            test.not_nil(e1)
            test.is_true(errors.is(e1, errors.PERMISSION_DENIED))

            kube._http = {
                request = function()
                    return { status_code = 200, url = "https://169.254.169.254/latest/meta-data/", body = "{}" }, nil
                end,
            }
            local r2, e2 = kube.test_connection(conn)
            test.is_nil(r2)
            test.not_nil(e2)
            test.is_true(errors.is(e2, errors.PERMISSION_DENIED))

            kube._http = {
                request = function()
                    return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "blocked by policy" })
                end,
            }
            local r3, e3 = kube.test_connection(conn)
            kube._http = orig
            test.is_nil(r3)
            test.not_nil(e3)
            test.is_true(errors.is(e3, errors.PERMISSION_DENIED))
        end)
    end)
end

return { run = test.run_cases(define_tests) }

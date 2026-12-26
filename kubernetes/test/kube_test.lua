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

local function define_tests()
    test.describe("kubernetes client", function()
        test.it("runs test_connection, passes TLS CA/skip flags, and handles namespace 403 gracefully", function()
            local calls: { any } = {}
            local orig = kube._http
            kube._http = {
                request = function(method: string, url: string, opts: any)
                    calls[#calls + 1] = { method = method, url = url, opts = opts }
                    if url:find("/version", 1, true) then
                        return { status_code = 200, body = json.encode({ gitVersion = "v1.31.4+k3s1" }) }, nil
                    end
                    return { status_code = 403, body = json.encode({ message = "forbidden" }) }, nil
                end,
            }
            local ok, res, err = pcall(kube.test_connection, make_conn({
                ca = "-----BEGIN CERTIFICATE-----\nTEST\n-----END CERTIFICATE-----",
                insecure_skip_verify = true,
            }))
            kube._http = orig
            test.is_true(ok, tostring(res))
            test.is_nil(err)
            test.is_true(res.success)
            test.eq(res.version, "v1.31.4+k3s1")
            test.eq(res.namespace_count, 0)
            test.eq(#calls, 2)
            test.eq(calls[1].method, "GET")
            test.eq(calls[1].opts.tls.insecure_skip_verify, true)
            test.is_true(calls[1].opts.tls.ca:find("BEGIN CERTIFICATE", 1, true) ~= nil)
            test.eq(calls[1].opts.timeout, "30s")
        end)

        test.it("filters list_namespaces and blocks out-of-scope namespaces", function()
            local orig = kube._http
            kube._http = {
                request = function(_method: string, _url: string, _opts: any)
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
                end,
            }
            local conn = make_conn({ allowed_namespaces = "prod, default" })
            local res, err = kube.list_namespaces(conn)
            local _, deny_err = kube.list_pods(conn, { namespace = "kube-system" })
            kube._http = orig
            test.is_nil(err)
            test.eq(#res.namespaces, 2)
            test.eq(res.namespaces[1].name, "default")
            test.eq(res.namespaces[2].name, "prod")
            test.not_nil(deny_err)
            test.is_true(errors.is(deny_err, errors.PERMISSION_DENIED))
        end)

        test.it("lists pods, deployments, services, events, and fetches bounded pod logs", function()
            local seen: { any } = {}
            local orig = kube._http
            kube._http = {
                request = function(method: string, url: string, opts: any)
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
                        return { status_code = 200, body = string.rep("x", kube.MAX_LOG_BYTES + 25) }, nil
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
                end,
            }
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
            kube._http = {
                request = function(method: string, url: string, opts: any)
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
                end,
            }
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

        test.it("redacts bearer token from API errors and network failures", function()
            local tok = "k8s-secret-" .. "tok-xyz"
            local orig = kube._http
            kube._http = {
                request = function(_method: string, _url: string, _opts: any)
                    return { status_code = 401, body = json.encode({ message = "invalid token " .. tok }) }, nil
                end,
            }
            local _, err = kube.list_namespaces(make_conn({ token = tok }))
            kube._http = orig
            test.not_nil(err)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            test.is_true(tostring(err):find(tok, 1, true) == nil)
            test.is_true(tostring(err):find("[REDACTED]", 1, true) ~= nil)
        end)

        test.it("rejects HTTP 3xx and cross-origin redirected responses from Kubernetes API", function()
            local orig = kube._http
            local conn = { api_url = "https://10.0.0.1:6443", token = "k8s-test-token" }
            kube._http = {
                request = function()
                    return { status_code = 302, body = "" }, nil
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
            kube._http = orig
            test.is_nil(r2)
            test.not_nil(e2)
            test.is_true(errors.is(e2, errors.PERMISSION_DENIED))
        end)
    end)
end

return { run = test.run_cases(define_tests) }

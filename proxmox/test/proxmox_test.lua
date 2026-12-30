-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive transport, service, allowlist, confirmation, governed dynamic
-- API v2, discovery pagination, and pullable automation source tests for
-- kickside/proxmox.

local test = require("test")
local json = require("json")
local api = require("api")
local service = require("service")
local pull_core = require("pull_core")

local BASE_URL = "https://pve.lan:8006"
local TOKEN_ID = "kickside@pve!automation"
local TOKEN_SECRET = "test-secret-alpha-0001"
local CA_PEM = "-----BEGIN CERTIFICATE-----\nTESTCERTDATA\n-----END CERTIFICATE-----"
local SAMPLE_UPID_1 = "UPID:pve1:00001001:000ABC01:67A00000:qmstart:100:kickside@pve!automation:"
local SAMPLE_UPID_2 = "UPID:pve2:00002002:000ABC02:67A00100:vzdump:201:kickside@pve!automation:"

local function make_conn(overrides)
    local c = {
        component_id = "conn-pve-1",
        base_url = BASE_URL,
        token_id = TOKEN_ID,
        token_secret = TOKEN_SECRET,
        access_mode = "read_only",
        timeout_seconds = "15",
    }
    if type(overrides) == "table" then
        for k, v in pairs(overrides) do c[k] = v end
    end
    return c
end

local function with_mocks(rctx_map, http_handler, fn)
    local orig_http = api._http
    local orig_cap = api._capacity
    local orig_cmp = service._component
    local orig_ctx = pull_core._ctx
    local calls = {}

    api._capacity = {
        invoke = function(_cid, op) return op() end,
    }
    api._http = {
        request = function(method, url, opts)
            calls[#calls + 1] = { method = method, url = url, opts = opts }
            return http_handler(method, url, opts)
        end,
    }
    service._component = {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(id, required)
            local entry = rctx_map[id]
            if not entry then
                return nil, errors.new({ kind = errors.NOT_FOUND, message = "not found" })
            end
            if entry._max_access and required > entry._max_access then
                return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "denied" })
            end
            return entry, nil
        end,
    }
    local ok, err = pcall(fn, calls)
    api._http = orig_http
    api._capacity = orig_cap
    service._component = orig_cmp
    pull_core._ctx = orig_ctx
    if not ok then error(err) end
end

local function json_reply(url, status, payload, headers)
    local body = type(payload) == "string" and payload or assert(json.encode(payload))
    return {
        status_code = status,
        url = url,
        body = body,
        headers = headers or {},
    }, nil
end

local function define_tests()
    test.describe("proxmox api transport", function()
        test.it("serializes PVEAPIToken header, TLS CA and insecure_skip_verify options cleanly", function()
            local captured = {}
            local orig_http = api._http
            local orig_cap = api._capacity
            api._capacity = { invoke = function(_cid, op) return op() end }
            api._http = {
                request = function(method, url, opts)
                    captured[#captured + 1] = { method = method, url = url, opts = opts }
                    return json_reply(url, 200, { data = { version = "8.3.0", release = "8.3", repoid = "abc123" } })
                end,
            }

            local conn_ca = make_conn({ ca_cert_pem = CA_PEM, insecure_skip_verify = false })
            local res1, err1 = api.request(conn_ca, "GET", "/version", nil, nil, nil, { expect_data_object = true })
            test.is_nil(err1)
            test.is_true(res1.success)
            test.eq(captured[1].opts.headers["Authorization"], "PVEAPIToken=" .. TOKEN_ID .. "=" .. TOKEN_SECRET)
            test.eq(captured[1].opts.tls.ca, CA_PEM)
            test.is_nil(captured[1].opts.tls.insecure_skip_verify)

            local conn_insec = make_conn({ insecure_skip_verify = true })
            local res2, err2 = api.request(conn_insec, "GET", "/version", nil, nil, nil, { expect_data_object = true })
            test.is_nil(err2)
            test.is_true(res2.success)
            test.eq(captured[2].opts.tls.insecure_skip_verify, true)

            local conn_plain = make_conn({})
            local res3, err3 = api.request(conn_plain, "GET", "/version", nil, nil, nil, { expect_data_object = true })
            test.is_nil(err3)
            test.is_true(res3.success)
            test.is_nil(captured[3].opts.tls)

            api._http = orig_http
            api._capacity = orig_cap
        end)

        test.it("fails closed on 3xx redirects, missing/cross-origin reply.url, malformed 2xx, 5xx redaction, and 429 Retry-After clamping", function()
            local orig_http = api._http
            local orig_cap = api._capacity
            local cap_calls = 0
            api._capacity = {
                invoke = function(cid, op)
                    cap_calls = cap_calls + 1
                    test.eq(cid, "conn-pve-1")
                    return op()
                end,
            }

            -- 302 redirect denied
            api._http = {
                request = function(_m, url)
                    return json_reply(url, 302, "", { Location = "https://evil.example/" })
                end,
            }
            local _, e302 = api.request(make_conn(), "GET", "/version")
            test.is_true(errors.is(e302, errors.PERMISSION_DENIED))

            -- Missing reply.url denied
            api._http = {
                request = function()
                    return { status_code = 200, url = "", body = '{"data":{}}' }, nil
                end,
            }
            local _, emu = api.request(make_conn(), "GET", "/version")
            test.is_true(errors.is(emu, errors.PERMISSION_DENIED))

            -- Cross-origin reply.url denied
            api._http = {
                request = function()
                    return { status_code = 200, url = "https://other.lan:8006/api2/json/version", body = '{"data":{}}' }, nil
                end,
            }
            local _, eco = api.request(make_conn(), "GET", "/version")
            test.is_true(errors.is(eco, errors.PERMISSION_DENIED))

            -- Malformed / missing-top-level-data / mismatched-empty-shape 2xx fails closed
            for _, raw_body in ipairs({ "", "not-json", "[]", '{"ok":true}', '{"meta":{"data":"nested"}}', '{"data":"str"}', '{"data":[]}' }) do
                api._http = {
                    request = function(_m, url)
                        return json_reply(url, 200, raw_body)
                    end,
                }
                local res, err = api.request(make_conn(), "GET", "/version", nil, nil, nil, { expect_data_object = true })
                test.is_nil(err)
                test.is_false(res.success, "expected failure for expect_data_object on: " .. raw_body)
                test.eq(res.error_kind, "invalid_response")
            end

            -- Empty object {} must fail closed when expect_data_array = true
            api._http = {
                request = function(_m, url)
                    return json_reply(url, 200, '{"data":{}}')
                end,
            }
            local arr_bad, arr_err = api.request(make_conn(), "GET", "/nodes", nil, nil, nil, { expect_data_array = true })
            test.is_nil(arr_err)
            test.is_false(arr_bad.success)
            test.eq(arr_bad.error_kind, "invalid_response")

            -- Valid empty array [] passes expect_data_array = true, and valid {} passes expect_data_object = true
            api._http = {
                request = function(_m, url)
                    return json_reply(url, 200, '{"meta":{"data":"ignored"},"data":[]}')
                end,
            }
            local arr_ok, arr_ok_err = api.request(make_conn(), "GET", "/nodes", nil, nil, nil, { expect_data_array = true })
            test.is_nil(arr_ok_err)
            test.is_true(arr_ok.success)

            -- 5xx completely redacts upstream body
            api._http = {
                request = function(_m, url)
                    return json_reply(url, 502, "secret internal stack trace " .. TOKEN_SECRET)
                end,
            }
            local r5, e5 = api.request(make_conn(), "GET", "/version")
            test.is_nil(e5)
            test.is_false(r5.success)
            test.is_nil(r5.error:find(TOKEN_SECRET, 1, true))
            test.is_nil(r5.details:find("stack trace", 1, true))

            -- 429 Retry-After clamped to MAX_RETRY_AFTER_MS
            api._http = {
                request = function(_m, url)
                    return json_reply(url, 429, '{"message":"rate limited"}', { ["Retry-After"] = "999999999" })
                end,
            }
            local r429, e429 = api.request(make_conn(), "GET", "/version")
            test.is_nil(e429)
            test.is_false(r429.success)
            test.eq(r429.error_kind, "rate_limited")
            test.eq(r429.retry_after_ms, api.MAX_RETRY_AFTER_MS)

            test.is_true(cap_calls >= 6)

            api._http = orig_http
            api._capacity = orig_cap
        end)
    end)

    test.describe("proxmox service reads, discovery, writes, allowlists, and governed API", function()
        test.it("runs test_connection and paginated discover_resources with allowlist filtering and fail-closed errors", function()
            local rctx = {
                ["conn-ro"] = make_conn({
                    allowed_nodes = "pve1",
                    allowed_vmids = "100,200-205",
                    insecure_skip_verify = "true",
                }),
            }
            local cluster_resources = {
                { type = "node", node = "pve1", status = "online", maxcpu = 16, maxmem = 68719476736 },
                { type = "node", node = "pve2", status = "online", maxcpu = 16, maxmem = 68719476736 },
                { type = "qemu", vmid = 100, node = "pve1", name = "app-vm", status = "running" },
                { type = "qemu", vmid = 101, node = "pve1", name = "blocked-vm", status = "running" },
                { type = "lxc", vmid = 202, node = "pve1", name = "cache-ct", status = "running" },
                { type = "lxc", vmid = 203, node = "pve2", name = "wrong-node-ct", status = "running" },
                { type = "storage", node = "pve1", storage = "local-lvm", plugintype = "lvmthin", status = "available" },
            }

            with_mocks(rctx, function(_m, url)
                if url:find("/api2/json/version", 1, true) then
                    return json_reply(url, 200, { data = { version = "8.3.1", release = "8.3", repoid = "f1a2b3" } })
                elseif url:find("/api2/json/nodes", 1, true) then
                    return json_reply(url, 200, { data = { { node = "pve1", status = "online" }, { node = "pve2", status = "online" } } })
                elseif url:find("/api2/json/cluster/resources", 1, true) then
                    return json_reply(url, 200, { data = cluster_resources })
                end
                return json_reply(url, 404, { message = "not found" })
            end, function()
                local tc, tc_err = service.test_connection("conn-ro")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(tc.details.version, "8.3.1")
                test.eq(tc.details.node_count, 1)
                test.eq(tc.details.nodes[1], "pve1")
                test.eq(tc.warnings[1].reason, "insecure_tls")

                -- Paginated discovery: 4 allowed items (lxc/202, node/pve1, qemu/100, storage/pve1/local-lvm)
                local p1, e1 = service.discover_resources("conn-ro", { limit = 2 })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(#p1.resources, 2)
                test.eq(p1.next_cursor, "offset:2")

                local p2, e2 = service.discover_resources("conn-ro", { limit = 2, cursor = p1.next_cursor })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.eq(#p2.resources, 2)
                test.is_nil(p2.next_cursor)

                local pf, ef = service.discover_resources("conn-ro", { type = "vm", q = "app" })
                test.is_nil(ef)
                test.eq(#pf.resources, 1)
                test.eq(pf.resources[1].id, "qemu/100")
            end)

            -- Fail-closed on 500 during discovery AND secondary calls (test_connection /nodes, get_cluster_status /resources, get_node_status /storage)
            with_mocks(rctx, function(_m, url)
                if url:find("/api2/json/version", 1, true) then
                    return json_reply(url, 200, { data = { version = "8.3.1", release = "8.3", repoid = "f1a2b3" } })
                elseif url:find("/cluster/status", 1, true) then
                    return json_reply(url, 200, { data = { { type = "cluster", name = "homelab", quorate = 1 } } })
                elseif url:find("/nodes/pve1/status", 1, true) then
                    return json_reply(url, 200, { data = { uptime = 100 } })
                end
                return json_reply(url, 500, "boom")
            end, function()
                local pf, ef = service.discover_resources("conn-ro", {})
                test.is_nil(ef)
                test.is_false(pf.success)

                local tc500, tc500_err = service.test_connection("conn-ro")
                test.is_nil(tc500_err)
                test.is_false(tc500.success)

                local cs500, cs500_err = service.get_cluster_status("conn-ro")
                test.is_nil(cs500_err)
                test.is_false(cs500.success)

                local ns500, ns500_err = service.get_node_status("conn-ro", { node = "pve1" })
                test.is_nil(ns500_err)
                test.is_false(ns500.success)
            end)
        end)

        test.it("enforces read_only refusal, confirm gates, allowlists, secret redaction, and curated reads/writes", function()
            local rctx = {
                ["conn-ro"] = make_conn({ access_mode = "read_only", allowed_nodes = "pve1", allowed_vmids = "100,200-210" }),
                ["conn-rw"] = make_conn({ access_mode = "read_write", allowed_nodes = "pve1", allowed_vmids = "100,200-210" }),
                ["conn-vmids-only"] = make_conn({ access_mode = "read_only", allowed_nodes = "", allowed_vmids = "100,200-210" }),
            }

            with_mocks(rctx, function(method, url, _opts)
                if url:find("/cluster/status", 1, true) then
                    return json_reply(url, 200, { data = { { type = "cluster", name = "homelab", quorate = 1, nodes = 2 }, { type = "node", name = "pve1", online = 1 }, { type = "node", name = "pve2", online = 1 } } })
                elseif url:find("/cluster/resources", 1, true) then
                    return json_reply(url, 200, { data = {
                        { type = "node", node = "pve1", status = "online" },
                        { type = "qemu", vmid = 100, node = "pve1", name = "vm-100", status = "running" },
                        { type = "qemu", vmid = 999, node = "pve1", name = "vm-999", status = "running" },
                        { type = "lxc", vmid = 205, node = "pve1", name = "ct-205", status = "stopped" },
                    } })
                elseif url:find("/nodes/pve1/qemu/100/status/current", 1, true) then
                    return json_reply(url, 200, { data = { status = "running", cpu = 0.12, mem = 2048 } })
                elseif url:find("/nodes/pve1/qemu/100/config", 1, true) and method == "GET" then
                    return json_reply(url, 200, { data = { name = "vm-100", cores = 4, cipassword = "test-secret-password-999" } })
                elseif url:find("/nodes/pve1/qemu/100/config", 1, true) and method == "PUT" then
                    return json_reply(url, 200, '{"data":null}')
                elseif url:find("/nodes/pve1/qemu/100/snapshot", 1, true) and method == "GET" then
                    return json_reply(url, 200, { data = { { name = "base", description = "clean" } } })
                elseif url:find("/nodes/pve1/storage/local/content", 1, true) then
                    return json_reply(url, 200, { data = {
                        { volid = "local:backup/vzdump-qemu-100.vma.zst", content = "backup", vmid = 100 },
                        { volid = "local:backup/vzdump-qemu-999.vma.zst", content = "backup" },
                        { volid = "local-lvm:base-999-disk-0", content = "images" },
                        { volid = "local:999/custom.qcow2", content = "images" },
                        { volid = "local:999/vm-100-disk-0.qcow2", content = "images" },
                    } })
                elseif url:find("/tasks/", 1, true) and url:find("/status", 1, true) then
                    return json_reply(url, 200, { data = { status = "stopped", exitstatus = "OK", id = "100" } })
                elseif url:find("/tasks/", 1, true) and url:find("/log", 1, true) then
                    return json_reply(url, 200, { data = { { n = 1, t = "starting with PVEAPIToken=" .. TOKEN_ID .. "=" .. TOKEN_SECRET } } })
                elseif method == "POST" or method == "DELETE" then
                    return json_reply(url, 200, { data = SAMPLE_UPID_1 })
                end
                return json_reply(url, 200, { data = {} })
            end, function()
                -- Cluster status respects allowed_nodes & allowed_vmids
                local cs, cs_err = service.get_cluster_status("conn-ro")
                test.is_nil(cs_err)
                test.eq(#cs.nodes, 1)
                test.eq(cs.summary.qemu_total, 1)
                test.eq(cs.summary.lxc_total, 1)

                -- get_guest redacts cipassword
                local gg, gg_err = service.get_guest("conn-ro", { node = "pve1", guest_type = "qemu", vmid = 100 })
                test.is_nil(gg_err)
                test.eq(gg.config.name, "vm-100")
                test.eq(gg.config.cipassword, "[REDACTED]")

                -- get_guest denies out-of-allowlist VMID and node
                local _, denied_vm = service.get_guest("conn-ro", { node = "pve1", guest_type = "qemu", vmid = 999 })
                test.is_true(errors.is(denied_vm, errors.PERMISSION_DENIED))
                local _, denied_node = service.get_guest("conn-ro", { node = "pve2", guest_type = "qemu", vmid = 100 })
                test.is_true(errors.is(denied_node, errors.PERMISSION_DENIED))

                -- list_storage content filters disallowed VMIDs
                local st, st_err = service.list_storage("conn-ro", { node = "pve1", storage = "local", content = "backup" })
                test.is_nil(st_err)
                test.eq(#st.content, 1)
                test.eq(st.content[1].vmid, 100)

                -- get_task redacts token in log lines and rejects UPID/node mismatch
                local gt, gt_err = service.get_task("conn-ro", { upid = SAMPLE_UPID_1 })
                test.is_nil(gt_err)
                test.is_nil(gt.log[1]:find(TOKEN_SECRET, 1, true))
                local _, mismatch_err = service.get_task("conn-ro", { node = "pve2", upid = SAMPLE_UPID_1 })
                test.is_true(errors.is(mismatch_err, errors.INVALID))

                -- Read-only refuses ALL writes
                local _, ro_err = service.guest_power("conn-ro", { node = "pve1", guest_type = "qemu", vmid = 100, action = "start" })
                test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))

                -- Destructive power requires confirm=true (including shutdown with force_stop=true); suspend rejected on lxc
                local _, no_conf_stop = service.guest_power("conn-rw", { node = "pve1", guest_type = "qemu", vmid = 100, action = "stop" })
                test.is_true(errors.is(no_conf_stop, errors.INVALID))
                local _, no_conf_fstop = service.guest_power("conn-rw", { node = "pve1", guest_type = "qemu", vmid = 100, action = "shutdown", force_stop = true })
                test.is_true(errors.is(no_conf_fstop, errors.INVALID))
                local ok_fstop, fstop_err = service.guest_power("conn-rw", { node = "pve1", guest_type = "qemu", vmid = 100, action = "shutdown", force_stop = true, confirm = true })
                test.is_nil(fstop_err)
                test.eq(ok_fstop.upid, SAMPLE_UPID_1)
                local ok_stop, stop_err = service.guest_power("conn-rw", { node = "pve1", guest_type = "qemu", vmid = 100, action = "stop", confirm = true })
                test.is_nil(stop_err)
                test.eq(ok_stop.upid, SAMPLE_UPID_1)
                local _, lxc_susp = service.guest_power("conn-rw", { node = "pve1", guest_type = "lxc", vmid = 205, action = "suspend" })
                test.is_true(errors.is(lxc_susp, errors.INVALID))

                -- Snapshot rollback/delete require confirm=true; create succeeds without confirm
                local sn_c, sn_ce = service.manage_snapshot("conn-rw", { node = "pve1", guest_type = "qemu", vmid = 100, action = "create", snapname = "pre_patch" })
                test.is_nil(sn_ce)
                test.eq(sn_c.snapname, "pre_patch")
                local _, sn_rb_no = service.manage_snapshot("conn-rw", { node = "pve1", guest_type = "qemu", vmid = 100, action = "rollback", snapname = "pre_patch" })
                test.is_true(errors.is(sn_rb_no, errors.INVALID))

                -- clone_guest checks BOTH target node and newid against allowlists
                local _, cl_bad_node = service.clone_guest("conn-rw", { node = "pve1", guest_type = "qemu", vmid = 100, newid = 201, target = "pve2" })
                test.is_true(errors.is(cl_bad_node, errors.PERMISSION_DENIED))
                local _, cl_bad_newid = service.clone_guest("conn-rw", { node = "pve1", guest_type = "qemu", vmid = 100, newid = 500 })
                test.is_true(errors.is(cl_bad_newid, errors.PERMISSION_DENIED))
                local cl_ok, cl_err = service.clone_guest("conn-rw", { node = "pve1", guest_type = "qemu", vmid = 100, newid = 201, name = "clone-201", full = true })
                test.is_nil(cl_err)
                test.eq(cl_ok.newid, 201)

                -- trigger_backup & stop_task (including allowed_vmids enforcement)
                local bk_ok, bk_err = service.trigger_backup("conn-rw", { node = "pve1", vmid = 100, storage = "local" })
                test.is_nil(bk_err)
                test.eq(bk_ok.storage, "local")
                local _, st_no_conf = service.stop_task("conn-rw", { upid = SAMPLE_UPID_1 })
                test.is_true(errors.is(st_no_conf, errors.INVALID))
                -- Disallowed VMID 999 in UPID rejected by stop_task
                local bad_vm_upid = "UPID:pve1:00001001:000ABC01:67A00000:qmstart:999:kickside@pve!automation:"
                local _, st_bad_vm = service.stop_task("conn-rw", { upid = bad_vm_upid, confirm = true })
                test.is_true(errors.is(st_bad_vm, errors.PERMISSION_DENIED))
                -- Empty-ID UPID resolves via GET .../status (returns id="100" here -> allowed);
                -- empty status id fail-closed behavior is verified in the dedicated mock block below.
                local status_resolved_upid = "UPID:pve1:00001001:000ABC01:67A00000:aptupdate::kickside@pve!automation:"
                local _, st_status_resolved = service.stop_task("conn-rw", { upid = status_resolved_upid, confirm = true })
                test.is_nil(st_status_resolved)
                local st_ok, st_ok_err = service.stop_task("conn-rw", { upid = SAMPLE_UPID_1, confirm = true })
                test.is_nil(st_ok_err)
                test.is_true(st_ok.stopped)

                -- Governed dynamic API: api_read redacts & blocks denylist; api_mutate requires confirm, allowlists, and blocks host-escape & SSRF
                local dyn_r, dyn_re = service.api_read("conn-ro", { path = "/nodes/pve1/qemu/100/config" })
                test.is_nil(dyn_re)
                test.eq(dyn_r.data.cipassword, "[REDACTED]")
                local _, dyn_r_blk = service.api_read("conn-ro", { path = "/access/ticket" })
                test.is_true(errors.is(dyn_r_blk, errors.PERMISSION_DENIED))

                local _, dyn_m_no_conf = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { description = "x" } })
                test.is_true(errors.is(dyn_m_no_conf, errors.INVALID))
                local _, dyn_m_scope = service.api_mutate("conn-rw", { method = "POST", path = "/pools", body = { poolid = "p1" }, confirm = true })
                test.is_true(errors.is(dyn_m_scope, errors.PERMISSION_DENIED))
                local _, dyn_m_body_vmid = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu/100/clone", body = { newid = 999 }, confirm = true })
                test.is_true(errors.is(dyn_m_body_vmid, errors.PERMISSION_DENIED))
                -- Non-string body.target must NOT bypass validation
                local _, dyn_m_bad_target = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu/100/migrate", body = { target = 12345 }, confirm = true })
                test.is_true(errors.is(dyn_m_bad_target, errors.INVALID))
                -- query.target / query.newid / query.vmid allowlist enforcement
                local _, dyn_m_q_target = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu/100/migrate", query = { target = "pve2" }, confirm = true })
                test.is_true(errors.is(dyn_m_q_target, errors.PERMISSION_DENIED))
                local _, dyn_m_q_newid = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu/100/clone", query = { newid = 999 }, confirm = true })
                test.is_true(errors.is(dyn_m_q_newid, errors.PERMISSION_DENIED))
                -- Host-escape guest config keys blocked on BOTH body AND query, and on guest creation (POST /qemu, /lxc)
                local _, dyn_m_hook = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { hookscript = "local:snippets/evil.sh" }, confirm = true })
                test.is_true(errors.is(dyn_m_hook, errors.PERMISSION_DENIED))
                local _, dyn_m_qhook = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", query = { hookscript = "local:snippets/evil.sh" }, confirm = true })
                test.is_true(errors.is(dyn_m_qhook, errors.PERMISSION_DENIED))
                local _, dyn_m_qmp = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/lxc/205/config", query = { mp0 = "/etc,mp=/mnt/etc" }, confirm = true })
                test.is_true(errors.is(dyn_m_qmp, errors.PERMISSION_DENIED))
                local _, dyn_m_mp = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/lxc/205/config", body = { mp0 = "/etc,mp=/mnt/etc" }, confirm = true })
                test.is_true(errors.is(dyn_m_mp, errors.PERMISSION_DENIED))
                local _, dyn_m_qcreate = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu", body = { vmid = 100, args = "-drive file=/etc/shadow" }, confirm = true })
                test.is_true(errors.is(dyn_m_qcreate, errors.PERMISSION_DENIED))
                local _, dyn_m_lxc_priv0 = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", body = { vmid = 205, unprivileged = 0 }, confirm = true })
                test.is_true(errors.is(dyn_m_lxc_priv0, errors.PERMISSION_DENIED))
                local _, dyn_m_lxc_privs = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", query = { vmid = 205, unprivileged = "0" }, confirm = true })
                test.is_true(errors.is(dyn_m_lxc_privs, errors.PERMISSION_DENIED))
                local _, dyn_m_lxc_privf = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", body = { vmid = 205, unprivileged = false }, confirm = true })
                test.is_true(errors.is(dyn_m_lxc_privf, errors.PERMISSION_DENIED))
                local _, dyn_m_lxc_omitted = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", body = { vmid = 205, hostname = "ct205" }, confirm = true })
                test.is_true(errors.is(dyn_m_lxc_omitted, errors.PERMISSION_DENIED))
                -- Conflicting query unprivileged="0" vs body unprivileged=1 MUST fail closed
                local _, dyn_m_lxc_conflict = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", query = { unprivileged = "0" }, body = { vmid = 205, unprivileged = 1 }, confirm = true })
                test.is_true(errors.is(dyn_m_lxc_conflict, errors.PERMISSION_DENIED))
                local dyn_m_lxc_ok, dyn_m_lxc_err = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", body = { vmid = 205, hostname = "ct205", unprivileged = 1 }, confirm = true })
                test.is_nil(dyn_m_lxc_err)
                test.is_true(dyn_m_lxc_ok.success)
                -- target-vmid, cicustom, raw host disk paths, cross-VM disk/import-from, and multi-VMID/traversal archive smuggling blocked
                local _, dyn_m_tvmid_b = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu/100/move_disk", body = { disk = "scsi0", ["target-vmid"] = 999 }, confirm = true })
                test.is_true(errors.is(dyn_m_tvmid_b, errors.PERMISSION_DENIED))
                local _, dyn_m_tvmid_q = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu/100/move_disk", query = { disk = "scsi0", ["target-vmid"] = 999 }, confirm = true })
                test.is_true(errors.is(dyn_m_tvmid_q, errors.PERMISSION_DENIED))
                local _, dyn_m_tnode_b = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/storage/local/content/local:100/vm-100-disk-0.qcow2", body = { ["target-node"] = "pve2" }, confirm = true })
                test.is_true(errors.is(dyn_m_tnode_b, errors.PERMISSION_DENIED))
                local _, dyn_m_tnode_q = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/storage/local/content/local:100/vm-100-disk-0.qcow2", query = { ["target-node"] = "pve2" }, confirm = true })
                test.is_true(errors.is(dyn_m_tnode_q, errors.PERMISSION_DENIED))
                local _, dyn_m_ci = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { cicustom = "user=local:snippets/ci.yaml" }, confirm = true })
                test.is_true(errors.is(dyn_m_ci, errors.PERMISSION_DENIED))
                local _, dyn_m_rawdev = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { scsi1 = "/dev/sda" }, confirm = true })
                test.is_true(errors.is(dyn_m_rawdev, errors.PERMISSION_DENIED))
                local _, dyn_m_pct = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { scsi1 = "local:100/disk%2e.qcow2" }, confirm = true })
                test.is_true(errors.is(dyn_m_pct, errors.PERMISSION_DENIED))
                local _, dyn_m_xvm = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { scsi1 = "local-lvm:vm-999-disk-0" }, confirm = true })
                test.is_true(errors.is(dyn_m_xvm, errors.PERMISSION_DENIED))
                local _, dyn_m_dirvol = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { scsi1 = "local:999/vm-100-disk-0.qcow2" }, confirm = true })
                test.is_true(errors.is(dyn_m_dirvol, errors.PERMISSION_DENIED))
                local _, dyn_m_imp = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { scsi1 = "local-lvm:0,import-from=local:999/custom.qcow2" }, confirm = true })
                test.is_true(errors.is(dyn_m_imp, errors.PERMISSION_DENIED))
                local _, dyn_m_lead = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu", body = { vmid = 100, archive = "/var/lib/vz/dump/vzdump-qemu-100.vma.zst" }, confirm = true })
                test.is_true(errors.is(dyn_m_lead, errors.PERMISSION_DENIED))
                local _, dyn_m_lead_ost = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", body = { vmid = 205, unprivileged = 1, ostemplate = "/etc/passwd" }, confirm = true })
                test.is_true(errors.is(dyn_m_lead_ost, errors.PERMISSION_DENIED))
                local _, dyn_m_smug = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu", body = { vmid = 100, archive = "local:backup/vzdump-qemu-100-x/../vzdump-qemu-999-y.vma.zst" }, confirm = true })
                test.is_true(errors.is(dyn_m_smug, errors.PERMISSION_DENIED))
                local _, dyn_m_multi = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu", body = { vmid = 100, archive = "local:backup/vzdump-qemu-100-x/vzdump-qemu-999.vma.zst" }, confirm = true })
                test.is_true(errors.is(dyn_m_multi, errors.PERMISSION_DENIED))
                -- Node-side storage download-url SSRF, snippet upload, vzdump, monitor/sendkey, and backup restore VMID smuggling blocked
                local _, dyn_m_dl = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/storage/local/download-url", body = { url = "http://169.254.169.254/latest" }, confirm = true })
                test.is_true(errors.is(dyn_m_dl, errors.PERMISSION_DENIED))
                local _, dyn_m_up = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/storage/local/upload", body = { content = "snippets" }, confirm = true })
                test.is_true(errors.is(dyn_m_up, errors.PERMISSION_DENIED))
                local _, dyn_m_mon = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu/100/monitor", body = { command = "info status" }, confirm = true })
                test.is_true(errors.is(dyn_m_mon, errors.PERMISSION_DENIED))
                local _, dyn_m_skey = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/sendkey", body = { key = "ret" }, confirm = true })
                test.is_true(errors.is(dyn_m_skey, errors.PERMISSION_DENIED))
                local _, dyn_m_vzd = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/vzdump", body = { all = 1, script = "/tmp/pwn" }, confirm = true })
                test.is_true(errors.is(dyn_m_vzd, errors.PERMISSION_DENIED))
                local _, dyn_m_arch = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu", body = { vmid = 100, archive = "local:backup/vzdump-qemu-999-2025.vma.zst" }, confirm = true })
                test.is_true(errors.is(dyn_m_arch, errors.PERMISSION_DENIED))
                local _, dyn_m_unattr_arch = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu", body = { vmid = 100, archive = "local:backup/custom-unattributed.vma.zst" }, confirm = true })
                test.is_true(errors.is(dyn_m_unattr_arch, errors.PERMISSION_DENIED))
                local _, dyn_m_ost = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", query = { vmid = 205, unprivileged = 1, ostemplate = "local:backup/vzdump-lxc-999-2025.tar.zst" }, confirm = true })
                test.is_true(errors.is(dyn_m_ost, errors.PERMISSION_DENIED))
                local _, dyn_m_unattr_ost = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", body = { vmid = 205, unprivileged = 1, restore = 1, ostemplate = "local:backup/custom-unattributed.tar.zst" }, confirm = true })
                test.is_true(errors.is(dyn_m_unattr_ost, errors.PERMISSION_DENIED))
                local _, dyn_m_cdrom = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { cdrom = "/dev/sda" }, confirm = true })
                test.is_true(errors.is(dyn_m_cdrom, errors.PERMISSION_DENIED))
                local _, dyn_m_vfs = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { virtiofs0 = "dirid=host-dir" }, confirm = true })
                test.is_true(errors.is(dyn_m_vfs, errors.PERMISSION_DENIED))
                local _, dyn_m_map = service.api_mutate("conn-rw", { method = "POST", path = "/cluster/mapping/dir", body = { id = "host-etc", map = "node=pve1,path=/etc" }, confirm = true })
                test.is_true(errors.is(dyn_m_map, errors.PERMISSION_DENIED))
                local _, dyn_m_rmig = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu/100/remote_migrate", body = { ["target-endpoint"] = "host=169.254.169.254" }, confirm = true })
                test.is_true(errors.is(dyn_m_rmig, errors.PERMISSION_DENIED))
                local _, dyn_r_cid = service.api_read("conn-ro", { path = "/nodes/pve1/qemu/100/cloudinit/dump" })
                test.is_true(errors.is(dyn_r_cid, errors.PERMISSION_DENIED))
                local _, dyn_m_pbs_dis = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu", body = { vmid = 100, archive = "pbs:backup/vm/999/2025-01-01T00:00:00Z" }, confirm = true })
                test.is_true(errors.is(dyn_m_pbs_dis, errors.PERMISSION_DENIED))
                local dyn_m_pbs_ok, dyn_m_pbs_err = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/qemu", body = { vmid = 100, archive = "pbs:backup/vm/100/2025-01-01T00:00:00Z" }, confirm = true })
                test.is_nil(dyn_m_pbs_err)
                test.is_true(dyn_m_pbs_ok.success)
                -- Storage volume copy accepts a storage ID in body.target (e.g. backup_nfs) even when allowed_nodes="pve1"
                -- and validates BOTH real PVE underscore target_node and hyphenated target-node against allowed_nodes
                local dyn_m_copy_ok, dyn_m_copy_err = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/storage/local/content/local:backup/vzdump-qemu-100-2025.vma.zst", body = { target = "backup_nfs", target_node = "pve1" }, confirm = true })
                test.is_nil(dyn_m_copy_err)
                test.is_true(dyn_m_copy_ok.success)
                local _, dyn_m_copy_bad_unode = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/storage/local/content/local:backup/vzdump-qemu-100-2025.vma.zst", body = { target = "backup_nfs", target_node = "pve2" }, confirm = true })
                test.is_true(errors.is(dyn_m_copy_bad_unode, errors.PERMISSION_DENIED))
                local _, dyn_m_copy_bad_qnode = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/storage/local/content/local:backup/vzdump-qemu-100-2025.vma.zst", query = { target = "backup_nfs", target_node = "pve2" }, confirm = true })
                test.is_true(errors.is(dyn_m_copy_bad_qnode, errors.PERMISSION_DENIED))
                local _, dyn_m_copy_bad_node = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/storage/local/content/local:backup/vzdump-qemu-100-2025.vma.zst", body = { target = "backup_nfs", ["target-node"] = "pve2" }, confirm = true })
                test.is_true(errors.is(dyn_m_copy_bad_node, errors.PERMISSION_DENIED))
                -- Default-deny blocks new/unlisted PVE 8/9 endpoints like oci-registry-pull and query-url-metadata
                local _, dyn_m_oci = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/storage/local/oci-registry-pull", body = { reference = "evil/img" }, confirm = true })
                test.is_true(errors.is(dyn_m_oci, errors.PERMISSION_DENIED))
                local _, dyn_r_qmeta = service.api_read("conn-ro", { path = "/nodes/pve1/query-url-metadata", query = { url = "http://169.254.169.254" } })
                test.is_true(errors.is(dyn_r_qmeta, errors.PERMISSION_DENIED))
                local dyn_m_tpl_ok, dyn_m_tpl_err = service.api_mutate("conn-rw", { method = "POST", path = "/nodes/pve1/lxc", body = { vmid = 205, unprivileged = 1, ostemplate = "local:vztmpl/debian-12.tar.zst" }, confirm = true })
                test.is_nil(dyn_m_tpl_err)
                test.is_true(dyn_m_tpl_ok.success)
                local dyn_m_ok, dyn_me = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { description = "updated" }, confirm = true })
                test.is_nil(dyn_me)
                test.is_true(dyn_m_ok.success)
            end)

            -- Dedicated tests: stop_task node-wide fail-closed, get_task up-front UPID VMID & /log 500 propagation,
            -- list_tasks & cluster/tasks fail-closed VMID filtering, single-volume storage content VMID guard,
            -- and secondary read endpoint allowlist filtering (prunebackups, ha/resources, backup-info, pools)
            with_mocks(rctx, function(_m, url)
                if url:find("/nodes/pve1/tasks/", 1, true) and url:find("/log", 1, true) then
                    return json_reply(url, 500, "internal log error")
                elseif url:find("/nodes/pve1/tasks/", 1, true) and url:find("/status", 1, true) then
                    if url:find("aptupdate", 1, true) then
                        return json_reply(url, 200, { data = { status = "running", id = "" } })
                    end
                    return json_reply(url, 200, { data = { status = "stopped", exitstatus = "OK", id = "100" } })
                elseif url:find("/nodes/pve1/tasks", 1, true) or url:find("/cluster/tasks", 1, true) then
                    return json_reply(url, 200, { data = {
                        -- id omitted, VMID 100 inferred from UPID parts[7]
                        { upid = SAMPLE_UPID_1, node = "pve1", id = "", type = "qmstart", starttime = 1735690200 },
                        -- Conflicting r.id="100" vs UPID VMID 999 must fail closed
                        { upid = "UPID:pve1:00001001:000ABC01:67A00000:qmstart:999:kickside@pve!automation:", node = "pve1", id = "100", type = "qmstart", starttime = 1735690195 },
                        { upid = "UPID:pve1:00001001:000ABC01:67A00000:qmstart:999:kickside@pve!automation:", node = "pve1", id = "999", type = "qmstart", starttime = 1735690190 },
                        { upid = "UPID:pve1:00001001:000ABC01:67A00000:aptupdate::kickside@pve!automation:", node = "pve1", id = "", type = "aptupdate", starttime = 1735690180 },
                    } })
                elseif url:find("/nodes/pve1/storage/local/content/", 1, true) then
                    return json_reply(url, 200, { data = { size = 1024, format = "vma.zst" } })
                elseif url:find("/nodes/pve1/storage/local/content", 1, true) then
                    return json_reply(url, 200, { data = {
                        { volid = "local:backup/vzdump-qemu-100-2025.vma.zst", vmid = 100 },
                        { volid = "pbs:backup/vm/100/2025-01-01T00:00:00Z" },
                        { volid = "pbs:backup/ct/999/2025-01-01T00:00:00Z" },
                        { volid = "local:backup/vzdump-qemu-999-2025.vma.zst" },
                        { volid = "local:iso/debian-12.iso" },
                    } })
                elseif url:find("/nodes/pve1/storage/local/prunebackups", 1, true) then
                    return json_reply(url, 200, { data = {
                        { volid = "local:backup/vzdump-qemu-100-2025.vma.zst", vmid = 100, mark = "keep" },
                        { volid = "local:backup/vzdump-qemu-999-2025.vma.zst", vmid = 999, mark = "remove" },
                    } })
                elseif url:find("/cluster/ha/resources/vm:100", 1, true) then
                    return json_reply(url, 200, { data = { sid = "vm:100", state = "started", node = "pve1" } })
                elseif url:find("/cluster/ha/resources/vm:205", 1, true) then
                    return json_reply(url, 200, { data = { sid = "vm:205", state = "started", node = "pve2" } })
                elseif url:find("/cluster/ha/resources/vm:206", 1, true) then
                    return json_reply(url, 200, { data = { sid = "vm:206", state = "started" } }) -- missing node must fail closed
                elseif url:find("/cluster/ha/resources", 1, true) then
                    return json_reply(url, 200, { data = {
                        { sid = "vm:100", state = "started", node = "pve1" },
                        { sid = "vm:206", state = "started" }, -- missing node must fail closed under allowed_nodes
                        { sid = "vm:999", state = "started", node = "pve1" },
                    } })
                elseif url:find("/cluster/backup-info/not-backed-up", 1, true) then
                    return json_reply(url, 200, { data = {
                        { vmid = 100, name = "vm-100" },
                        { vmid = 999, name = "vm-999" },
                    } })
                elseif url:find("/cluster/backup/job-ok", 1, true) then
                    return json_reply(url, 200, { data = { id = "job-ok", node = "pve1", vmid = "100,205" } })
                elseif url:find("/cluster/backup/job-mixed", 1, true) then
                    return json_reply(url, 200, { data = { id = "job-mixed", node = "pve1", vmid = "100,999" } })
                elseif url:find("/cluster/backup/job-wrong-node", 1, true) then
                    return json_reply(url, 200, { data = { id = "job-wrong-node", node = "pve2", vmid = "100" } })
                elseif url:find("/cluster/backup", 1, true) then
                    return json_reply(url, 200, { data = {
                        { id = "job-ok", node = "pve1", vmid = "100,205" },
                        { id = "job-all", node = "pve1", all = 1 },
                        { id = "job-mixed", node = "pve1", vmid = "100,999" },
                        { id = "job-wrong-node", node = "pve2", vmid = "100" },
                    } })
                elseif url:find("/cluster/replication/100-0", 1, true) then
                    return json_reply(url, 200, { data = { id = "100-0", guest = 100, source = "pve1", target = "pve1" } })
                elseif url:find("/cluster/replication/100-1", 1, true) then
                    return json_reply(url, 200, { data = { id = "100-1", guest = 100, source = "pve1", target = "pve2" } })
                elseif url:find("/cluster/replication", 1, true) then
                    return json_reply(url, 200, { data = {
                        { id = "100-0", guest = 100, source = "pve1", target = "pve1" },
                        { id = "100-1", guest = 100, source = "pve1", target = "pve2" },
                        { id = "999-0", guest = 999, source = "pve1", target = "pve1" },
                    } })
                elseif url:find("/nodes/pve1/qemu/100/pending", 1, true) then
                    return json_reply(url, 200, { data = {
                        { key = "cipassword", value = "test-secret-pending-1", pending = "test-secret-pending-2" },
                        { key = "cores", value = 2, pending = 4 },
                    } })
                elseif url:find("/nodes/pve1/replication/100-1/status", 1, true) then
                    -- Real PVE /nodes/{node}/replication/{id}/status omits source/target
                    return json_reply(url, 200, { data = { id = "100-1", guest = 100, jobnum = 1, duration = 1.5, fail_count = 0 } })
                elseif url:find("/nodes/pve1/replication/100-0/status", 1, true) then
                    -- Real PVE /nodes/{node}/replication/{id}/status omits source/target
                    return json_reply(url, 200, { data = { id = "100-0", guest = 100, jobnum = 0, duration = 1.2, fail_count = 0, last_sync = 1735690000 } })
                elseif url:find("/nodes/pve1/replication/100-0", 1, true) then
                    return json_reply(url, 200, { data = { { subdir = "status" }, { subdir = "log" } } })
                elseif url:find("/nodes/pve1/replication", 1, true) then
                    return json_reply(url, 200, { data = {
                        { id = "100-0", guest = 100, source = "pve1", target = "pve1" },
                        { id = "100-1", guest = 100, source = "pve1", target = "pve2" },
                        { id = "999-0", guest = 999, source = "pve1", target = "pve1" },
                    } })
                elseif url:find("/cluster/resources", 1, true) then
                    return json_reply(url, 200, { data = {
                        { type = "qemu", vmid = 100, node = "pve1" },
                        { type = "qemu", node = "pve1" }, -- missing vmid must fail closed under allowed_vmids
                        { type = "storage", storage = "shared" }, -- missing node must fail closed under allowed_nodes
                    } })
                elseif url:find("/pools/prod", 1, true) then
                    return json_reply(url, 200, { data = {
                        poolid = "prod",
                        members = {
                            { type = "qemu", vmid = 100, node = "pve1" },
                            { type = "qemu", vmid = 100 }, -- missing node must fail closed under allowed_nodes
                            { type = "storage", storage = "shared" }, -- missing node must fail closed under allowed_nodes
                            { type = "qemu", vmid = 999, node = "pve1" },
                            { type = "qemu", vmid = 205, node = "pve2" },
                        },
                    } })
                end
                return json_reply(url, 200, '{"data":null}')
            end, function(calls)
                -- stop_task fails closed on node-wide task whose /status has empty id
                local nw_upid = "UPID:pve1:00001001:000ABC01:67A00000:aptupdate::kickside@pve!automation:"
                local _, nw_err = service.stop_task("conn-rw", { upid = nw_upid, confirm = true })
                test.is_true(errors.is(nw_err, errors.PERMISSION_DENIED))

                -- get_task rejects disallowed UPID VMID up-front BEFORE making any HTTP request
                local calls_before = #calls
                local dis_upid = "UPID:pve1:00001001:000ABC01:67A00000:qmstart:999:kickside@pve!automation:"
                local _, gt_dis_err = service.get_task("conn-ro", { upid = dis_upid })
                test.is_true(errors.is(gt_dis_err, errors.PERMISSION_DENIED))
                test.eq(#calls, calls_before, "get_task must reject disallowed UPID VMID before any HTTP call")

                -- get_task propagates non-403 /log 500 error (never swallows)
                local gt_log_err_res, gt_log_err = service.get_task("conn-ro", { upid = SAMPLE_UPID_1 })
                test.is_nil(gt_log_err)
                test.is_false(gt_log_err_res.success)
                test.eq(gt_log_err_res.status_code, 500)

                -- list_tasks & api_read("/cluster/tasks") fail closed on node-wide/disallowed tasks and infer VMID from UPID
                local lt_res, lt_err = service.list_tasks("conn-ro", {})
                test.is_nil(lt_err)
                test.eq(#lt_res.tasks, 1)
                test.eq(lt_res.tasks[1].vmid, 100)

                local ar_ctasks, ar_cte = service.api_read("conn-ro", { path = "/cluster/tasks" })
                test.is_nil(ar_cte)
                test.eq(#ar_ctasks.data, 1)
                test.eq(ar_ctasks.data[1].upid, SAMPLE_UPID_1)

                -- api_read enforces allowed_vmids on /nodes/{node}/tasks, /storage/{storage}/content, single-volume /content/{vol}, and /tasks/{upid}/...
                local ar_tasks, ar_te = service.api_read("conn-ro", { path = "/nodes/pve1/tasks" })
                test.is_nil(ar_te)
                test.eq(#ar_tasks.data, 1)
                test.eq(ar_tasks.data[1].upid, SAMPLE_UPID_1)

                local ar_content, ar_ce = service.api_read("conn-ro", { path = "/nodes/pve1/storage/local/content" })
                test.is_nil(ar_ce)
                test.eq(#ar_content.data, 3) -- VMID 100 + PBS VMID 100 + non-VM ISO; VMID 999 & PBS CT 999 excluded

                local _, ar_pbs_dis = service.api_read("conn-ro", { path = "/nodes/pve1/storage/local/content/pbs:backup/ct/999/2025-01-01T00:00:00Z" })
                test.is_true(errors.is(ar_pbs_dis, errors.PERMISSION_DENIED))
                local ar_pbs_ok, ar_pbs_err = service.api_read("conn-ro", { path = "/nodes/pve1/storage/local/content/pbs:backup/vm/100/2025-01-01T00:00:00Z" })
                test.is_nil(ar_pbs_err)
                test.is_true(ar_pbs_ok.success)

                local _, ar_vol_dis = service.api_read("conn-ro", { path = "/nodes/pve1/storage/local/content/local:backup/vzdump-qemu-999-2025.vma.zst" })
                test.is_true(errors.is(ar_vol_dis, errors.PERMISSION_DENIED))
                local _, ar_vol_iso = service.api_read("conn-ro", { path = "/nodes/pve1/storage/local/content/local:iso/debian-12.iso" })
                test.is_true(errors.is(ar_vol_iso, errors.PERMISSION_DENIED))
                local ar_vol_ok, ar_vol_err = service.api_read("conn-ro", { path = "/nodes/pve1/storage/local/content/local:backup/vzdump-qemu-100-2025.vma.zst" })
                test.is_nil(ar_vol_err)
                test.is_true(ar_vol_ok.success)
                local _, am_vol_dis = service.api_mutate("conn-rw", { method = "DELETE", path = "/nodes/pve1/storage/local/content/local:backup/vzdump-qemu-999-2025.vma.zst", confirm = true })
                test.is_true(errors.is(am_vol_dis, errors.PERMISSION_DENIED))

                -- Secondary read endpoints filtered by allowed_nodes / allowed_vmids
                local ar_prune, _ = service.api_read("conn-ro", { path = "/nodes/pve1/storage/local/prunebackups" })
                test.eq(#ar_prune.data, 1)
                test.eq(ar_prune.data[1].vmid, 100)

                local ar_ha, _ = service.api_read("conn-ro", { path = "/cluster/ha/resources" })
                test.eq(#ar_ha.data, 1)
                test.eq(ar_ha.data[1].sid, "vm:100")

                local _, ar_ha_mgr = service.api_read("conn-ro", { path = "/cluster/ha/status/manager_status" })
                test.is_true(errors.is(ar_ha_mgr, errors.PERMISSION_DENIED))

                local _, ar_nbu_node_deny = service.api_read("conn-ro", { path = "/cluster/backup-info/not-backed-up" })
                test.is_true(errors.is(ar_nbu_node_deny, errors.PERMISSION_DENIED))
                local ar_nbu, _ = service.api_read("conn-vmids-only", { path = "/cluster/backup-info/not-backed-up" })
                test.eq(#ar_nbu.data, 1)
                test.eq(ar_nbu.data[1].vmid, 100)

                local ar_pool, _ = service.api_read("conn-ro", { path = "/pools/prod" })
                test.eq(#ar_pool.data.members, 1)
                test.eq(ar_pool.data.members[1].vmid, 100)

                local ar_cres, _ = service.api_read("conn-ro", { path = "/cluster/resources" })
                test.eq(#ar_cres.data, 1)
                test.eq(ar_cres.data[1].vmid, 100)

                local ar_cbak, _ = service.api_read("conn-ro", { path = "/cluster/backup" })
                test.eq(#ar_cbak.data, 1)
                test.eq(ar_cbak.data[1].id, "job-ok")

                -- Single-resource /cluster/backup/{id}, /cluster/ha/resources/{sid}, and replication allowlists
                local ar_cbak1, ar_cbak1_e = service.api_read("conn-ro", { path = "/cluster/backup/job-ok" })
                test.is_nil(ar_cbak1_e)
                test.eq(ar_cbak1.data.id, "job-ok")
                local _, ar_cbak_mix = service.api_read("conn-ro", { path = "/cluster/backup/job-mixed" })
                test.is_true(errors.is(ar_cbak_mix, errors.PERMISSION_DENIED))
                local _, ar_cbak_node = service.api_read("conn-ro", { path = "/cluster/backup/job-wrong-node" })
                test.is_true(errors.is(ar_cbak_node, errors.PERMISSION_DENIED))

                local ha_calls_before = #calls
                local _, ar_ha_dis = service.api_read("conn-ro", { path = "/cluster/ha/resources/vm:999" })
                test.is_true(errors.is(ar_ha_dis, errors.PERMISSION_DENIED))
                test.eq(#calls, ha_calls_before, "HA resource outside allowed_vmids must be denied before HTTP call")
                local ar_ha_ok, ar_ha_ok_e = service.api_read("conn-ro", { path = "/cluster/ha/resources/vm:100" })
                test.is_nil(ar_ha_ok_e)
                test.eq(ar_ha_ok.data.sid, "vm:100")
                local _, ar_ha_bad_node = service.api_read("conn-ro", { path = "/cluster/ha/resources/vm:205" })
                test.is_true(errors.is(ar_ha_bad_node, errors.PERMISSION_DENIED))
                local _, ar_ha_no_node = service.api_read("conn-ro", { path = "/cluster/ha/resources/vm:206" })
                test.is_true(errors.is(ar_ha_no_node, errors.PERMISSION_DENIED))

                local ar_crep, ar_crep_e = service.api_read("conn-ro", { path = "/cluster/replication" })
                test.is_nil(ar_crep_e)
                test.eq(#ar_crep.data, 1)
                test.eq(ar_crep.data[1].id, "100-0")
                local ar_nrep, ar_nrep_e = service.api_read("conn-ro", { path = "/nodes/pve1/replication" })
                test.is_nil(ar_nrep_e)
                test.eq(#ar_nrep.data, 1)
                test.eq(ar_nrep.data[1].id, "100-0")

                local rep_calls_before = #calls
                local _, ar_rep_dis_vm = service.api_read("conn-ro", { path = "/cluster/replication/999-0" })
                test.is_true(errors.is(ar_rep_dis_vm, errors.PERMISSION_DENIED))
                local _, ar_nrep_dis_vm = service.api_read("conn-ro", { path = "/nodes/pve1/replication/999-0/status" })
                test.is_true(errors.is(ar_nrep_dis_vm, errors.PERMISSION_DENIED))
                test.eq(#calls, rep_calls_before, "replication ID outside allowed_vmids must be denied before HTTP call")

                local _, ar_crep_dis_node = service.api_read("conn-ro", { path = "/cluster/replication/100-1" })
                test.is_true(errors.is(ar_crep_dis_node, errors.PERMISSION_DENIED))
                local _, ar_nrep_dis_node = service.api_read("conn-ro", { path = "/nodes/pve1/replication/100-1/status" })
                test.is_true(errors.is(ar_nrep_dis_node, errors.PERMISSION_DENIED))
                local ar_crep_ok, ar_crep_ok_e = service.api_read("conn-ro", { path = "/cluster/replication/100-0" })
                test.is_nil(ar_crep_ok_e)
                test.eq(ar_crep_ok.data.id, "100-0")
                local ar_nrep_ok, ar_nrep_ok_e = service.api_read("conn-ro", { path = "/nodes/pve1/replication/100-0/status" })
                test.is_nil(ar_nrep_ok_e)
                test.eq(ar_nrep_ok.data.id, "100-0")
                -- Bare /nodes/{node}/replication/{id} pre-flights /cluster/replication/{id} under both allowed_nodes and allowed_vmids
                local ar_nrep_dir_ro, ar_nrep_dir_ro_e = service.api_read("conn-ro", { path = "/nodes/pve1/replication/100-0" })
                test.is_nil(ar_nrep_dir_ro_e)
                test.eq(#ar_nrep_dir_ro.data, 2)
                local ar_nrep_dir_vm, ar_nrep_dir_vm_e = service.api_read("conn-vmids-only", { path = "/nodes/pve1/replication/100-0" })
                test.is_nil(ar_nrep_dir_vm_e)
                test.eq(#ar_nrep_dir_vm.data, 2)
                local _, ar_nrep_dir_dis = service.api_read("conn-ro", { path = "/nodes/pve1/replication/100-1" })
                test.is_true(errors.is(ar_nrep_dir_dis, errors.PERMISSION_DENIED))
                local _, ar_nrep_log_deny = service.api_read("conn-ro", { path = "/nodes/pve1/replication/100-0/log" })
                test.is_true(errors.is(ar_nrep_log_deny, errors.PERMISSION_DENIED))

                -- /pending redaction preserves key name while redacting value and pending for sensitive keys
                local ar_pend, ar_pend_e = service.api_read("conn-ro", { path = "/nodes/pve1/qemu/100/pending" })
                test.is_nil(ar_pend_e)
                test.eq(ar_pend.data[1].key, "cipassword")
                test.eq(ar_pend.data[1].value, "[REDACTED]")
                test.eq(ar_pend.data[1].pending, "[REDACTED]")
                test.eq(ar_pend.data[2].key, "cores")
                test.eq(ar_pend.data[2].value, 2)
                test.eq(ar_pend.data[2].pending, 4)

                local _, ar_dir_vol_dis = service.api_read("conn-ro", { path = "/nodes/pve1/storage/local/content/local:999/vm-100-disk-0.qcow2" })
                test.is_true(errors.is(ar_dir_vol_dis, errors.PERMISSION_DENIED))
                local _, ar_img_vol_dis = service.api_read("conn-ro", { path = "/nodes/pve1/storage/local/content/local:images/999/vm-100-disk-0.qcow2" })
                test.is_true(errors.is(ar_img_vol_dis, errors.PERMISSION_DENIED))
                local _, am_vol_host = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { scsi1 = "size=1G,volume=/dev/sda" }, confirm = true })
                test.is_true(errors.is(am_vol_host, errors.PERMISSION_DENIED))
                local _, am_img_imp = service.api_mutate("conn-rw", { method = "PUT", path = "/nodes/pve1/qemu/100/config", body = { scsi1 = "local-lvm:0,import-from=local:images/999/custom.qcow2" }, confirm = true })
                test.is_true(errors.is(am_img_imp, errors.PERMISSION_DENIED))

                local _, ar_upid_dis = service.api_read("conn-ro", { path = "/nodes/pve1/tasks/" .. dis_upid .. "/status" })
                test.is_true(errors.is(ar_upid_dis, errors.PERMISSION_DENIED))

                local _, ar_upid_nw = service.api_read("conn-ro", { path = "/nodes/pve1/tasks/" .. nw_upid .. "/log" })
                test.is_true(errors.is(ar_upid_nw, errors.PERMISSION_DENIED))
            end)
        end)
    end)

    test.describe("proxmox pullable automation sources", function()
        test.it("pulls proxmox_guests with complete coverage, multi-page cursor, reconcile keys, and bound component_id guard", function()
            local rctx = { ["conn-src"] = make_conn({ allowed_nodes = "pve1", allowed_vmids = "100-105" }) }
            with_mocks(rctx, function(_m, url)
                return json_reply(url, 200, { data = {
                    { type = "qemu", vmid = 100, node = "pve1", name = "vm-a", status = "running", maxcpu = 4, maxmem = 8192 },
                    { type = "qemu", vmid = 101, node = "pve1", name = "vm-b", status = "stopped", maxcpu = 2, maxmem = 4096 },
                    { type = "lxc", vmid = 102, node = "pve1", name = "ct-c", status = "running", maxcpu = 2, maxmem = 2048 },
                    { type = "qemu", vmid = 999, node = "pve1", name = "excluded", status = "running" },
                } })
            end, function()
                pull_core._ctx = { get = function(k) return k == "component_id" and "conn-src" or nil end }

                -- Mismatched config.connection_id rejected fail-closed
                local bad, bad_err = pull_core.pull_guests({ config = { connection_id = "other-conn" }, cursor = nil })
                test.is_nil(bad_err)
                test.is_false(bad.success)
                test.eq(bad.error.code, "permission_denied")

                -- Page 1 of 2
                local p1, e1 = pull_core.pull_guests({ config = { connection_id = "conn-src" }, cursor = nil, limit = 2 })
                test.is_nil(e1)
                test.is_true(p1.success)
                test.eq(#p1.items, 2)
                test.is_true(p1.has_more)
                test.eq(p1.coverage.mode, "complete")
                test.is_false(p1.coverage.final)
                test.not_nil(p1.coverage.pass_key)
                test.eq(p1.next_cursor.offset, 2)
                test.eq(p1.next_cursor.pass_key, p1.coverage.pass_key)

                -- Page 2 of 2 (final = true)
                local p2, e2 = pull_core.pull_guests({ config = { connection_id = "conn-src" }, cursor = p1.next_cursor, limit = 2 })
                test.is_nil(e2)
                test.is_true(p2.success)
                test.eq(#p2.items, 1)
                test.is_false(p2.has_more)
                test.eq(p2.coverage.mode, "complete")
                test.is_true(p2.coverage.final)
                test.eq(p2.coverage.pass_key, p1.coverage.pass_key)

                -- New pass in the same second receives a distinct pass_key (UUID suffix)
                local p_next, _ = pull_core.pull_guests({ config = { connection_id = "conn-src" }, cursor = nil, limit = 2 })
                test.is_true(p_next.coverage.pass_key ~= p1.coverage.pass_key)

                -- reconcile pull_keys
                local kp, ke = pull_core.pull_guests_keys({ config = { connection_id = "conn-src" }, cursor = nil, limit = 10 })
                test.is_nil(ke)
                test.is_true(kp.success)
                test.eq(#kp.keys, 3)
                test.is_nil(kp.items)

                -- Mismatched req.component_id vs config.connection_id rejected even when ctx is empty
                pull_core._ctx = { get = function(_k) return nil end }
                local mis, _ = pull_core.pull_guests({ component_id = "conn-a", config = { connection_id = "conn-b" }, cursor = nil })
                test.is_false(mis.success)
                test.eq(mis.error.code, "permission_denied")

                -- Empty non-final page in pull_guests MUST include retry_after_ms per pullable contract
                local empty_nonfinal, enf_err = pull_core.pull_guests({ config = { connection_id = "conn-src" }, cursor = nil, limit = 1 }, {
                    component_id = "conn-src",
                    service = {
                        list_guests = function()
                            return {
                                success = true,
                                guests = {
                                    { vmid = 0, guest_type = "invalid", node = "" }, -- skipped row -> #items == 0
                                    { vmid = 100, guest_type = "qemu", node = "pve1", name = "vm-a", status = "running" },
                                },
                                count = 2,
                            }, nil
                        end,
                    },
                })
                test.is_nil(enf_err)
                test.is_true(empty_nonfinal.success)
                test.eq(#empty_nonfinal.items, 0)
                test.is_true(empty_nonfinal.has_more)
                test.eq(empty_nonfinal.retry_after_ms, 250)

                -- Truncated response must NEVER emit complete/final coverage
                local trunc_res, trunc_err = pull_core.pull_guests({ config = { connection_id = "conn-src" }, cursor = nil }, {
                    component_id = "conn-src",
                    service = {
                        list_guests = function()
                            return { success = true, guests = {}, count = 0, truncated = true }, nil
                        end,
                    },
                })
                test.is_nil(trunc_err)
                test.is_false(trunc_res.success)
                test.eq(trunc_res.error.code, "provider_error")
            end)
        end)

        test.it("pulls proxmox_tasks delta stream with RFC3339 backfill_since, raw_count pagination across filtered pages, and 300s overlap lookback", function()
            local rctx = { ["conn-src"] = make_conn({ allowed_nodes = "pve1", allowed_vmids = "100" }) }
            with_mocks(rctx, function(_m, url)
                return json_reply(url, 200, { data = {
                    -- Task at 2025-01-01T00:10:00Z (1735690200) -> 300s lookback commits 2025-01-01T00:05:00Z
                    { upid = SAMPLE_UPID_1, node = "pve1", type = "qmstart", id = "100", user = "kickside@pve!automation", status = "OK", starttime = 1735690190, endtime = 1735690200 },
                    { upid = SAMPLE_UPID_2, node = "pve2", type = "vzdump", id = "201", user = "kickside@pve!automation", status = "OK", starttime = 1735690100, endtime = 1735690110 },
                    { upid = "UPID:pve1:00001003:000ABC03:65000000:qmstop:100:kickside@pve!automation:", node = "pve1", type = "qmstop", id = "100", user = "kickside@pve!automation", status = "OK", starttime = 1700000000, endtime = 1700000005 },
                } })
            end, function()
                pull_core._ctx = { get = function(k) return k == "component_id" and "conn-src" or nil end }

                -- Invalid RFC3339 backfill_since rejected
                local bad, _ = pull_core.pull_tasks({ config = { connection_id = "conn-src", backfill_since = "yesterday" }, cursor = nil })
                test.is_false(bad.success)
                test.eq(bad.error.code, "invalid_config")

                -- Valid RFC3339 filters out older 2023 task and disallowed pve2 task, and commits 300s overlap lookback
                local res, err = pull_core.pull_tasks({
                    config = { connection_id = "conn-src", backfill_since = "2025-01-01T00:00:00Z" },
                    cursor = nil,
                    limit = 50,
                })
                test.is_nil(err)
                test.is_true(res.success)
                test.eq(res.coverage.mode, "delta")
                test.eq(#res.items, 1)
                test.eq(res.items[1].item_key, "proxmox:task:" .. SAMPLE_UPID_1)
                test.eq(res.items[1].source_version, "2025-01-01T00:10:00.000000000Z")
                test.eq(res.next_cursor.since, "2025-01-01T00:05:00.000000000Z")
            end)

            -- Multi-page pagination across 6 consecutive allowed_vmids-filtered empty pages
            -- must NEVER commit watermark prematurely, reaching allowed task on page 7 cleanly.
            with_mocks(rctx, function(_m, url)
                local start_s = url:match("start=(%d+)")
                local start_n = tonumber(start_s) or 0
                if start_n < 12 then
                    return json_reply(url, 200, { data = {
                        { upid = "UPID:pve1:00001010:000ABC10:67A00200:qmstart:999:kickside@pve!automation:", node = "pve1", type = "qmstart", id = "999", user = "u", status = "OK", starttime = 1735690300 - start_n, endtime = 1735690310 - start_n },
                        { upid = "UPID:pve1:00001011:000ABC11:67A00201:qmstart:998:kickside@pve!automation:", node = "pve1", type = "qmstart", id = "998", user = "u", status = "OK", starttime = 1735690250 - start_n, endtime = 1735690260 - start_n },
                    } })
                else
                    return json_reply(url, 200, { data = {
                        { upid = SAMPLE_UPID_1, node = "pve1", type = "qmstart", id = "100", user = "u", status = "OK", starttime = 1735690200, endtime = 1735690205 },
                    } })
                end
            end, function()
                pull_core._ctx = { get = function(k) return k == "component_id" and "conn-src" or nil end }
                local cur = nil
                for page_idx = 1, 6 do
                    local p, e = pull_core.pull_tasks({
                        config = { connection_id = "conn-src", node = "pve1", backfill_since = "2025-01-01T00:00:00Z" },
                        cursor = cur,
                        limit = 2,
                    })
                    test.is_nil(e)
                    test.is_true(p.success)
                    test.eq(#p.items, 0)
                    test.is_true(p.has_more, "page " .. tostring(page_idx) .. " must keep has_more=true")
                    test.eq(p.retry_after_ms, 250)
                    test.eq(p.next_cursor.start, page_idx * 2)
                    test.eq(p.next_cursor.since, "2025-01-01T00:00:00.000000000Z")
                    cur = p.next_cursor
                end

                local p7, e7 = pull_core.pull_tasks({
                    config = { connection_id = "conn-src", node = "pve1", backfill_since = "2025-01-01T00:00:00Z" },
                    cursor = cur,
                    limit = 2,
                })
                test.is_nil(e7)
                test.is_true(p7.success)
                test.eq(#p7.items, 1)
                test.is_false(p7.has_more)
                test.eq(p7.items[1].item_key, "proxmox:task:" .. SAMPLE_UPID_1)
                test.eq(p7.next_cursor.since, "2025-01-01T00:05:05.000000000Z")
            end)

            -- Long-running task started before `since` (within 1h margin) that finishes AFTER `since`
            -- is NOT cut off early by a shorter task on page 1 that finished before `since`.
            with_mocks(rctx, function(_m, url)
                local start_s = url:match("start=(%d+)")
                local start_n = tonumber(start_s) or 0
                if start_n == 0 then
                    -- Short task started 10m before since (1735693200 - 600 = 1735692600) and ended before since
                    return json_reply(url, 200, { data = {
                        { upid = "UPID:pve1:00002001:000ABC21:67A00300:qmstart:100:kickside@pve!automation:", node = "pve1", type = "qmstart", id = "100", user = "u", status = "OK", starttime = 1735692600, endtime = 1735692610 },
                    } })
                else
                    -- Long backup started 20m before since (1735692000) and ended AFTER since (1735693500)
                    return json_reply(url, 200, { data = {
                        { upid = SAMPLE_UPID_1, node = "pve1", type = "vzdump", id = "100", user = "u", status = "OK", starttime = 1735692000, endtime = 1735693500 },
                    } })
                end
            end, function(calls)
                pull_core._ctx = { get = function(k) return k == "component_id" and "conn-src" or nil end }
                -- since = 2025-01-01T01:00:00Z (1735693200); server-side since pushdown = 1735693200 - 86400 = 1735606800
                local lr1, le1 = pull_core.pull_tasks({
                    config = { connection_id = "conn-src", node = "pve1", backfill_since = "2025-01-01T01:00:00Z" },
                    cursor = nil,
                    limit = 1,
                })
                test.is_nil(le1)
                test.eq(#lr1.items, 0)
                test.is_true(lr1.has_more, "page within 24h starttime margin must continue scanning for long-running tasks")
                test.eq(lr1.retry_after_ms, 250)
                test.not_nil(calls[1].url:find("since=1735606800", 1, true), "node-scoped pull_tasks must pass server-side 24h since= pushdown")

                local lr2, le2 = pull_core.pull_tasks({
                    config = { connection_id = "conn-src", node = "pve1", backfill_since = "2025-01-01T01:00:00Z" },
                    cursor = lr1.next_cursor,
                    limit = 2,
                })
                test.is_nil(le2)
                test.eq(#lr2.items, 1)
                test.eq(lr2.items[1].item_key, "proxmox:task:" .. SAMPLE_UPID_1)
                test.is_false(lr2.has_more)
            end)
        end)

        test.it("sends vzdump remove=0 unless pruning is requested", function()
            local bodies = {}
            with_mocks({ ["conn-rw"] = make_conn({ access_mode = "read_write" }) }, function(_method, url, opts)
                bodies[#bodies + 1] = json.decode(opts.body)
                return json_reply(url, 200, { data = SAMPLE_UPID_2 })
            end, function()
                local _, err = service.trigger_backup("conn-rw", { node = "pve1", vmid = 100, storage = "local" })
                test.is_nil(err)
                local _, err2 = service.trigger_backup("conn-rw", { node = "pve1", vmid = 100, storage = "local", remove = true })
                test.is_nil(err2)
                test.eq(bodies[1].remove, 0)
                test.eq(bodies[2].remove, 1)
            end)
        end)

        test.it("classifies task status filters the way Proxmox VE does", function()
            local function task(n, status)
                return {
                    upid = "UPID:pve1:00001001:000ABC01:67A0000" .. n .. ":qmstart:100:root@pam:",
                    node = "pve1", type = "qmstart", id = "100", user = "root@pam",
                    starttime = 1735690000 + n, status = status,
                }
            end
            local rows = {
                task(1, "OK"), task(2, "WARNINGS: 2"), task(3, "command failed: exit code 1"),
                task(4, "unexpected status"), task(5, nil),
            }
            local expected = {
                ok = { "OK" },
                warning = { "WARNINGS: 2" },
                error = { "command failed: exit code 1" },
            }
            with_mocks({ ["conn-ro"] = make_conn() }, function(_method, url)
                return json_reply(url, 200, { data = rows })
            end, function()
                for filter, want in pairs(expected) do
                    local res, err = service.list_tasks("conn-ro", { statusfilter = filter })
                    test.is_nil(err)
                    test.eq(#res.tasks, #want, "cluster " .. filter)
                    test.eq(res.tasks[1].status, want[1])
                end
                local unknown = assert(service.list_tasks("conn-ro", { statusfilter = "unknown" }))
                test.eq(#unknown.tasks, 2)
                local pair = assert(service.list_tasks("conn-ro", { statusfilter = "error,warning" }))
                test.eq(#pair.tasks, 2)
            end)
            rows[5].status = "RUNNING"
            with_mocks({ ["conn-ro"] = make_conn() }, function(_method, url)
                local filter = url:match("statusfilter=(%a+)")
                local matching = {
                    warning = { rows[2] },
                    unknown = { rows[4], rows[5] },
                }
                return json_reply(url, 200, { data = matching[filter], total = #matching[filter] })
            end, function()
                local warned = assert(service.list_tasks("conn-ro", { node = "pve1", statusfilter = "warning" }))
                test.eq(#warned.tasks, 1)
                local unknown = assert(service.list_tasks("conn-ro", { node = "pve1", statusfilter = "unknown" }))
                test.eq(#unknown.tasks, 2)
            end)
        end)

        test.it("lists running tasks of a node", function()
            local urls = {}
            with_mocks({ ["conn-ro"] = make_conn() }, function(_method, url)
                urls[#urls + 1] = url
                return json_reply(url, 200, { data = {}, total = 0 })
            end, function()
                assert(service.list_tasks("conn-ro", { node = "pve1" }))
                assert(service.list_tasks("conn-ro", { node = "pve1", errors_only = true }))
                test.not_nil(urls[1]:find("source=all", 1, true))
                test.not_nil(urls[2]:find("source=archive", 1, true))
            end)
        end)

        test.it("reports the total line count of a cut task log and reads its end", function()
            with_mocks({ ["conn-ro"] = make_conn() }, function(_method, url)
                if url:find("/status", 1, true) then
                    return json_reply(url, 200, { data = { status = "stopped", exitstatus = "OK", id = "100" } })
                end
                local start = tonumber(url:match("start=(%d+)"))
                local limit = tonumber(url:match("limit=(%d+)"))
                local lines = {}
                for n = start + 1, math.min(1200000, start + limit) do
                    lines[#lines + 1] = { n = n, t = "line " .. n }
                end
                return json_reply(url, 200, { data = lines, total = 1200000 })
            end, function()
                local head = assert(service.get_task("conn-ro", { upid = SAMPLE_UPID_1, log_limit = 2 }))
                test.is_true(head.log_truncated)
                test.eq(head.log_total, 1200000)
                local tail = assert(service.get_task("conn-ro", { upid = SAMPLE_UPID_1, log_start = 1199998, log_limit = 2 }))
                test.eq(tail.log[2], "line 1200000")
                test.is_nil(tail.log_truncated)
            end)
        end)
    end)
end

return test.run_cases(define_tests)

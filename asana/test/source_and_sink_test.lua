-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pullable sources (asana_projects, asana_tasks, asana_users) and at_most_once
-- writable task sink (asana_task) tests:
--   * Multi-page offset pagination + same-second watermark ties (ZERO dropped items)
--   * Bounded non-bricking cursor guard on repeated offset tokens
--   * Deterministic source_version (RFC3339NANO for projects/tasks, SHA-256 for users)
--   * reconcile.pull_keys clean sweep (never leaks modified_since)
--   * Capacity-scoped errors.RATE_LIMITED passed through as typed RPC error
--   * Writable sink origin enforcement, create/update, cross-workspace/malformed dest_ref refusal
--   * Pre-send read_only / allowlist / PERMISSION_DENIED -> permission_denied (retriable=false, scope=connection)
--   * Post-2xx ambiguous/malformed mutation response -> provider_unavailable (retriable=true, scope=provider)
--     per round/write.lua at_most_once UNCERTAIN semantics

local test = require("test")
local registry = require("registry")
local uuid = require("uuid")
local pull_core = require("pull_core")
local task_sink = require("task_sink")

local WS_A = "1200000000000001"
local WS_B = "1200000000000002"
local PROJ_1 = "1200000000000101"
local TASK_1 = "1200000000000301"
local TASK_2 = "1200000000000302"
local USER_1 = "1200000000000501"

local function define_tests()
    test.describe("asana pullable sources and at_most_once writable task sink", function()
        test.it("registers 3 pullable automation ports and 1 at_most_once writable task port with valid schemas", function()
            for _, port_id in ipairs({
                "kickside.asana.source:asana_projects",
                "kickside.asana.source:asana_tasks",
                "kickside.asana.source:asana_users",
            }) do
                local p = assert(registry.get(port_id), port_id)
                test.eq(p.meta.type, "kickside.automation.port")
                test.not_nil(p.data.reconcile.pull_keys)
                test.not_nil(p.data.output_schema)
            end

            local sink_binding = assert(registry.get("kickside.asana.sink:asana_task_sink"))
            test.eq(sink_binding.meta.delivery, "at_most_once")
            test.eq(sink_binding.meta.input_shape, "record")

            local sink_port = assert(registry.get("kickside.asana.sink:asana_task"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.not_nil(sink_port.data.operations.upsert)
            test.is_nil(sink_port.data.operations.delete)
            test.not_nil(sink_port.data.input_schema)
        end)

        test.it("pulls tasks incrementally with multi-page offset pagination, preserves same-second ties, and guards against repeating offsets", function()
            local seen_modified_since: { any } = {}
            local sweep = 1
            local mock_svc = {
                list_tasks = function(_cid: string, args: any)
                    seen_modified_since[#seen_modified_since + 1] = args.modified_since or false
                    if sweep == 1 then
                        if args.offset == nil then
                            return {
                                success = true,
                                workspace_gid = WS_A,
                                tasks = {
                                    { gid = TASK_1, name = "Task 1", workspace_gid = WS_A, modified_at = "2026-03-01T10:00:00.100000000Z" },
                                },
                                next_offset = "tok-page-2",
                                has_more = true,
                            }, nil
                        end
                        return {
                            success = true,
                            workspace_gid = WS_A,
                            tasks = {
                                { gid = TASK_2, name = "Task 2", workspace_gid = WS_A, modified_at = "2026-03-01T10:00:00.050000000Z" },
                            },
                            next_offset = nil,
                            has_more = false,
                        }, nil
                    end
                    -- Sweep 2: TASK_1 updated at .500 in the same second, TASK_2 unchanged at .050
                    return {
                        success = true,
                        workspace_gid = WS_A,
                        tasks = {
                            { gid = TASK_1, name = "Task 1 v2", workspace_gid = WS_A, modified_at = "2026-03-01T10:00:00.500000000Z" },
                            { gid = TASK_2, name = "Task 2", workspace_gid = WS_A, modified_at = "2026-03-01T10:00:00.050000000Z" },
                        },
                        next_offset = nil,
                        has_more = false,
                    }, nil
                end,
            }

            local cid = uuid.v4()
            local r1, e1 = pull_core.pull("tasks", { cursor = nil, config = { project_gid = PROJ_1 } }, { service = mock_svc, component_id = cid })
            test.is_nil(e1)
            test.is_true(r1.success)
            test.eq(#r1.items, 1)
            test.is_true(r1.has_more)
            test.eq(r1.items[1].item_key, "asana:" .. WS_A .. ":task:" .. TASK_1)
            test.eq(r1.items[1].source_version, "2026-03-01T10:00:00.100000000Z")

            local r2, e2 = pull_core.pull("tasks", { cursor = r1.next_cursor, config = { project_gid = PROJ_1 } }, { service = mock_svc, component_id = cid })
            test.is_nil(e2)
            test.is_true(r2.success)
            test.eq(#r2.items, 1)
            test.is_false(r2.has_more)
            test.eq(r2.items[1].payload.gid, TASK_2)

            sweep = 2
            local r3, e3 = pull_core.pull("tasks", { cursor = r2.next_cursor, config = { project_gid = PROJ_1 } }, { service = mock_svc, component_id = cid })
            test.is_nil(e3)
            test.is_true(r3.success)
            test.eq(seen_modified_since[3], "2026-03-01T10:00:00Z")
            test.eq(#r3.items, 1)
            test.eq(r3.items[1].payload.gid, TASK_1)
            test.eq(r3.items[1].source_version, "2026-03-01T10:00:00.500000000Z")

            -- Non-bricking repeating offset token terminates cleanly instead of looping forever
            local loop_svc = {
                list_projects = function()
                    return {
                        success = true,
                        workspace_gid = WS_A,
                        projects = { { gid = PROJ_1, name = "Loop Proj", workspace_gid = WS_A, modified_at = "2026-03-01T00:00:00Z" } },
                        next_offset = "same-offset",
                        has_more = true,
                    }, nil
                end,
            }
            local rl1 = assert(pull_core.pull("projects", { cursor = { offset = "same-offset" }, config = {} }, { service = loop_svc, component_id = cid }))
            test.is_true(rl1.success)
            test.is_false(rl1.has_more)
        end)

        test.it("streams >500 asana_users cleanly as complete snapshot without cursor truncation, enforces mutual exclusivity on asana_tasks, runs clean reconcile pull_keys, and passes capacity RATE_LIMITED through", function()
            local cid = uuid.v4()

            -- Defect 2 regression: asana_tasks rejects both project_gid and section_gid with invalid_config (0 service calls)
            local task_calls = 0
            local both_svc = {
                list_tasks = function()
                    task_calls = task_calls + 1
                    return { success = true, tasks = {} }, nil
                end,
            }
            local both_pull = assert(pull_core.pull("tasks", {
                cursor = nil,
                config = { project_gid = PROJ_1, section_gid = "1200000000000201" },
            }, { service = both_svc, component_id = cid }))
            test.is_false(both_pull.success)
            test.eq(both_pull.error.code, "invalid_config")
            local both_keys = assert(pull_core.pull_keys("tasks", {
                cursor = nil,
                config = { project_gid = PROJ_1, section_gid = "1200000000000201" },
            }, { service = both_svc, component_id = cid }))
            test.is_false(both_keys.success)
            test.eq(both_keys.error.code, "invalid_config")
            test.eq(task_calls, 0)

            -- Defect 3 regression: >500 users (650 users across 7 pages of 100/50) stream completely
            -- with O(1) cursor (zero 500-entry seen_at_wm truncation!), coverage.mode == "complete",
            -- and deterministic sha256 source_version that changes only when user data changes.
            local total_users = 650
            local renamed_user_1 = false
            local large_user_svc = {
                list_users = function(_cid: string, args: any)
                    local start_idx = 1
                    if type(args.offset) == "string" then
                        start_idx = tonumber(args.offset:match("^u%-(%d+)$")) or 1
                    end
                    local end_idx = math.min(total_users, start_idx + 99)
                    local rows: { any } = {}
                    for i = start_idx, end_idx do
                        local name = (i == 1 and renamed_user_1) and "User 1 Renamed" or ("User " .. tostring(i))
                        rows[#rows + 1] = {
                            gid = tostring(1200000000001000 + i),
                            name = name,
                            email = "user" .. tostring(i) .. "@example.test",
                        }
                    end
                    local next_off = (end_idx < total_users) and ("u-" .. tostring(end_idx + 1)) or nil
                    return {
                        success = true,
                        workspace_gid = WS_A,
                        users = rows,
                        next_offset = next_off,
                        has_more = (next_off ~= nil),
                    }, nil
                end,
            }

            local sweep1_versions: { [string]: string } = {}
            local cursor: any = nil
            local pages = 0
            local pass_key: string? = nil
            while true do
                pages = pages + 1
                local res = assert(pull_core.pull("users", { cursor = cursor, config = {} }, { service = large_user_svc, component_id = cid }))
                test.is_true(res.success)
                test.eq(res.coverage.mode, "complete")
                test.eq(res.coverage.scope_key, WS_A)
                test.is_nil(res.next_cursor.seen_at_wm, "users cursor must stay O(1) without lossy seen_at_wm")
                if pass_key == nil then
                    pass_key = res.coverage.pass_key
                else
                    test.eq(res.coverage.pass_key, pass_key)
                end
                for _, it in ipairs(res.items) do
                    test.is_true(it.source_version:match("^sha256:[0-9a-f]+$") ~= nil)
                    sweep1_versions[it.item_key] = it.source_version
                end
                if not res.has_more then
                    test.is_true(res.coverage.final)
                    test.is_nil(next(res.next_cursor), "final users cursor must reset to {}")
                    break
                end
                test.is_false(res.coverage.final)
                cursor = res.next_cursor
            end
            test.eq(pages, 7)
            local unique_count = 0
            for _, _ in pairs(sweep1_versions) do unique_count = unique_count + 1 end
            test.eq(unique_count, 650)

            -- Sweep 2 with user 1 renamed: user 1 gets new version, user 650 keeps identical deterministic version
            renamed_user_1 = true
            local sweep2_p1 = assert(pull_core.pull("users", { cursor = {}, config = {} }, { service = large_user_svc, component_id = cid }))
            local u1_key = "asana:" .. WS_A .. ":user:1200000000001001"
            local u2_key = "asana:" .. WS_A .. ":user:1200000000001002"
            local u1_v2: string? = nil
            local u2_v2: string? = nil
            for _, it in ipairs(sweep2_p1.items) do
                if it.item_key == u1_key then u1_v2 = it.source_version end
                if it.item_key == u2_key then u2_v2 = it.source_version end
            end
            test.is_true(u1_v2 ~= sweep1_versions[u1_key], "renamed user must get a new source_version")
            test.eq(u2_v2, sweep1_versions[u2_key], "unchanged user must keep identical deterministic source_version")

            -- pull_keys on tasks never passes modified_since even if stale watermark is in cursor
            local seen_ms: any = "unset"
            local key_svc = {
                list_tasks = function(_cid: string, args: any)
                    seen_ms = args.modified_since
                    return {
                        success = true,
                        workspace_gid = WS_A,
                        tasks = { { gid = TASK_1, name = "T1", workspace_gid = WS_A, modified_at = "2026-03-01T00:00:00Z" } },
                        has_more = false,
                    }, nil
                end,
            }
            local kr = assert(pull_core.pull_keys("tasks", { cursor = { wm_sec = 1700000000 }, config = { project_gid = PROJ_1 } }, { service = key_svc, component_id = cid }))
            test.is_true(kr.success)
            test.is_nil(seen_ms)
            test.eq(#kr.keys, 1)
            test.eq(kr.keys[1].item_key, "asana:" .. WS_A .. ":task:" .. TASK_1)

            -- Reconcile lists archived, completed and old records, past any page count,
            -- and fails on an offset that does not advance.
            local key_args: any = nil
            local endless = {
                list_tasks = function(_cid: string, args: any)
                    key_args = args
                    local page = tonumber(args.offset) or 1
                    return {
                        success = true,
                        workspace_gid = WS_A,
                        tasks = { { gid = TASK_1, modified_at = "2020-01-01T00:00:00Z" } },
                        next_offset = tostring(page + 1),
                    }, nil
                end,
                list_projects = function(_cid: string, args: any)
                    key_args = args
                    return { success = true, workspace_gid = WS_A, projects = {}, next_offset = "same" }, nil
                end,
            }
            local deep = assert(pull_core.pull_keys("tasks", {
                cursor = { offset = "1500", pages_in_sweep = 1500 },
                config = { project_gid = PROJ_1, completed_since = "2026-01-01T00:00:00Z", backfill_since = "2026-01-01T00:00:00Z" },
            }, { service = endless, component_id = cid }))
            test.eq(#deep.keys, 1)
            test.is_true(deep.has_more)
            test.is_nil(key_args.completed_since)

            local stuck = assert(pull_core.pull_keys("projects", {
                cursor = { offset = "same" },
                config = { archived = false },
            }, { service = endless, component_id = cid }))
            test.is_nil(key_args.archived)
            test.is_false(stuck.success)
            test.eq(stuck.error.code, "provider_error")

            -- Capacity RATE_LIMITED passthrough
            local rl_err = errors.new({
                kind = errors.RATE_LIMITED,
                retryable = true,
                message = "provider capacity unavailable",
                details = { code = "provider_capacity", scope = "capacity", retry_after_ms = 5000 },
            })
            local rl_res, rl_out_err = pull_core.pull("projects", { cursor = nil, config = {} }, {
                service = { list_projects = function() return nil, rl_err end },
                component_id = cid,
            })
            test.is_nil(rl_res)
            test.is_true(errors.is(rl_out_err, errors.RATE_LIMITED))
            test.eq((rl_out_err :: any):details().scope, "capacity")
        end)

        test.it("enforces at_most_once task sink origin, dest_ref parity, permission_denied pre-send mapping, and UNCERTAIN post-2xx mapping", function()
            local write_calls = 0
            local mock_svc = {
                load_connection = function()
                    return { component_id = uuid.v4(), default_workspace_gid = WS_A, access_mode = "read_write" }, nil
                end,
                resolve_workspace_gid = function()
                    return WS_A, nil, nil
                end,
                create_task = function(_cid: string, args: any)
                    write_calls = write_calls + 1
                    return {
                        success = true,
                        workspace_gid = WS_A,
                        task = { gid = TASK_1, name = args.name, modified_at = "2026-03-04T12:00:00.250000000Z" },
                    }, nil
                end,
                update_task = function(_cid: string, args: any)
                    write_calls = write_calls + 1
                    return {
                        success = true,
                        task = { gid = args.task_gid, name = args.name or "Updated", modified_at = "2026-03-04T13:00:00.500000000Z" },
                    }, nil
                end,
            }
            local deps = { service = mock_svc, component_id = uuid.v4() }

            -- 1) Missing origin rejected with 0 calls
            local r_no_origin = assert(task_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Task" },
                identity_key = "id-1",
                idempotency_key = "idem-1",
                origin = "",
            }, deps))
            test.is_false(r_no_origin.success)
            test.eq(r_no_origin.error.code, "invalid_request")
            test.eq(write_calls, 0)

            -- 2) Cross-workspace dest_ref fails closed as invalid_request scope="item" with 0 calls
            local r_xws = assert(task_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Task" },
                identity_key = "id-1",
                idempotency_key = "idem-2",
                origin = "auto-1",
                dest_ref = { entity = "task", workspace_gid = WS_B, gid = TASK_1 },
            }, deps))
            test.is_false(r_xws.success)
            test.eq(r_xws.error.code, "invalid_request")
            test.eq(r_xws.error.scope, "item")
            test.is_false(r_xws.error.retriable)
            test.eq(write_calls, 0)

            -- 3) Create and update happy paths
            local r_create = assert(task_sink.write({
                config = { project_gid = PROJ_1 },
                sink_op = "upsert",
                input = { name = "New Task" },
                identity_key = "id-2",
                idempotency_key = "idem-3",
                origin = "auto-1",
            }, deps))
            test.is_true(r_create.success)
            test.eq(r_create.result, "created")
            test.eq(r_create.dest_ref.entity, "task")
            test.eq(r_create.dest_ref.workspace_gid, WS_A)
            test.eq(r_create.dest_ref.gid, TASK_1)
            test.eq(r_create.dest_version, "2026-03-04T12:00:00.250000000Z")

            local r_upd = assert(task_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Updated Task", completed = true },
                identity_key = "id-2",
                idempotency_key = "idem-4",
                origin = "auto-1",
                dest_ref = { entity = "task", workspace_gid = WS_A, gid = TASK_1 },
            }, deps))
            test.is_true(r_upd.success)
            test.eq(r_upd.result, "updated")
            test.eq(r_upd.dest_version, "2026-03-04T13:00:00.500000000Z")

            -- 4) Pre-send read_only / allowlist / PERMISSION_DENIED -> permission_denied (retriable=false, scope="connection")
            local ro_deps = {
                service = {
                    load_connection = function()
                        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Asana connection is configured in read-only mode" })
                    end,
                },
                component_id = uuid.v4(),
            }
            local r_ro = assert(task_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Blocked" },
                identity_key = "id-3",
                idempotency_key = "idem-5",
                origin = "auto-1",
            }, ro_deps))
            test.is_false(r_ro.success)
            test.eq(r_ro.error.code, "permission_denied")
            test.is_false(r_ro.error.retriable)
            test.eq(r_ro.error.scope, "connection")

            -- 5) Post-2xx ambiguous/malformed mutation response -> provider_unavailable (retriable=true, scope="provider")
            -- so round/write.lua at_most_once transitions to UNCERTAIN with zero automatic retry!
            local ambig_deps = {
                service = {
                    load_connection = mock_svc.load_connection,
                    resolve_workspace_gid = mock_svc.resolve_workspace_gid,
                    create_task = function()
                        return {
                            success = false,
                            status_code = 201,
                            error_code = "invalid_response",
                            error_kind = "invalid_response",
                            post_2xx_ambiguous = true,
                            retryable = false,
                            error = "Asana returned malformed 2xx JSON response",
                        }, nil
                    end,
                },
                component_id = uuid.v4(),
            }
            local r_ambig = assert(task_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Ambiguous Task" },
                identity_key = "id-4",
                idempotency_key = "idem-6",
                origin = "auto-1",
            }, ambig_deps))
            test.is_false(r_ambig.success)
            test.eq(r_ambig.error.code, "provider_unavailable")
            test.is_true(r_ambig.error.retriable)
            test.eq(r_ambig.error.scope, "provider")
        end)
    end)
end

return { run = test.run_cases(define_tests) }

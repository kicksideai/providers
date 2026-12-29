-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive tests for all 3 Figma pullable sources (figma_project_files,
-- figma_file_comments, figma_team_components) with reconcile.pull_keys,
-- the at_most_once writable figma_comment sink (output_schema conformance,
-- allowed_file_keys -> item invalid_request, dest_ref noop parity, missing
-- comment_id -> provider_unavailable retriable=true for UNCERTAIN routing),
-- capacity-scoped RATE_LIMITED pass-through, and binding_validation port rules.

local test = require("test")
local json = require("json")
local registry = require("registry")
local pull_core = require("pull_core")
local comment_sink = require("comment_sink")
local service = require("service")
local api = require("api")

local TEAM_ID = "100200300"
local PROJECT_ID = "777888"
local FILE_A = "AbCdEf123456"
local FILE_B = "ZyXwVu987654"
local TEST_PAT = "figd_sourceSinkPat01"

local function stub_capacity_wrapper(real_wrapped: any)
    return function(conn: any, method: string, safe_url: string, encoded_body: string?, timeout: string, allow_empty: boolean)
        local copy: { [string]: any } = {}
        for k, v in pairs(conn) do copy[k] = v end
        copy.component_id = nil
        copy.connection_id = nil
        return real_wrapped(copy, method, safe_url, encoded_body, timeout, allow_empty)
    end
end

local function mock_component_snapshot(cfg: { [string]: any })
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            local copy: { [string]: any } = {}
            for k, v in pairs(cfg) do copy[k] = v end
            return copy, nil
        end,
    }
end

local function assert_conforms_to_writable_contract(resp: { [string]: any }, label: string)
    local def = assert(registry.get("kickside.data:writable"))
    local methods = def.data and def.data.methods or {}
    local raw_schema: any = nil
    for _, m in ipairs(methods) do
        if m.name == "write" and m.output_schemas and m.output_schemas[1] then
            raw_schema = m.output_schemas[1].definition
            break
        end
    end
    assert(raw_schema ~= nil, "missing writable output_schema")
    local schema = type(raw_schema) == "string" and assert(json.decode(raw_schema)) or raw_schema
    local allowed_top = schema.properties
    local allowed_err = schema["$defs"].DataError.properties
    local allowed_codes: { [string]: boolean } = {}
    for _, c in ipairs(allowed_err.code.enum) do allowed_codes[c] = true end
    local allowed_scopes: { [string]: boolean } = {}
    for _, s in ipairs(allowed_err.scope.enum) do allowed_scopes[s] = true end
    local allowed_results: { [string]: boolean } = {}
    for _, r in ipairs(allowed_top.result.enum) do allowed_results[r] = true end

    test.is_true(type(resp.success) == "boolean", label .. ": success boolean required")
    for k, _ in pairs(resp) do
        test.not_nil(allowed_top[k], label .. ": unexpected top-level property " .. tostring(k))
    end
    if resp.success == true then
        test.is_nil(resp.error, label .. ": error forbidden on success=true")
        test.is_true(allowed_results[resp.result] == true, label .. ": invalid result " .. tostring(resp.result))
        if resp.result == "created" then
            test.is_true(type(resp.dest_ref) == "table", label .. ": dest_ref required on result=created")
            test.is_true(type(resp.dest_ref.file_key) == "string" and #resp.dest_ref.file_key > 0, label)
            test.is_true(type(resp.dest_ref.comment_id) == "string" and #resp.dest_ref.comment_id > 0, label)
        end
    else
        test.is_nil(resp.result, label .. ": result forbidden on success=false")
        test.is_nil(resp.dest_ref, label .. ": dest_ref forbidden on success=false")
        test.is_nil(resp.dest_version, label .. ": dest_version forbidden on success=false")
        test.is_nil(resp.dest_refs, label .. ": dest_refs forbidden on success=false")
        test.is_true(type(resp.error) == "table", label .. ": error object required on success=false")
        local e = resp.error
        for ek, _ in pairs(e) do
            test.not_nil(allowed_err[ek], label .. ": unexpected error property " .. tostring(ek))
        end
        test.is_true(allowed_codes[e.code] == true, label .. ": invalid DataError.code " .. tostring(e.code))
        test.is_true(allowed_scopes[e.scope] == true, label .. ": invalid DataError.scope " .. tostring(e.scope))
        test.is_true(type(e.message) == "string", label .. ": DataError.message must be string")
        test.is_true(type(e.retriable) == "boolean", label .. ": DataError.retriable must be boolean")
    end
end

local function define_tests()
    test.describe("figma 3 pullable sources, reconcile, and at_most_once writable comment sink", function()
        test.it("conforms all 4 automation ports to binding_validation.lua rules", function()
            local allowed_port_keys = {
                binding = true, event = true, operations = true,
                input_schema = true, output_schema = true, config_schema = true, reconcile = true, input_mode = true,
            }
            local sources = {
                { port = "figma_project_files", binding = "figma_project_files_source", keys = "pull_project_files_keys" },
                { port = "figma_file_comments", binding = "figma_file_comments_source", keys = "pull_file_comments_keys" },
                { port = "figma_team_components", binding = "figma_team_components_source", keys = "pull_team_components_keys" },
            }
            for _, s in ipairs(sources) do
                local port = assert(registry.get("kickside.figma.source:" .. s.port), s.port)
                test.eq(port.meta.type, "kickside.automation.port")
                test.is_true(type(port.meta.title) == "string" and #port.meta.title > 0)
                for k, _ in pairs(port.data) do
                    test.is_true(allowed_port_keys[k] == true, s.port .. " unknown port field " .. tostring(k))
                end
                test.eq(port.data.binding, "kickside.figma.source:" .. s.binding)
                test.eq(port.data.reconcile.pull_keys, "kickside.figma.source:" .. s.keys)
                local out_schema = assert(json.decode(port.data.output_schema), s.port)
                test.eq(out_schema.properties.provider.const, "figma")
                test.eq(out_schema.properties.resource.const, s.port)

                local b = assert(registry.get("kickside.figma.source:" .. s.binding), s.binding)
                test.eq(b.data.contracts[1].contract, "kickside.data:pullable")
                test.eq(b.data.contracts[1].context_required[1], "component_id")
            end

            local sink_binding = assert(registry.get("kickside.figma.sink:figma_comment_sink"))
            test.eq(sink_binding.meta.delivery, "at_most_once")
            test.eq(sink_binding.meta.input_shape, "record")

            local sink_port = assert(registry.get("kickside.figma.sink:figma_comment"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            for k, _ in pairs(sink_port.data) do
                test.is_true(allowed_port_keys[k] == true, "figma_comment unknown port field " .. tostring(k))
            end
            local op_count = 0
            for op, _ in pairs(sink_port.data.operations) do
                test.eq(op, "upsert")
                op_count = op_count + 1
            end
            test.eq(op_count, 1)
            test.is_nil(sink_port.data.reconcile)
            test.not_nil(assert(json.decode(sink_port.data.input_schema)))
            local sink_out = assert(json.decode(sink_port.data.output_schema))
            test.is_false(sink_out.additionalProperties)
            test.is_false(sink_out.properties.dest_ref.additionalProperties)
            test.is_false(sink_out.properties.error.additionalProperties)
        end)

        test.it("pulls figma_project_files, figma_file_comments, and paginated figma_team_components with watermarks, allowlists, and reconcile.pull_keys", function()
            local saved_http = api._http
            local saved_wrap = api._wrapped_execute
            local saved_cmp = service._component
            api._wrapped_execute = stub_capacity_wrapper(saved_wrap)
            service._component = mock_component_snapshot({
                access_token = TEST_PAT,
                default_team_id = TEAM_ID,
                access_mode = "read_only",
                allowed_file_keys = FILE_A,
            })

            local resolved_c1 = false
            api._http = {
                request = function(_m: string, url: string)
                    if url:find("/v1/teams/" .. TEAM_ID .. "/projects", 1, true) then
                        return { status_code = 200, url = url, body = '{"projects":[{"id":"' .. PROJECT_ID .. '","name":"Core"}]}' }, nil
                    elseif url:find("/v1/projects/" .. PROJECT_ID .. "/files", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"name":"Core","files":[{"key":"' .. FILE_A .. '","name":"Design A","last_modified":"2026-12-29T10:00:00Z"},{"key":"' .. FILE_B .. '","name":"Blocked B","last_modified":"2026-12-29T11:00:00Z"}]}',
                        }, nil
                    elseif url:find("/v1/files/" .. FILE_A .. "/comments", 1, true) then
                        local res_field = resolved_c1 and ',"resolved_at":"2026-12-29T10:00:00Z"' or ''
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"comments":[{"id":"c1","message":"Fix padding","created_at":"2026-12-29T10:00:00Z"' .. res_field .. '}]}',
                        }, nil
                    elseif url:find("/v1/teams/" .. TEAM_ID .. "/components", 1, true) then
                        if url:find("after=10", 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"meta":{"components":[{"key":"k2","file_key":"' .. FILE_A .. '","name":"Card","updated_at":"2026-12-29T12:00:00Z"}],"cursor":{}}}',
                            }, nil
                        else
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"meta":{"components":[{"key":"k1","file_key":"' .. FILE_A .. '","name":"Btn","updated_at":"2026-12-29T11:00:00Z"},{"key":"kBlocked","file_key":"' .. FILE_B .. '","name":"Secret","updated_at":"2026-12-29T11:30:00Z"}],"cursor":{"after":10}}}',
                            }, nil
                        end
                    end
                    return { status_code = 404, url = url, body = '{"err":"not found"}' }, nil
                end,
            }

            local ok_run, run_err = pcall(function()
                -- 1) figma_project_files: fixed-width UTC RFC3339NANO version, FILE_B filtered out, re-poll emits 0
                local pf1, pf1_err = pull_core.pull("figma_project_files", { config = { connection_id = "c1" } })
                test.is_nil(pf1_err)
                test.is_true(pf1.success)
                test.eq(#pf1.items, 1)
                test.eq(pf1.items[1].item_key, "figma:file:" .. FILE_A)
                test.eq(pf1.items[1].source_version, "2026-12-29T10:00:00.000000000Z")
                local pf2 = pull_core.pull("figma_project_files", { config = { connection_id = "c1" }, cursor = pf1.next_cursor })
                test.eq(#pf2.items, 0)
                local pfk = pull_core.pull_keys("figma_project_files", { config = { connection_id = "c1" } })
                test.eq(#pfk.keys, 1)
                test.eq(pfk.keys[1].item_key, pf1.items[1].item_key)

                -- 2) figma_file_comments: resolving c1 at the same timestamp emits a strictly greater source_version!
                local fc1 = pull_core.pull("figma_file_comments", { config = { connection_id = "c1", file_key = FILE_A } })
                test.is_true(fc1.success)
                test.eq(#fc1.items, 1)
                test.eq(fc1.items[1].source_version, "2026-12-29T10:00:00.000000000Z|0")
                resolved_c1 = true
                local fc2 = pull_core.pull("figma_file_comments", { config = { connection_id = "c1", file_key = FILE_A }, cursor = fc1.next_cursor })
                test.is_true(fc2.success)
                test.eq(#fc2.items, 1)
                test.eq(fc2.items[1].source_version, "2026-12-29T10:00:00.000000000Z|1")
                test.is_true(fc1.items[1].source_version < fc2.items[1].source_version)
                local fck = pull_core.pull_keys("figma_file_comments", { config = { connection_id = "c1", file_key = FILE_A } })
                test.eq(#fck.keys, 1)

                -- Disallowed file_key rejected on figma_file_comments
                local fc_blk = pull_core.pull("figma_file_comments", { config = { connection_id = "c1", file_key = FILE_B } })
                test.is_false(fc_blk.success)
                test.eq(fc_blk.error.code, "permission_denied")

                -- 3) figma_team_components: paginates with after cursor, filters FILE_B, reconciles keys
                local tc1 = pull_core.pull("figma_team_components", { config = { connection_id = "c1" }, limit = 10 })
                test.is_true(tc1.success)
                test.is_true(tc1.has_more)
                test.eq(#tc1.items, 1)
                test.eq(tc1.items[1].item_key, "figma:component:" .. TEAM_ID .. ":k1")
                test.eq(tc1.next_cursor.after, "10")

                local tc2 = pull_core.pull("figma_team_components", { config = { connection_id = "c1" }, cursor = tc1.next_cursor, limit = 10 })
                test.is_true(tc2.success)
                test.is_false(tc2.has_more)
                test.eq(#tc2.items, 1)
                test.eq(tc2.items[1].item_key, "figma:component:" .. TEAM_ID .. ":k2")

                local tck1 = pull_core.pull_keys("figma_team_components", { config = { connection_id = "c1" }, limit = 10 })
                test.is_true(tck1.has_more)
                test.eq(tck1.next_cursor.after, "10")
            end)

            api._http = saved_http
            api._wrapped_execute = saved_wrap
            service._component = saved_cmp
            if not ok_run then error(run_err) end
        end)

        test.it("validates figma_comment at_most_once sink: output_schema, allowed_file_keys, dest_ref noop parity, missing comment_id -> UNCERTAIN, and capacity pass-through", function()
            local saved_http = api._http
            local saved_wrap = api._wrapped_execute
            local saved_cmp = service._component
            api._wrapped_execute = stub_capacity_wrapper(saved_wrap)
            service._component = mock_component_snapshot({
                access_token = TEST_PAT,
                access_mode = "read_write",
                allowed_file_keys = FILE_A,
            })

            local post_calls = 0
            local omit_id = false
            api._http = {
                request = function(_m: string, url: string)
                    post_calls = post_calls + 1
                    if omit_id then
                        return { status_code = 200, url = url, body = '{"file_key":"' .. FILE_A .. '","message":"ambiguous"}' }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"id":"cmt-777","file_key":"' .. FILE_A .. '","message":"Looks good","created_at":"2026-12-29T18:00:00Z"}',
                    }, nil
                end,
            }

            local ok_run, run_err = pcall(function()
                -- 1) Successful create conforms strictly to kickside.data:writable output_schema
                local r_ok, e_ok = comment_sink.write({
                    origin = "auto:figma-review",
                    idempotency_key = "idem-1",
                    sink_op = "upsert",
                    config = { connection_id = "c1" },
                    input = { file_key = FILE_A, message = "Looks good" },
                })
                test.is_nil(e_ok)
                assert_conforms_to_writable_contract(r_ok, "create")
                test.is_true(r_ok.success)
                test.eq(r_ok.result, "created")
                test.eq(r_ok.dest_ref.file_key, FILE_A)
                test.eq(r_ok.dest_ref.comment_id, "cmt-777")
                test.eq(post_calls, 1)

                -- 2) dest_ref { file_key, comment_id } parity -> noop with ZERO HTTP calls!
                local r_noop, e_noop = comment_sink.write({
                    origin = "auto:figma-review",
                    idempotency_key = "idem-2",
                    sink_op = "upsert",
                    dest_ref = { file_key = FILE_A, comment_id = "cmt-777" },
                    config = { connection_id = "c1" },
                    input = { file_key = FILE_A, message = "Looks good" },
                })
                test.is_nil(e_noop)
                assert_conforms_to_writable_contract(r_noop, "noop")
                test.is_true(r_noop.success)
                test.eq(r_noop.result, "noop")
                test.eq(post_calls, 1)

                -- 3) Mismatched dest_ref.file_key -> item-scoped invalid_request
                local r_bad_ref = comment_sink.write({
                    origin = "auto:figma-review",
                    idempotency_key = "idem-3",
                    sink_op = "upsert",
                    dest_ref = { file_key = FILE_B, comment_id = "cmt-777" },
                    config = { connection_id = "c1" },
                    input = { file_key = FILE_A, message = "Looks good" },
                })
                assert_conforms_to_writable_contract(r_bad_ref, "bad_ref")
                test.is_false(r_bad_ref.success)
                test.eq(r_bad_ref.error.code, "invalid_request")
                test.eq(r_bad_ref.error.scope, "item")
                test.is_false(r_bad_ref.error.retriable)

                -- 4) allowed_file_keys refusal -> item-scoped invalid_request (zero HTTP)
                local r_allow = comment_sink.write({
                    origin = "auto:figma-review",
                    idempotency_key = "idem-4",
                    sink_op = "upsert",
                    config = { connection_id = "c1" },
                    input = { file_key = FILE_B, message = "Disallowed file" },
                })
                assert_conforms_to_writable_contract(r_allow, "allowed_file_keys")
                test.is_false(r_allow.success)
                test.eq(r_allow.error.code, "invalid_request")
                test.eq(r_allow.error.scope, "item")
                test.is_false(r_allow.error.retriable)
                test.eq(post_calls, 1)

                -- 5) Missing comment_id after 2xx POST -> provider_unavailable retriable=true (UNCERTAIN on at_most_once!)
                omit_id = true
                local r_unc, e_unc = comment_sink.write({
                    origin = "auto:figma-review",
                    idempotency_key = "idem-5",
                    sink_op = "upsert",
                    config = { connection_id = "c1" },
                    input = { file_key = FILE_A, message = "Ambiguous post" },
                })
                test.is_nil(e_unc)
                assert_conforms_to_writable_contract(r_unc, "missing_comment_id")
                test.is_false(r_unc.success)
                test.eq(r_unc.error.code, "provider_unavailable")
                test.is_true(r_unc.error.retriable)
                test.eq(r_unc.error.scope, "provider")

                -- 5b) Pre-send read_only / ACCESS.WRITE PERMISSION_DENIED returns structured DataError
                -- (permission_denied, retriable=false, scope="connection") — NEVER a raw RPC error that strands at_most_once items in UNCERTAIN!
                service._component = mock_component_snapshot({
                    access_token = TEST_PAT,
                    access_mode = "read_only",
                    allowed_file_keys = FILE_A,
                })
                local r_ro, e_ro = comment_sink.write({
                    origin = "auto:figma-review",
                    idempotency_key = "idem-5b",
                    sink_op = "upsert",
                    config = { connection_id = "c1" },
                    input = { file_key = FILE_A, message = "Blocked on read-only" },
                })
                test.is_nil(e_ro)
                assert_conforms_to_writable_contract(r_ro, "read_only_permission_denied")
                test.is_false(r_ro.success)
                test.eq(r_ro.error.code, "permission_denied")
                test.is_false(r_ro.error.retriable)
                test.eq(r_ro.error.scope, "connection")
                service._component = mock_component_snapshot({
                    access_token = TEST_PAT,
                    access_mode = "read_write",
                    allowed_file_keys = FILE_A,
                })

                -- 6) Capacity-scoped errors.RATE_LIMITED passes through as typed RPC error
                local cap_err = errors.new({
                    kind = errors.RATE_LIMITED,
                    retryable = true,
                    message = "connection capacity wait",
                    details = { code = "connection_capacity_wait", scope = "capacity", retry_after_ms = 5000 },
                })
                local _, sink_cap = comment_sink.write({
                    origin = "auto:figma-review",
                    idempotency_key = "idem-6",
                    sink_op = "upsert",
                    config = { connection_id = "c1" },
                    input = { file_key = FILE_A, message = "Rate limited" },
                }, {
                    service = {
                        validate_connection = function() return { allowed_file_keys_set = { [FILE_A] = true } }, nil end,
                        post_comment = function() return nil, cap_err end,
                    },
                })
                test.is_true(errors.is(sink_cap, errors.RATE_LIMITED))
                test.eq(sink_cap:details().scope, "capacity")

                local _, src_cap = pull_core.pull("figma_file_comments", {
                    config = { connection_id = "c1", file_key = FILE_A },
                }, {
                    service = {
                        list_file_comments = function() return nil, cap_err end,
                    },
                })
                test.is_true(errors.is(src_cap, errors.RATE_LIMITED))
                test.eq(src_cap:details().scope, "capacity")
            end)

            api._http = saved_http
            api._wrapped_execute = saved_wrap
            service._component = saved_cmp
            if not ok_run then error(run_err) end
        end)

        test.it("drains mixed undated and dated items with limit=1 without looping or stalling, and paginates large numeric cursors (>= 1e14)", function()
            local saved_http = api._http
            local saved_wrap = api._wrapped_execute
            local saved_cmp = service._component
            api._wrapped_execute = stub_capacity_wrapper(saved_wrap)
            service._component = mock_component_snapshot({
                access_token = TEST_PAT,
                default_team_id = TEAM_ID,
                access_mode = "read_only",
            })

            local BIG_AFTER = "123456789012345"
            api._http = {
                request = function(_m: string, url: string)
                    if url:find("/v1/projects/" .. PROJECT_ID .. "/files", 1, true) then
                        -- 2 undated files + 2 dated files (order intentionally scrambled)
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"name":"Mixed","files":['
                                .. '{"key":"fileDated2","name":"Dated 2","last_modified":"2026-12-29T12:00:00Z"},'
                                .. '{"key":"fileUndatedB","name":"Undated B"},'
                                .. '{"key":"fileDated1","name":"Dated 1","last_modified":"2026-12-29T10:00:00Z"},'
                                .. '{"key":"fileUndatedA","name":"Undated A"}'
                                .. ']}',
                        }, nil
                    elseif url:find("/v1/files/" .. FILE_A .. "/comments", 1, true) then
                        -- 2 undated comments + 2 dated comments
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"comments":['
                                .. '{"id":"cmtDated2","message":"D2","created_at":"2026-12-29T12:00:00Z"},'
                                .. '{"id":"cmtUndatedB","message":"UB"},'
                                .. '{"id":"cmtDated1","message":"D1","created_at":"2026-12-29T10:00:00Z"},'
                                .. '{"id":"cmtUndatedA","message":"UA"}'
                                .. ']}',
                        }, nil
                    elseif url:find("/v1/teams/" .. TEAM_ID .. "/components", 1, true) then
                        if url:find("after=" .. BIG_AFTER, 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"meta":{"components":[{"key":"kBig2","file_key":"' .. FILE_A .. '","name":"Second","updated_at":"2026-12-29T12:00:00Z"}],"cursor":{}}}',
                            }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"meta":{"components":[{"key":"kBig1","file_key":"' .. FILE_A .. '","name":"First","updated_at":"2026-12-29T11:00:00Z"}],"cursor":{"after":123456789012345}}}',
                        }, nil
                    end
                    return { status_code = 404, url = url, body = '{"err":"not found"}' }, nil
                end,
            }

            local ok_run, run_err = pcall(function()
                -- 1) figma_project_files: limit=1 drains all 4 items in 4 polls with zero loops; poll 5 emits 0!
                local f_cursor: any = nil
                local f_seen: { string } = {}
                for step = 1, 4 do
                    local r, e = pull_core.pull("figma_project_files", {
                        config = { connection_id = "c1", project_id = PROJECT_ID },
                        cursor = f_cursor,
                        limit = 1,
                    })
                    test.is_nil(e, "file step " .. tostring(step))
                    test.is_true(r.success, "file step " .. tostring(step))
                    test.eq(#r.items, 1, "file step " .. tostring(step))
                    test.eq(r.has_more, step < 4, "file has_more step " .. tostring(step))
                    f_seen[#f_seen + 1] = r.items[1].payload.file_key
                    f_cursor = r.next_cursor
                end
                test.eq(f_seen[1], "fileUndatedA")
                test.eq(f_seen[2], "fileUndatedB")
                test.eq(f_seen[3], "fileDated1")
                test.eq(f_seen[4], "fileDated2")
                -- Poll 5 (after watermark advanced past dated items) MUST emit 0 (undated items NOT re-emitted!)
                local f_end = pull_core.pull("figma_project_files", {
                    config = { connection_id = "c1", project_id = PROJECT_ID },
                    cursor = f_cursor,
                    limit = 1,
                })
                test.is_true(f_end.success)
                test.eq(#f_end.items, 0)
                test.is_false(f_end.has_more)

                -- 2) figma_file_comments: limit=1 drains all 4 items in 4 polls with zero loops; poll 5 emits 0!
                local c_cursor: any = nil
                local c_seen: { string } = {}
                for step = 1, 4 do
                    local r, e = pull_core.pull("figma_file_comments", {
                        config = { connection_id = "c1", file_key = FILE_A },
                        cursor = c_cursor,
                        limit = 1,
                    })
                    test.is_nil(e, "comment step " .. tostring(step))
                    test.is_true(r.success, "comment step " .. tostring(step))
                    test.eq(#r.items, 1, "comment step " .. tostring(step))
                    test.eq(r.has_more, step < 4, "comment has_more step " .. tostring(step))
                    c_seen[#c_seen + 1] = r.items[1].payload.id
                    c_cursor = r.next_cursor
                end
                test.eq(c_seen[1], "cmtUndatedA")
                test.eq(c_seen[2], "cmtUndatedB")
                test.eq(c_seen[3], "cmtDated1")
                test.eq(c_seen[4], "cmtDated2")
                local c_end = pull_core.pull("figma_file_comments", {
                    config = { connection_id = "c1", file_key = FILE_A },
                    cursor = c_cursor,
                    limit = 1,
                })
                test.is_true(c_end.success)
                test.eq(#c_end.items, 0)
                test.is_false(c_end.has_more)

                -- 3) figma_team_components: large numeric cursor.after = 123456789012345 formats cleanly and paginates page 2!
                local tc1 = pull_core.pull("figma_team_components", { config = { connection_id = "c1" }, limit = 1 })
                test.is_true(tc1.success)
                test.is_true(tc1.has_more)
                test.eq(tc1.next_cursor.after, BIG_AFTER)
                local tc2 = pull_core.pull("figma_team_components", {
                    config = { connection_id = "c1" },
                    cursor = tc1.next_cursor,
                    limit = 1,
                })
                test.is_true(tc2.success)
                test.is_false(tc2.has_more)
                test.eq(#tc2.items, 1)
                test.eq(tc2.items[1].payload.key, "kBig2")
            end)

            api._http = saved_http
            api._wrapped_execute = saved_wrap
            service._component = saved_cmp
            if not ok_run then error(run_err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }

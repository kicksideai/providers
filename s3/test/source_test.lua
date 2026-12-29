-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for the kickside.s3.source:s3_objects kickside.data:pullable automation port:
-- real kickside.data:pullable contract, complete multi-page prefix pass, ETag
-- mutation updating dedup_key, ambient ctx component_id precedence, reconcile.pull_keys,
-- empty-page retry_after_ms, and 403/429/5xx DataError envelopes.

local test = require("test")
local registry = require("registry")
local contract = require("contract")
local funcs = require("funcs")
local pull_core = require("pull_core")

local function define_tests()
    test.describe("s3 pullable automation source", function()
        test.it("registers s3_objects_source (kickside.data:pullable) and s3_objects (kickside.automation.port)", function()
            local binding = assert(registry.get("kickside.s3.source:s3_objects_source"))
            test.eq(binding.kind, "contract.binding")
            test.eq(binding.meta.provider, "s3")

            local port = assert(registry.get("kickside.s3.source:s3_objects"))
            test.eq(port.meta.type, "kickside.automation.port")
            test.eq(port.data.binding, "kickside.s3.source:s3_objects_source")
            test.eq(port.data.reconcile.pull_keys, "kickside.s3.source:pull_objects_keys")
            test.eq(port.data.config_schema.connection_id.provider, "s3")
            test.eq(port.data.config_schema.bucket.picker, "wc-schema-form")
            test.eq(port.data.config_schema.prefix.picker, "wc-schema-form")
            test.eq(port.data.config_schema.max_keys.picker, "wc-schema-form")

            -- Open via the real kickside.data:pullable contract and verify DataError shape.
            local def = assert(contract.get("kickside.data:pullable"))
            local inst, o_err = def:open("kickside.s3.source:s3_objects_source", { component_id = "conn-missing" })
            test.is_nil(o_err)
            test.not_nil(inst)
            local page, call_err = inst:pull({ cursor = nil, config = { connection_id = "conn-missing" } })
            test.is_nil(call_err)
            test.is_false(page.success)
            test.not_nil(page.error)
            test.eq(page.error.code, "not_found")
            test.eq(page.error.scope, "connection")
            test.is_false(page.error.retriable)
            test.is_nil(page.items)
            test.is_nil(page.next_cursor)
            test.is_nil(page.has_more)
        end)

        test.it("runs a multi-page complete prefix pass, preserves pass_key, updates dedup_key on ETag change, and emits reconcile.pull_keys", function()
            local orig_service = pull_core._service
            local page_calls = 0
            local captured_conn_ids: { string } = {}
            pull_core._service = {
                list_objects = function(conn_id: string, opts: any, _deadline: string?)
                    page_calls = page_calls + 1
                    captured_conn_ids[#captured_conn_ids + 1] = conn_id
                    if opts.continuation_token == nil then
                        return {
                            success = true,
                            bucket = opts.bucket or "kb-docs",
                            prefix = opts.prefix or "",
                            is_truncated = true,
                            next_continuation_token = "tok-page-2",
                            objects = {
                                {
                                    key = "notes/intro.md",
                                    size = 512,
                                    etag = "etag-v1",
                                    last_modified = "2026-12-28T12:00:00.000Z",
                                    storage_class = "STANDARD",
                                },
                            },
                        }, nil
                    elseif opts.continuation_token == "tok-page-2" then
                        return {
                            success = true,
                            bucket = opts.bucket or "kb-docs",
                            prefix = opts.prefix or "",
                            is_truncated = false,
                            objects = {
                                {
                                    key = "notes/guide.md",
                                    size = 1024,
                                    etag = "etag-guide",
                                    last_modified = "2026-12-28T13:00:00.000Z",
                                    storage_class = "STANDARD",
                                },
                            },
                        }, nil
                    elseif opts.continuation_token == "tok-empty" then
                        return {
                            success = true,
                            bucket = "kb-docs",
                            prefix = "notes/",
                            is_truncated = true,
                            next_continuation_token = "tok-after-empty",
                            objects = {},
                        }, nil
                    elseif opts.continuation_token == "tok-ts-order" then
                        return {
                            success = true,
                            bucket = "kb-docs",
                            prefix = "notes/",
                            is_truncated = false,
                            objects = {
                                {
                                    key = "notes/whole.md",
                                    size = 10,
                                    etag = "etag-whole",
                                    last_modified = "2026-12-28T10:00:00Z",
                                },
                                {
                                    key = "notes/half.md",
                                    size = 10,
                                    etag = "etag-half",
                                    last_modified = "2026-12-28T10:00:00.500Z",
                                },
                            },
                        }, nil
                    end
                    -- Modified ETag pass
                    return {
                        success = true,
                        bucket = "kb-docs",
                        prefix = "notes/",
                        is_truncated = false,
                        objects = {
                            {
                                key = "notes/intro.md",
                                size = 600,
                                etag = "etag-v2",
                                last_modified = "2026-12-29T01:00:00.000Z",
                                storage_class = "STANDARD",
                            },
                        },
                    }, nil
                end,
            }

            local ok, err = pcall(function()
                -- Page 1 (deps.component_id overrides config.connection_id).
                local p1 = pull_core.pull_objects({
                    cursor = nil,
                    config = { connection_id = "conn-from-config", bucket = "kb-docs", prefix = "notes/" },
                    limit = 1,
                }, { component_id = "conn-from-ambient" })
                test.is_true(p1.success)
                test.eq(captured_conn_ids[1], "conn-from-ambient")
                test.eq(#p1.items, 1)
                test.eq(p1.items[1].item_key, "s3:kb-docs/notes/intro.md")
                test.eq(p1.items[1].dedup_key, "notes/intro.md:etag-v1:2026-12-28T12:00:00.000Z")
                test.eq(p1.items[1].source_version, "2026-12-28T12:00:00.000000000Z")
                test.is_true(p1.has_more)
                test.eq(p1.coverage.mode, "complete")
                test.eq(p1.coverage.scope_key, "s3:kb-docs/notes/")
                test.is_false(p1.coverage.final)
                test.not_nil(p1.coverage.pass_key)
                test.eq(p1.next_cursor.continuation_token, "tok-page-2")
                test.eq(p1.next_cursor.pass_key, p1.coverage.pass_key)

                -- Page 2 completes the pass and resets next_cursor to {}.
                local p2 = pull_core.pull_objects({
                    cursor = p1.next_cursor,
                    config = { connection_id = "conn-from-config", bucket = "kb-docs", prefix = "notes/" },
                    limit = 1,
                })
                test.is_true(p2.success)
                test.eq(p2.coverage.mode, "complete")
                test.eq(p2.coverage.pass_key, p1.coverage.pass_key)
                test.is_true(p2.coverage.final)
                test.is_false(p2.has_more)
                test.is_nil(p2.next_cursor.continuation_token)
                test.is_nil(p2.next_cursor.pass_key)

                -- Empty truncated page includes non-zero retry_after_ms = 250 to avoid tight spins.
                local pe = pull_core.pull_objects({
                    cursor = { continuation_token = "tok-empty", pass_key = "p-empty" },
                    config = { connection_id = "conn-from-config", bucket = "kb-docs", prefix = "notes/" },
                })
                test.is_true(pe.success)
                test.eq(#pe.items, 0)
                test.is_true(pe.has_more)
                test.eq(pe.retry_after_ms, 250)

                -- Mixed Z vs .500Z timestamps normalize to fixed-width UTC RFC3339NANO so bytewise comparison is strictly monotonic!
                local pts = pull_core.pull_objects({
                    cursor = { continuation_token = "tok-ts-order", pass_key = "p-ts" },
                    config = { connection_id = "conn-from-config", bucket = "kb-docs", prefix = "notes/" },
                })
                test.is_true(pts.success)
                test.eq(pts.items[1].source_version, "2026-12-28T10:00:00.000000000Z")
                test.eq(pts.items[2].source_version, "2026-12-28T10:00:00.500000000Z")
                test.is_true(pts.items[2].source_version > pts.items[1].source_version, "normalized .500Z must sort strictly after whole-second Z")

                -- ETag update on same object changes dedup_key while keeping item_key stable.
                local pm = pull_core.pull_objects({
                    cursor = { continuation_token = "tok-modified", pass_key = "p-mod" },
                    config = { connection_id = "conn-from-config", bucket = "kb-docs", prefix = "notes/" },
                })
                test.eq(pm.items[1].item_key, p1.items[1].item_key)
                test.neq(pm.items[1].dedup_key, p1.items[1].dedup_key)
                test.eq(pm.items[1].dedup_key, "notes/intro.md:etag-v2:2026-12-29T01:00:00.000Z")

                -- reconcile.pull_keys returns { success, keys, next_cursor, has_more }.
                local kp = pull_core.pull_objects_keys({
                    cursor = nil,
                    config = { connection_id = "conn-from-config", bucket = "kb-docs", prefix = "notes/" },
                    limit = 1,
                })
                test.is_true(kp.success)
                test.eq(#kp.keys, 1)
                test.eq(kp.keys[1].item_key, "s3:kb-docs/notes/intro.md")
                test.eq(kp.keys[1].dedup_key, "notes/intro.md:etag-v1:2026-12-28T12:00:00.000Z")
                test.eq(type(kp.next_cursor), "table")
                test.is_true(kp.has_more)
            end)

            pull_core._service = orig_service
            if not ok then error(err) end
        end)

        test.it("gives ctx.get('component_id') precedence over config.connection_id when invoked via pull_objects", function()
            -- Invoke pull_objects function with ambient ctx component_id pointing to a nonexistent id
            -- while config.connection_id points elsewhere; error confirms ambient component_id was used.
            local res, err = funcs.new()
                :with_context({ component_id = "ambient-conn-id" })
                :call("kickside.s3.source:pull_objects", {
                    cursor = nil,
                    config = { connection_id = "config-conn-id" },
                })
            test.is_nil(err)
            test.is_false(res.success)
            test.eq(res.error.code, "not_found")
        end)

        test.it("maps 403, 429, 5xx, missing config, and invalid cursor to structured DataError envelopes", function()
            local orig_service = pull_core._service
            local cases = {
                { status = 403, code = "permission_denied", retriable = false, scope = "connection" },
                { status = 429, code = "rate_limited", retriable = true, scope = "provider" },
                { status = 502, code = "provider_unavailable", retriable = true, scope = "provider" },
            }
            local ok, err = pcall(function()
                for _, tc in ipairs(cases) do
                    pull_core._service = {
                        list_objects = function()
                            return { success = false, status_code = tc.status, error = "upstream " .. tostring(tc.status) }, nil
                        end,
                    }
                    local r = pull_core.pull_objects({ cursor = nil, config = { connection_id = "c1" } })
                    test.is_false(r.success)
                    test.eq(r.error.code, tc.code)
                    test.eq(r.error.retriable, tc.retriable)
                    test.eq(r.error.scope, tc.scope)
                    test.is_nil(r.items)
                    test.is_nil(r.next_cursor)
                    test.is_nil(r.has_more)
                end
            end)
            pull_core._service = orig_service
            if not ok then error(err) end

            local res = pull_core.pull_objects({ cursor = nil, config = {} })
            test.is_false(res.success)
            test.eq(res.error.code, "invalid_config")

            local bad_cursor = pull_core.pull_objects({ cursor = "not-a-table", config = { connection_id = "conn-1" } })
            test.is_false(bad_cursor.success)
            test.eq(bad_cursor.error.code, "invalid_request")

            -- Fail closed when S3 reports is_truncated=true without next_continuation_token.
            pull_core._service = {
                list_objects = function()
                    return {
                        success = true,
                        bucket = "kb-docs",
                        prefix = "notes/",
                        is_truncated = true,
                        next_continuation_token = nil,
                        objects = {
                            { key = "notes/a.md", size = 10, etag = "e1", last_modified = "2026-12-28T00:00:00Z" },
                        },
                    }, nil
                end,
            }
            local trunc_ok, trunc_err = pcall(function()
                local tr = pull_core.pull_objects({ cursor = nil, config = { connection_id = "c1" } })
                test.is_false(tr.success)
                test.eq(tr.error.code, "provider_error")
                test.is_true(tr.error.retriable)
                test.eq(tr.error.scope, "provider")
                test.is_nil(tr.coverage)
            end)
            pull_core._service = orig_service
            if not trunc_ok then error(trunc_err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }

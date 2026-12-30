-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive tests for kickside.data:pullable sources (docusign_envelopes,
-- docusign_templates) including multi-page same-second ties, fixed-width UTC
-- RFC3339NANO source_version ordering, reconcile.pull_keys, capacity-scoped
-- RATE_LIMITED passthrough, and kickside.data:writable docusign_envelope sink
-- (operations={upsert:{}}, dest_ref noop, cross-account mismatch, item-scoped
-- domain rejection, and transient provider_unavailable handling).

local test = require("test")
local registry = require("registry")
local pull_core = require("pull_core")
local envelope_sink = require("envelope_sink")

local function define_tests()
    test.describe("docusign pullable sources and writable envelope sink", function()
        test.it("declares pullable ports, reconcile.pull_keys, and writable sink matching binding_validation ABI", function()
            local env_port = assert(registry.get("kickside.docusign.source:docusign_envelopes"))
            test.eq(env_port.meta.type, "kickside.automation.port")
            test.eq(env_port.data.binding, "kickside.docusign.source:envelopes_source")
            test.eq(env_port.data.reconcile.pull_keys, "kickside.docusign.source:pull_envelopes_keys")

            local tpl_port = assert(registry.get("kickside.docusign.source:docusign_templates"))
            test.eq(tpl_port.meta.type, "kickside.automation.port")
            test.eq(tpl_port.data.binding, "kickside.docusign.source:templates_source")
            test.eq(tpl_port.data.reconcile.pull_keys, "kickside.docusign.source:pull_templates_keys")

            local sink_binding = assert(registry.get("kickside.docusign.sink:docusign_envelope_sink"))
            test.eq(sink_binding.meta.delivery, "at_most_once")
            test.eq(sink_binding.meta.input_shape, "record")

            local sink_port = assert(registry.get("kickside.docusign.sink:docusign_envelope"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.eq(sink_port.data.binding, "kickside.docusign.sink:docusign_envelope_sink")
            test.not_nil(sink_port.data.operations.upsert)
            -- Only upsert is declared (matching binding_validation.lua WRITABLE_OPS)
            for k, _ in pairs(sink_port.data.operations) do
                test.eq(k, "upsert")
            end
        end)

        test.it("normalizes timestamps to fixed-width UTC RFC3339NANO for strict bytewise monotonic source_version", function()
            local v1, s1 = pull_core.normalize_timestamp("2026-05-01T10:15:30Z")
            local v2, s2 = pull_core.normalize_timestamp("2026-05-01T10:15:30.5Z")
            local v3, s3 = pull_core.normalize_timestamp("2026-05-01T10:15:30.5000001Z")
            local v4, s4 = pull_core.normalize_timestamp("2026-05-01T12:15:30.6+02:00")
            test.eq(v1, "2026-05-01T10:15:30.000000000Z")
            test.eq(v2, "2026-05-01T10:15:30.500000000Z")
            test.eq(v3, "2026-05-01T10:15:30.500000100Z")
            test.eq(v4, "2026-05-01T10:15:30.600000000Z")
            test.eq(s1, "2026-05-01T10:15:30Z")
            test.eq(s2, "2026-05-01T10:15:30Z")
            test.eq(s3, "2026-05-01T10:15:30Z")
            test.eq(s4, "2026-05-01T10:15:30Z")
            test.is_true(v1 < v2 and v2 < v3 and v3 < v4)
        end)

        test.it("preserves multi-page same-second ties via seen_at_wm and deduplicates cleanly on next poll", function()
            local pages = {
                -- Poll 1, page 1 (start_position = 0): env-a and env-b share exact second 10:00:00Z
                [0] = {
                    success = true,
                    account_id = "acc-1",
                    envelopes = {
                        { envelope_id = "env-a", status = "sent", last_modified_date_time = "2026-05-01T10:00:00.100Z" },
                        { envelope_id = "env-b", status = "sent", last_modified_date_time = "2026-05-01T10:00:00.200Z" },
                    },
                    next_start_position = 2,
                },
                -- Poll 1, page 2 (start_position = 2): env-c STILL in the same second 10:00:00Z!
                [2] = {
                    success = true,
                    account_id = "acc-1",
                    envelopes = {
                        { envelope_id = "env-c", status = "sent", last_modified_date_time = "2026-05-01T10:00:00.300Z" },
                    },
                    next_start_position = nil,
                },
            }

            local stub_svc = {
                list_envelopes = function(_cid, args)
                    return pages[args.start_position or 0], nil
                end,
            }

            local p1, e1 = pull_core.pull_envelopes({
                cursor = nil,
                config = { connection_id = "conn-1", backfill_since = "2026-05-01T00:00:00Z" },
                limit = 2,
            }, nil, { service = stub_svc })
            test.is_nil(e1)
            test.is_true(p1.success)
            test.is_true(p1.has_more)
            test.eq(#p1.items, 2)
            test.eq(p1.items[1].payload.envelope_id, "env-a")
            test.eq(p1.items[2].payload.envelope_id, "env-b")
            test.eq(p1.next_cursor.start_position, 2)

            local p2, e2 = pull_core.pull_envelopes({
                cursor = p1.next_cursor,
                config = { connection_id = "conn-1", backfill_since = "2026-05-01T00:00:00Z" },
                limit = 2,
            }, nil, { service = stub_svc })
            test.is_nil(e2)
            test.is_true(p2.success)
            test.is_false(p2.has_more)
            test.eq(#p2.items, 1)
            test.eq(p2.items[1].payload.envelope_id, "env-c")
            test.eq(p2.next_cursor.wm_sec, "2026-05-01T10:00:00Z")
            test.not_nil(p2.next_cursor.seen_at_wm["env-a"])
            test.not_nil(p2.next_cursor.seen_at_wm["env-b"])
            test.not_nil(p2.next_cursor.seen_at_wm["env-c"])

            -- Poll 2 resumes from wm_sec = 2026-05-01T10:00:00Z:
            -- env-a/env-b/env-c are unchanged (must be skipped!), env-d arrives in same second,
            -- and env-b transitions to completed in the same second (must be emitted!).
            local poll2_svc = {
                list_envelopes = function(_cid, args)
                    test.eq(args.from_date, "2026-05-01T10:00:00Z")
                    return {
                        success = true,
                        account_id = "acc-1",
                        envelopes = {
                            { envelope_id = "env-a", status = "sent", last_modified_date_time = "2026-05-01T10:00:00.100Z" },
                            { envelope_id = "env-b", status = "completed", last_modified_date_time = "2026-05-01T10:00:00.800Z" },
                            { envelope_id = "env-c", status = "sent", last_modified_date_time = "2026-05-01T10:00:00.300Z" },
                            { envelope_id = "env-d", status = "sent", last_modified_date_time = "2026-05-01T10:00:00.900Z" },
                        },
                        next_start_position = nil,
                    }, nil
                end,
            }
            local p3, e3 = pull_core.pull_envelopes({
                cursor = p2.next_cursor,
                config = { connection_id = "conn-1" },
                limit = 10,
            }, nil, { service = poll2_svc })
            test.is_nil(e3)
            test.is_true(p3.success)
            test.eq(#p3.items, 2)
            test.eq(p3.items[1].payload.envelope_id, "env-b")
            test.eq(p3.items[1].payload.status, "completed")
            test.eq(p3.items[2].payload.envelope_id, "env-d")

            -- pull_envelopes_keys projects item_key + dedup_key for reconcile
            local keys_res, k_err = pull_core.pull_envelopes_keys({
                config = { connection_id = "conn-1" },
                limit = 10,
            }, nil, { service = {
                list_envelopes = function(_cid, _args)
                    return {
                        success = true,
                        account_id = "acc-1",
                        envelopes = {
                            { envelope_id = "env-b", status = "completed", last_modified_date_time = "2026-05-01T10:00:00.800Z" },
                            { envelope_id = "env-d", status = "sent", last_modified_date_time = "2026-05-01T10:00:00.900Z" },
                        },
                    }, nil
                end,
            } })
            test.is_nil(k_err)
            test.is_true(keys_res.success)
            test.is_nil(keys_res.items)
            test.eq(#keys_res.keys, 2)
            test.eq(keys_res.keys[1].item_key, "docusign:envelope:acc-1:env-b")
        end)

        test.it("paginates docusign_templates complete passes and passes capacity-scoped RATE_LIMITED through as typed RPC errors", function()
            local tpl_svc = {
                list_templates = function(_cid, args)
                    if (args.start_position or 0) == 0 then
                        return {
                            success = true,
                            account_id = "acc-1",
                            templates = { { template_id = "tpl-1", name = "NDA", last_modified = "2026-05-01T08:00:00Z" } },
                            next_start_position = 1,
                        }, nil
                    end
                    return {
                        success = true,
                        account_id = "acc-1",
                        templates = { { template_id = "tpl-2", name = "MSA", last_modified = "2026-05-02T09:00:00Z" } },
                        next_start_position = nil,
                    }, nil
                end,
            }
            local t1, te1 = pull_core.pull_templates({ cursor = nil, config = { connection_id = "conn-1" }, limit = 1 }, nil, { service = tpl_svc })
            test.is_nil(te1)
            test.is_true(t1.has_more)
            test.eq(t1.coverage.mode, "complete")
            test.is_false(t1.coverage.final)

            local t2, te2 = pull_core.pull_templates({ cursor = t1.next_cursor, config = { connection_id = "conn-1" }, limit = 1 }, nil, { service = tpl_svc })
            test.is_nil(te2)
            test.is_false(t2.has_more)
            test.is_true(t2.coverage.final)
            test.eq(t2.coverage.pass_key, t1.coverage.pass_key)
            test.eq(t2.items[1].source_version, "2026-05-02T09:00:00.000000000Z")

            -- Capacity-scoped RATE_LIMITED must pass through as typed RPC error (nil, err)
            local cap_err = errors.new({
                kind = errors.RATE_LIMITED,
                retryable = true,
                message = "provider capacity",
                details = { code = "provider_capacity", scope = "capacity", retry_after_ms = 5000 },
            })
            local cap_svc = {
                list_envelopes = function() return nil, cap_err end,
                list_templates = function() return nil, cap_err end,
            }
            local r_env, err_env = pull_core.pull_envelopes({ cursor = nil, config = { connection_id = "conn-1" } }, nil, { service = cap_svc })
            test.is_nil(r_env)
            test.is_true(errors.is(err_env, errors.RATE_LIMITED))
            test.eq(err_env:details().scope, "capacity")

            local r_tpl, err_tpl = pull_core.pull_templates({ cursor = nil, config = { connection_id = "conn-1" } }, nil, { service = cap_svc })
            test.is_nil(r_tpl)
            test.is_true(errors.is(err_tpl, errors.RATE_LIMITED))
            test.eq(err_tpl:details().scope, "capacity")

            -- Whitespace-only backfill_since must fail closed with invalid_config
            local ws_bf, ws_bf_err = pull_core.pull_envelopes({
                cursor = nil,
                config = { connection_id = "conn-1", backfill_since = "   " },
            }, nil, { service = cap_svc })
            test.is_nil(ws_bf_err)
            test.is_false(ws_bf.success)
            test.eq(ws_bf.error.code, "invalid_config")
        end)

        test.it("enforces writable sink origin, dest_ref idempotent noop, cross-account mismatch, item-scoped domain rejection, and transient provider_unavailable", function()
            local create_calls = 0
            local stub_svc = {
                validate_connection = function(_cid, _write)
                    return { account_id = "acc-live-1", base_uri = "https://na1.docusign.net" }, nil, nil
                end,
                create_envelope_from_template = function(_cid, args)
                    create_calls = create_calls + 1
                    test.is_true(args.confirm)
                    return {
                        success = true,
                        account_id = "acc-live-1",
                        envelope_id = "env-created-1",
                        status = args.status,
                    }, nil
                end,
            }

            -- 1. Fresh upsert creates draft by default
            local r1, e1 = envelope_sink.write({
                origin = "auto-1",
                identity_key = "deal-100",
                idempotency_key = "idem-100",
                config = { connection_id = "conn-1", template_id = "tpl-nda" },
                input = {
                    template_roles = { { role_name = "Signer 1", name = "Alice", email = "alice@acme.com" } },
                },
            }, { service = stub_svc })
            test.is_nil(e1)
            test.is_true(r1.success)
            test.eq(r1.status, "created")
            test.eq(r1.dest_ref.envelope_id, "env-created-1")
            test.eq(r1.dest_ref.account_id, "acc-live-1")
            test.eq(r1.dest_ref.status, "created")
            test.eq(create_calls, 1)

            -- 2. Re-sync with matching dest_ref returns idempotent noop with ZERO extra creates!
            local r2, e2 = envelope_sink.write({
                origin = "auto-1",
                identity_key = "deal-100",
                idempotency_key = "idem-101",
                dest_ref = r1.dest_ref,
                config = { connection_id = "conn-1", template_id = "tpl-nda" },
                input = {
                    template_roles = { { role_name = "Signer 1", name = "Alice", email = "alice@acme.com" } },
                },
            }, { service = stub_svc })
            test.is_nil(e2)
            test.is_true(r2.success)
            test.eq(r2.status, "noop")
            test.eq(r2.dest_ref.envelope_id, "env-created-1")
            test.eq(create_calls, 1, "idempotent dest_ref noop must NEVER send a duplicate envelope")

            -- 3. Cross-account dest_ref mismatch fails closed with item-scoped invalid_request
            local r3, e3 = envelope_sink.write({
                origin = "auto-1",
                identity_key = "deal-100",
                idempotency_key = "idem-102",
                dest_ref = { envelope_id = "env-created-1", account_id = "acc-DIFFERENT" },
                config = { connection_id = "conn-1" },
                input = { template_roles = {} },
            }, { service = stub_svc })
            test.is_nil(e3)
            test.is_false(r3.success)
            test.eq(r3.error.code, "invalid_request")
            test.eq(r3.error.scope, "item")
            test.is_false(r3.error.retriable)

            -- 4. Malformed dest_ref fails closed with item-scoped invalid_request
            local r4, e4 = envelope_sink.write({
                origin = "auto-1",
                identity_key = "deal-100",
                idempotency_key = "idem-103",
                dest_ref = { envelope_id = "env-only-missing-account" },
                config = { connection_id = "conn-1" },
                input = { template_roles = {} },
            }, { service = stub_svc })
            test.is_nil(e4)
            test.is_false(r4.success)
            test.eq(r4.error.code, "invalid_request")
            test.eq(r4.error.scope, "item")

            -- 5. allowed_recipient_domains rejection maps to item-scoped invalid_request (NOT BLOCKED_ACCESS!)
            local dom_svc = {
                create_envelope_from_template = function()
                    return nil, errors.new({
                        kind = errors.PERMISSION_DENIED,
                        details = { reason = "recipient_domain_not_allowed", domain = "evil.org" },
                        message = "Recipient email domain is not permitted: evil.org",
                    })
                end,
            }
            local r5, e5 = envelope_sink.write({
                origin = "auto-1",
                identity_key = "deal-200",
                idempotency_key = "idem-200",
                config = { connection_id = "conn-1", template_id = "tpl-nda" },
                input = { template_roles = { { role_name = "Signer 1", name = "Eve", email = "eve@evil.org" } } },
            }, { service = dom_svc })
            test.is_nil(e5)
            test.is_false(r5.success)
            test.eq(r5.error.code, "invalid_request")
            test.eq(r5.error.scope, "item")
            test.is_false(r5.error.retriable)

            -- 6. Transient UNAVAILABLE from validate_connection maps to provider_unavailable (scope = provider, retriable = true)
            local unavail_svc = {
                validate_connection = function()
                    return nil, nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "settings temporarily unavailable" })
                end,
            }
            local r6, e6 = envelope_sink.write({
                origin = "auto-1",
                identity_key = "deal-100",
                idempotency_key = "idem-104",
                dest_ref = { envelope_id = "env-created-1", account_id = "acc-live-1" },
                config = { connection_id = "conn-1" },
                input = { template_roles = {} },
            }, { service = unavail_svc })
            test.is_nil(e6)
            test.is_false(r6.success)
            test.eq(r6.error.code, "provider_unavailable")
            test.eq(r6.error.scope, "provider")
            test.is_true(r6.error.retriable)
        end)

        test.it("lists every envelope for reconcile, ignoring filters and ordering by creation", function()
            local seen: any = nil
            local svc = {
                list_envelopes = function(_cid, args)
                    seen = args
                    return {
                        success = true,
                        account_id = "acc-1",
                        envelopes = { { envelope_id = "env-old", status = "completed", last_modified_date_time = "2019-03-01T10:00:00Z" } },
                    }, nil
                end,
            }
            local res, err = pull_core.pull_envelopes_keys({
                config = {
                    connection_id = "conn-1",
                    status = "sent",
                    folder_ids = "inbox",
                    backfill_since = "2026-05-01T00:00:00Z",
                },
            }, nil, { service = svc })
            test.is_nil(err)
            test.eq(seen.from_date, "2000-01-01T00:00:00Z")
            test.eq(seen.order_by, "created")
            test.eq(seen.order, "asc")
            test.is_nil(seen.status)
            test.is_nil(seen.folder_ids)
            test.eq(res.keys[1].item_key, "docusign:envelope:acc-1:env-old")
            test.is_false(res.has_more)
        end)

        test.it("orders the template catalog pass by name", function()
            local seen: any = nil
            local svc = {
                list_templates = function(_cid, args)
                    seen = args
                    return { success = true, account_id = "acc-1", templates = {} }, nil
                end,
            }
            local _, err = pull_core.pull_templates({ config = { connection_id = "conn-1" } }, nil, { service = svc })
            test.is_nil(err)
            test.eq(seen.order_by, "name")
        end)
    end)
end

return { run = test.run_cases(define_tests) }

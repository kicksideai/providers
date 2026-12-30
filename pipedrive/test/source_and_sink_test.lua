-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive tests for Pipedrive pullable sources (pipedrive_deals,
-- pipedrive_persons, pipedrive_organizations with reconcile.pull_keys and
-- bounded non-bricking cursors) and writable deal sink (pipedrive_deal_sink,
-- delivery: at_most_once, pre-send guardrails, strict dest_ref validation, and
-- post-2xx UNCERTAIN mapping).

local test = require("test")
local json = require("json")
local registry = require("registry")
local uuid = require("uuid")
local component = require("component")
local pull_core = require("pull_core")
local deal_sink = require("deal_sink")

local function define_tests()
    test.describe("pipedrive pullable sources and writable deal sink", function()
        test.it("declares 3 pullable sources with reconcile.pull_keys and 1 at_most_once deal sink with upsert", function()
            for _, spec in ipairs({
                { port = "kickside.pipedrive.source:pipedrive_deals", binding = "kickside.pipedrive.source:deals_source", keys = "kickside.pipedrive.source:pull_deals_keys" },
                { port = "kickside.pipedrive.source:pipedrive_persons", binding = "kickside.pipedrive.source:persons_source", keys = "kickside.pipedrive.source:pull_persons_keys" },
                { port = "kickside.pipedrive.source:pipedrive_organizations", binding = "kickside.pipedrive.source:organizations_source", keys = "kickside.pipedrive.source:pull_organizations_keys" },
            }) do
                local port = assert(registry.get(spec.port), spec.port)
                test.eq(port.meta.type, "kickside.automation.port")
                test.eq(port.data.binding, spec.binding)
                test.eq(port.data.reconcile.pull_keys, spec.keys)
                local b = assert(registry.get(spec.binding), spec.binding)
                test.eq(b.meta.provider, "pipedrive")
                test.eq(b.data.contracts[1].contract, "kickside.data:pullable")
            end

            local sink_port = assert(registry.get("kickside.pipedrive.sink:pipedrive_deal"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.eq(sink_port.data.binding, "kickside.pipedrive.sink:pipedrive_deal_sink")
            test.not_nil(sink_port.data.operations.upsert)
            local sink_b = assert(registry.get("kickside.pipedrive.sink:pipedrive_deal_sink"))
            test.eq(sink_b.meta.delivery, "at_most_once")
            test.eq(sink_b.data.contracts[1].contract, "kickside.data:writable")
        end)

        test.it("pulls deals incrementally with cursor pagination, same-second watermark tie tracking, deletes, bounded cursors, and reconcile.pull_keys", function()
            local cid = "conn-pull-1"
            local seen_calls: { any } = {}
            local mock_svc = {
                list_deals = function(_cid: string, args: any, _dl: string?)
                    seen_calls[#seen_calls + 1] = args
                    if args.cursor == "cur-p2" then
                        return {
                            success = true,
                            domain = "acme.pipedrive.com",
                            deals = {
                                { id = 12, title = "Deal 12", value = 500, status = "open", update_time = "2026-04-01T10:00:00Z", is_deleted = false },
                                { id = 13, title = "Deal 13", value = 0, status = "deleted", update_time = "2026-04-01T10:00:05Z", is_deleted = true },
                            },
                            next_cursor = nil,
                            has_more = false,
                        }, nil
                    end
                    return {
                        success = true,
                        domain = "acme.pipedrive.com",
                        deals = {
                            { id = 10, title = "Deal 10", value = 100, status = "open", update_time = "2026-04-01T10:00:00Z", is_deleted = false },
                            { id = 11, title = "Deal 11", value = 200, status = "open", update_time = "2026-04-01T10:00:00Z", is_deleted = false },
                        },
                        next_cursor = "cur-p2",
                        has_more = true,
                    }, nil
                end,
            }

            mock_svc.list_archived_deals = function(_cid: string, args: any, _dl: string?)
                seen_calls[#seen_calls + 1] = args
                return {
                    success = true,
                    domain = "acme.pipedrive.com",
                    deals = { { id = 14, title = "Archived", status = "won", update_time = "2020-01-01T00:00:00Z", is_archived = true, is_deleted = false } },
                    has_more = false,
                }, nil
            end

            -- Page 1
            local r1, e1 = pull_core.pull("deals", { config = { connection_id = cid }, cursor = nil }, { service = mock_svc })
            test.is_nil(e1)
            test.is_true(r1.success)
            test.is_true(r1.has_more)
            test.eq(#r1.items, 2)
            test.eq(r1.items[1].item_key, "pipedrive:acme.pipedrive.com:deal:10")
            test.eq(r1.items[1].source_version, "2026-04-01T10:00:00.000000000Z")
            test.eq(r1.next_cursor.page_cursor, "cur-p2")

            -- Page 2 finishes sweep and records watermark + seen_at_wm
            local r2, e2 = pull_core.pull("deals", { config = { connection_id = cid }, cursor = r1.next_cursor }, { service = mock_svc })
            test.is_nil(e2)
            test.is_true(r2.success)
            test.is_false(r2.has_more)
            test.eq(#r2.items, 2)
            test.eq(r2.items[1].item_key, "pipedrive:acme.pipedrive.com:deal:12")
            test.eq(r2.items[2].op, "delete")
            test.eq(r2.next_cursor.wm_sec, 1775037605)
            test.eq(r2.next_cursor.seen_at_wm["13"], "2026-04-01T10:00:05.000000000Z")

            -- Cursor stays strictly <= 256 KiB
            local enc = assert(json.encode(r2.next_cursor))
            test.is_true(#enc <= 256 * 1024)

            -- Reconcile pull_keys runs clean full-key sweep (updated_since == nil) and excludes deleted Deal 13!
            local k1, ke1 = pull_core.pull_keys("deals", { config = { connection_id = cid }, cursor = nil }, { service = mock_svc })
            test.is_nil(ke1)
            test.is_true(k1.success)
            test.is_true(k1.has_more)
            test.eq(#k1.keys, 2)
            test.is_nil(seen_calls[#seen_calls].updated_since)

            local k2, ke2 = pull_core.pull_keys("deals", { config = { connection_id = cid }, cursor = k1.next_cursor }, { service = mock_svc })
            test.is_nil(ke2)
            test.is_true(k2.success)
            test.is_true(k2.has_more)
            test.eq(#k2.keys, 1)
            test.eq(k2.keys[1].item_key, "pipedrive:acme.pipedrive.com:deal:12")

            -- Archived deals have their own endpoint and belong to the listing.
            local k3, ke3 = pull_core.pull_keys("deals", { config = { connection_id = cid }, cursor = k2.next_cursor }, { service = mock_svc })
            test.is_nil(ke3)
            test.is_false(k3.has_more)
            test.eq(#k3.keys, 1)
            test.eq(k3.keys[1].item_key, "pipedrive:acme.pipedrive.com:deal:14")
        end)

        test.it("lists records for reconcile regardless of source filters and fails on a repeated cursor", function()
            local seen: any = nil
            local mock_svc = {
                list_deals = function(_cid: string, args: any)
                    seen = args
                    return {
                        success = true,
                        domain = "acme.pipedrive.com",
                        deals = { { id = 1, update_time = "2020-01-01T00:00:00Z" } },
                        next_cursor = "same",
                    }, nil
                end,
            }
            local config = {
                connection_id = "c1",
                pipeline_id = 1,
                stage_id = 2,
                status = "open",
                backfill_since = "2026-01-01T00:00:00Z",
            }
            local first = pull_core.pull_keys("deals", { config = config }, { service = mock_svc })
            test.eq(#first.keys, 1)
            test.is_nil(seen.pipeline_id)
            test.is_nil(seen.stage_id)
            test.is_nil(seen.status)
            local stuck = pull_core.pull_keys("deals", { config = config, cursor = first.next_cursor }, { service = mock_svc })
            test.is_false(stuck.success)
            test.eq(stuck.error.code, "provider_error")
        end)

        test.it("pulls persons and organizations and passes capacity RATE_LIMITED through", function()
            local mock_svc = {
                list_persons = function(_cid: string, _args: any)
                    return {
                        success = true,
                        domain = "acme.pipedrive.com",
                        persons = { { id = 50, name = "Chris", update_time = "2026-04-02T08:00:00Z", is_deleted = false } },
                        has_more = false,
                    }, nil
                end,
                list_organizations = function(_cid: string, _args: any)
                    return nil, errors.new({ kind = errors.RATE_LIMITED, message = "429", retryable = true })
                end,
            }

            local rp, ep = pull_core.pull("persons", { config = { connection_id = "c1" } }, { service = mock_svc })
            test.is_nil(ep)
            test.is_true(rp.success)
            test.eq(rp.items[1].item_key, "pipedrive:acme.pipedrive.com:person:50")

            local ro, eo = pull_core.pull("organizations", { config = { connection_id = "c1" } }, { service = mock_svc })
            test.is_nil(ro)
            test.not_nil(eo)
            test.is_true(errors.is(eo, errors.RATE_LIMITED))

            -- Conflicting explicit config.connection_id vs ambient component_id -> permission_denied
            local rc, ec = pull_core.pull("deals", { config = { connection_id = "conn-other" } }, { component_id = "conn-bound", service = mock_svc })
            test.is_nil(ec)
            test.is_false(rc.success)
            test.eq(rc.error.code, "permission_denied")
            test.eq(rc.error.scope, "flow")
            test.is_false(rc.error.retriable)

            local rk, ek = pull_core.pull_keys("deals", { config = { connection_id = "conn-other" } }, { component_id = "conn-bound", service = mock_svc })
            test.is_nil(ek)
            test.is_false(rk.success)
            test.eq(rk.error.code, "permission_denied")
            test.eq(rk.error.scope, "flow")
            test.is_false(rk.error.retriable)
        end)

        test.it("writes deals via pipedrive_deal_sink with pre-send permission_denied, dest_ref parity, and post-2xx UNCERTAIN semantics", function()
            local base_conn = {
                component_id = "c-sink-1",
                domain_key = "acme.pipedrive.com",
                access_mode = "read_write",
                allowed_pipeline_ids = { [2] = true },
                pipeline_allowlist_empty = false,
                max_deal_value = 10000,
            }

            -- 1) Create succeeds and returns Deal dest_ref + RFC3339NANO dest_version
            local mock_create = {
                load_connection = function() return base_conn, nil end,
                create_deal_with_conn = function(_conn, input)
                    return {
                        success = true,
                        domain = "acme.pipedrive.com",
                        deal = { id = 901, title = input.title, value = input.value, pipeline_id = 2, update_time = "2026-04-05T09:00:00Z" },
                    }, nil
                end,
            }
            local r_cr, e_cr = deal_sink.write({
                origin = "sync:flow-1",
                identity_key = "id-901",
                idempotency_key = "idem-901",
                sink_op = "upsert",
                config = { connection_id = "c-sink-1" },
                input = { title = "New SMB Deal", pipeline_id = 2, value = 5000 },
            }, { service = mock_create })
            test.is_nil(e_cr)
            test.is_true(r_cr.success)
            test.eq(r_cr.result, "created")
            test.eq(r_cr.dest_ref.entity, "Deal")
            test.eq(r_cr.dest_ref.domain, "acme.pipedrive.com")
            test.eq(r_cr.dest_ref.id, 901)
            test.eq(r_cr.dest_version, "2026-04-05T09:00:00.000000000Z")

            -- 2) Update with valid dest_ref succeeds
            local mock_update = {
                load_connection = function() return base_conn, nil end,
                update_deal_with_conn = function(_conn, deal_id, input)
                    test.eq(deal_id, 901)
                    return {
                        success = true,
                        domain = "acme.pipedrive.com",
                        deal = { id = 901, title = input.title, value = input.value, pipeline_id = 2, update_time = "2026-04-05T09:30:00Z" },
                    }, nil
                end,
            }
            local r_up, e_up = deal_sink.write({
                origin = "sync:flow-1",
                identity_key = "id-901",
                idempotency_key = "idem-902",
                sink_op = "upsert",
                config = { connection_id = "c-sink-1" },
                dest_ref = { entity = "Deal", domain = "acme.pipedrive.com", id = 901 },
                input = { title = "Updated SMB Deal", value = 6000 },
            }, { service = mock_update })
            test.is_nil(e_up)
            test.is_true(r_up.success)
            test.eq(r_up.result, "updated")

            -- 3) Cross-domain dest_ref fails closed as invalid_request scope="item"
            local r_xd, e_xd = deal_sink.write({
                origin = "sync:flow-1",
                identity_key = "id-901",
                idempotency_key = "idem-903",
                sink_op = "upsert",
                config = { connection_id = "c-sink-1" },
                dest_ref = { entity = "Deal", domain = "other.pipedrive.com", id = 901 },
                input = { title = "Cross Domain" },
            }, { service = mock_update })
            test.is_nil(e_xd)
            test.is_false(r_xd.success)
            test.eq(r_xd.error.code, "invalid_request")
            test.eq(r_xd.error.scope, "item")
            test.is_false(r_xd.error.retriable)

            -- 4) Pre-send read_only / guardrail PERMISSION_DENIED -> permission_denied, retriable=false, scope="connection"
            local mock_ro = {
                load_connection = function()
                    return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Pipedrive connection is configured in read-only mode" })
                end,
            }
            local r_ro, e_ro = deal_sink.write({
                origin = "sync:flow-1",
                identity_key = "id-902",
                idempotency_key = "idem-904",
                sink_op = "upsert",
                config = { connection_id = "c-sink-1" },
                input = { title = "Blocked Deal", pipeline_id = 2, value = 5000 },
            }, { service = mock_ro })
            test.is_nil(e_ro)
            test.is_false(r_ro.success)
            test.eq(r_ro.error.code, "permission_denied")
            test.is_false(r_ro.error.retriable)
            test.eq(r_ro.error.scope, "connection")

            -- Pre-send guardrail (disallowed pipeline or max_deal_value) -> permission_denied, retriable=false, scope="connection"
            local mock_guard = {
                load_connection = function() return base_conn, nil end,
                create_deal_with_conn = function()
                    return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Deal value 50000 exceeds max_deal_value limit of 10000" })
                end,
            }
            local r_gd, e_gd = deal_sink.write({
                origin = "sync:flow-1",
                identity_key = "id-903",
                idempotency_key = "idem-905",
                sink_op = "upsert",
                config = { connection_id = "c-sink-1" },
                input = { title = "Too Big", pipeline_id = 2, value = 50000 },
            }, { service = mock_guard })
            test.is_nil(e_gd)
            test.is_false(r_gd.success)
            test.eq(r_gd.error.code, "permission_denied")
            test.is_false(r_gd.error.retriable)
            test.eq(r_gd.error.scope, "connection")

            -- 5) Post-2xx ambiguous/malformed mutation response -> provider_unavailable (retriable=true, scope="provider") for UNCERTAIN!
            local mock_ambiguous = {
                load_connection = function() return base_conn, nil end,
                create_deal_with_conn = function()
                    return {
                        success = false,
                        status_code = 200,
                        error_code = "invalid_response",
                        error_kind = "invalid_response",
                        error = "Pipedrive returned malformed 2xx JSON response",
                        retryable = false,
                        ambiguous_mutation = true,
                    }, nil
                end,
            }
            local r_amb, e_amb = deal_sink.write({
                origin = "sync:flow-1",
                identity_key = "id-904",
                idempotency_key = "idem-906",
                sink_op = "upsert",
                config = { connection_id = "c-sink-1" },
                input = { title = "Ambiguous Deal", pipeline_id = 2, value = 1000 },
            }, { service = mock_ambiguous })
            test.is_nil(e_amb)
            test.is_false(r_amb.success)
            test.eq(r_amb.error.code, "provider_unavailable")
            test.is_true(r_amb.error.retriable)
            test.eq(r_amb.error.scope, "provider")

            -- 6) Conflicting explicit config.connection_id vs ambient component_id -> permission_denied
            local r_mm, e_mm = deal_sink.write({
                origin = "sync:flow-1",
                identity_key = "id-905",
                idempotency_key = "idem-907",
                sink_op = "upsert",
                config = { connection_id = "conn-other" },
                input = { title = "Mismatch Deal" },
            }, { component_id = "conn-bound", service = mock_create })
            test.is_nil(e_mm)
            test.is_false(r_mm.success)
            test.eq(r_mm.error.code, "permission_denied")
            test.eq(r_mm.error.scope, "flow")
            test.is_false(r_mm.error.retriable)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

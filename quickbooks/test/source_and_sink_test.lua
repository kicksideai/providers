-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive tests for all 4 QuickBooks pullable sources (qbo_invoices,
-- qbo_customers, qbo_payments, qbo_bills), valid QBO v3 SELECT * projection
-- (zero dotted fields in SELECT), second-precision WHERE timestamps,
-- SyncToken-aware source_version/dedup_key monotonicity within the same second,
-- reconcile.pull_keys, capacity-scoped errors.RATE_LIMITED typed RPC pass-through,
-- writable qbo_customer_sink (Active IN (true, false) inactive lookup, fail-closed
-- missing SyncToken, active=false create, live kickside.data:writable contract
-- schema conformance), and binding_validation port conformance.

local test = require("test")
local json = require("json")
local registry = require("registry")
local pull_core = require("pull_core")
local customer_sink = require("customer_sink")
local service = require("service")
local api = require("api")
local capacity_http = require("capacity_http")

local REALM_ID = "1234567890123456"
local TEST_TOKEN = "qbo-source-sink-token-01"

local function stub_capacity()
    return capacity_http.new({
        owner = {
            invoke = function(_cid: any, op: any) return op() end,
            record = function() return true, nil end,
        },
    })
end

local function url_decode(s: string): string
    return (s:gsub("%%(%x%x)", function(hex: string): string
        return string.char(tonumber(hex, 16) :: number)
    end))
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
    local allowed_codes = {}
    for _, c in ipairs(allowed_err.code.enum) do allowed_codes[c] = true end
    local allowed_scopes = {}
    for _, s in ipairs(allowed_err.scope.enum) do allowed_scopes[s] = true end
    local allowed_results = {}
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
    test.describe("quickbooks 4 pullable sources, reconcile, capacity pass-through, and writable sink", function()
        test.it("conforms all 5 automation ports to binding_validation.lua rules", function()
            local allowed_port_keys = {
                binding = true, event = true, operations = true,
                input_schema = true, output_schema = true, config_schema = true, reconcile = true, input_mode = true,
            }
            local allowed_writable_ops = { upsert = true, delete = true, list_keys = true }

            local sources = {
                { port = "qbo_invoices", binding = "qbo_invoices_source", keys = "pull_invoices_keys" },
                { port = "qbo_customers", binding = "qbo_customers_source", keys = "pull_customers_keys" },
                { port = "qbo_payments", binding = "qbo_payments_source", keys = "pull_payments_keys" },
                { port = "qbo_bills", binding = "qbo_bills_source", keys = "pull_bills_keys" },
            }
            for _, s in ipairs(sources) do
                local port = assert(registry.get("kickside.quickbooks.source:" .. s.port), s.port)
                test.eq(port.meta.type, "kickside.automation.port")
                test.is_true(type(port.meta.title) == "string" and #port.meta.title > 0)
                for k, _ in pairs(port.data) do
                    test.is_true(allowed_port_keys[k] == true, s.port .. " unknown port field " .. tostring(k))
                end
                test.eq(port.data.binding, "kickside.quickbooks.source:" .. s.binding)
                test.eq(port.data.reconcile.pull_keys, "kickside.quickbooks.source:" .. s.keys)
                local out_schema = assert(json.decode(port.data.output_schema), s.port)
                test.eq(out_schema.properties.provider.const, "quickbooks")
                test.eq(out_schema.properties.resource.const, s.port)
                test.is_nil(out_schema.properties.items)

                local b = assert(registry.get("kickside.quickbooks.source:" .. s.binding), s.binding)
                test.eq(b.data.contracts[1].contract, "kickside.data:pullable")
                test.eq(b.data.contracts[1].context_required[1], "component_id")
            end

            local sink_binding = assert(registry.get("kickside.quickbooks.sink:qbo_customer_sink"))
            test.eq(sink_binding.meta.delivery, "at_least_once")
            test.eq(sink_binding.meta.input_shape, "record")

            local sink_port = assert(registry.get("kickside.quickbooks.sink:qbo_customer"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.is_true(type(sink_port.meta.title) == "string" and #sink_port.meta.title > 0)
            for k, _ in pairs(sink_port.data) do
                test.is_true(allowed_port_keys[k] == true, "qbo_customer unknown port field " .. tostring(k))
            end
            for op, _ in pairs(sink_port.data.operations) do
                test.is_true(allowed_writable_ops[op] == true, "qbo_customer non-canonical op " .. tostring(op))
            end
            test.is_nil(sink_port.data.reconcile)
            test.not_nil(assert(json.decode(sink_port.data.input_schema)))
            test.not_nil(assert(json.decode(sink_port.data.output_schema)))
        end)

        test.it("uses valid QBO SELECT * (no dotted SELECT), second-precision WHERE timestamps, and SyncToken-aware source_version on same-second updates", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            api._capacity = stub_capacity()
            service._component = mock_component_snapshot({
                realm_id = REALM_ID,
                environment = "production",
                access_token = TEST_TOKEN,
                access_mode = "read_only",
            })

            local seen_queries: { string } = {}
            local inv_page = 0
            api._http = {
                request = function(_m: string, url: string)
                    local raw_q = url:match("[?&]query=([^&]+)")
                    if raw_q then seen_queries[#seen_queries + 1] = url_decode(raw_q) end
                    if url:find("FROM%20Invoice", 1, true) then
                        if url:find("ORDERBY%20Id%20ASC", 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"QueryResponse":{"Invoice":[{"Id":"9","SyncToken":"0","MetaData":{"LastUpdatedTime":"2026-12-29T10:00:00-07:00"}},{"Id":"10","SyncToken":"1","MetaData":{"LastUpdatedTime":"2026-12-29T10:00:00-07:00"}}]}}',
                            }, nil
                        end
                        inv_page = inv_page + 1
                        if inv_page == 1 then
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"QueryResponse":{"Invoice":['
                                    .. '{"Id":"10","SyncToken":"0","DocNumber":"INV-10","TotalAmt":200,"Balance":200,"CustomerRef":{"value":"1","name":"Acme"},"MetaData":{"CreateTime":"2026-12-29T09:00:00-07:00","LastUpdatedTime":"2026-12-29T10:00:00-07:00"}},'
                                    .. '{"Id":"9","SyncToken":"0","DocNumber":"INV-9","TotalAmt":100,"Balance":0,"CustomerRef":{"value":"1","name":"Acme"},"MetaData":{"CreateTime":"2026-12-29T09:00:00-07:00","LastUpdatedTime":"2026-12-29T10:00:00-07:00"}}'
                                    .. ']}}',
                            }, nil
                        else
                            -- Same-second update to Invoice Id=10: SyncToken increments from "0" -> "1" at the EXACT same LastUpdatedTime!
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"QueryResponse":{"Invoice":['
                                    .. '{"Id":"10","SyncToken":"1","DocNumber":"INV-10","TotalAmt":250,"Balance":250,"CustomerRef":{"value":"1","name":"Acme"},"MetaData":{"LastUpdatedTime":"2026-12-29T10:00:00-07:00"}}'
                                    .. ']}}',
                            }, nil
                        end
                    elseif url:find("FROM%20Customer", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Customer":[{"Id":"1","SyncToken":"2","DisplayName":"Acme","Active":true,"MetaData":{"LastUpdatedTime":"2026-12-29T17:00:00Z"}}]}}',
                        }, nil
                    elseif url:find("FROM%20Payment", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Payment":[{"Id":"21","SyncToken":"0","TotalAmt":100,"CustomerRef":{"value":"1"},"MetaData":{"LastUpdatedTime":"2026-12-29T17:00:00Z"}}]}}',
                        }, nil
                    elseif url:find("FROM%20Bill", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Bill":[{"Id":"31","SyncToken":"0","TotalAmt":75,"VendorRef":{"value":"5","name":"OfficeCo"},"MetaData":{"LastUpdatedTime":"2026-12-29T17:00:00Z"}}]}}',
                        }, nil
                    end
                    return { status_code = 200, url = url, body = '{"QueryResponse":{}}' }, nil
                end,
            }

            -- Page 1 with backfill_since carrying fractional nanoseconds -> WHERE must be second-precision!
            local p1, p1_err = pull_core.pull("qbo_invoices", {
                cursor = nil,
                limit = 2,
                config = { connection_id = "c1", backfill_since = "2026-12-29T16:00:00.987654321Z" },
            })
            test.is_nil(p1_err)
            test.is_true(p1.success)
            test.is_true(p1.has_more)
            test.eq(#p1.items, 2)
            test.eq(p1.items[1].item_key, "quickbooks:" .. REALM_ID .. ":qbo_invoices:9")
            test.eq(p1.items[1].source_version, "2026-12-29T17:00:00.000000000Z|0000000000000000")
            test.eq(p1.items[2].item_key, "quickbooks:" .. REALM_ID .. ":qbo_invoices:10")
            test.eq(p1.items[2].source_version, "2026-12-29T17:00:00.000000000Z|0000000000000000")
            test.eq(p1.next_cursor.query_watermark, "2026-12-29T17:00:00.000000000Z")
            test.eq(p1.next_cursor.start_position, 1)
            test.eq(p1.next_cursor.scan_seen_at_max["10"], "0")
            -- Assert second-precision WHERE timestamp (NO .987654321 or .000000000 in WHERE)
            test.is_true(seen_queries[1]:find("WHERE MetaData.LastUpdatedTime >= '2026-12-29T16:00:00Z'", 1, true) ~= nil)

            -- Page 2 continues from the last timestamp read -> emits same-second SyncToken 0 -> 1 update with strictly greater source_version & distinct dedup_key!
            local p2, p2_err = pull_core.pull("qbo_invoices", {
                cursor = p1.next_cursor,
                limit = 5,
                config = { connection_id = "c1" },
            })
            test.is_nil(p2_err)
            test.is_true(p2.success)
            test.is_false(p2.has_more)
            test.eq(#p2.items, 1)
            test.eq(p2.items[1].item_key, "quickbooks:" .. REALM_ID .. ":qbo_invoices:10")
            test.eq(p2.items[1].source_version, "2026-12-29T17:00:00.000000000Z|0000000000000001")
            test.is_true(p1.items[2].source_version < p2.items[1].source_version)
            test.is_true(p1.items[2].dedup_key ~= p2.items[1].dedup_key)
            test.eq(p2.next_cursor.watermark_ts, "2026-12-29T17:00:00.000000000Z")
            test.eq(p2.next_cursor.seen_at_wm["9"], "0")
            test.eq(p2.next_cursor.seen_at_wm["10"], "1")
            test.is_nil(p2.next_cursor.start_position)
            test.is_true(seen_queries[2]:find(">= '2026-12-29T17:00:00Z'", 1, true) ~= nil)
            test.is_true(seen_queries[2]:find("STARTPOSITION 1 MAXRESULTS 5", 1, true) ~= nil)

            -- Poll 3 (incremental poll from finalized cursor) uses second-precision WHERE watermark >= 17:00:00Z!
            local p3, p3_err = pull_core.pull("qbo_invoices", {
                cursor = p2.next_cursor,
                limit = 5,
                config = { connection_id = "c1" },
            })
            test.is_nil(p3_err)
            test.is_true(p3.success)
            test.is_false(p3.has_more)
            test.eq(#p3.items, 0) -- Id=10 SyncToken=1 already in seen_at_wm!
            test.is_true(seen_queries[3]:find("WHERE MetaData.LastUpdatedTime >= '2026-12-29T17:00:00Z'", 1, true) ~= nil)

            -- F3 Regression: Multi-page out-of-order same-second Id ties NEVER drop Id < max_id across pages!
            -- Page 1 (limit=2): (10:00:00Z, Id=1) and (10:00:01Z, Id=5)
            -- Page 2 (limit=2): (10:00:01Z, Id=5 dup) and (10:00:01Z, Id=2 smaller Id!)
            -- Page 3 (limit=2): empty -> finalizes watermark_ts + seen_at_wm = { ["5"]="0", ["2"]="0" }
            -- Poll 4 (incremental): (10:00:01Z, Id=2 ST=0 dup), (10:00:01Z, Id=5 ST=1 updated), (10:00:01Z, Id=1 ST=1 updated)
            local tie_queries: { string } = {}
            local tie_call = 0
            api._http = {
                request = function(_m: string, url: string)
                    local raw_q = url:match("[?&]query=([^&]+)")
                    if raw_q then tie_queries[#tie_queries + 1] = url_decode(raw_q) end
                    tie_call = tie_call + 1
                    if tie_call == 1 then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Invoice":['
                                .. '{"Id":"1","SyncToken":"0","TotalAmt":10,"MetaData":{"LastUpdatedTime":"2026-04-01T10:00:00Z"}},'
                                .. '{"Id":"5","SyncToken":"0","TotalAmt":50,"MetaData":{"LastUpdatedTime":"2026-04-01T10:00:01Z"}}'
                                .. ']}}',
                        }, nil
                    elseif tie_call == 2 then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Invoice":['
                                .. '{"Id":"5","SyncToken":"0","TotalAmt":50,"MetaData":{"LastUpdatedTime":"2026-04-01T10:00:01Z"}},'
                                .. '{"Id":"2","SyncToken":"0","TotalAmt":20,"MetaData":{"LastUpdatedTime":"2026-04-01T10:00:01Z"}}'
                                .. ']}}',
                        }, nil
                    elseif tie_call == 3 then
                        return { status_code = 200, url = url, body = '{"QueryResponse":{}}' }, nil
                    else
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Invoice":['
                                .. '{"Id":"2","SyncToken":"0","TotalAmt":20,"MetaData":{"LastUpdatedTime":"2026-04-01T10:00:01Z"}},'
                                .. '{"Id":"5","SyncToken":"1","TotalAmt":55,"MetaData":{"LastUpdatedTime":"2026-04-01T10:00:01Z"}},'
                                .. '{"Id":"1","SyncToken":"1","TotalAmt":15,"MetaData":{"LastUpdatedTime":"2026-04-01T10:00:01Z"}}'
                                .. ']}}',
                        }, nil
                    end
                end,
            }

            local tp1, te1 = pull_core.pull("qbo_invoices", { cursor = nil, limit = 2, config = { connection_id = "c1" } })
            test.is_nil(te1)
            test.is_true(tp1.success)
            test.is_true(tp1.has_more)
            test.eq(#tp1.items, 2)
            test.eq(tp1.items[1].payload.id, "1")
            test.eq(tp1.items[2].payload.id, "5")
            test.eq(tp1.next_cursor.query_watermark, "2026-04-01T10:00:01.000000000Z")
            test.eq(tp1.next_cursor.start_position, 1)

            local tp2, te2 = pull_core.pull("qbo_invoices", { cursor = tp1.next_cursor, limit = 2, config = { connection_id = "c1" } })
            test.is_nil(te2)
            test.is_true(tp2.success)
            test.is_true(tp2.has_more)
            test.eq(#tp2.items, 1)
            test.eq(tp2.items[1].payload.id, "2") -- Id=2 emitted despite 2 < 5; Id=5 page-shift dup skipped!
            test.eq(tp2.next_cursor.start_position, 3)
            test.is_true(tie_queries[2]:find("STARTPOSITION 1 MAXRESULTS 2", 1, true) ~= nil)

            local tp3, te3 = pull_core.pull("qbo_invoices", { cursor = tp2.next_cursor, limit = 2, config = { connection_id = "c1" } })
            test.is_nil(te3)
            test.is_true(tp3.success)
            test.is_false(tp3.has_more)
            test.eq(#tp3.items, 0)
            test.eq(tp3.next_cursor.watermark_ts, "2026-04-01T10:00:01.000000000Z")
            test.eq(tp3.next_cursor.seen_at_wm["5"], "0")
            test.eq(tp3.next_cursor.seen_at_wm["2"], "0")
            test.is_nil(tp3.next_cursor.start_position)

            local tp4, te4 = pull_core.pull("qbo_invoices", { cursor = tp3.next_cursor, limit = 5, config = { connection_id = "c1" } })
            test.is_nil(te4)
            test.is_true(tp4.success)
            test.is_false(tp4.has_more)
            test.eq(#tp4.items, 2) -- Id=2 (ST=0) skipped; Id=1 (ST=1) & Id=5 (ST=1) both emitted!
            test.eq(tp4.items[1].payload.id, "1")
            test.eq(tp4.items[2].payload.id, "5")
            test.eq(tp4.next_cursor.seen_at_wm["1"], "1")
            test.eq(tp4.next_cursor.seen_at_wm["2"], "0")
            test.eq(tp4.next_cursor.seen_at_wm["5"], "1")

            -- F4: Corrupted mid-scan cursor (start_position > 1 with watermark_ts set but missing query_watermark) fails closed!
            local bad_cur, bad_cur_err = pull_core.pull("qbo_invoices", {
                cursor = {
                    watermark_ts = "2026-04-01T10:00:01.000000000Z",
                    start_position = 3,
                },
                limit = 2,
                config = { connection_id = "c1" },
            })
            test.is_nil(bad_cur_err)
            test.is_false(bad_cur.success)
            test.eq(bad_cur.error.code, "invalid_config")
            test.eq(bad_cur.error.scope, "flow")

            -- Restore invoice/customer/payment/bill mock for reconcile & other 3 sources
            api._http = {
                request = function(_m: string, url: string)
                    local raw_q = url:match("[?&]query=([^&]+)")
                    if raw_q then seen_queries[#seen_queries + 1] = url_decode(raw_q) end
                    if url:find("FROM%20Invoice", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Invoice":[{"Id":"9","SyncToken":"0","MetaData":{"LastUpdatedTime":"2026-12-29T10:00:00-07:00"}},{"Id":"10","SyncToken":"1","MetaData":{"LastUpdatedTime":"2026-12-29T10:00:00-07:00"}}]}}',
                        }, nil
                    elseif url:find("FROM%20Customer", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Customer":[{"Id":"1","SyncToken":"2","DisplayName":"Acme","Active":true,"MetaData":{"LastUpdatedTime":"2026-12-29T17:00:00Z"}}]}}',
                        }, nil
                    elseif url:find("FROM%20Payment", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Payment":[{"Id":"21","SyncToken":"0","TotalAmt":100,"CustomerRef":{"value":"1"},"MetaData":{"LastUpdatedTime":"2026-12-29T17:00:00Z"}}]}}',
                        }, nil
                    elseif url:find("FROM%20Bill", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Bill":[{"Id":"31","SyncToken":"0","TotalAmt":75,"VendorRef":{"value":"5","name":"OfficeCo"},"MetaData":{"LastUpdatedTime":"2026-12-29T17:00:00Z"}}]}}',
                        }, nil
                    end
                    return { status_code = 200, url = url, body = '{"QueryResponse":{}}' }, nil
                end,
            }

            -- Reconcile pull_keys MUST use SELECT * (zero dotted fields in SELECT) and match exact dedup_key!
            local rk, rk_err = pull_core.pull_keys("qbo_invoices", {
                cursor = nil,
                limit = 50,
                config = { connection_id = "c1" },
            })
            test.is_nil(rk_err)
            test.is_true(rk.success)
            local rk_query = seen_queries[#seen_queries]
            test.is_true(rk_query:find("SELECT * FROM Invoice", 1, true) == 1)
            test.is_true(rk_query:find("SELECT Id, SyncToken, MetaData", 1, true) == nil)
            test.eq(rk.keys[1].item_key, p2.items[1].item_key)
            test.eq(rk.keys[1].dedup_key, p2.items[1].dedup_key)
            test.eq(rk.keys[2].item_key, p1.items[1].item_key)
            test.eq(rk.keys[2].dedup_key, p1.items[1].dedup_key)

            -- Remaining 3 pullable sources + reconcile key parity
            for _, src_kind in ipairs({ "qbo_customers", "qbo_payments", "qbo_bills" }) do
                local pr, pe = pull_core.pull(src_kind, { cursor = nil, limit = 10, config = { connection_id = "c1" } })
                test.is_nil(pe, src_kind)
                test.is_true(pr.success, src_kind)
                test.eq(#pr.items, 1, src_kind)
                local kr, ke = pull_core.pull_keys(src_kind, { cursor = nil, limit = 10, config = { connection_id = "c1" } })
                test.is_nil(ke, src_kind .. " keys")
                test.is_true(kr.success, src_kind .. " keys")
                test.eq(kr.keys[1].item_key, pr.items[1].item_key, src_kind .. " key parity")
                test.eq(kr.keys[1].dedup_key, pr.items[1].dedup_key, src_kind .. " dedup parity")
            end

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
        end)

        test.it("passes capacity-scoped errors.RATE_LIMITED through as typed RPC errors for failure_classification", function()
            local saved_cap = api._capacity
            local saved_cmp = service._component
            service._component = mock_component_snapshot({
                realm_id = REALM_ID,
                environment = "production",
                access_token = TEST_TOKEN,
                access_mode = "read_write",
            })

            local cap_err = capacity_http.rate_limit("QuickBooks connection throttled", 4500, 1799999999000)
            api._capacity = capacity_http.new({
                owner = {
                    invoke = function() return nil, cap_err end,
                    record = function() return true, nil end,
                },
            })

            local pull_res, pull_err = pull_core.pull("qbo_invoices", {
                cursor = nil,
                config = { connection_id = "c1" },
            })
            test.is_nil(pull_res)
            test.is_true(errors.is(pull_err, errors.RATE_LIMITED))
            local pdet = (pull_err :: any):details()
            test.eq(pdet.scope, "capacity")
            test.eq(pdet.code, "provider_capacity")
            test.eq(pdet.retry_at_ms, 1799999999000)

            local sink_res, sink_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "Acme" },
                idempotency_key = "idem-cap-1",
            })
            test.is_nil(sink_res)
            test.is_true(errors.is(sink_err, errors.RATE_LIMITED))
            local sdet = (sink_err :: any):details()
            test.eq(sdet.scope, "capacity")
            test.eq(sdet.code, "provider_capacity")

            api._capacity = saved_cap
            service._component = saved_cmp
        end)

        test.it("enforces writable customer sink origin, Active IN (true, false) inactive lookup, fail-closed missing SyncToken, and strict kickside.data:writable conformance", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            api._capacity = stub_capacity()

            local no_orig = customer_sink.write({
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "Acme" },
                idempotency_key = "idem-1",
            })
            test.is_false(no_orig.success)
            assert_conforms_to_writable_contract(no_orig, "missing_origin")

            service._component = mock_component_snapshot({
                realm_id = "BAD",
                access_token = TEST_TOKEN,
                access_mode = "read_write",
            })
            local bad_conn = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = {},
                idempotency_key = "idem-2",
            })
            test.is_false(bad_conn.success)
            test.eq(bad_conn.error.code, "invalid_config")
            test.eq(bad_conn.error.scope, "connection")
            assert_conforms_to_writable_contract(bad_conn, "broken_connection")

            service._component = mock_component_snapshot({
                realm_id = REALM_ID,
                access_token = TEST_TOKEN,
                access_mode = "read_only",
            })
            local _, ro_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "Acme" },
                idempotency_key = "idem-3",
            })
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))

            service._component = mock_component_snapshot({
                realm_id = REALM_ID,
                environment = "production",
                access_token = TEST_TOKEN,
                access_mode = "read_write",
            })

            -- Case A: Fail closed when existing customer lacks SyncToken (NEVER falls through to create_customer!)
            local post_calls = 0
            local lookup_queries: { string } = {}
            api._http = {
                request = function(method: string, url: string)
                    local raw_q = url:match("[?&]query=([^&]+)")
                    if raw_q then lookup_queries[#lookup_queries + 1] = url_decode(raw_q) end
                    if method == "POST" then
                        post_calls = post_calls + 1
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"QueryResponse":{"Customer":[{"Id":"42","DisplayName":"NoSyncToken Co"}]}}',
                    }, nil
                end,
            }
            local no_st_res, no_st_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "NoSyncToken Co" },
                idempotency_key = "idem-nost",
            })
            test.is_nil(no_st_err)
            test.is_false(no_st_res.success)
            test.eq(no_st_res.error.code, "provider_unavailable")
            test.eq(post_calls, 0) -- NEVER created a duplicate!
            assert_conforms_to_writable_contract(no_st_res, "missing_sync_token")
            -- Lookup MUST include Active IN (true, false) to find inactive customers too!
            test.is_true(lookup_queries[1]:find("Active IN (true, false)", 1, true) ~= nil)

            -- F3: Strict dest_ref validation (reject mismatched realm_id, mismatched entity, malformed dest_ref.id — NEVER fall through!)
            local http_before_ref = post_calls
            local bad_realm_res, bad_realm_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "Acme Corp" },
                dest_ref = { realm_id = "9999888877776666", entity = "Customer", id = "42" },
                idempotency_key = "idem-bad-realm",
            })
            test.is_nil(bad_realm_err)
            test.is_false(bad_realm_res.success)
            test.eq(bad_realm_res.error.code, "invalid_request")
            test.eq(bad_realm_res.error.scope, "item")
            assert_conforms_to_writable_contract(bad_realm_res, "dest_ref_bad_realm")

            local bad_ent_res, bad_ent_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "Acme Corp" },
                dest_ref = { realm_id = REALM_ID, entity = "Invoice", id = "42" },
                idempotency_key = "idem-bad-ent",
            })
            test.is_nil(bad_ent_err)
            test.is_false(bad_ent_res.success)
            test.eq(bad_ent_res.error.code, "invalid_request")
            test.eq(bad_ent_res.error.scope, "item")
            assert_conforms_to_writable_contract(bad_ent_res, "dest_ref_bad_entity")

            local bad_id_res, bad_id_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "Acme Corp" },
                dest_ref = { realm_id = REALM_ID, entity = "Customer", id = "not-numeric" },
                idempotency_key = "idem-bad-id",
            })
            test.is_nil(bad_id_err)
            test.is_false(bad_id_res.success)
            test.eq(bad_id_res.error.code, "invalid_request")
            test.eq(bad_id_res.error.scope, "item")
            test.eq(post_calls, http_before_ref)
            assert_conforms_to_writable_contract(bad_id_res, "dest_ref_bad_id")

            -- F4: Transient errors.UNAVAILABLE from validate_connection maps to retriable provider_unavailable
            local unavail_res, unavail_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "Acme Corp" },
                idempotency_key = "idem-unavail",
            }, {
                service = {
                    validate_connection = function()
                        return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "settings store restarting" })
                    end,
                },
            })
            test.is_nil(unavail_err)
            test.is_false(unavail_res.success)
            test.eq(unavail_res.error.code, "provider_unavailable")
            test.eq(unavail_res.error.scope, "provider")
            test.is_true(unavail_res.error.retriable)
            assert_conforms_to_writable_contract(unavail_res, "validate_connection_unavailable")

            -- Case B: Create inactive customer -> Update via dest_ref -> Update via DisplayName lookup
            local created_once = false
            local last_post_body: any = nil
            api._http = {
                request = function(method: string, url: string, opts: any)
                    if method == "GET" and url:find("FROM%20Customer", 1, true) then
                        if not created_once then
                            return { status_code = 200, url = url, body = '{"QueryResponse":{}}' }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"QueryResponse":{"Customer":[{"Id":"42","SyncToken":"1","DisplayName":"Acme Corp","Active":false,"MetaData":{"LastUpdatedTime":"2026-12-29T18:00:00Z"}}]}}',
                        }, nil
                    elseif method == "GET" and url:find("/customer/42", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"Customer":{"Id":"42","SyncToken":"0","DisplayName":"Acme Corp","Active":false,"MetaData":{"LastUpdatedTime":"2026-12-29T17:00:00Z"}}}',
                        }, nil
                    elseif method == "POST" and url:find("/customer", 1, true) then
                        last_post_body = json.decode(opts.body)
                        if last_post_body.Id == "42" then
                            local next_st = tostring((tonumber(last_post_body.SyncToken) or 0) + 1)
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"Customer":{"Id":"42","SyncToken":"' .. next_st .. '","DisplayName":"Acme Corp","Active":true,"MetaData":{"LastUpdatedTime":"2026-12-29T19:00:00Z"}}}',
                            }, nil
                        end
                        created_once = true
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"Customer":{"Id":"42","SyncToken":"0","DisplayName":"Acme Corp","Active":false,"MetaData":{"LastUpdatedTime":"2026-12-29T17:00:00Z"}}}',
                        }, nil
                    end
                    return { status_code = 404, url = url, body = '{}' }, nil
                end,
            }

            local c_res, c_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "Acme Corp", email = "ap@acme.example", active = false },
                idempotency_key = "idem-4",
            })
            test.is_nil(c_err)
            test.is_true(c_res.success)
            test.eq(c_res.result, "created")
            test.is_false(last_post_body.Active)
            test.eq(c_res.dest_version, "2026-12-29T17:00:00.000000000Z|0000000000000000")
            assert_conforms_to_writable_contract(c_res, "create_success")

            local u1_res, u1_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { display_name = "Acme Corp", phone = "555-0199", active = true },
                dest_ref = c_res.dest_ref,
                idempotency_key = "idem-5",
            })
            test.is_nil(u1_err)
            test.is_true(u1_res.success)
            test.eq(u1_res.result, "updated")
            test.eq(u1_res.dest_version, "2026-12-29T19:00:00.000000000Z|0000000000000001")
            assert_conforms_to_writable_contract(u1_res, "update_by_dest_ref")

            local u2_res, u2_err = customer_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { record = { display_name = "Acme Corp", notes = "Reactivated" } },
                idempotency_key = "idem-6",
            })
            test.is_nil(u2_err)
            test.is_true(u2_res.success)
            test.eq(u2_res.result, "updated")
            assert_conforms_to_writable_contract(u2_res, "update_by_display_name")

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
        end)

        local function with_company(access_mode: string, handler: (string, string, any) -> (any?, error?), fn: () -> ())
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            api._capacity = stub_capacity()
            service._component = mock_component_snapshot({
                realm_id = REALM_ID,
                environment = "production",
                access_token = TEST_TOKEN,
                access_mode = access_mode,
            })
            api._http = { request = handler }
            local ok, err = pcall(fn)
            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            if not ok then error(err) end
        end

        test.it("includes inactive customers in the delta and the reconcile listing", function()
            local queries: { string } = {}
            with_company("read_only", function(_method: string, url: string)
                queries[#queries + 1] = url_decode(assert(url:match("[?&]query=([^&]+)")))
                return { status_code = 200, url = url, body = '{"QueryResponse":{}}' }, nil
            end, function()
                assert(pull_core.pull("qbo_customers", { config = { connection_id = "c1" } }))
                assert(pull_core.pull_keys("qbo_customers", { config = { connection_id = "c1" } }))
            end)
            test.eq(#queries, 2)
            for _, q in ipairs(queries) do
                test.is_true(q:find("Active IN (true, false)", 1, true) ~= nil, q)
            end
        end)

        test.it("lists records older than backfill_since for reconcile", function()
            local queries: { string } = {}
            with_company("read_only", function(_method: string, url: string)
                queries[#queries + 1] = url_decode(assert(url:match("[?&]query=([^&]+)")))
                return { status_code = 200, url = url, body = '{"QueryResponse":{}}' }, nil
            end, function()
                assert(pull_core.pull_keys("qbo_invoices", { config = { connection_id = "c1", backfill_since = "2026-01-01T00:00:00Z" } }))
            end)
            test.is_nil((queries[1]:find("WHERE", 1, true)), queries[1])
        end)

        test.it("reads every row when a row changes between delta pages", function()
            local rows: { { id: string, at: string } } = {}
            for i = 1, 5 do rows[i] = { id = tostring(i), at = "2026-03-01T10:00:0" .. tostring(i) .. "Z" } end
            with_company("read_only", function(_method: string, url: string)
                local q = url_decode(assert(url:match("[?&]query=([^&]+)")))
                local bound = q:match("LastUpdatedTime >= '([^']+)'") or ""
                local start = tonumber(q:match("STARTPOSITION (%d+)")) :: number
                local max = tonumber(q:match("MAXRESULTS (%d+)")) :: number
                local window: { any } = {}
                for _, row in ipairs(rows) do
                    if row.at >= bound then
                        window[#window + 1] = { Id = row.id, SyncToken = "0", MetaData = { LastUpdatedTime = row.at } }
                    end
                end
                table.sort(window, function(a: any, b: any): boolean return a.MetaData.LastUpdatedTime < b.MetaData.LastUpdatedTime end)
                local page: { any } = {}
                for i = start, math.min(#window, start + max - 1) do page[#page + 1] = window[i] end
                local body = #page > 0 and { QueryResponse = { Invoice = page } } or { QueryResponse = {} }
                return { status_code = 200, url = url, body = json.encode(body) }, nil
            end, function()
                local seen: { [string]: boolean } = {}
                local cursor: any = nil
                local pages = 0
                repeat
                    local page = assert(pull_core.pull("qbo_invoices", { cursor = cursor, limit = 2, config = { connection_id = "c1" } }))
                    test.is_true(page.success)
                    for _, item in ipairs(page.items) do seen[item.item_key] = true end
                    cursor = page.next_cursor
                    pages = pages + 1
                    if pages == 1 then rows[1].at = "2026-03-01T10:00:09Z" end
                until page.has_more ~= true or pages > 20
                for i = 1, 5 do
                    test.is_true(seen["quickbooks:" .. REALM_ID .. ":qbo_invoices:" .. tostring(i)] == true, "missing row " .. tostring(i))
                end
            end)
        end)

        test.it("reports an unanswered invoice or payment write as not retryable", function()
            local reply: any = nil
            with_company("read_write", function(_method: string, url: string)
                if reply then
                    return { status_code = reply.status_code, url = url, body = reply.body }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "connection reset" })
            end, function()
                local writes = {
                    function() return service.create_invoice("c1", { customer_id = "10", lines = { { amount = 100 } }, confirm = true }) end,
                    function() return service.record_payment("c1", { customer_id = "10", total_amt = 100, confirm = true }) end,
                }
                for _, write in ipairs(writes) do
                    reply = nil
                    local _, err = write()
                    test.not_nil(err)
                    test.is_false((err :: any):retryable())
                    for _, answer in ipairs({
                        { status_code = 503, body = "unavailable" },
                        { status_code = 200, body = "" },
                        { status_code = 200, body = "{}" },
                    }) do
                        reply = answer
                        local res = assert(write())
                        test.is_false(res.success)
                        test.is_false(res.retryable)
                    end
                end
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

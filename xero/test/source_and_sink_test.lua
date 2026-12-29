-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pullable sources (xero_invoices, xero_contacts, xero_payments) and writable
-- contact sink (xero_contact) tests:
--   * Xero /Date(...)/ and ISO-8601 fixed-width UTC RFC3339NANO source_version
--   * Multi-page same-second ties with unordered UUIDs (ZERO dropped items)
--   * If-Modified-Since header + reconcile.pull_keys
--   * Capacity-scoped errors.RATE_LIMITED passed through as typed RPC error
--   * Writable sink origin enforcement, create/update, cross-tenant & malformed
--     dest_ref fail-closed as invalid_request scope="item", and UNAVAILABLE
--     connection validation mapped to provider_unavailable scope="provider"

local test = require("test")
local registry = require("registry")
local uuid = require("uuid")
local component = require("component")
local api = require("api")
local service = require("service")
local pull_core = require("pull_core")
local contact_sink = require("contact_sink")

local TENANT_A = "11111111-1111-4111-8111-111111111111"
local TENANT_B = "22222222-2222-4222-8222-222222222222"
local CONTACT_1 = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

local function define_tests()
    test.describe("xero pullable sources and writable contact sink", function()
        test.it("registers 3 pullable automation ports and 1 writable contact port with valid schemas", function()
            for _, port_id in ipairs({
                "kickside.xero.source:xero_invoices",
                "kickside.xero.source:xero_contacts",
                "kickside.xero.source:xero_payments",
            }) do
                local p = assert(registry.get(port_id), port_id)
                test.eq(p.meta.type, "kickside.automation.port")
                test.not_nil(p.data.reconcile.pull_keys)
                test.not_nil(p.data.output_schema)
            end

            local sink_binding = assert(registry.get("kickside.xero.sink:xero_contact_sink"))
            test.eq(sink_binding.meta.delivery, "at_least_once")
            test.eq(sink_binding.meta.input_shape, "record")

            local sink_port = assert(registry.get("kickside.xero.sink:xero_contact"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.not_nil(sink_port.data.operations.upsert)
            test.is_nil(sink_port.data.operations.delete)
            test.not_nil(sink_port.data.input_schema)
        end)

        test.it("preserves ALL same-second ties across multiple pages regardless of UUID ordering and emits same-second ms updates", function()
            -- Page 1 has 100 items at wm_sec = 1700000100 (UUIDs starting with ffff... / 5555...),
            -- Page 2 has an item with lexicographically SMALLER UUID ("00000000-...") at the EXACT SAME second!
            local page1_rows: { any } = {}
            for i = 1, 100 do
                page1_rows[i] = {
                    invoice_id = string.format("55555555-5555-4555-8555-%012d", i),
                    status = "AUTHORISED",
                    total = 100 + i,
                    updated_date_raw = "/Date(1700000100100+0000)/",
                    updated_date_utc = "2023-11-14T22:15:00.100000000Z",
                }
            end
            local page2_rows = {
                {
                    invoice_id = "00000000-0000-4000-8000-000000000001",
                    status = "AUTHORISED",
                    total = 250,
                    updated_date_raw = "/Date(1700000100050+0000)/",
                    updated_date_utc = "2023-11-14T22:15:00.050000000Z",
                },
            }

            local seen_since_headers: { any } = {}
            local list_calls = 0
            local sweep_round = 1
            local mock_svc = {
                list_invoices = function(_cid: string, args: any)
                    list_calls = list_calls + 1
                    seen_since_headers[list_calls] = args.modified_since or false
                    if sweep_round == 1 then
                        if args.page == 1 then
                            return { success = true, tenant_id = TENANT_A, invoices = page1_rows, has_more = true }, nil
                        end
                        return { success = true, tenant_id = TENANT_A, invoices = page2_rows, has_more = false }, nil
                    end
                    -- Round 2: same 100 items on page 1, PLUS item #1 updated at higher ms (.500) in the SAME second,
                    -- PLUS a brand-new same-second tie with smaller UUID on page 2!
                    if args.page == 1 then
                        local r2_p1: { any } = {}
                        for i = 1, 100 do
                            local raw_ts = (i == 1) and "/Date(1700000100500+0000)/" or "/Date(1700000100100+0000)/"
                            r2_p1[i] = {
                                invoice_id = string.format("55555555-5555-4555-8555-%012d", i),
                                status = "PAID",
                                total = 100 + i,
                                updated_date_raw = raw_ts,
                            }
                        end
                        return { success = true, tenant_id = TENANT_A, invoices = r2_p1, has_more = true }, nil
                    end
                    return {
                        success = true,
                        tenant_id = TENANT_A,
                        invoices = {
                            {
                                invoice_id = "00000000-0000-4000-8000-000000000001",
                                status = "AUTHORISED",
                                total = 250,
                                updated_date_raw = "/Date(1700000100050+0000)/",
                            },
                            {
                                invoice_id = "00000000-0000-4000-8000-000000000002",
                                status = "DRAFT",
                                total = 99,
                                updated_date_raw = "/Date(1700000100020+0000)/",
                            },
                        },
                        has_more = false,
                    }, nil
                end,
            }

            local cid = uuid.v4()
            local r1_p1, e1 = pull_core.pull("invoices", { cursor = nil, config = {} }, { service = mock_svc, component_id = cid })
            test.is_nil(e1)
            test.is_true(r1_p1.success)
            test.eq(#r1_p1.items, 100)
            test.is_true(r1_p1.has_more)
            test.eq(r1_p1.items[1].source_version, "2023-11-14T22:15:00.100000000Z")

            local r1_p2, e2 = pull_core.pull("invoices", { cursor = r1_p1.next_cursor, config = {} }, { service = mock_svc, component_id = cid })
            test.is_nil(e2)
            test.is_true(r1_p2.success)
            test.eq(#r1_p2.items, 1)
            test.is_false(r1_p2.has_more)
            test.eq(r1_p2.items[1].payload.invoice_id, "00000000-0000-4000-8000-000000000001")
            test.eq(r1_p2.next_cursor.wm_sec, 1700000100)
            test.not_nil(r1_p2.next_cursor.seen_at_wm["00000000-0000-4000-8000-000000000001"])

            -- Round 2: sends If-Modified-Since for wm_sec = 1700000100, skips 99 unchanged items,
            -- emits the 1 updated item (.500 > .100) on page 1 and the new smaller-UUID tie on page 2!
            sweep_round = 2
            local r2_p1, e3 = pull_core.pull("invoices", { cursor = r1_p2.next_cursor, config = {} }, { service = mock_svc, component_id = cid })
            test.is_nil(e3)
            test.is_true(r2_p1.success)
            test.eq(seen_since_headers[3], "2023-11-14T22:15:00Z")
            test.eq(#r2_p1.items, 1)
            test.eq(r2_p1.items[1].source_version, "2023-11-14T22:15:00.500000000Z")
            test.is_true(r2_p1.has_more)

            local r2_p2, e4 = pull_core.pull("invoices", { cursor = r2_p1.next_cursor, config = {} }, { service = mock_svc, component_id = cid })
            test.is_nil(e4)
            test.is_true(r2_p2.success)
            test.is_false(r2_p2.has_more)
            test.eq(#r2_p2.items, 1)
            test.eq(r2_p2.items[1].payload.invoice_id, "00000000-0000-4000-8000-000000000002")
        end)

        test.it("passes capacity-scoped errors.RATE_LIMITED through as typed RPC error and supports pull_keys on contacts and payments", function()
            local rl_err = errors.new({
                kind = errors.RATE_LIMITED,
                retryable = true,
                message = "provider capacity unavailable",
                details = { code = "provider_capacity", scope = "capacity", retry_after_ms = 5000, retry_at_ms = 1700000005000 },
            })
            local rl_svc = {
                list_payments = function() return nil, rl_err end,
            }
            local res, err = pull_core.pull("payments", { cursor = nil, config = {} }, { service = rl_svc, component_id = uuid.v4() })
            test.is_nil(res)
            test.not_nil(err)
            test.is_true(errors.is(err, errors.RATE_LIMITED))
            test.eq((err :: any):details().scope, "capacity")

            -- pull_keys on contacts
            local ct_svc = {
                list_contacts = function()
                    return {
                        success = true,
                        tenant_id = TENANT_A,
                        contacts = {
                            { contact_id = CONTACT_1, name = "Acme", updated_date_raw = "2026-01-01T00:00:00Z" },
                        },
                        has_more = false,
                    }, nil
                end,
            }
            local k_res, k_err = pull_core.pull_keys("contacts", { cursor = nil, config = {} }, { service = ct_svc, component_id = uuid.v4() })
            test.is_nil(k_err)
            test.is_true(k_res.success)
            test.is_nil(k_res.items)
            test.eq(#k_res.keys, 1)
            test.eq(k_res.keys[1].item_key, "xero:" .. TENANT_A .. ":contact:" .. CONTACT_1)
        end)

        test.it("excludes DELETED invoices and payments from reconcile pull_keys and never leaks delta watermark state", function()
            local inv_modified_since: any = "unset"
            local pay_modified_since: any = "unset"
            local inv_live_id = "11111111-2222-4333-8444-555555555551"
            local inv_del_id = "11111111-2222-4333-8444-555555555552"
            local pay_live_id = "66666666-7777-4888-8999-aaaaaaaaaaa1"
            local pay_del_id = "66666666-7777-4888-8999-aaaaaaaaaaa2"

            local mock_svc = {
                list_invoices = function(_cid: string, args: any)
                    inv_modified_since = args.modified_since
                    return {
                        success = true,
                        tenant_id = TENANT_A,
                        invoices = {
                            { invoice_id = inv_live_id, status = "AUTHORISED", updated_date_raw = "/Date(1700000100000+0000)/" },
                            { invoice_id = inv_del_id, status = "DELETED", updated_date_raw = "/Date(1700000200000+0000)/" },
                        },
                        has_more = false,
                    }, nil
                end,
                list_payments = function(_cid: string, args: any)
                    pay_modified_since = args.modified_since
                    return {
                        success = true,
                        tenant_id = TENANT_A,
                        payments = {
                            { payment_id = pay_live_id, status = "AUTHORISED", updated_date_raw = "/Date(1700000100000+0000)/" },
                            { payment_id = pay_del_id, status = "DELETED", updated_date_raw = "/Date(1700000200000+0000)/" },
                        },
                        has_more = false,
                    }, nil
                end,
            }

            local cid = uuid.v4()
            local inv_res, inv_err = pull_core.pull_keys("invoices", {
                cursor = { wm_sec = 1700000050 },
                config = {},
            }, { service = mock_svc, component_id = cid })
            test.is_nil(inv_err)
            test.is_true(inv_res.success)
            test.is_nil(inv_modified_since)
            test.is_nil(inv_res.next_cursor.wm_sec)
            test.eq(#inv_res.keys, 1)
            test.eq(inv_res.keys[1].item_key, "xero:" .. TENANT_A .. ":invoice:" .. inv_live_id)

            local pay_res, pay_err = pull_core.pull_keys("payments", {
                cursor = { wm_sec = 1700000050 },
                config = {},
            }, { service = mock_svc, component_id = cid })
            test.is_nil(pay_err)
            test.is_true(pay_res.success)
            test.is_nil(pay_modified_since)
            test.is_nil(pay_res.next_cursor.wm_sec)
            test.eq(#pay_res.keys, 1)
            test.eq(pay_res.keys[1].item_key, "xero:" .. TENANT_A .. ":payment:" .. pay_live_id)
        end)

        test.it("enforces writable_sink.origin, strict cross-tenant/malformed dest_ref refusal, and UNAVAILABLE -> provider_unavailable mapping", function()
            local http_calls = 0
            local get_where_seen: string? = nil
            local get_include_archived_seen: string? = nil
            local last_posted_contact_number: string? = nil
            local existing_by_number: { [string]: { id: string, status: string } } = {}
            local mock_svc = {
                load_and_resolve = function()
                    return { component_id = uuid.v4(), tenant_id = TENANT_A, access_mode = "read_write" }, nil, nil
                end,
            }
            local mock_api = {
                get = function(_conn: any, _path: string, params: any)
                    get_where_seen = type(params) == "table" and (params :: any).where or nil
                    get_include_archived_seen = type(params) == "table" and (params :: any).includeArchived or nil
                    local matched: { any } = {}
                    for cn, rec in pairs(existing_by_number) do
                        if get_where_seen and get_where_seen:find('"' .. cn .. '"', 1, true) then
                            matched[#matched + 1] = {
                                ContactID = rec.id,
                                ContactNumber = cn,
                                ContactStatus = rec.status,
                                Name = "Old Name",
                            }
                        end
                    end
                    return {
                        success = true,
                        status_code = 200,
                        data = { Contacts = matched },
                    }, nil
                end,
                post = function(_conn: any, _path: string, body: any)
                    http_calls = http_calls + 1
                    local sent = body.Contacts[1]
                    local out_id = sent.ContactID or CONTACT_1
                    if type(sent.ContactNumber) == "string" and sent.ContactNumber ~= "" then
                        last_posted_contact_number = sent.ContactNumber
                        existing_by_number[sent.ContactNumber] = { id = out_id, status = "ACTIVE" }
                    end
                    return {
                        success = true,
                        status_code = 200,
                        data = {
                            Contacts = {
                                {
                                    ContactID = out_id,
                                    Name = sent.Name,
                                    UpdatedDateUTC = "/Date(1700000200250+0000)/",
                                },
                            },
                        },
                    }, nil
                end,
            }
            local deps = { service = mock_svc, api = mock_api, component_id = uuid.v4() }

            -- 1) Missing origin or automation_ref mismatch rejected
            local r_no_origin = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme" },
                idempotency_key = "idem-1",
                origin = "",
            }, deps))
            test.is_false(r_no_origin.success)
            test.eq(r_no_origin.error.code, "invalid_request")
            test.eq(http_calls, 0)

            local r_bad_ref = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme" },
                idempotency_key = "idem-1",
                origin = "auto-1",
                automation_ref = { kind = "automation", id = "auto-2", revision = 1 },
            }, deps))
            test.is_false(r_bad_ref.success)
            test.eq(r_bad_ref.error.code, "invalid_request")
            test.eq(http_calls, 0)

            -- 2) Cross-tenant dest_ref MUST fail closed as invalid_request scope="item" with 0 HTTP calls!
            local r_xtenant = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme" },
                idempotency_key = "idem-2",
                origin = "auto-1",
                dest_ref = { entity = "Contact", tenant_id = TENANT_B, id = CONTACT_1 },
            }, deps))
            test.is_false(r_xtenant.success)
            test.eq(r_xtenant.error.code, "invalid_request")
            test.eq(r_xtenant.error.scope, "item")
            test.is_false(r_xtenant.error.retriable)
            test.eq(http_calls, 0)

            -- 3) Wrong dest_ref.entity and malformed dest_ref.id fail closed with 0 HTTP calls!
            local r_bad_ent = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme" },
                idempotency_key = "idem-3",
                origin = "auto-1",
                dest_ref = { entity = "Invoice", tenant_id = TENANT_A, id = CONTACT_1 },
            }, deps))
            test.is_false(r_bad_ent.success)
            test.eq(r_bad_ent.error.code, "invalid_request")
            test.eq(r_bad_ent.error.scope, "item")
            test.eq(http_calls, 0)

            local r_bad_id = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme" },
                idempotency_key = "idem-4",
                origin = "auto-1",
                dest_ref = { entity = "Contact", tenant_id = TENANT_A, id = "not-a-uuid" },
            }, deps))
            test.is_false(r_bad_id.success)
            test.eq(r_bad_id.error.code, "invalid_request")
            test.eq(r_bad_id.error.scope, "item")
            test.eq(http_calls, 0)

            -- 4) Create (no dest_ref) -> created + tenant-scoped dest_ref + RFC3339NANO dest_version
            local r_create = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme Corp", email_address = "billing@acme.test" },
                idempotency_key = "idem-5",
                identity_key = "crm-cust-42",
                origin = "auto-1",
            }, deps))
            test.is_true(r_create.success)
            test.eq(r_create.result, "created")
            test.eq(r_create.dest_ref.entity, "Contact")
            test.eq(r_create.dest_ref.tenant_id, TENANT_A)
            test.eq(r_create.dest_ref.id, CONTACT_1)
            test.eq(r_create.dest_version, "2023-11-14T22:16:40.250000000Z")
            test.eq(http_calls, 1)

            -- 5) Update (valid matching dest_ref) -> updated
            local r_update = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme Corp LLC" },
                idempotency_key = "idem-6",
                origin = "auto-1",
                dest_ref = { entity = "Contact", tenant_id = TENANT_A, id = CONTACT_1 },
            }, deps))
            test.is_true(r_update.success)
            test.eq(r_update.result, "updated")
            test.eq(http_calls, 2)

            -- 5b) Retry without dest_ref after contact was renamed: ContactNumber lookup finds
            -- existing CONTACT_1 via GET /Contacts?where=ContactNumber=="crm-cust-42" and updates
            -- in place instead of creating a duplicate!
            local r_retry_renamed = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme Renamed Corp" },
                idempotency_key = "idem-6b",
                identity_key = "crm-cust-42",
                origin = "auto-1",
            }, deps))
            test.is_true(r_retry_renamed.success)
            test.eq(r_retry_renamed.result, "updated")
            test.eq(r_retry_renamed.dest_ref.id, CONTACT_1)
            test.eq(get_where_seen, 'ContactNumber=="crm-cust-42"')
            test.eq(get_include_archived_seen, "true")
            test.eq(http_calls, 3)

            -- 5c) Realistic 115+-char KickSide identity.lua length-prefixed 4-tuple identity_key:
            -- deterministically derives a 35-char SHA-256 ContactNumber (<= 50 chars) and deduplicates on retry!
            local long_identity_key = "36:019c1111-2222-7333-8444-555555555555|25:kickside.hubspot:contacts|26:kickside.xero:xero_contact|24:hubspot:contact:98765432"
            test.is_true(#long_identity_key > 115)
            local r_long_create = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Long Identity Corp" },
                idempotency_key = "idem-long-1",
                identity_key = long_identity_key,
                origin = "auto-1",
            }, deps))
            test.is_true(r_long_create.success)
            test.eq(r_long_create.result, "created")
            local derived_cn = last_posted_contact_number
            test.not_nil(derived_cn)
            test.eq(#(derived_cn :: string), 35)
            test.is_true((derived_cn :: string):match("^ks%-[0-9a-f]+$") ~= nil)
            test.eq(http_calls, 4)

            -- Retry with same long identity_key (renamed, no dest_ref) MUST find via derived ContactNumber and update!
            local r_long_retry = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Long Identity Corp Renamed" },
                idempotency_key = "idem-long-2",
                identity_key = long_identity_key,
                origin = "auto-1",
            }, deps))
            test.is_true(r_long_retry.success)
            test.eq(r_long_retry.result, "updated")
            test.eq(r_long_retry.dest_ref.id, CONTACT_1)
            test.eq(get_where_seen, 'ContactNumber=="' .. (derived_cn :: string) .. '"')
            test.eq(get_include_archived_seen, "true")
            test.eq(http_calls, 5)

            -- 5d) Archived contact matching ContactNumber MUST fail deterministically as conflict (0 POST calls)!
            existing_by_number["archived-cn-1"] = { id = CONTACT_1, status = "ARCHIVED" }
            local r_archived = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Archived Customer" },
                idempotency_key = "idem-arch-1",
                identity_key = "archived-cn-1",
                origin = "auto-1",
            }, deps))
            test.is_false(r_archived.success)
            test.eq(r_archived.error.code, "conflict")
            test.eq(r_archived.error.scope, "item")
            test.is_false(r_archived.error.retriable)
            test.eq(get_include_archived_seen, "true")
            test.eq(http_calls, 5)

            -- 6) UNAVAILABLE from validate_connection / settings read -> provider_unavailable scope="provider" retriable=true
            local unavail_svc = {
                load_and_resolve = function()
                    return nil, nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "settings service unavailable" })
                end,
            }
            local r_unavail = assert(contact_sink.write({
                config = {},
                sink_op = "upsert",
                input = { name = "Acme" },
                idempotency_key = "idem-7",
                origin = "auto-1",
            }, { service = unavail_svc, api = mock_api, component_id = uuid.v4() }))
            test.is_false(r_unavail.success)
            test.eq(r_unavail.error.code, "provider_unavailable")
            test.eq(r_unavail.error.scope, "provider")
            test.is_true(r_unavail.error.retriable)
        end)

        test.it("handles HTTP 304 Not Modified end-to-end across api + service + pull_core preserving watermark cursor", function()
            local orig_http = api._http
            local orig_cfg = service._config
            local cid = assert(uuid.v4())
            local comp_svc = assert(component.get_service())
            assert(comp_svc:register({
                component_id = cid,
                impl_id = "kickside.xero.connection:connection",
                meta = { class = "connection", provider = "xero", title = "304 Test Xero" },
                private_context = {
                    access_token = "test-access-token-304-0001",
                    tenant_id = TENANT_A,
                    access_mode = "read_only",
                },
            }).success)

            local seen_ims: string? = nil
            local seen_url: string? = nil
            api._http = {
                request = function(_m: string, url: string, opts: any)
                    seen_url = url
                    seen_ims = opts.headers["If-Modified-Since"]
                    return { status_code = 304, body = "" }, nil
                end,
            }
            service._config = {
                load_connection = function()
                    return {
                        component_id = cid,
                        auth_mode = "access_token",
                        access_token = "test-access-token-304-0001",
                        tenant_id = TENANT_A,
                        access_mode = "read_only",
                        timeout_seconds = 30,
                        webhook_key = "",
                    }, nil
                end,
            }

            local prior_cursor = {
                wm_sec = 1700000100,
                seen_at_wm = { [CONTACT_1] = "2023-11-14T22:15:00.100000000Z" },
            }
            local pull_res, pull_err = pull_core.pull("invoices", {
                cursor = prior_cursor,
                config = {},
            }, { service = service, component_id = cid })

            api._http = orig_http
            service._config = orig_cfg

            test.is_nil(pull_err)
            test.is_true(pull_res.success)
            test.eq(#pull_res.items, 0)
            test.is_false(pull_res.has_more)
            test.eq(pull_res.next_cursor.wm_sec, 1700000100)
            test.eq(pull_res.next_cursor.seen_at_wm[CONTACT_1], "2023-11-14T22:15:00.100000000Z")
            test.eq(seen_ims, "Tue, 14 Nov 2023 22:15:00 GMT")
            test.is_true(tostring(seen_url):find("pageSize=100", 1, true) ~= nil)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Service, transport, capacity_http rate-limit, single 401 OAuth refresh retry,
-- tenant resolution, financial cap / line-item parity, paginated discovery, and
-- HMAC-SHA256 webhook verification tests for kickside/xero.

local test = require("test")
local base64 = require("base64")
local hash = require("hash")
local json = require("json")
local uuid = require("uuid")
local component = require("component")
local api = require("api")
local config = require("config")
local service = require("service")
local webhook = require("webhook")
local pull_core = require("pull_core")

local TENANT_A = "11111111-1111-4111-8111-111111111111"
local TENANT_B = "22222222-2222-4222-8222-222222222222"
local CONTACT_1 = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
local INVOICE_1 = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
local ACCOUNT_1 = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
local PAYMENT_1 = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"

local function register_conn_id(explicit_id: string?): string
    local cid = explicit_id or uuid.v4()
    local svc = assert(component.get_service())
    local reg = svc:register({
        component_id = cid,
        impl_id = "kickside.xero.connection:connection",
        meta = { class = "connection", provider = "xero", title = "Test Xero" },
        private_context = {
            access_token = "test-access-token-0001",
            tenant_id = TENANT_A,
            access_mode = "read_write",
        },
    })
    assert(reg and reg.success, tostring(reg and reg.error or "register failed"))
    return cid
end

local function make_conn(overrides: { [string]: any }?): { [string]: any }
    local cid = (type(overrides) == "table" and type((overrides :: any).component_id) == "string")
        and (overrides :: any).component_id
        or register_conn_id(nil)
    local c: { [string]: any } = {
        component_id = cid,
        auth_mode = "access_token",
        access_token = "test-access-token-0001",
        oauth_conn = nil,
        tenant_id = TENANT_A,
        access_mode = "read_write",
        max_invoice_amount = nil,
        timeout_seconds = 30,
        webhook_key = "test-webhook-key-0001",
    }
    if type(overrides) == "table" then
        for k, v in pairs(overrides :: { [string]: any }) do
            c[k] = v
        end
    end
    return c
end

local function define_tests()
    test.describe("xero transport, service, caps, tenant resolution, and webhook", function()
        test.it("enforces real capacity_http.wrap on 429 and honors X-MinLimit-Remaining / X-DayLimit-Remaining", function()
            local orig_http = api._http
            local calls = 0
            local comp_id = register_conn_id(nil)
            api._http = {
                request = function(_method: string, _url: string, _opts: any)
                    calls = calls + 1
                    return {
                        status_code = 429,
                        headers = { ["Retry-After"] = "3" },
                        body = '{"Title":"Rate limit exceeded"}',
                    }, nil
                end,
            }

            local conn = make_conn({ component_id = comp_id })
            local r1, e1 = api.get(conn, "/api.xro/2.0/Organisation")
            test.is_nil(e1)
            test.is_false(r1.success)
            test.eq(r1.status_code, 429)
            test.eq(r1.retry_after_ms, 3000)
            test.eq(calls, 1)

            -- Second call for the same component_id MUST short-circuit inside real
            -- capacity_http with typed errors.RATE_LIMITED (scope = "capacity") and 0 new HTTP calls.
            local r2, e2 = api.get(conn, "/api.xro/2.0/Organisation")
            test.is_nil(r2)
            test.not_nil(e2)
            test.is_true(errors.is(e2, errors.RATE_LIMITED))
            local details = (e2 :: any):details()
            test.eq(details.scope, "capacity")
            test.eq(calls, 1)

            -- Verify X-MinLimit-Remaining and X-DayLimit-Remaining header parsing.
            test.eq(api.parse_retry_after_ms({ ["X-MinLimit-Remaining"] = "0" }), 60000)
            test.eq(api.parse_retry_after_ms({ ["X-DayLimit-Remaining"] = "0" }), 300000)

            api._http = orig_http
        end)

        test.it("performs single 401 OAuth retry with rejected_access_token and never loops", function()
            local orig_http = api._http
            local http_calls = 0
            local seen_auths: { string } = {}
            api._http = {
                request = function(_method: string, _url: string, opts: any)
                    http_calls = http_calls + 1
                    seen_auths[#seen_auths + 1] = opts.headers["Authorization"]
                    if http_calls == 1 then
                        return { status_code = 401, body = '{"Detail":"Token expired"}' }, nil
                    end
                    return {
                        status_code = 200,
                        url = "https://api.xero.com/api.xro/2.0/Organisation",
                        body = json.encode({ Organisations = { { Name = "Acme Ltd" } } }),
                    }, nil
                end,
            }

            local rejected_seen: string? = nil
            local token_calls = 0
            local oauth_stub = {
                get_access_token = function(_self: any, dto: any)
                    token_calls = token_calls + 1
                    if type(dto) == "table" and dto.rejected_access_token then
                        rejected_seen = dto.rejected_access_token
                        return { success = true, access_token = "test-refreshed-token-0002" }, nil
                    end
                    return { success = true, access_token = "test-stale-token-0001" }, nil
                end,
            }

            local conn = make_conn({ auth_mode = "oauth", access_token = nil, oauth_conn = oauth_stub })
            local res, err = api.get(conn, "/api.xro/2.0/Organisation")
            test.is_nil(err)
            test.is_true(res.success)
            test.eq(http_calls, 2)
            test.eq(token_calls, 2)
            test.eq(rejected_seen, "test-stale-token-0001")
            test.eq(seen_auths[1], "Bearer test-stale-token-0001")
            test.eq(seen_auths[2], "Bearer test-refreshed-token-0002")

            -- If the refreshed token ALSO returns 401, must NOT loop past 2 HTTP calls.
            http_calls = 0
            token_calls = 0
            api._http = {
                request = function()
                    http_calls = http_calls + 1
                    return { status_code = 401, body = '{"Detail":"Still unauthorized"}' }, nil
                end,
            }
            local res2, err2 = api.get(make_conn({ auth_mode = "oauth", access_token = nil, oauth_conn = oauth_stub }), "/api.xro/2.0/Organisation")
            test.is_nil(err2)
            test.is_false(res2.success)
            test.eq(res2.status_code, 401)
            test.eq(http_calls, 2)
            test.eq(token_calls, 2)

            -- Transient OAuth token errors (UNAVAILABLE/TIMEOUT/INTERNAL) propagate as retryable UNAVAILABLE (NOT needs_reauth).
            for _, transient_kind in ipairs({ errors.UNAVAILABLE, errors.TIMEOUT, errors.INTERNAL }) do
                local transient_oauth = {
                    get_access_token = function()
                        return nil, errors.new({ kind = transient_kind, retryable = true, message = "db blip" })
                    end,
                }
                local tr_res, tr_err = api.get(make_conn({ auth_mode = "oauth", access_token = nil, oauth_conn = transient_oauth }), "/api.xro/2.0/Organisation")
                test.is_nil(tr_res)
                test.not_nil(tr_err)
                test.is_true(errors.is(tr_err, errors.UNAVAILABLE), "expected UNAVAILABLE for " .. tostring(transient_kind))
                test.is_true((tr_err :: any):retryable() == true)
            end

            -- Auth/permission OAuth error maps to PERMISSION_DENIED (needs_reauth).
            local denied_oauth = {
                get_access_token = function()
                    return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "revoked" })
                end,
            }
            local dn_res, dn_err = api.get(make_conn({ auth_mode = "oauth", access_token = nil, oauth_conn = denied_oauth }), "/api.xro/2.0/Organisation")
            test.is_nil(dn_res)
            test.not_nil(dn_err)
            test.is_true(errors.is(dn_err, errors.PERMISSION_DENIED))

            api._http = orig_http
        end)

        test.it("refuses 3xx redirects, same-origin path drift, malformed 2xx JSON, and suppresses 5xx bodies", function()
            local orig_http = api._http
            local captured_max_bytes: number? = nil

            -- 3xx refusal + 10 MiB max_response_body cap check
            api._http = {
                request = function(_m: string, _u: string, opts: any)
                    captured_max_bytes = opts.max_response_body
                    return { status_code = 302, headers = { Location = "https://evil.example/" }, body = "" }, nil
                end,
            }
            local _, e302 = api.get(make_conn(), "/api.xro/2.0/Organisation")
            test.not_nil(e302)
            test.is_true(errors.is(e302, errors.PERMISSION_DENIED))
            test.eq(captured_max_bytes, 10 * 1024 * 1024)

            -- Same-origin path drift refusal
            api._http = {
                request = function()
                    return {
                        status_code = 200,
                        url = "https://api.xero.com/api.xro/2.0/DifferentEndpoint",
                        body = '{"Organisations":[]}',
                    }, nil
                end,
            }
            local _, edrift = api.get(make_conn(), "/api.xro/2.0/Organisation")
            test.not_nil(edrift)
            test.is_true(errors.is(edrift, errors.PERMISSION_DENIED))

            -- Malformed 2xx JSON fails closed
            api._http = {
                request = function()
                    return { status_code = 200, body = "{not-valid-json" }, nil
                end,
            }
            local rbad, ebad = api.get(make_conn(), "/api.xro/2.0/Organisation")
            test.is_nil(ebad)
            test.is_false(rbad.success)
            test.eq(rbad.error_kind, "invalid_response")

            -- Complete 5xx body suppression
            api._http = {
                request = function()
                    return { status_code = 502, body = "SECRET_INTERNAL_STACK_TRACE_XYZ" }, nil
                end,
            }
            local r502, e502 = api.get(make_conn(), "/api.xro/2.0/Organisation")
            test.is_nil(e502)
            test.is_false(r502.success)
            test.eq(r502.details, "[5xx response body redacted]")
            test.is_true(tostring(r502.error):find("SECRET_INTERNAL", 1, true) == nil)

            -- HTTP 304 Not Modified (empty body) succeeds with not_modified=true, while 302 stays refused
            local orig_cfg = service._config
            local seen_urls: { string } = {}
            service._config = {
                load_connection = function() return make_conn(), nil end,
            }
            api._http = {
                request = function(_m: string, url: string)
                    seen_urls[#seen_urls + 1] = url
                    return { status_code = 304, body = "" }, nil
                end,
            }
            local r304_inv, e304_inv = service.list_invoices(uuid.v4(), { page = 1, modified_since = "2026-01-01T00:00:00Z" })
            test.is_nil(e304_inv)
            test.is_true(r304_inv.success)
            test.is_true(r304_inv.not_modified)
            test.eq(#r304_inv.invoices, 0)
            test.eq(r304_inv.count, 0)
            test.is_false(r304_inv.has_more)
            test.is_true(seen_urls[1]:find("pageSize=100", 1, true) ~= nil)

            local r304_ct, e304_ct = service.list_contacts(uuid.v4(), { page = 1, modified_since = "2026-01-01T00:00:00Z" })
            test.is_nil(e304_ct)
            test.is_true(r304_ct.success)
            test.is_true(r304_ct.not_modified)
            test.eq(#r304_ct.contacts, 0)
            test.is_true(seen_urls[2]:find("pageSize=100", 1, true) ~= nil)

            local r304_pay, e304_pay = service.list_payments(uuid.v4(), { page = 1, modified_since = "2026-01-01T00:00:00Z" })
            test.is_nil(e304_pay)
            test.is_true(r304_pay.success)
            test.is_true(r304_pay.not_modified)
            test.eq(#r304_pay.payments, 0)
            test.is_true(seen_urls[3]:find("pageSize=100", 1, true) ~= nil)

            service._config = orig_cfg
            api._http = orig_http
        end)

        test.it("auto-discovers single tenant and fails closed on zero or ambiguous multiple tenants", function()
            local orig_http = api._http
            local orig_cfg = service._config

            -- Ambiguous 2 tenants without configured tenant_id -> fails closed!
            service._config = {
                load_connection = function()
                    local c = make_conn()
                    c.tenant_id = nil
                    return c, nil
                end,
            }
            api._http = {
                request = function()
                    return {
                        status_code = 200,
                        body = json.encode({
                            { id = "1", tenantId = TENANT_A, tenantName = "Org A", tenantType = "ORGANISATION" },
                            { id = "2", tenantId = TENANT_B, tenantName = "Org B", tenantType = "ORGANISATION" },
                        }),
                    }, nil
                end,
            }
            local res_amb, err_amb = service.get_organisation(uuid.v4())
            test.is_nil(res_amb)
            test.not_nil(err_amb)
            test.is_true(errors.is(err_amb, errors.INVALID))
            test.is_true(tostring(err_amb):find("Multiple Xero tenants", 1, true) ~= nil)

            -- Zero tenants -> fails closed with NOT_FOUND!
            api._http = {
                request = function()
                    return { status_code = 200, body = "[]" }, nil
                end,
            }
            local res_zero, err_zero = service.get_organisation(uuid.v4())
            test.is_nil(res_zero)
            test.not_nil(err_zero)
            test.is_true(errors.is(err_zero, errors.NOT_FOUND))

            -- Single tenant -> auto-discovers and sends xero-tenant-id!
            local sent_tenant_header: string? = nil
            api._http = {
                request = function(_m: string, url: string, opts: any)
                    if url:find("/connections", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({
                                { id = "1", tenantId = TENANT_A, tenantName = "Solo Org", tenantType = "ORGANISATION" },
                            }),
                        }, nil
                    end
                    sent_tenant_header = opts.headers["xero-tenant-id"]
                    return {
                        status_code = 200,
                        body = json.encode({
                            Organisations = { { OrganisationID = TENANT_A, Name = "Solo Org", BaseCurrency = "USD" } },
                        }),
                    }, nil
                end,
            }
            local res_ok, err_ok = service.get_organisation(uuid.v4())
            test.is_nil(err_ok)
            test.is_true(res_ok.success)
            test.eq(sent_tenant_header, TENANT_A)
            test.eq(res_ok.organisation.name, "Solo Org")

            local tc_id = assert(uuid.v4())
            local tc_ok, tc_err = service.test_connection(tc_id)
            test.is_nil(tc_err)
            test.is_true(tc_ok.success)
            test.eq(tc_ok.details.tenant_id, TENANT_A)
            test.eq(tc_ok.details.name, "Solo Org")

            api._http = orig_http
            service._config = orig_cfg
        end)

        test.it("enforces max_invoice_amount and line_amount parity BEFORE HTTP dispatch on create_invoice, update_invoice_status, and record_payment", function()
            local orig_http = api._http
            local orig_cfg = service._config
            local http_calls = 0

            service._config = {
                load_connection = function()
                    return make_conn({ access_mode = "read_write", max_invoice_amount = 500 }), nil
                end,
            }
            api._http = {
                request = function(method: string, url: string)
                    http_calls = http_calls + 1
                    if method == "GET" and url:find("/Invoices/" .. INVOICE_1, 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({
                                Invoices = { { InvoiceID = INVOICE_1, Total = 750.00, Status = "DRAFT" } },
                            }),
                        }, nil
                    end
                    return { status_code = 200, body = '{"Invoices":[{"InvoiceID":"' .. INVOICE_1 .. '"}]}' }, nil
                end,
            }

            -- 1) Line amount parity spoof attempt: quantity=10, unit_amount=100 (=1000) with line_amount=10 -> rejected BEFORE HTTP!
            local _, parity_err = service.create_invoice(uuid.v4(), {
                invoice_type = "ACCREC",
                contact_id = CONTACT_1,
                confirm = true,
                line_items = {
                    { description = "Consulting", quantity = 10, unit_amount = 100, line_amount = 10, account_code = "200" },
                },
            })
            test.not_nil(parity_err)
            test.is_true(errors.is(parity_err, errors.INVALID))
            test.eq(http_calls, 0)

            -- 2) Invoice total exceeds max_invoice_amount (600 > 500) -> rejected BEFORE HTTP!
            local _, cap_err = service.create_invoice(uuid.v4(), {
                invoice_type = "ACCREC",
                contact_id = CONTACT_1,
                confirm = true,
                line_items = {
                    { description = "Consulting", quantity = 6, unit_amount = 100, account_code = "200" },
                },
            })
            test.not_nil(cap_err)
            test.is_true(errors.is(cap_err, errors.PERMISSION_DENIED))
            test.eq(http_calls, 0)

            -- 3) Missing confirm=true -> rejected BEFORE HTTP!
            local _, confirm_err = service.create_invoice(uuid.v4(), {
                invoice_type = "ACCREC",
                contact_id = CONTACT_1,
                confirm = false,
                line_items = {
                    { description = "Consulting", quantity = 1, unit_amount = 100, account_code = "200" },
                },
            })
            test.not_nil(confirm_err)
            test.is_true(errors.is(confirm_err, errors.INVALID))
            test.eq(http_calls, 0)

            -- 4) record_payment exceeding max_invoice_amount (501 > 500) -> rejected BEFORE HTTP!
            local _, pay_cap_err = service.record_payment(uuid.v4(), {
                invoice_id = INVOICE_1,
                account_code = "090",
                date = "2026-01-15",
                amount = 501,
                confirm = true,
            })
            test.not_nil(pay_cap_err)
            test.is_true(errors.is(pay_cap_err, errors.PERMISSION_DENIED))
            test.eq(http_calls, 0)

            -- 5) update_invoice_status -> AUTHORISED pre-checks Total (750 > 500) and blocks POST!
            local _, status_cap_err = service.update_invoice_status(uuid.v4(), {
                invoice_id = INVOICE_1,
                status = "AUTHORISED",
                confirm = true,
            })
            test.not_nil(status_cap_err)
            test.is_true(errors.is(status_cap_err, errors.PERMISSION_DENIED))
            test.eq(http_calls, 1) -- only the GET pre-check ran, POST never dispatched!

            -- 6) Valid invoice within cap (2 * 150 = 300 <= 500) succeeds!
            local ok_res, ok_err = service.create_invoice(uuid.v4(), {
                invoice_type = "ACCREC",
                contact_id = CONTACT_1,
                confirm = true,
                line_items = {
                    { description = "Consulting", quantity = 2, unit_amount = 150, line_amount = 300, account_code = "200" },
                },
            })
            test.is_nil(ok_err)
            test.is_true(ok_res.success)
            test.eq(http_calls, 2)

            -- 7) Inclusive invoice just under max_invoice_amount (480 with tax_amount=80 included inside 480 <= 500)
            -- MUST NOT double-count tax_amount into 560!
            local inc_res, inc_err = service.create_invoice(uuid.v4(), {
                invoice_type = "ACCREC",
                contact_id = CONTACT_1,
                line_amount_types = "Inclusive",
                confirm = true,
                line_items = {
                    { description = "Inclusive Consulting", quantity = 1, unit_amount = 480, line_amount = 480, tax_amount = 80, account_code = "200" },
                },
            })
            test.is_nil(inc_err)
            test.is_true(inc_res.success)
            test.eq(http_calls, 3)

            -- 8) Exclusive invoice with 480 + tax_amount=80 (= 560 > 500) IS blocked BEFORE HTTP!
            local _, exc_err = service.create_invoice(uuid.v4(), {
                invoice_type = "ACCREC",
                contact_id = CONTACT_1,
                line_amount_types = "Exclusive",
                confirm = true,
                line_items = {
                    { description = "Exclusive Consulting", quantity = 1, unit_amount = 480, line_amount = 480, tax_amount = 80, account_code = "200" },
                },
            })
            test.not_nil(exc_err)
            test.is_true(errors.is(exc_err, errors.PERMISSION_DENIED))
            test.eq(http_calls, 3)

            -- 9) Nonsensical Inclusive invoice where tax_amount (500) > effective_line (400) is rejected as INVALID BEFORE HTTP!
            local _, bad_inc_err = service.create_invoice(uuid.v4(), {
                invoice_type = "ACCREC",
                contact_id = CONTACT_1,
                line_amount_types = "Inclusive",
                confirm = true,
                line_items = {
                    { description = "Bad Inclusive", quantity = 1, unit_amount = 400, line_amount = 400, tax_amount = 500, account_code = "200" },
                },
            })
            test.not_nil(bad_inc_err)
            test.is_true(errors.is(bad_inc_err, errors.INVALID))
            test.eq(http_calls, 3)

            api._http = orig_http
            service._config = orig_cfg
        end)

        test.it("runs paginated discover_resources across tenants, accounts, and contacts with selectable=true and zero silent errors", function()
            local orig_http = api._http
            local orig_cfg = service._config
            service._config = {
                load_connection = function() return make_conn(), nil end,
            }
            api._http = {
                request = function(_m: string, url: string)
                    if url:find("/connections", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({ { id = "1", tenantId = TENANT_A, tenantName = "Acme Books", tenantType = "ORGANISATION" } }),
                        }, nil
                    elseif url:find("/Accounts", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({ Accounts = { { AccountID = ACCOUNT_1, Code = "200", Name = "Sales", Type = "REVENUE", Status = "ACTIVE" } } }),
                        }, nil
                    elseif url:find("/Contacts", 1, true) then
                        return {
                            status_code = 200,
                            body = json.encode({ Contacts = { { ContactID = CONTACT_1, Name = "Globex Corp", EmailAddress = "ap@globex.test" } } }),
                        }, nil
                    end
                    return { status_code = 404, body = '{"Detail":"not found"}' }, nil
                end,
            }

            local cid = uuid.v4()
            local p1, e1 = service.discover_resources(cid, {})
            test.is_nil(e1)
            test.eq(#p1.resources, 1)
            test.is_true(p1.resources[1].selectable)
            test.not_nil(p1.next_cursor)

            local p2, e2 = service.discover_resources(cid, { cursor = p1.next_cursor })
            test.is_nil(e2)
            test.eq(#p2.resources, 1)
            test.is_true(p2.resources[1].selectable)
            test.not_nil(p2.next_cursor)

            local p3, e3 = service.discover_resources(cid, { cursor = p2.next_cursor })
            test.is_nil(e3)
            test.eq(#p3.resources, 1)
            test.is_true(p3.resources[1].selectable)
            test.is_nil(p3.next_cursor)

            -- Upstream 5xx error propagates as retryable UNAVAILABLE (no silent swallowing)
            api._http = {
                request = function()
                    return { status_code = 500, body = "boom" }, nil
                end,
            }
            local pfail, efail = service.discover_resources(cid, {})
            test.is_nil(pfail)
            test.not_nil(efail)
            test.is_true(errors.is(efail, errors.UNAVAILABLE))
            test.is_true((efail :: any):retryable() == true)

            -- Permanent 401/403/404 failures in discover_resources MUST NOT be converted to retryable UNAVAILABLE!
            api._http = {
                request = function()
                    return { status_code = 401, body = '{"Detail":"Unauthorized"}' }, nil
                end,
            }
            local p401, e401 = service.discover_resources(cid, {})
            test.is_nil(p401)
            test.not_nil(e401)
            test.is_true(errors.is(e401, errors.PERMISSION_DENIED))
            test.is_false((e401 :: any):retryable() == true)
            test.eq((e401 :: any):details().code, "needs_reauth")

            api._http = {
                request = function()
                    return { status_code = 403, body = '{"Detail":"Forbidden"}' }, nil
                end,
            }
            local p403, e403 = service.discover_resources(cid, { cursor = p1.next_cursor })
            test.is_nil(p403)
            test.not_nil(e403)
            test.is_true(errors.is(e403, errors.PERMISSION_DENIED))
            test.is_false((e403 :: any):retryable() == true)

            api._http = {
                request = function()
                    return { status_code = 404, body = '{"Detail":"Not Found"}' }, nil
                end,
            }
            local p404, e404 = service.discover_resources(cid, { cursor = p2.next_cursor })
            test.is_nil(p404)
            test.not_nil(e404)
            test.is_true(errors.is(e404, errors.NOT_FOUND))
            test.is_false((e404 :: any):retryable() == true)

            api._http = orig_http
            service._config = orig_cfg
        end)

        test.it("propagates transient errors from get_runtime_context/open/get_info and fails closed on corrupted manual access_token", function()
            local orig_cmp = config._component
            local cid = assert(uuid.v4())

            -- 1) Transient UNAVAILABLE/TIMEOUT/INTERNAL from get_runtime_context propagates directly (NOT rewritten to NOT_FOUND)
            for _, t_kind in ipairs({ errors.UNAVAILABLE, errors.TIMEOUT, errors.INTERNAL }) do
                config._component = {
                    ACCESS = orig_cmp.ACCESS,
                    get_runtime_context = function()
                        return nil, errors.new({ kind = t_kind, retryable = true, message = "transient db blip" })
                    end,
                }
                local c1, e1 = config.load_connection(cid, false)
                test.is_nil(c1)
                test.not_nil(e1)
                test.is_true(errors.is(e1, t_kind), "load_connection must propagate " .. tostring(t_kind))

                local w1, we1 = config.load_webhook_config(cid)
                test.is_nil(w1)
                test.not_nil(we1)
                test.is_true(errors.is(we1, t_kind), "load_webhook_config must propagate " .. tostring(t_kind))
            end

            -- 2) Corrupted/whitespace/non-string manual access_token fails closed with INVALID (NEVER falls through to OAuth open!)
            local open_called = false
            for _, bad_tok in ipairs({ "", "   \t\n ", 12345, true, {} }) do
                open_called = false
                config._component = {
                    ACCESS = orig_cmp.ACCESS,
                    get_runtime_context = function()
                        return { access_token = bad_tok, tenant_id = TENANT_A }, nil
                    end,
                    open = function()
                        open_called = true
                        return nil, nil
                    end,
                }
                local cb, eb = config.load_connection(cid, false)
                test.is_nil(cb)
                test.not_nil(eb)
                test.is_true(errors.is(eb, errors.INVALID), "corrupted access_token must fail closed with INVALID")
                test.is_false(open_called, "corrupted access_token must NEVER fall through to OAuth open")
            end

            -- 3) Transient UNAVAILABLE/TIMEOUT/INTERNAL from cmp.open propagates retryable UNAVAILABLE (NOT needs_reauth)
            for _, t_kind in ipairs({ errors.UNAVAILABLE, errors.TIMEOUT, errors.INTERNAL }) do
                config._component = {
                    ACCESS = orig_cmp.ACCESS,
                    get_runtime_context = function()
                        return { tenant_id = TENANT_A }, nil
                    end,
                    open = function()
                        return nil, errors.new({ kind = t_kind, retryable = true, message = "oauth open transient" })
                    end,
                }
                local co, eo = config.load_connection(cid, false)
                test.is_nil(co)
                test.not_nil(eo)
                test.is_true(errors.is(eo, errors.UNAVAILABLE))
                test.is_true((eo :: any):retryable() == true)
            end

            -- 4) Transient error or error payload from oauth_conn:get_info({}) propagates retryable UNAVAILABLE
            for _, t_kind in ipairs({ errors.UNAVAILABLE, errors.TIMEOUT, errors.INTERNAL }) do
                config._component = {
                    ACCESS = orig_cmp.ACCESS,
                    get_runtime_context = function()
                        return { tenant_id = TENANT_A }, nil
                    end,
                    open = function()
                        return {
                            get_info = function()
                                return nil, errors.new({ kind = t_kind, retryable = true, message = "get_info transient" })
                            end,
                        }, nil
                    end,
                }
                local ci, ei = config.load_connection(cid, false)
                test.is_nil(ci)
                test.not_nil(ei)
                test.is_true(errors.is(ei, errors.UNAVAILABLE))
                test.is_true((ei :: any):retryable() == true)
            end

            config._component = {
                ACCESS = orig_cmp.ACCESS,
                get_runtime_context = function()
                    return { tenant_id = TENANT_A }, nil
                end,
                open = function()
                    return {
                        get_info = function()
                            return { error = "connection row missing" }, nil
                        end,
                    }, nil
                end,
            }
            local cie, eie = config.load_connection(cid, false)
            test.is_nil(cie)
            test.not_nil(eie)
            test.is_true(errors.is(eie, errors.UNAVAILABLE))
            test.is_true((eie :: any):retryable() == true)

            config._component = orig_cmp
        end)

        test.it("verifies Xero HMAC-SHA256 base64 webhook signatures in constant time", function()
            local key = "test-xero-webhook-signing-key-0001"
            local payload = '{"events":[{"resourceId":"' .. INVOICE_1 .. '","eventCategory":"INVOICE"}],"entropy":"abc123"}'
            local raw_mac = assert(hash.hmac_sha256(payload, key, true))
            local valid_sig = assert(base64.encode(raw_mac))

            local ok1, err1 = webhook.verify_signature(key, payload, valid_sig)
            test.is_nil(err1)
            test.is_true(ok1)

            local ok2, err2 = webhook.verify_signature(key, payload .. " ", valid_sig)
            test.is_nil(err2)
            test.is_false(ok2)

            local ok3, err3 = webhook.verify_signature("different-webhook-key-0002", payload, valid_sig)
            test.is_nil(err3)
            test.is_false(ok3)

            local ok4, err4 = webhook.verify_signature(key, payload, "")
            test.is_nil(err4)
            test.is_false(ok4)
        end)

        test.it("covers list_accounts, list_contacts, get_contact, list_invoices, get_invoice, list_payments, get_report, create/update_contact, and record_payment happy paths", function()
            local orig_http = api._http
            local orig_cfg = service._config
            service._config = {
                load_connection = function() return make_conn({ access_mode = "read_write", max_invoice_amount = 5000 }), nil end,
            }
            api._http = {
                request = function(_m: string, url: string)
                    if url:find("/Accounts", 1, true) then
                        return { status_code = 200, body = json.encode({ Accounts = { { AccountID = ACCOUNT_1, Code = "200", Name = "Sales" } } }) }, nil
                    elseif url:find("/Contacts/" .. CONTACT_1, 1, true) then
                        return { status_code = 200, body = json.encode({ Contacts = { { ContactID = CONTACT_1, Name = "Globex Updated" } } }) }, nil
                    elseif url:find("/Contacts", 1, true) then
                        return { status_code = 200, body = json.encode({ Contacts = { { ContactID = CONTACT_1, Name = "Globex" } } }) }, nil
                    elseif url:find("/Invoices/" .. INVOICE_1, 1, true) then
                        return { status_code = 200, body = json.encode({ Invoices = { { InvoiceID = INVOICE_1, Total = 250, Status = "AUTHORISED" } } }) }, nil
                    elseif url:find("/Invoices", 1, true) then
                        return { status_code = 200, body = json.encode({ Invoices = { { InvoiceID = INVOICE_1, Total = 250, Status = "DRAFT" } } }) }, nil
                    elseif url:find("/Payments", 1, true) then
                        return { status_code = 200, body = json.encode({ Payments = { { PaymentID = PAYMENT_1, Amount = 250, Status = "AUTHORISED" } } }) }, nil
                    elseif url:find("/Reports/ProfitAndLoss", 1, true) then
                        return { status_code = 200, body = json.encode({ Reports = { { ReportID = "ProfitAndLoss", ReportName = "Profit and Loss" } } }) }, nil
                    end
                    return { status_code = 404, body = '{"Detail":"not found"}' }, nil
                end,
            }

            local cid = uuid.v4()
            test.is_true(assert(service.list_accounts(cid, { status = "ACTIVE", class_filter = "REVENUE", code = "200" })).success)
            test.is_true(assert(service.list_contacts(cid, { page = 1, search_term = "Globex" })).success)
            test.is_true(assert(service.get_contact(cid, { contact_id = CONTACT_1 })).success)
            test.is_true(assert(service.list_invoices(cid, { status = "DRAFT", invoice_type = "ACCREC" })).success)
            test.is_true(assert(service.get_invoice(cid, { invoice_id = INVOICE_1 })).success)
            test.is_true(assert(service.list_payments(cid, { invoice_id = INVOICE_1, status = "AUTHORISED" })).success)
            test.is_true(assert(service.get_report(cid, { report_name = "ProfitAndLoss", from_date = "2026-01-01", to_date = "2026-03-31", periods = 3, timeframe = "MONTH" })).success)
            -- Invalid report name fails closed
            local _, bad_rep = service.get_report(cid, { report_name = "ArbitraryReport" })
            test.not_nil(bad_rep)

            test.is_true(assert(service.create_contact(cid, { name = "Globex", email_address = "ap@globex.test", confirm = true })).success)
            test.is_true(assert(service.update_contact(cid, { contact_id = CONTACT_1, name = "Globex Updated", confirm = true })).success)
            test.is_true(assert(service.record_payment(cid, { invoice_id = INVOICE_1, account_code = "090", date = "2026-02-01", amount = 250, confirm = true })).success)

            api._http = orig_http
            service._config = orig_cfg
        end)

        local function with_xero(conn_overrides: { [string]: any }, handler: (string, string, any) -> (any?, error?), fn: () -> ())
            local orig_http = api._http
            local orig_cfg = service._config
            service._config = {
                load_connection = function() return make_conn(conn_overrides), nil end,
            }
            api._http = { request = handler }
            local ok, err = pcall(fn)
            api._http = orig_http
            service._config = orig_cfg
            if not ok then error(err) end
        end

        test.it("lists every invoice, contact and payment for reconcile in ID order without filters", function()
            local urls: { string } = {}
            with_xero({}, function(_method: string, url: string, opts: any)
                urls[#urls + 1] = url
                test.is_nil(opts.headers["If-Modified-Since"])
                return { status_code = 200, body = '{"Invoices":[],"Contacts":[],"Payments":[]}' }, nil
            end, function()
                local deps = { service = service, component_id = uuid.v4() }
                local config = {
                    status = "AUTHORISED", invoice_type = "ACCREC", contact_id = CONTACT_1,
                    is_customer = true, invoice_id = INVOICE_1, backfill_since = "2026-01-01T00:00:00Z",
                }
                for _, kind in ipairs({ "invoices", "contacts", "payments" }) do
                    local res = assert(pull_core.pull_keys(kind, { config = config }, deps))
                    test.is_true(res.success)
                end
            end)
            test.eq(#urls, 3)
            for i, field in ipairs({ "InvoiceID", "ContactID", "PaymentID" }) do
                test.is_true(urls[i]:find("order=" .. field, 1, true) ~= nil, urls[i])
                test.is_nil((urls[i]:find("where=", 1, true)), urls[i])
                test.is_nil((urls[i]:find("Statuses=", 1, true)), urls[i])
                test.is_nil((urls[i]:find("ContactIDs=", 1, true)), urls[i])
            end
            test.is_true(urls[2]:find("includeArchived=true", 1, true) ~= nil, urls[2])
        end)

        test.it("delivers archived contacts in the contact delta", function()
            local urls: { string } = {}
            with_xero({}, function(_method: string, url: string)
                urls[#urls + 1] = url
                return { status_code = 200, body = '{"Contacts":[]}' }, nil
            end, function()
                local res = assert(pull_core.pull("contacts", { config = {} }, { service = service, component_id = uuid.v4() }))
                test.is_true(res.success)
            end)
            test.is_true(urls[1]:find("includeArchived=true", 1, true) ~= nil, urls[1])
        end)

        test.it("creates a contact with the create-only method and returns the conflict", function()
            local seen: { string } = {}
            with_xero({ access_mode = "read_write" }, function(method: string, url: string)
                seen[#seen + 1] = method .. " " .. url
                return { status_code = 400, body = json.encode({
                    ErrorNumber = 10,
                    Type = "ValidationException",
                    Message = "A validation exception occurred",
                    Elements = { { Name = "Globex", ValidationErrors = { { Message = "The contact name Globex is already assigned to another contact." } } } },
                }) }, nil
            end, function()
                local res = assert(service.create_contact(uuid.v4(), { name = "Globex", confirm = true }))
                test.is_false(res.success)
                test.eq(res.status_code, 400)
                test.is_false(res.retryable)
            end)
            test.eq(#seen, 1)
            test.is_true(seen[1]:find("PUT ", 1, true) == 1, seen[1])
            test.is_true(seen[1]:find("summarizeErrors=true", 1, true) ~= nil, seen[1])
        end)

        test.it("reports an unanswered invoice or payment write as not retryable", function()
            local reply: any = nil
            with_xero({ access_mode = "read_write" }, function(_method: string, _url: string)
                if reply then return reply, nil end
                return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "connection reset" })
            end, function()
                local writes = {
                    function()
                        return service.create_invoice(uuid.v4(), {
                            invoice_type = "ACCREC", contact_id = CONTACT_1, confirm = true,
                            line_items = { { description = "Consulting", quantity = 1, unit_amount = 100, account_code = "200" } },
                        })
                    end,
                    function()
                        return service.record_payment(uuid.v4(), { invoice_id = INVOICE_1, account_code = "090", date = "2026-02-01", amount = 250, confirm = true })
                    end,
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

        test.it("refuses to authorise a tax-exclusive invoice whose total the cap cannot see", function()
            local calls = 0
            with_xero({ access_mode = "read_write", max_invoice_amount = 500 }, function(_method: string, _url: string)
                calls = calls + 1
                return { status_code = 200, body = json.encode({ Invoices = { { InvoiceID = INVOICE_1, Total = 480 } } }) }, nil
            end, function()
                local function create(status: string?, line_amount_types: string?, tax_amount: number?): (any?, error?)
                    return service.create_invoice(uuid.v4(), {
                        invoice_type = "ACCREC", contact_id = CONTACT_1, confirm = true,
                        status = status, line_amount_types = line_amount_types,
                        line_items = { { description = "Consulting", quantity = 1, unit_amount = 480, tax_amount = tax_amount, account_code = "200" } },
                    })
                end
                for _, status in ipairs({ "AUTHORISED", "SUBMITTED" }) do
                    local _, err = create(status, nil, nil)
                    test.not_nil(err)
                    test.is_true(errors.is(err, errors.INVALID))
                end
                test.eq(calls, 0)
                test.is_true(assert(create("DRAFT", nil, nil)).success)
                test.is_true(assert(create("AUTHORISED", "Inclusive", nil)).success)
                test.is_true(assert(create("AUTHORISED", "NoTax", nil)).success)
                test.is_true(assert(create("AUTHORISED", "Exclusive", 20)).success)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

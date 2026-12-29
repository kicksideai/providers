-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local soql = require("soql")
local address = require("address")
local failure = require("failure")
local reader = require("reader")

local NAME = { name = "Name", type = "string", filterable = true, sortable = true }
local ID = { name = "Id", type = "id", filterable = true, sortable = true }
local EMPLOYEES = { name = "NumberOfEmployees", type = "int", filterable = true, sortable = true }
local NOTES = { name = "Description", type = "textarea", filterable = false, sortable = false }
local CHANGED = { name = "LastModifiedDate", type = "datetime", filterable = true, sortable = true }

local function build(where: any): (string?, error?)
    return soql.build({ object = "Account", fields = { "Id", "Owner.Name" }, where = where })
end

local function define_tests()
    test.describe("Salesforce queries", function()
        test.it("quotes typed text so that it stays one value", function()
            local text = assert(build({ all = { { field = NAME, operator = "equals", value = "a' OR Name != '\\" } } }))
            test.eq(text, "SELECT Id, Owner.Name FROM Account WHERE Name = 'a\\' OR Name != \\'\\\\'")
        end)

        test.it("matches percent and underscore literally", function()
            local text = assert(build({ all = { { field = NAME, operator = "contains", value = "50%_" } } }))
            test.eq(text, "SELECT Id, Owner.Name FROM Account WHERE Name LIKE '%50\\%\\_%'")
        end)

        test.it("brackets every nested group", function()
            local text = assert(build({ all = {
                { any = { { field = NAME, operator = "starts_with", value = "a" }, { field = NAME, operator = "equals" } } },
                { field = EMPLOYEES, operator = "at_least", value = "10" },
                { field = CHANGED, operator = "less_than", value = "2026-01-31T09:00:00Z" },
                { field = ID, operator = "in", values = { "001000000000001AAA" } },
            } }))
            test.eq(text, "SELECT Id, Owner.Name FROM Account WHERE (Name LIKE 'a%' OR Name = null)"
                .. " AND NumberOfEmployees >= 10 AND LastModifiedDate < 2026-01-31T09:00:00Z"
                .. " AND Id IN ('001000000000001AAA')")
        end)

        test.it("orders and limits", function()
            local text = assert(soql.build({ object = "Account", fields = { "Id" },
                order = { { field = NAME, descending = true }, { field = ID } }, limit = 26 }))
            test.eq(text, "SELECT Id FROM Account ORDER BY Name DESC, Id ASC LIMIT 26")
        end)

        test.it("refuses a value, field or name outside the forms", function()
            for _, where in ipairs({
                { field = EMPLOYEES, operator = "equals", value = "1 OR Name != null" },
                { field = CHANGED, operator = "equals", value = "TODAY" },
                { field = NOTES, operator = "contains", value = "x" },
                { field = EMPLOYEES, operator = "contains", value = "1" },
                { field = NAME, operator = "like", value = "x" },
                { field = NAME, operator = "greater_than" },
            }) do
                local query, err = build({ all = { where } })
                test.is_nil(query)
                test.not_nil(err)
            end
            local bad_object, bad_object_err = soql.build({ object = "Account WHERE", fields = { "Id" } })
            test.is_nil(bad_object)
            test.not_nil(bad_object_err)
            local bad_field, bad_field_err = soql.build({ object = "Account", fields = { "Id FROM User" } })
            test.is_nil(bad_field)
            test.not_nil(bad_field_err)
            local bad_order, bad_order_err = soql.build({ object = "Account", fields = { "Id" }, order = { { field = NOTES } } })
            test.is_nil(bad_order)
            test.not_nil(bad_order_err)
        end)
    end)

    test.describe("Salesforce org addresses", function()
        test.it("accepts My Domain hosts and normalizes uppercase letters", function()
            for _, host in ipairs({ "acme.my.salesforce.com", "acme--uat.sandbox.my.salesforce.com",
                "acme-dev-ed.develop.my.salesforce.com", "agency.my.salesforce.mil" }) do
                test.eq(address.host(host), host)
            end
            test.eq(address.host("Acme.My.Salesforce.com"), "acme.my.salesforce.com")
            test.eq(address.origin("https://acme.my.salesforce.com"), "https://acme.my.salesforce.com")
            test.eq(address.origin("HTTPS://Acme.My.Salesforce.com/"), "https://acme.my.salesforce.com")
        end)

        test.it("refuses every other address", function()
            for _, value in ipairs({ "login.salesforce.com", "my.salesforce.com", ".my.salesforce.com",
                "acme.my.salesforce.com.evil.example", "evil.example/.my.salesforce.com", "evil.example#.my.salesforce.com",
                "a@evil.example", "https://acme.my.salesforce.com", "acme.my.salesforce.com:443", "127.0.0.1", "" }) do
                test.is_nil(address.host(value), value)
            end
            for _, value in ipairs({ "http://acme.my.salesforce.com", "https://evil.example",
                "https://acme.my.salesforce.com/path" }) do
                test.is_nil(address.origin(value), value)
            end
        end)
    end)

    test.describe("Salesforce error classification and reader hardening", function()
        test.it("classifies stripped-body HTTP statuses and structured/JSON vendor errors", function()
            local e401 = failure.refused({ status_code = 401, error = "Provider rejected request (HTTP 401)" })
            test.eq(e401:details().code, "needs_reauth")

            local e403 = failure.refused({ status_code = 403, error = "Provider rejected request (HTTP 403)" })
            test.eq(e403:details().code, "forbidden")
            test.contains(e403:message(), "API access or permission denied")

            local e404 = failure.refused({ status_code = 404, error = "Provider rejected request (HTTP 404)" })
            test.eq(e404:details().code, "not_found")

            local e429 = failure.refused({ status_code = 429, error = "Provider rejected request (HTTP 429)", retry_after_ms = 5000 })
            test.eq(e429:details().code, "rate_limited")

            local e503 = failure.refused({ status_code = 503, error = "Provider rejected request (HTTP 503)", retry_after_ms = 5000, error_kind = "rate_limited" })
            test.is_true(errors.is(e503, errors.UNAVAILABLE))
            test.eq(e503:details().code, "unavailable")
            test.is_true(e503:retryable() == true)

            local vendor_rl = failure.refused({
                status_code = 403,
                error = 'Provider rejected request (HTTP 403): [{"errorCode":"REQUEST_LIMIT_EXCEEDED","message":"TotalRequests Limit exceeded."}]',
            })
            test.eq(vendor_rl:details().code, "rate_limited")

            local vendor_api = failure.refused({
                status_code = 403,
                error = 'Provider rejected request (HTTP 403): [{"errorCode":"API_DISABLED_FOR_ORG","message":"API is not enabled for this Organization or Partner"}]',
            })
            test.eq(vendor_api:details().code, "api_disabled")

            local vendor_data = failure.refused({
                status_code = 400,
                error = "Provider rejected request (HTTP 400)",
                data = { { errorCode = "INVALID_FIELD", message = "No such column Salary__c" } },
            })
            test.eq(vendor_data:details().code, "field_missing")
            test.contains(vendor_data:message(), "Salary__c")
        end)

        test.it("validates nextRecordsUrl, deduplicates SOQL fields, and reports Account in not_searched on email search", function()
            local captured_queries: { string } = {}
            local get_calls: { string } = {}
            local function fake_session(next_url: any): any
                return {
                    data = function(path: string): (any?, error?)
                        if path == "/sobjects/" then
                            return { sobjects = {
                                { name = "Account", label = "Account", queryable = true },
                                { name = "Contact", label = "Contact", queryable = true },
                                { name = "Lead", label = "Lead", queryable = true },
                            } }, nil
                        end
                        if path == "/sobjects/Account/describe" then
                            return { name = "Account", label = "Account", fields = {
                                { name = "Id", type = "id", filterable = true, sortable = true },
                                { name = "Name", type = "string", filterable = true, sortable = true },
                                { name = "Website", type = "url", filterable = true, sortable = true },
                            } }, nil
                        end
                        if path == "/sobjects/Contact/describe" or path == "/sobjects/Lead/describe" then
                            local obj = path == "/sobjects/Contact/describe" and "Contact" or "Lead"
                            return { name = obj, label = obj, fields = {
                                { name = "Id", type = "id", filterable = true, sortable = true },
                                { name = "Name", type = "string", filterable = true, sortable = true },
                                { name = "Email", type = "email", filterable = true, sortable = true },
                            } }, nil
                        end
                        if path:sub(1, 10) == "/query/?q=" then
                            captured_queries[#captured_queries + 1] = path
                            return {
                                done = next_url == nil,
                                nextRecordsUrl = next_url,
                                records = { { Id = "001000000000001AAA", Name = "Acme" } },
                            }, nil
                        end
                        return nil, failure.new("not_found")
                    end,
                    get = function(path: string): (any?, error?)
                        get_calls[#get_calls + 1] = path
                        return { done = true, records = { { Id = "001000000000002AAA", Name = "Globex" } } }, nil
                    end,
                }
            end

            -- Duplicate fields deduplication (case-insensitive)
            local listed, list_err = reader.list(fake_session(nil), {
                object = "Account",
                fields = { "Name", "Name", "name", "id", "Id" },
            })
            test.is_nil(list_err)
            test.eq(#listed.records, 1)
            local last_q = captured_queries[#captured_queries]
            -- Decoded SELECT should be "SELECT Id, Name FROM Account ..." (only one Id and one Name)
            test.contains(last_q, "SELECT%20Id%2C%20Name%20FROM%20Account")

            -- Valid nextRecordsUrl is followed
            local paged, page_err = reader.list(fake_session("/services/data/v68.0/query/01gxx0000000001-2000"), {
                object = "Account",
                limit = 2,
            })
            test.is_nil(page_err)
            test.eq(#paged.records, 2)
            test.eq(get_calls[1], "/services/data/v68.0/query/01gxx0000000001-2000")

            -- Invalid/malicious nextRecordsUrl values are rejected before s.get()
            local before_calls = #get_calls
            for _, bad_url in ipairs({
                "https://evil.example/services/data/v68.0/query/1",
                "http://evil.example/services/data/v68.0/query/1",
                "//evil.example/services/data/v68.0/query/1",
                "user@evil.example/services/data/v68.0/query/1",
                "/services/data/v68.0/query/../../sobjects/Secret",
                "/services/data/v68.0/sobjects/Account",
                "/services/data/v68.0/query/abc\r\nX-Injected: 1",
                "",
            }) do
                local bad_res, bad_err = reader.list(fake_session(bad_url), { object = "Account", limit = 2 })
                test.is_nil(bad_res, bad_url)
                test.not_nil(bad_err, bad_url)
            end
            test.eq(#get_calls, before_calls, "malicious nextRecordsUrl must never reach session.get")

            -- Search by email alone reports Account in not_searched
            local searched, search_err = reader.search(fake_session(nil), { email = "ada@acme.example" })
            test.is_nil(search_err)
            test.not_nil(searched.not_searched)
            local found_account_skip = false
            for _, entry in ipairs(searched.not_searched) do
                if entry.object == "Account" then found_account_skip = true end
            end
            test.is_true(found_account_skip, "Account must appear in not_searched when searching by email alone")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local soql = require("soql")
local address = require("address")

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
        test.it("accepts My Domain hosts", function()
            for _, host in ipairs({ "acme.my.salesforce.com", "acme--uat.sandbox.my.salesforce.com",
                "acme-dev-ed.develop.my.salesforce.com", "agency.my.salesforce.mil" }) do
                test.eq(address.host(host), host)
            end
            test.eq(address.origin("https://acme.my.salesforce.com"), "https://acme.my.salesforce.com")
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
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local json = require("json")

local BINDING = "kickside.wordpress.connection:wordpress_connection"

local function value(entry: any, key: string): any
    if type(entry) ~= "table" then return nil end
    if key == "id" or key == "kind" or key == "meta" then return entry[key] end
    if type(entry.data) == "table" then return entry.data[key] end
    return nil
end

local function meta(entry: any): any
    return type(entry) == "table" and (entry.meta or (entry.data and entry.data.meta)) or nil
end

local function get(id: string): any
    local entry, err = registry.get(id)
    test.is_nil(err)
    test.not_nil(entry, id .. " is missing")
    return entry
end

local function field(schema: any, key: string): any
    for _, item in ipairs(schema.fields or {}) do
        if item.key == key then return item end
    end
    return nil
end

local function contract(binding: any, contract_id: string): any
    for _, item in ipairs(value(binding, "contracts") or {}) do
        if type(item) == "table" and item.contract == contract_id then return item end
    end
    return nil
end

local function define_tests()
    test.describe("kickside.wordpress packaging", function()
        test.it("declares the WordPress connection binding metadata", function()
            local m = meta(get(BINDING))
            test.eq(m.provider, "wordpress")
            test.eq(m.title, "WordPress")
            test.eq(m.icon, "tabler:brand-wordpress")
            test.eq(#m.class, 1)
            test.eq(m.class[1], "connection")
        end)

        test.it("declares site_url, username and a secret application password", function()
            local m = meta(get(BINDING))
            local schema = m.credential_schema
            test.eq(#schema.fields, 3)
            test.eq(field(schema, "site_url").type, "text")
            test.is_true(field(schema, "site_url").required)
            test.eq(field(schema, "username").type, "text")
            test.is_true(field(schema, "username").required)
            local password = field(schema, "application_password")
            test.eq(password.type, "password")
            test.is_true(password.required)
            test.eq(#m.secret_fields, 1)
            test.eq(m.secret_fields[1].path[1], "application_password")
        end)

        test.it("implements the connection contracts with component_id context", function()
            local binding = get(BINDING)
            local conn = contract(binding, "kickside.connection:connection")
            test.not_nil(conn)
            test.eq(conn.context_required[1], "component_id")
            test.eq(conn.methods.test_connection, "kickside.wordpress.connection:test_connection")
            test.eq(conn.methods.discover_resources, "kickside.wordpress.connection:discover_resources")
            test.eq(contract(binding, "kickside.contract:deletable").context_required[1], "component_id")
            test.not_nil(contract(binding, "kickside.contract:component"))
        end)

        test.it("exposes reader, writer and manager traits over the two tools", function()
            test.eq(#value(get("kickside.wordpress.traits:reader"), "tools"), 1)
            test.eq(#value(get("kickside.wordpress.traits:writer"), "tools"), 1)
            test.eq(#value(get("kickside.wordpress.traits:manager"), "tools"), 2)
        end)

        test.it("closes the writer schema so it has no status or publish field", function()
            local schema = json.decode(meta(get("kickside.wordpress.traits:write_tool")).input_schema)
            test.is_false(schema.additionalProperties)
            test.is_false(schema.properties.payload.additionalProperties)
            test.is_nil(schema.properties.payload.properties.status)
            test.is_nil(schema.properties.status)
            local actions = {}
            for _, action in ipairs(schema.properties.action.enum) do actions[action] = true end
            test.is_true(actions.create_draft)
            test.is_true(actions.update_draft)
            test.is_nil(actions.publish)
        end)

        test.it("closes the reader schema", function()
            local schema = json.decode(meta(get("kickside.wordpress.traits:read_tool")).input_schema)
            test.is_false(schema.additionalProperties)
            test.eq(schema.required[1], "action")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

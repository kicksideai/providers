-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local json = require("json")

local BINDING = "kickside.wordpress.connection:wordpress_connection"
type Record = {[string]: unknown}

local function data(entry: registry.Entry): Record
    local value = entry.data
    assert(type(value) == "table", entry.id .. " is missing entry data")
    return value
end

local function get(id: string): registry.Entry
    local entry, err = registry.get(id)
    test.is_nil(err)
    assert(entry, id .. " is missing")
    return entry
end

local function field(schema: Record, key: string): Record?
    for _, item in ipairs(schema.fields or {}) do
        if type(item) == "table" and item.key == key then return item end
    end
    return nil
end

local function contract(binding: registry.Entry, contract_id: string): Record?
    for _, item in ipairs(data(binding).contracts or {}) do
        if type(item) == "table" and item.contract == contract_id then return item end
    end
    return nil
end

local function tool_schema(id: string): Record
    local encoded = get(id).meta.input_schema
    assert(type(encoded) == "string", id .. " is missing an input schema")
    local schema, err = json.decode(encoded)
    test.is_nil(err)
    assert(type(schema) == "table", id .. " must declare an object schema")
    return schema
end

local function define_tests()
    test.describe("kickside.wordpress packaging", function()
        test.it("declares the WordPress connection binding metadata", function()
            local m = get(BINDING).meta
            test.eq(m.provider, "wordpress")
            test.eq(m.title, "WordPress")
            test.eq(m.icon, "tabler:brand-wordpress")
            test.eq(#m.class, 1)
            test.eq(m.class[1], "connection")
        end)

        test.it("declares site_url, username and a secret application password", function()
            local m = get(BINDING).meta
            local schema = m.credential_schema
            assert(type(schema) == "table", "Expected a credential schema")
            test.eq(#schema.fields, 3)
            test.is_nil(field(schema, "review_required"))
            local site_url = assert(field(schema, "site_url"), "Expected a site URL field")
            test.eq(site_url.type, "text")
            test.is_true(site_url.required)
            local username = assert(field(schema, "username"), "Expected a username field")
            test.eq(username.type, "text")
            test.is_true(username.required)
            local password = assert(field(schema, "application_password"), "Expected an application password field")
            test.eq(password.label, "Application password")
            test.eq(password.help, "Create it in WordPress under Users > <user> > Application Passwords on this site. "
                .. "The account login password does not work.")
            test.eq(password.type, "password")
            test.is_true(password.required)
            test.eq(#m.secret_fields, 1)
            test.eq(m.secret_fields[1].path[1], "application_password")
        end)

        test.it("implements the connection contracts with component_id context", function()
            local binding = get(BINDING)
            local conn = assert(contract(binding, "kickside.connection:connection"), "Expected a connection contract")
            test.eq(conn.context_required[1], "component_id")
            test.eq(conn.methods.test_connection, "kickside.wordpress.connection:test_connection")
            test.eq(conn.methods.discover_resources, "kickside.wordpress.connection:discover_resources")
            local deletable = assert(contract(binding, "kickside.contract:deletable"), "Expected a deletable contract")
            local component = assert(contract(binding, "kickside.contract:component"), "Expected a component contract")
            test.eq(deletable.context_required[1], "component_id")
            test.eq(component.context_required[1], "component_id")
        end)

        test.it("keeps the five capability grants separate", function()
            local owners = {}
            for _, trait in ipairs({"reader", "editor", "publisher", "moderator", "administrator"}) do
                local entry = get("kickside.wordpress.traits:" .. trait)
                local grant = get("kickside.wordpress.security:" .. trait .. "_tools")
                local declared = {}
                for _, resource in ipairs(data(grant).policy.resources) do declared[resource] = true end
                for _, tool in ipairs(data(entry).tools) do
                    test.is_nil(owners[tool])
                    test.is_true(declared[tool])
                    owners[tool] = trait
                end
            end
            test.eq(owners["kickside.wordpress.traits:publish_tool"], "publisher")
        end)

        test.it("closes the editor schema and reserves publication for the Publisher", function()
            local schema = tool_schema("kickside.wordpress.traits:write_tool")
            test.is_false(schema.additionalProperties)
            test.is_false(schema.properties.payload.additionalProperties)
            test.eq(#schema.properties.action.enum, 1)
            test.eq(schema.properties.action.enum[1], "create_draft")
            for _, status in ipairs(schema.properties.payload.properties.status.enum) do
                test.is_false(status == "publish" or status == "future")
            end
        end)

        test.it("scopes outbound denies to every authenticated entry", function()
            for _, id in ipairs({
                "kickside.wordpress.connection:test_connection", "kickside.wordpress.connection:discover_resources",
                "kickside.wordpress.traits:read_tool", "kickside.wordpress.traits:write_tool",
            }) do
                local found = {}
                for _, policy in ipairs(data(get(id)).security.policies) do found[policy] = true end
                test.is_true(found["kickside.wordpress.security:deny_private_http"], id)
                test.is_true(found["kickside.wordpress.security:deny_plain_http"], id)
            end
        end)

        test.it("registers source and sink ports for generic automation", function()
            test.not_nil(get("kickside.wordpress.source:posts"))
            test.not_nil(get("kickside.wordpress.source:pages"))
            test.not_nil(get("kickside.wordpress.source:content_attachment"))
            test.not_nil(get("kickside.wordpress.sink:draft"))
        end)

        test.it("closes the reader schema", function()
            local schema = tool_schema("kickside.wordpress.traits:read_tool")
            test.is_false(schema.additionalProperties)
            test.eq(schema.required[1], "action")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

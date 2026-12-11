-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local json = require("json")

local BINDING = "kickside.wordpress.connection:wordpress_connection"

local function value(entry: {[string]: unknown}, key: string): {[string]: unknown}
    if type(entry) ~= "table" then return nil end
    if key == "id" or key == "kind" or key == "meta" then return entry[key] end
    if type(entry.data) == "table" then return entry.data[key] end
    return nil
end

local function meta(entry: {[string]: unknown}): {[string]: unknown}
    return type(entry) == "table" and (entry.meta or (entry.data and entry.data.meta)) or nil
end

local function get(id: string): {[string]: unknown}
    local entry, err = registry.get(id)
    test.is_nil(err)
    test.not_nil(entry, id .. " is missing")
    return entry
end

local function field(schema: {[string]: unknown}, key: string): {[string]: unknown}
    for _, item in ipairs(schema.fields or {}) do
        if item.key == key then return item end
    end
    return nil
end

local function contract(binding: {[string]: unknown}, contract_id: string): {[string]: unknown}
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
            test.is_nil(field(schema, "review_required"))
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
            test.eq(contract(binding, "kickside.contract:component").context_required[1], "component_id")
        end)

        test.it("keeps the five capability grants separate", function()
            local owners = {}
            for _, trait in ipairs({"reader", "editor", "publisher", "moderator", "administrator"}) do
                local entry = get("kickside.wordpress.traits:" .. trait)
                local grant = get("kickside.wordpress.security:" .. trait .. "_tools")
                local declared = {}
                for _, resource in ipairs(value(grant, "policy").resources) do declared[resource] = true end
                for _, tool in ipairs(value(entry, "tools")) do
                    test.is_nil(owners[tool])
                    test.is_true(declared[tool])
                    owners[tool] = trait
                end
            end
            test.eq(owners["kickside.wordpress.traits:publish_tool"], "publisher")
        end)

        test.it("closes the editor schema and reserves publication for the Publisher", function()
            local schema = json.decode(meta(get("kickside.wordpress.traits:write_tool")).input_schema)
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
                for _, policy in ipairs(value(get(id), "security").policies) do found[policy] = true end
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
            local schema = json.decode(meta(get("kickside.wordpress.traits:read_tool")).input_schema)
            test.is_false(schema.additionalProperties)
            test.eq(schema.required[1], "action")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

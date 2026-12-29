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

        test.it("declares site_url, username, application_password, and optional WooCommerce fields", function()
            local m = get(BINDING).meta
            test.eq(m.read_access, "admin")
            local schema = m.credential_schema
            assert(type(schema) == "table", "Expected a credential schema")
            test.eq(#schema.fields, 7)
            test.is_nil(field(schema, "review_required"))
            local site_url = assert(field(schema, "site_url"), "Expected a site URL field")
            test.eq(site_url.type, "url")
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

            local wc_key = assert(field(schema, "wc_consumer_key"), "Expected optional wc_consumer_key field")
            test.eq(wc_key.type, "password")
            test.is_false(wc_key.required)
            local wc_secret = assert(field(schema, "wc_consumer_secret"), "Expected optional wc_consumer_secret field")
            test.eq(wc_secret.type, "password")
            test.is_false(wc_secret.required)
            local wc_mode = assert(field(schema, "wc_access_mode"), "Expected optional wc_access_mode field")
            test.eq(wc_mode.type, "select")
            test.is_false(wc_mode.required)
            test.eq(wc_mode.default, "read_only")
            local wc_wh = assert(field(schema, "wc_webhook_secret"), "Expected optional wc_webhook_secret field")
            test.eq(wc_wh.type, "password")
            test.is_false(wc_wh.required)

            local secrets = {}
            for _, sf in ipairs(m.secret_fields) do secrets[sf.path[1]] = true end
            test.eq(#m.secret_fields, 4)
            test.is_true(secrets.application_password)
            test.is_true(secrets.wc_consumer_key)
            test.is_true(secrets.wc_consumer_secret)
            test.is_true(secrets.wc_webhook_secret)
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

        test.it("keeps the five WordPress and two WooCommerce capability grants separate with zero wildcards in commerce grants", function()
            local owners = {}
            for _, trait in ipairs({"reader", "editor", "publisher", "moderator", "administrator", "commerce_reader", "commerce_manager"}) do
                local entry = get("kickside.wordpress.traits:" .. trait)
                local grant = get("kickside.wordpress.security:" .. trait .. "_tools")
                local declared = {}
                for _, resource in ipairs(data(grant).policy.resources) do
                    declared[resource] = true
                    if trait == "commerce_reader" or trait == "commerce_manager" then
                        test.is_nil(tostring(resource):find("*", 1, true), "commerce grant must not contain wildcard: " .. tostring(resource))
                    end
                end
                for _, tool in ipairs(data(entry).tools) do
                    test.is_nil(owners[tool])
                    test.is_true(declared[tool])
                    owners[tool] = trait
                end
            end
            test.eq(owners["kickside.wordpress.traits:publish_tool"], "publisher")
            test.eq(owners["kickside.wordpress.traits:wc_list_products"], "commerce_reader")
            test.eq(owners["kickside.wordpress.traits:wc_create_product"], "commerce_manager")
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

        test.it("registers source, sink, webhook, and doc ports for WordPress and WooCommerce", function()
            test.not_nil(get("kickside.wordpress.source:posts"))
            test.not_nil(get("kickside.wordpress.source:pages"))
            test.not_nil(get("kickside.wordpress.source:content_attachment"))
            test.not_nil(get("kickside.wordpress.sink:draft"))
            test.not_nil(get("kickside.wordpress.source:wc_products"))
            test.not_nil(get("kickside.wordpress.source:wc_orders"))
            test.not_nil(get("kickside.wordpress.source:wc_customers"))
            local wc_sink = get("kickside.wordpress.sink:wc_product_sink")
            test.eq(wc_sink.meta.delivery, "at_most_once")
            test.eq(wc_sink.meta.input_shape, "record")
            local wc_port = get("kickside.wordpress.sink:wc_product")
            test.not_nil(data(wc_port).operations.upsert)
            test.not_nil(get("kickside.wordpress.woocommerce:verify_wc_webhook_signature"))
            test.not_nil(get("kickside.wordpress.woocommerce:normalize_wc_webhook_payload"))
            test.not_nil(get("kickside.wordpress.docs:pages.woocommerce_setup"))
            test.not_nil(get("kickside.wordpress.docs:pages.woocommerce_sync_and_webhooks"))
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

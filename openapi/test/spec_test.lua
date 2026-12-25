-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for OpenAPI 3.x / Swagger 2.0 parsing, $ref resolution, filtering, and path substitution.

local test = require("test")
local json = require("json")
local spec = require("spec")
local url_guard = require("url_guard")

local SAMPLE_OAS3 = json.encode({
    openapi = "3.0.3",
    info = { title = "Acme Orders API", version = "1.2.0" },
    servers = { { url = "https://api.acme.example/v1" } },
    components = {
        schemas = {
            OrderCreate = {
                type = "object",
                required = { "sku", "qty" },
                properties = {
                    sku = { type = "string" },
                    qty = { type = "integer" },
                },
            },
            Node = {
                type = "object",
                properties = {
                    next = { ["$ref"] = "#/components/schemas/Node" },
                },
            },
        },
    },
    paths = {
        ["/orders"] = {
            get = {
                operationId = "listOrders",
                summary = "List customer orders",
                tags = { "orders" },
                parameters = {
                    { name = "status", ["in"] = "query", schema = { type = "string" } },
                },
                responses = { ["200"] = { description = "OK" } },
            },
            post = {
                operationId = "createOrder",
                summary = "Create an order",
                tags = { "orders" },
                requestBody = {
                    required = true,
                    content = {
                        ["application/json"] = { schema = { ["$ref"] = "#/components/schemas/OrderCreate" } },
                    },
                },
                responses = { ["201"] = { description = "Created" } },
            },
        },
        ["/orders/{order_id}"] = {
            parameters = {
                { name = "order_id", ["in"] = "path", required = true, schema = { type = "string" } },
            },
            get = {
                operationId = "getOrder",
                summary = "Get one order",
                tags = { "orders" },
                responses = { ["200"] = { description = "OK" } },
            },
            delete = {
                operationId = "deleteOrder",
                summary = "Cancel an order",
                tags = { "orders", "admin" },
                responses = { ["204"] = { description = "Deleted" } },
            },
        },
        ["/health"] = {
            head = {
                summary = "Health probe",
                tags = { "system" },
                responses = { ["200"] = { description = "OK" } },
            },
            post = {
                operationId = "cycleNode",
                summary = "Test recursive schema",
                tags = { "system" },
                requestBody = {
                    content = {
                        ["application/json"] = { schema = { ["$ref"] = "#/components/schemas/Node" } },
                    },
                },
                responses = { ["200"] = { description = "OK" } },
            },
        },
    },
})

local function define_tests()
    test.describe("openapi spec parser", function()
        test.it("parses OpenAPI 3.0 operations, expands local $refs safely, and splits read/write", function()
            local cat, err = spec.parse(SAMPLE_OAS3)
            test.is_nil(err)
            test.eq(cat.title, "Acme Orders API")
            test.eq(cat.version, "1.2.0")
            test.eq(#cat.operations, 6)

            local create_op = assert(spec.find_operation(cat, "createOrder"))
            test.eq(create_op.method, "POST")
            test.eq(create_op.kind, "write")
            test.eq(create_op.request_body.schema.properties.sku.type, "string")

            local get_op = assert(spec.find_operation(cat, "getOrder"))
            test.eq(get_op.kind, "read")
            test.eq(#get_op.parameters, 1)
            test.eq(get_op.parameters[1].name, "order_id")

            local head_op = assert(spec.find_operation(cat, nil, "HEAD", "/health"))
            test.eq(head_op.kind, "read")
        end)

        test.it("filters operations by tag, query, method, kind, and paginates", function()
            local cat = assert(spec.parse(SAMPLE_OAS3))
            local writes = spec.list_operations(cat, { kind = "write" })
            test.eq(writes.total, 3)

            local admin = spec.list_operations(cat, { tag = "ADMIN" })
            test.eq(admin.total, 1)
            test.eq(admin.operations[1].operation_id, "deleteOrder")

            local searched = spec.list_operations(cat, { query = "cancel" })
            test.eq(searched.total, 1)

            local p1 = spec.list_operations(cat, { limit = 2, offset = 0 })
            test.eq(#p1.operations, 2)
            test.is_true(p1.has_more)
            local p2 = spec.list_operations(cat, { limit = 2, offset = 4 })
            test.eq(#p2.operations, 2)
            test.is_false(p2.has_more)
        end)

        test.it("supports basic Swagger 2.0 specs", function()
            local sw2 = json.encode({
                swagger = "2.0",
                info = { title = "Legacy API", version = "2.0" },
                paths = {
                    ["/items"] = {
                        get = { operationId = "listItems", responses = { ["200"] = {} } },
                    },
                },
            })
            local cat, err = spec.parse(sw2)
            test.is_nil(err)
            test.eq(cat.spec_version, "2.0")
            test.eq(#cat.operations, 1)
        end)

        test.it("rejects invalid JSON, unsupported versions, and missing paths", function()
            for _, raw in ipairs({
                "",
                "not json",
                json.encode({ openapi = "1.0.0", paths = {} }),
                json.encode({ info = { title = "no version" }, paths = {} }),
                json.encode({ openapi = "3.0.0" }),
            }) do
                local cat, err = spec.parse(raw)
                test.is_nil(cat)
                test.not_nil(err)
            end
        end)

        test.it("substitutes path params safely and rejects traversal/separators", function()
            local ok, err = spec.substitute_path("/orders/{id}", { id = "ord 123" }, url_guard.encode_component)
            test.is_nil(err)
            test.eq(ok, "/orders/ord%20123")

            local miss, m_err = spec.substitute_path("/orders/{id}", {}, url_guard.encode_component)
            test.is_nil(miss)
            test.not_nil(m_err)

            for _, evil in ipairs({ "..", "a/b", "a\\b", "%2e%2e", "a%2fb" }) do
                local bad, b_err = spec.substitute_path("/orders/{id}", { id = evil }, url_guard.encode_component)
                test.is_nil(bad, evil)
                test.not_nil(b_err, evil)
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }

local test = require("test")
local service = require("service")
local connection = require("connection")
local driver = require("driver")
local registry = require("registry")
local json = require("json")
local types = require("types")
local function cases()
    test.describe("Airtable API contracts", function()
        test.it("declares the Connection client contract it imports", function()
            local dependency = registry.get("kickside.airtable:dep.kickside.connection")
            test.eq(dependency.data.component, "kickside/connection")
            test.eq(dependency.data.version, ">=0.5.9")
        end)
        test.it("publishes separate public reader/writer capabilities", function()
            for _, direction in ipairs({"reader", "writer"}) do
                local row, err = registry.get("kickside.airtable.traits:" .. direction)
                test.is_nil(err)
                test.eq(row.meta.type, "agent.trait")
                test.eq(row.meta.provider, "airtable")
                test.eq(row.meta.public, true)
            end
        end)
        test.it("publishes OAuth and access-token authentication without binaries", function()
            local oauth = registry.get("kickside.airtable.oauth:provider")
            test.eq(oauth.data.connector_contract.implementation_id, "kickside.oauth:base_connector")
            local client_id_env = registry.get("kickside.airtable.oauth:client_id")
            test.is_true(client_id_env.meta.private, "oauth client_id env must be marked private")
            local binding = registry.get("kickside.airtable.connection:connection")
            test.eq(binding.meta.credential_schema.fields[1].type, "password")
        end)

        test.it("discovers selectable and drillable bases with accurate boolean has_more and drills into tables", function()
            local orig_base = connection._base
            local orig_service = connection._service
            connection._base = { component_id = function() return "conn-1", nil end }
            local last_list_bases_params: any = nil
            connection._service = {
                config = service.config,
                new = function()
                    return {
                        run = function(action: string, params: any)
                            if action == "list_bases" then
                                last_list_bases_params = params
                                if params.offset == "next-page" then
                                    return { success = true, data = { bases = { { id = "app2", name = "CRM" } } } }, nil
                                end
                                return {
                                    success = true,
                                    data = { bases = { { id = "app1", name = "Roadmap" } } },
                                    next_cursor = "next-page",
                                }, nil
                            elseif action == "list_tables" then
                                test.eq(params.base_id, "app1")
                                return {
                                    success = true,
                                    data = { tables = { { id = "tbl1", name = "Tasks" } } },
                                }, nil
                            end
                            return { success = false, error = "unexpected action" }, nil
                        end,
                    }
                end,
            }
            local ok, test_err = pcall(function()
                local page1, err1 = connection.discover_resources({})
                test.is_nil(err1)
                test.is_true(page1.success)
                test.eq(page1.next_cursor, "next-page")
                test.eq(page1.has_more, true)
                test.eq(#page1.resources, 1)
                test.eq(page1.resources[1].type, "airtable_base")
                test.eq(page1.resources[1].name, "Roadmap")
                test.eq(page1.resources[1].selectable, true)
                test.eq(page1.resources[1].drillable, true)

                local page2, err2 = connection.discover_resources({ cursor = "next-page" })
                test.is_nil(err2)
                test.eq(page2.has_more, false)
                test.is_nil(page2.next_cursor)

                for _, bad_cursor in ipairs({ "", 123, { "x" } }) do
                    local ignored, ierr = connection.discover_resources({ cursor = bad_cursor })
                    test.is_nil(ierr)
                    test.is_nil(last_list_bases_params.offset, "non-string or empty cursor must not set offset param")
                    test.eq(ignored.resources[1].id, "app1")
                end

                local tables, err3 = connection.discover_resources({ parent_id = "app1" })
                test.is_nil(err3)
                test.eq(#tables.resources, 1)
                test.eq(tables.resources[1].type, "airtable_table")
                test.eq(tables.resources[1].id, "tbl1")
                test.eq(tables.resources[1].parent_id, "app1")
                test.eq(tables.resources[1].selectable, true)
                test.eq(tables.resources[1].drillable, false)
            end)
            connection._base = orig_base
            connection._service = orig_service
            if not ok then error(test_err) end
        end)
        test.it("rejects a write through a read capability before resolving credentials", function()
            local client = {connect = function() error("must not resolve credentials") end}
            local run = service.new({client = client}).run
            for name, operation in pairs(service.config.operations) do
                if operation.write then
                    local result, err = run(name, {}, nil, false)
                    test.is_nil(result)
                    test.is_true(errors.is(err, errors.INVALID))
                end
            end
        end)
        test.it("rejects unknown fields before resolving credentials", function()
            local client = {connect = function() error("must not resolve credentials") end}
            local run = service.new({client = client}).run
            for name, operation in pairs(service.config.operations) do
                local result, err = run(name, {__unexpected = "https://attacker.test"}, nil, operation.write)
                test.is_nil(result)
                test.is_true(errors.is(err, errors.INVALID))
            end
        end)
        test.it("keeps the tool and runtime schemas identical for every action", function()
            local count = 0
            for _, direction in ipairs({"read", "write"}) do
                local tool = registry.get("kickside.airtable.traits:" .. direction .. "_tool")
                local schema = json.decode(tool.meta.input_schema)
                for _, variant in ipairs(schema.oneOf) do
                    local name = variant.properties.action.enum[1]
                    local operation = service.config.operations[name]
                    test.not_nil(operation)
                    test.eq(operation.write, direction == "write")
                    test.eq(json.encode(variant.properties.params), (json.encode(operation.schema)))
                    count = count + 1
                end
            end
            test.eq(count, 25)
        end)
    end)
end
return {run = test.run_cases(cases)}

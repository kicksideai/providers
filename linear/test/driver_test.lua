local test = require("test")
local service = require("service")
local connection = require("connection")
local base = require("base")
local driver = require("driver")
local registry = require("registry")
local security = require("security")
local json = require("json")
local types = require("types")
local upstream = require("upstream")
local function cases()
    test.describe("Linear API contracts", function()
        test.it("declares the Connection client contract it imports", function()
            local dependency = registry.get("kickside.linear:dep.kickside.connection")
            test.eq(dependency.data.component, "kickside/connection")
            test.eq(dependency.data.version, ">=0.5.9")
        end)
        test.it("publishes separate public reader/writer capabilities", function()
            for _, direction in ipairs({"reader", "writer"}) do
                local row, err = registry.get("kickside.linear.traits:" .. direction)
                test.is_nil(err)
                test.eq(row.meta.type, "agent.trait")
                test.eq(row.meta.provider, "linear")
                test.eq(row.meta.public, true)
            end
        end)
        test.it("publishes OAuth and access-token authentication without binaries", function()
            local oauth = registry.get("kickside.linear.oauth:provider")
            test.eq(oauth.data.connector_contract.implementation_id, "kickside.oauth:base_connector")
            local binding = registry.get("kickside.linear.connection:connection")
            test.eq(binding.meta.credential_schema.fields[1].type, "password")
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
        test.it("matches official mutation input fields and required values", function()
            for name, expected in pairs(upstream) do
                local input = service.config.operations[name].schema.properties.input
                local allowed = {}; for _, field in ipairs(expected.fields) do allowed[field] = true end
                for field in pairs(input.properties) do test.eq(allowed[field], true, name .. ": " .. field) end
                local required = {}; for _, field in ipairs(input.required) do required[field] = true end
                for _, field in ipairs(expected.required) do test.eq(required[field], true, name .. ": required " .. field) end
            end
        end)
        test.it("keeps the tool and runtime schemas identical for every action", function()
            local count = 0
            for _, direction in ipairs({"read", "write"}) do
                local tool = registry.get("kickside.linear.traits:" .. direction .. "_tool")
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
            test.eq(count, 43)
        end)
        test.it("discovers Linear teams as selectable rows and tolerates an answer without nodes", function()
            local component_id, new = base.component_id, service.new
            local data: any = {nodes = {{id = "team-1", name = "Engineering"}, {id = "team-2"}}}
            base.component_id = function(): (string?, error?) return "lin-conn-1", nil end
            service.new = function(): any
                return {run = function(action: string, params: any, id: string?): (any, any?)
                    test.eq(action, "list_teams")
                    test.eq(id, "lin-conn-1")
                    test.eq(params.after, "cur-1")
                    return {success = true, data = data, next_cursor = "cur-2", has_more = true}, nil
                end}
            end
            local listed, listed_err = connection.discover_resources({cursor = "cur-1"})
            data = "not-a-table"
            local empty, empty_err = connection.discover_resources({cursor = "cur-1"})
            base.component_id, service.new = component_id, new

            test.is_nil(listed_err)
            test.is_true(listed.success)
            test.eq(#listed.resources, 2)
            test.eq(listed.resources[1].type, "linear_team")
            test.eq(listed.resources[1].id, "team-1")
            test.eq(listed.resources[1].name, "Engineering")
            test.is_true(listed.resources[1].selectable)
            test.eq(listed.resources[2].name, "team-2")
            test.is_true(listed.resources[2].selectable)
            test.eq(listed.next_cursor, "cur-2")
            test.is_true(listed.has_more)
            test.is_nil(empty_err)
            test.eq(#empty.resources, 0)
        end)
        test.it("publishes exact-ID module_access without wildcards or secret policy grants", function()
            local decl = assert(registry.get("kickside.linear.security:module_access"))
            local rt = assert(registry.get("kickside.linear.security:module_runtime"))
            test.is_true(#decl.data.policy.resources > 0)
            test.eq(#decl.data.policy.resources, #rt.data.policy.resources)
            for _, resource in ipairs(decl.data.policy.resources) do
                test.is_nil((tostring(resource):find("*", 1, true)), "wildcard resource forbidden: " .. tostring(resource))
            end
            local policy = assert(security.policy("kickside.linear.security:module_access"))
            local actor = security.new_actor("linear-member", {})
            test.eq(policy:evaluate(actor, "registry.get", "kickside.linear.connection:connection"), "allow")
            test.eq(policy:evaluate(actor, "funcs.call", "kickside.linear.traits:read_tool"), "allow")
            test.eq(policy:evaluate(actor, "registry.get", "kickside.linear.security:secret_context_read"), "undefined")
            test.eq(policy:evaluate(actor, "registry.get", "kickside.linear.oauth:client_secret"), "undefined")
        end)
    end)
end
return {run = test.run_cases(cases)}

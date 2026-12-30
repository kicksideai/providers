local test = require("test")
local service = require("service")
local driver = require("driver")
local registry = require("registry")
local security = require("security")
local json = require("json")
local types = require("types")
local upstream = require("upstream")
local connection_impl = require("connection_impl")
local base = require("base")
local function cases()
    test.describe("Box API contracts", function()
        test.it("publishes separate public reader/writer capabilities", function()
            for _, direction in ipairs({"reader", "writer"}) do
                local row, err = registry.get("kickside.box.traits:" .. direction)
                test.is_nil(err)
                test.eq(row.meta.type, "agent.trait")
                test.eq(row.meta.provider, "box")
                test.eq(row.meta.public, true)
            end
        end)
        test.it("publishes OAuth and access-token authentication without binaries", function()
            local oauth = registry.get("kickside.box.oauth:provider")
            test.eq(oauth.data.connector_contract.implementation_id, "kickside.oauth:base_connector")
            test.eq(oauth.data.connector_contract.context_values.oauth_use_pkce, false)
            test.eq(oauth.data.connector_contract.context_values.oauth_pkce_method, "S256")
            local binding = registry.get("kickside.box.connection:connection")
            test.eq(binding.meta.credential_schema.fields[1].type, "password")
        end)

        test.it("scopes module_access and module_runtime to exact IDs without wildcards", function()
            for _, policy_id in ipairs({ "kickside.box.security:module_access", "kickside.box.security:module_runtime" }) do
                local decl = assert(registry.get(policy_id))
                for _, res in ipairs(decl.data.policy.resources) do
                    test.is_nil((tostring(res):find("*", 1, true)), policy_id .. " must not use wildcard: " .. tostring(res))
                end
            end
            local policy = assert(security.policy("kickside.box.security:module_access"))
            local actor = security.new_actor("box-member", {})
            test.eq(policy:evaluate(actor, "registry.get", "kickside.box.connection:connection"), "allow")
            for _, forbidden in ipairs({
                "kickside.box.client:service",
                "kickside.box.security:secret_context_read",
                "kickside.box.oauth:client_secret",
                "kickside.box.connection:implementation",
            }) do
                test.eq(policy:evaluate(actor, "registry.get", forbidden), "undefined", forbidden)
                test.eq(policy:evaluate(actor, "funcs.call", forbidden), "undefined", forbidden)
            end
        end)

        test.it("covers the administrator's client settings in module access", function()
            local policy = assert(security.policy("kickside.box.security:module_access"))
            local actor = security.new_actor("settings-member", {})
            for _, id in ipairs({ "kickside.box.oauth:setting_client_id", "kickside.box.oauth:setting_client_secret" }) do
                test.not_nil(registry.get(id), id)
                test.eq(policy:evaluate(actor, "registry.get", id), "allow", id)
            end
        end)

        test.it("discover_resources marks items selectable/drillable and honors parent_id", function()
            local orig_cid = base.component_id
            local orig_new = service.new
            local seen_params: any = nil
            base.component_id = function(): (string?, error?) return "box-conn-1", nil end
            service.new = function(): any
                return {
                    run = function(_action: string, params: any): (any, any)
                        seen_params = params
                        return {
                            success = true,
                            data = {
                                entries = {
                                    { type = "folder", id = "100", name = "Finance" },
                                    { type = "file", id = "200", name = "Budget.xlsx" },
                                },
                            },
                            next_cursor = "m2",
                            has_more = true,
                        }, nil
                    end,
                }
            end
            local root_res, root_err = connection_impl.discover_resources({})
            test.is_nil(root_err)
            test.is_true(root_res.success)
            test.eq(seen_params.folder_id, "0")
            test.eq(root_res.resources[1].selectable, true)
            test.eq(root_res.resources[1].drillable, true)
            test.is_nil(root_res.resources[1].parent_id)
            test.eq(root_res.resources[2].selectable, true)
            test.eq(root_res.resources[2].drillable, false)

            local child_res, child_err = connection_impl.discover_resources({ parent_id = "100" })
            test.is_nil(child_err)
            test.is_true(child_res.success)
            test.eq(seen_params.folder_id, "100")
            test.eq(child_res.resources[1].parent_id, "100")

            local bad_res, bad_err = connection_impl.discover_resources({ parent_id = "../escape" })
            base.component_id = orig_cid
            service.new = orig_new
            test.is_nil(bad_res)
            test.is_true(errors.is(bad_err, errors.INVALID))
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
        test.it("matches the pinned upstream route and query contracts", function()
            local contracts = {}
            for _, operation in ipairs(upstream) do
                contracts[operation.method .. " " .. operation.path:gsub("{[^}]+}", "{}")] = operation
            end
            for name, operation in pairs(service.config.operations) do
                local contract = contracts[operation.method .. " " .. operation.path:gsub("{[^}]+}", "{}")]
                test.not_nil(contract, name .. " has no upstream API route")
                local allowed = {}
                for _, field in ipairs(contract.queryParams) do allowed[field] = true end
                for _, field in ipairs(operation.query) do test.eq(allowed[field], true, name .. ": unsupported query " .. field) end
            end
        end)
        test.it("keeps the tool and runtime schemas identical for every action", function()
            local count = 0
            for _, direction in ipairs({"read", "write"}) do
                local tool = registry.get("kickside.box.traits:" .. direction .. "_tool")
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
            test.eq(count, 63)
        end)
    end)
end
return {run = test.run_cases(cases)}

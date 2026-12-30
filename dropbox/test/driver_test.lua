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
    test.describe("Dropbox API contracts", function()
        test.it("publishes separate public reader/writer capabilities", function()
            for _, direction in ipairs({"reader", "writer"}) do
                local row, err = registry.get("kickside.dropbox.traits:" .. direction)
                test.is_nil(err)
                test.eq(row.meta.type, "agent.trait")
                test.eq(row.meta.provider, "dropbox")
                test.eq(row.meta.public, true)
            end
        end)
        test.it("publishes OAuth and access-token authentication without binaries", function()
            local oauth = registry.get("kickside.dropbox.oauth:provider")
            test.eq(oauth.data.connector_contract.implementation_id, "kickside.oauth:base_connector")
            local binding = registry.get("kickside.dropbox.connection:connection")
            test.eq(binding.meta.credential_schema.fields[1].type, "password")
        end)

        test.it("scopes module_access and module_runtime to exact IDs without wildcards", function()
            for _, policy_id in ipairs({ "kickside.dropbox.security:module_access", "kickside.dropbox.security:module_runtime" }) do
                local decl = assert(registry.get(policy_id))
                for _, res in ipairs(decl.data.policy.resources) do
                    test.is_nil((tostring(res):find("*", 1, true)), policy_id .. " must not use wildcard: " .. tostring(res))
                end
            end
            local policy = assert(security.policy("kickside.dropbox.security:module_access"))
            local actor = security.new_actor("dropbox-member", {})
            test.eq(policy:evaluate(actor, "registry.get", "kickside.dropbox.connection:connection"), "allow")
            for _, forbidden in ipairs({
                "kickside.dropbox.client:service",
                "kickside.dropbox.security:secret_context_read",
                "kickside.dropbox.oauth:client_secret",
                "kickside.dropbox.connection:implementation",
            }) do
                test.eq(policy:evaluate(actor, "registry.get", forbidden), "undefined", forbidden)
                test.eq(policy:evaluate(actor, "funcs.call", forbidden), "undefined", forbidden)
            end
        end)

        test.it("covers the administrator's client settings in module access", function()
            local policy = assert(security.policy("kickside.dropbox.security:module_access"))
            local actor = security.new_actor("settings-member", {})
            for _, id in ipairs({ "kickside.dropbox.oauth:setting_client_id", "kickside.dropbox.oauth:setting_client_secret" }) do
                test.not_nil(registry.get(id), id)
                test.eq(policy:evaluate(actor, "registry.get", id), "allow", id)
            end
        end)

        test.it("discover_resources marks items selectable/drillable and honors parent_id", function()
            local orig_cid = base.component_id
            local orig_new = service.new
            local seen_action: string? = nil
            local seen_params: any = nil
            base.component_id = function(): (string?, error?) return "dbx-conn-1", nil end
            service.new = function(): any
                return {
                    run = function(action: string, params: any): (any, any)
                        seen_action = action
                        seen_params = params
                        return {
                            success = true,
                            data = {
                                entries = {
                                    { [".tag"] = "folder", id = "id:folder-1", name = "Reports" },
                                    { [".tag"] = "file", id = "id:file-1", name = "Q1.pdf" },
                                },
                            },
                            next_cursor = "c2",
                            has_more = true,
                        }, nil
                    end,
                }
            end
            local root_res, root_err = connection_impl.discover_resources({})
            test.is_nil(root_err)
            test.is_true(root_res.success)
            test.eq(seen_action, "list_folder")
            test.eq(seen_params.path, "")
            test.eq(root_res.resources[1].selectable, true)
            test.eq(root_res.resources[1].drillable, true)
            test.is_nil(root_res.resources[1].parent_id)
            test.eq(root_res.resources[2].selectable, true)
            test.eq(root_res.resources[2].drillable, false)

            local child_res, child_err = connection_impl.discover_resources({ parent_id = "id:folder-1" })
            test.is_nil(child_err)
            test.is_true(child_res.success)
            test.eq(seen_action, "list_folder")
            test.eq(seen_params.path, "id:folder-1")
            test.eq(child_res.resources[1].parent_id, "id:folder-1")

            local slash_res, slash_err = connection_impl.discover_resources({ parent_id = "/" })
            test.is_nil(slash_err)
            test.is_true(slash_res.success)
            test.eq(seen_action, "list_folder")
            test.eq(seen_params.path, "")
            test.is_nil(slash_res.resources[1].parent_id)

            local page_res, page_err = connection_impl.discover_resources({ cursor = "c2" })
            test.is_nil(page_err)
            test.is_true(page_res.success)
            test.eq(seen_action, "continue_list_folder")
            test.eq(seen_params.cursor, "c2")

            local bad_res, bad_err = connection_impl.discover_resources({ parent_id = "relative-bad" })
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
        test.it("matches upstream API/content routing and RPC body conventions", function()
            for name, operation in pairs(service.config.operations) do
                local contract = upstream[name]
                test.not_nil(contract)
                test.eq(operation.path, contract.path)
                test.eq(operation.endpoint or "api", contract.endpoint)
                if contract.mode ~= "rpc" then test.eq(operation.mode, contract.mode) end
                if contract.null_body then test.eq(operation.mode, "null") end
            end
        end)
        test.it("keeps the tool and runtime schemas identical for every action", function()
            local count = 0
            for _, direction in ipairs({"read", "write"}) do
                local tool = registry.get("kickside.dropbox.traits:" .. direction .. "_tool")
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
            test.eq(count, 34)
        end)
    end)
end
return {run = test.run_cases(cases)}

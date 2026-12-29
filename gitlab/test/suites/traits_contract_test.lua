-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")
local json = require("json")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local NS = "kickside.gitlab"
local READ_TOOL = NS .. ".traits:read_tool"
local WRITE_TOOL = NS .. ".traits:write_tool"

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function scope(): any
    return assert(security.new_scope({ assert(security.policy("app:user")) }))
end

local function actor(prefix: string): any
    return assert(security.new_actor(prefix .. "-" .. uuid.v7(), {}))
end

local function define_tests()
    test.describe("GitLab traits and read_tool/write_tool boundaries", function()
        test.it("declares reader, writer, and manager with exact tool sets and closed context schema", function()
            local cases = {
                { name = "reader", tools = { READ_TOOL } },
                { name = "writer", tools = { WRITE_TOOL } },
                { name = "manager", tools = { READ_TOOL, WRITE_TOOL } },
            }
            for _, spec in ipairs(cases) do
                local trait = assert(registry.get(NS .. ".traits:" .. spec.name))
                test.eq(trait.meta.type, "agent.trait")
                test.is_true(trait.meta.public)
                test.eq(trait.meta.provider, "gitlab")
                test.eq(trait.meta.web_component, "kickside-connection-trait-picker")
                test.is_false(trait.meta.context_schema.additionalProperties)
                test.eq(trait.meta.context_schema.required[1], "connection_id")
                test.eq(#trait.data.tools, #spec.tools)
                for i, id in ipairs(spec.tools) do
                    test.eq(trait.data.tools[i], id)
                end
            end
        end)

        test.it("enforces closed schemas, MCP scopes, approval on write_tool, and secret-context policies", function()
            local r = assert(registry.get(READ_TOOL))
            local w = assert(registry.get(WRITE_TOOL))

            local rs = assert(json.decode(tostring(r.meta.input_schema)))
            local ws = assert(json.decode(tostring(w.meta.input_schema)))
            test.is_false(rs.additionalProperties)
            test.is_false(ws.additionalProperties)

            test.is_true(has_item(r.meta.mcp.required_scopes, "state.read"))
            test.is_false(has_item(r.meta.mcp.required_scopes, "state.write"))
            test.is_true(has_item(w.meta.mcp.required_scopes, "state.read"))
            test.is_true(has_item(w.meta.mcp.required_scopes, "state.write"))
            test.is_true(type(w.meta.approval) == "table" and w.meta.approval.required == true)

            for _, entry in ipairs({ r, w }) do
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:secret_context_dispatch"))
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:secret_context_read"))
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:deny_private_http"))
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:deny_plain_http"))
                test.is_true(has_item(entry.data.security.policies, NS .. ".security:deny_metadata_http"))
            end
        end)

        test.it("fails closed when read_tool or write_tool is called without actor, connection, or with an unknown connection", function()
            local user = actor("gl-neg")
            local missing = uuid.v4()
            local calls = {
                { id = READ_TOOL, args = { action = "viewer" } },
                { id = WRITE_TOOL, args = { action = "create_issue", project = "acme/core", payload = { title = "Denied" } } },
            }
            for _, spec in ipairs(calls) do
                local anon_out, anon_err = funcs.new():with_context({ connection_id = missing }):call(spec.id, spec.args)
                test.is_true(anon_err ~= nil or (type(anon_out) == "table" and anon_out.success == false), spec.id .. " anon")

                local no_conn_out, no_conn_err = funcs.new():with_actor(user):with_scope(scope()):call(spec.id, spec.args)
                test.is_true(no_conn_err ~= nil or (type(no_conn_out) == "table" and no_conn_out.success == false), spec.id .. " no_conn")

                local bad_out, bad_err = funcs.new():with_actor(user):with_scope(scope())
                    :with_context({ connection_id = missing }):call(spec.id, spec.args)
                test.is_true(bad_err ~= nil or (type(bad_out) == "table" and bad_out.success == false), spec.id .. " missing")
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }

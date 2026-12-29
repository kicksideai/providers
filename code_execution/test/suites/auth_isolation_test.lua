-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local RUN_CODE_TOOL = "kickside.code_execution.traits:run_code_tool"
local RECOMMEND_TOOL = "kickside.code_execution.traits:recommend_tools_tool"
local ECHO = "app:stub_echo_tool"
local SECRET = "app:stub_secret_tool"

local function suite_scope(): any
    return assert(security.new_scope({ assert(security.policy("app:code_execution_suite_policy")) }))
end

local function member_scope(): any
    return assert(security.new_scope({ assert(security.policy("app:code_execution_member_policy")) }))
end

local function actor(prefix: string): any
    return assert(security.new_actor(prefix .. "-" .. uuid.v7(), {}))
end

local function define_tests()
    test.describe("Code execution auth and sandbox isolation", function()
        test.it("declares closed trait schema and requires approval on RunCode", function()
            local trait = assert(registry.get("kickside.code_execution.traits:code_execution"))
            test.eq(trait.meta.type, "agent.trait")
            test.is_true(trait.meta.public)
            test.is_false(trait.meta.context_schema.additionalProperties)
            test.not_nil(trait.meta.context_schema.properties.tool_ids)

            local run_tool = assert(registry.get(RUN_CODE_TOOL))
            test.is_true(type(run_tool.meta.approval) == "table" and run_tool.meta.approval.required == true)

            local rec_tool = assert(registry.get(RECOMMEND_TOOL))
            test.eq(rec_tool.meta.type, "tool")
        end)

        test.it("ignores model-supplied tool_ids and keeps ungranted tools unreachable", function()
            local out, err = funcs.new()
                :with_actor(actor("cx-widen"))
                :with_scope(suite_scope())
                :with_context({ tool_ids = { ECHO } })
                :call(RUN_CODE_TOOL, {
                    tool_ids = { ECHO, SECRET },
                    code = [[
                        local secret = sdk.tools["app:stub_secret_tool"]
                        return { has_echo = sdk.tools["app:stub_echo_tool"] ~= nil, has_secret = secret ~= nil, list = sdk.list() }
                    ]],
                })
            test.is_nil(err, tostring(err))
            test.is_true(out.success, tostring(out.error))
            test.is_true(out.result.has_echo)
            test.is_false(out.result.has_secret)
            test.eq(#out.result.list, 1)
            test.eq(out.result.list[1], ECHO)
        end)

        test.it("blocks raw host modules and restricts os to safe time helpers inside the sandbox", function()
            local user = actor("cx-sandbox")
            for _, mod in ipairs({ "http", "http_client", "io", "process", "sql", "fs", "exec", "system" }) do
                local out, err = funcs.new()
                    :with_actor(user)
                    :with_scope(suite_scope())
                    :with_context({ tool_ids = { ECHO } })
                    :call(RUN_CODE_TOOL, {
                        code = string.format([[ local m = require(%q); return m ]], mod),
                    })
                test.is_nil(err, mod .. ": " .. tostring(err))
                test.is_false(out.success, "sandbox must block " .. mod)
            end

            local os_out, os_err = funcs.new()
                :with_actor(user)
                :with_scope(suite_scope())
                :with_context({ tool_ids = { ECHO } })
                :call(RUN_CODE_TOOL, {
                    code = [[
                        local m = require("os")
                        return {
                            execute = m.execute ~= nil,
                            getenv = m.getenv ~= nil,
                            remove = m.remove ~= nil,
                            rename = m.rename ~= nil,
                            exit = m.exit ~= nil,
                            tmpname = m.tmpname ~= nil,
                            setlocale = m.setlocale ~= nil,
                        }
                    ]],
                })
            test.is_nil(os_err, tostring(os_err))
            test.is_true(os_out.success, tostring(os_out.error))
            for k, present in pairs(os_out.result) do
                test.is_false(present, "sandbox os must not expose " .. k)
            end
        end)

        test.it("keeps caller identity bound inside RunCode and prevents spoofing another actor", function()
            local alice = actor("cx-alice")
            local bob = actor("cx-bob")
            local out_a, err_a = funcs.new()
                :with_actor(alice)
                :with_scope(suite_scope())
                :with_context({ tool_ids = { ECHO } })
                :call(RUN_CODE_TOOL, {
                    code = [[ local r, e = sdk.tools["app:stub_echo_tool"]({ message = "from-alice" }); return { r = r, e = e } ]],
                })
            local out_b, err_b = funcs.new()
                :with_actor(bob)
                :with_scope(suite_scope())
                :with_context({ tool_ids = { ECHO } })
                :call(RUN_CODE_TOOL, {
                    code = [[ local r, e = sdk.tools["app:stub_echo_tool"]({ message = "from-bob" }); return { r = r, e = e } ]],
                })
            test.is_nil(err_a); test.is_nil(err_b)
            test.is_true(out_a.success, tostring(out_a.error))
            test.is_true(out_b.success, tostring(out_b.error))
            test.eq(out_a.result.r.actor_id, alice:id())
            test.eq(out_b.result.r.actor_id, bob:id())
            test.neq(out_a.result.r.actor_id, out_b.result.r.actor_id)
        end)

        test.it("denies a member scope without registry.get from discovering or calling ungranted tools", function()
            local out, err = funcs.new()
                :with_actor(actor("cx-member"))
                :with_scope(member_scope())
                :with_context({ tool_ids = { ECHO } })
                :call(RUN_CODE_TOOL, {
                    code = [[
                        local secret = sdk.tools["app:stub_secret_tool"]
                        if secret then return { leaked = true, value = secret({}) } end
                        return { leaked = false, count = #sdk.list() }
                    ]],
                })
            if err ~= nil then
                test.is_nil(out)
            else
                test.is_true(out.success == false or (type(out.result) == "table" and out.result.leaked == false))
            end
        end)

        test.it("refuses RecommendTools with empty need", function()
            local out, err = funcs.new()
                :with_actor(actor("cx-rec"))
                :with_scope(suite_scope())
                :with_context({ tool_ids = { ECHO } })
                :call(RECOMMEND_TOOL, {})
            test.is_nil(err)
            test.is_false(out.success)
            test.contains(out.error, "need is required")
        end)

        test.it("allows tool_access holders to invoke RunCode via its internal run_code_dispatch while denying direct run_code calls", function()
            local tool_scope = assert(security.new_scope({
                assert(security.policy("kickside.code_execution.security:code_execution_tools")),
            }))
            local caller = actor("cx-tool-only")

            -- Direct un-gated kickside.code_execution:run_code is NOT authorized by code_execution_tools
            test.eq(tool_scope:evaluate(caller, "funcs.call", "kickside.code_execution:run_code"), "undefined")
            test.eq(tool_scope:evaluate(caller, "funcs.call", RUN_CODE_TOOL), "allow")

            -- Invoking through approval-gated run_code_tool works under a tool_access-only scope
            -- because run_code_tool attaches the private run_code_dispatch policy
            local tool_out, tool_err = funcs.new()
                :with_actor(caller)
                :with_scope(tool_scope)
                :with_context({ tool_ids = {} })
                :call(RUN_CODE_TOOL, { code = "return 6 * 7" })
            test.is_nil(tool_err, tostring(tool_err))
            test.is_true(tool_out.success, tostring(tool_out.error))
            test.eq(tool_out.result, 42)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

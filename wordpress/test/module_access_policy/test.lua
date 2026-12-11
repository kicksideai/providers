-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local security = require("security")

local function define_tests()
    test.describe("WordPress module access", function()
        test.it("grants connection and source dispatch and keeps tools opt-in", function()
            local policy_id = "kickside.wordpress.security:module_access"
            local declaration = assert(registry.get(policy_id))
            test.eq(declaration.meta.intent, "module_access")
            test.eq(declaration.meta.surface, "kickside.wordpress")
            test.is_true(declaration.meta.private ~= true)
            local member = assert(security.policy(policy_id))
            local actor = assert(security.new_actor("module-member", {}))
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.connection:test_connection"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.source:pull_posts"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.traits:read_tool"), "undefined")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.component.system:read_runtime_context"), "undefined")
            test.eq(member:evaluate(actor, "funcs.call", "unrelated.module:list.endpoint"), "undefined")
        end)

        test.it("requires the Editor grant to open and dispatch all four writable bindings", function()
            local member = assert(security.policy("kickside.wordpress.security:module_access"))
            local editor = assert(security.new_scope({
                assert(security.policy("kickside.wordpress.security:editor_tools")),
                assert(security.policy("kickside.wordpress.security:editor_writable_bindings")),
            }))
            local actor = assert(security.new_actor("module-member", {}))
            for _, name in ipairs({"draft", "content", "media", "assign_terms"}) do
                local binding = "kickside.wordpress.sink:" .. name .. "_sink"
                local write = "kickside.wordpress.sink:" .. name .. "_write"
                test.eq(member:evaluate(actor, "contract.open", binding), "undefined")
                test.eq(editor:evaluate(actor, "contract.open", binding), "allow")
                test.eq(member:evaluate(actor, "funcs.call", write), "undefined")
                test.eq(editor:evaluate(actor, "funcs.call", write), "allow")
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {run = function(options) return run_cases(options) end}

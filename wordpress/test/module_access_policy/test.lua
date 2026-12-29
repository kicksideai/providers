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

        test.it("keeps WooCommerce tools opt-in and requires Commerce Manager for wc_product_sink", function()
            local member = assert(security.policy("kickside.wordpress.security:module_access"))
            local editor = assert(security.new_scope({
                assert(security.policy("kickside.wordpress.security:editor_tools")),
                assert(security.policy("kickside.wordpress.security:editor_writable_bindings")),
            }))
            local commerce_reader = assert(security.policy("kickside.wordpress.security:commerce_reader_tools"))
            local commerce_manager = assert(security.new_scope({
                assert(security.policy("kickside.wordpress.security:commerce_manager_tools")),
                assert(security.policy("kickside.wordpress.security:commerce_writable_bindings")),
            }))
            local actor = assert(security.new_actor("module-member", {}))

            -- Sources, non-tool webhook verifier, and docs are available to module members.
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.source:pull_wc_products"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.source:pull_wc_orders"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.source:pull_wc_customers"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.woocommerce:verify_wc_webhook_signature"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.woocommerce:normalize_wc_webhook_payload"), "allow")
            test.eq(member:evaluate(actor, "registry.get", "kickside.wordpress.docs:pages.woocommerce_setup"), "allow")

            -- Zero tool-policy shadowing in module_access.
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.traits:wc_list_products"), "undefined")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.traits:wc_create_product"), "undefined")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.traits:wc_verify_webhook"), "undefined")

            -- Zero privilege escalation: Editor cannot open or invoke wc_product_sink.
            test.eq(member:evaluate(actor, "contract.open", "kickside.wordpress.sink:wc_product_sink"), "undefined")
            test.eq(editor:evaluate(actor, "contract.open", "kickside.wordpress.sink:wc_product_sink"), "undefined")
            test.eq(editor:evaluate(actor, "funcs.call", "kickside.wordpress.sink:wc_product_write"), "undefined")
            test.eq(commerce_reader:evaluate(actor, "contract.open", "kickside.wordpress.sink:wc_product_sink"), "undefined")

            -- Commerce Manager can open and invoke wc_product_sink, and cannot touch WP draft_sink.
            test.eq(commerce_manager:evaluate(actor, "contract.open", "kickside.wordpress.sink:wc_product_sink"), "allow")
            test.eq(commerce_manager:evaluate(actor, "funcs.call", "kickside.wordpress.sink:wc_product_write"), "allow")
            test.eq(commerce_manager:evaluate(actor, "contract.open", "kickside.wordpress.sink:draft_sink"), "undefined")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {run = function(options) return run_cases(options) end}

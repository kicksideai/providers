-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local security = require("security")

local function define_tests()
    test.describe("WordPress module access", function()
        test.it("grants the connection, its sources and every tool", function()
            local policy_id = "kickside.wordpress.security:module_access"
            local declaration = assert(registry.get(policy_id))
            test.eq(declaration.meta.intent, "module_access")
            test.eq(declaration.meta.surface, "kickside.wordpress")
            test.is_true(declaration.meta.private ~= true)
            local member = assert(security.policy(policy_id))
            local actor = assert(security.new_actor("module-member", {}))
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.connection:test_connection"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.source:pull_posts"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.traits:read_tool"), "allow")
            for _, tool in ipairs({"write_tool", "publish_tool", "comment_moderate", "settings_update", "user_read"}) do
                test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.traits:" .. tool), "allow", tool)
            end
            test.eq(member:evaluate(actor, "funcs.call", "kickside.component.system:read_runtime_context"), "undefined")
            test.eq(member:evaluate(actor, "funcs.call", "unrelated.module:list.endpoint"), "undefined")
        end)

        test.it("opens and dispatches all four writable bindings with module access", function()
            local member = assert(security.policy("kickside.wordpress.security:module_access"))
            local actor = assert(security.new_actor("module-member", {}))
            for _, name in ipairs({"draft", "content", "media", "assign_terms"}) do
                test.eq(member:evaluate(actor, "contract.open", "kickside.wordpress.sink:" .. name .. "_sink"), "allow")
                test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.sink:" .. name .. "_write"), "allow")
            end
        end)

        test.it("includes every WooCommerce tool and the product writer", function()
            local member = assert(security.policy("kickside.wordpress.security:module_access"))
            local actor = assert(security.new_actor("module-member", {}))

            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.source:pull_wc_products"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.source:pull_wc_orders"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.source:pull_wc_customers"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.woocommerce:verify_wc_webhook_signature"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.woocommerce:normalize_wc_webhook_payload"), "allow")
            test.eq(member:evaluate(actor, "registry.get", "kickside.wordpress.docs:pages.woocommerce_setup"), "allow")

            for _, tool in ipairs({"wc_list_products", "wc_create_product", "wc_verify_webhook"}) do
                test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.traits:" .. tool), "allow", tool)
            end
            test.eq(member:evaluate(actor, "contract.open", "kickside.wordpress.sink:wc_product_sink"), "allow")
            test.eq(member:evaluate(actor, "funcs.call", "kickside.wordpress.sink:wc_product_write"), "allow")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {run = function(options) return run_cases(options) end}

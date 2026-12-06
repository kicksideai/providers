-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local security = require("security")
local blocks = require("settings_blocks")

local NAMESPACE = "kickside.mail.mailgun"

return {run = test.run_cases(function()
    test.describe("Mailgun settings in System Settings", function()
        test.it("describes host requirements and their scalar values", function()
            for _, name in ipairs({"us_api_base_url", "eu_api_base_url", "sending_domain"}) do
                local requirement = assert(registry.get(NAMESPACE .. ":" .. name))
                test.eq("string", requirement.meta.value_type)
                test.is_true(type(requirement.meta.description) == "string" and #requirement.meta.description > 0)
            end
        end)

        test.it("declares its namespace for discovery by composite Mail settings", function()
            local descriptors = assert(registry.find({["meta.type"] = "kickside.mail.driver"}))
            local count = 0
            for _, descriptor in ipairs(descriptors) do
                if descriptor.data.settings_ns == NAMESPACE then
                    count = count + 1
                    test.is_nil(descriptor.data.ui_component)
                end
            end
            test.eq(1, count)
        end)

        test.it("grants descriptor discovery to delivery administrators and Mail transports", function()
            local id = NAMESPACE .. ":driver"
            local admin_policy = assert(security.policy(NAMESPACE .. ".security:driver_admin"))
            local runtime_policy = assert(security.policy(NAMESPACE .. ".security:module_runtime"))
            local actor = assert(security.new_actor("delivery-admin", {}))
            for _, policy in ipairs({admin_policy, runtime_policy}) do
                local scope = assert(security.new_scope({policy}))
                test.eq("allow", scope:evaluate(actor, "registry.get", id))
                test.eq("allow", scope:evaluate(actor, "registry.find", id))
            end
            local declaration = assert(registry.get(NAMESPACE .. ".security:module_runtime"))
            local groups = {}
            for _, group in ipairs(declaration.data.groups) do groups[group] = true end
            test.is_true(groups["kickside.mail.security:transports"])
        end)

        test.it("leaves its settings namespace for the composite Mail block", function()
            for _, block in ipairs(blocks.declared()) do
                test.neq(NAMESPACE, block.namespace)
                for _, namespace in ipairs(block.namespaces or {}) do
                    test.neq(NAMESPACE, namespace)
                end
            end
        end)
    end)
end)}

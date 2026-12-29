local test = require("test")
local registry = require("registry")
local security = require("security")

local function compose(policy_id: string): any
    local policies, seen = {}, {}
    local function include(id: string)
        if seen[id] then return end
        seen[id] = true
        local entry, entry_err = registry.get(id)
        test.is_nil(entry_err, id)
        test.not_nil(entry, id)
        local policy, policy_err = security.policy(id)
        test.is_nil(policy_err, id)
        policies[#policies + 1] = policy
        for _, child in ipairs(entry.meta.includes or {}) do include(child) end
    end
    include(policy_id)
    local scope, scope_err = security.new_scope(policies)
    test.is_nil(scope_err)
    return scope
end

local function define_tests()
    test.describe("Module access composition", function()
        test.it("declares least-privilege discovery, exact-ID runtime, and member scope requirement", function()
            local policy_id = "kickside.asr.security:module_access"
            local declaration, declaration_err = registry.get(policy_id)
            test.is_nil(declaration_err)
            test.not_nil(declaration)
            test.is_true(type(declaration.meta.title) == "string" and declaration.meta.title ~= "")
            test.eq(declaration.meta.intent, "module_access")
            test.eq(declaration.meta.surface, "kickside.asr")
            test.is_true(declaration.meta.private ~= true)

            -- module_access must NOT grant funcs.call or contract.call directly.
            local direct = assert(security.policy(policy_id))
            local actor = security.new_actor("module-member", {})
            test.eq(direct:evaluate(actor, "registry.get", "kickside.asr:stage_implementation"), "allow")
            test.eq(direct:evaluate(actor, "funcs.call", "kickside.asr:stage"), "undefined")
            test.eq(direct:evaluate(actor, "contract.call", "kickside.asr:transcriber"), "undefined")
            test.eq(direct:evaluate(actor, "registry.get", "kickside.asr.security:module_access"), "undefined")

            -- Included runtime policies must be private and free of wildcards.
            for _, child_id in ipairs(declaration.meta.includes or {}) do
                local child = assert(registry.get(child_id))
                test.eq(child.meta.private, true, child_id)
                for _, res in ipairs(child.data.policy.resources or {}) do
                    test.is_nil(tostring(res):find("*", 1, true), child_id .. " must not use wildcards: " .. tostring(res))
                end
            end

            -- user_security_scope must bind all three policies to kickside.security.groups:members.
            local req, req_err = registry.get("kickside.asr.security:user_security_scope")
            test.is_nil(req_err)
            test.not_nil(req)
            test.eq(req.kind, "ns.requirement")
            test.eq(req.data.default, "kickside.security.groups:members")
            test.eq(req.meta.value_kind, "security.scope")
            test.eq(#req.data.targets, 3)
        end)

        test.it("admits owned member endpoints and rejects other modules", function()
            local scope = compose("kickside.asr.security:module_access")
            local actor = security.new_actor("module-member", {})
            local endpoints, find_err = registry.find({ [".kind"] = "http.endpoint" })
            test.is_nil(find_err)
            for _, entry in ipairs(endpoints) do
                local id = tostring(entry.id)
                test.eq(scope:evaluate(actor, "access", id), "undefined", id)
            end
            for _, id in ipairs({ "unrelated.module:list.endpoint", "kickside.asr_extension:list.endpoint" }) do
                test.eq(scope:evaluate(actor, "access", id), "undefined", id)
            end
        end)

        test.it("grants exact-ID transcriber contract and stage call without wildcard funcs.call", function()
            local scope = compose("kickside.asr.security:module_access")
            local actor = security.new_actor("module-member", {})
            test.eq(scope:evaluate(actor, "registry.get", "kickside.asr:stage_implementation"), "allow")
            test.eq(scope:evaluate(actor, "contract.open", "kickside.asr:transcriber"), "allow")
            test.eq(scope:evaluate(actor, "contract.call", "kickside.asr:transcriber"), "allow")
            test.eq(scope:evaluate(actor, "funcs.call", "kickside.asr:stage"), "allow")
            -- Non-stage entries and security namespace must NOT receive funcs.call or funcs.security.
            test.eq(scope:evaluate(actor, "funcs.call", "kickside.asr:stage_implementation"), "undefined")
            test.eq(scope:evaluate(actor, "funcs.call", "kickside.asr:unlisted_func"), "undefined")
            test.eq(scope:evaluate(actor, "funcs.security", "kickside.asr:stage"), "undefined")
            test.eq(scope:evaluate(actor, "funcs.call", "kickside.asr.security:module_access"), "undefined")
            for _, action in ipairs({ "access", "registry.get", "funcs.call" }) do
                test.eq(scope:evaluate(actor, action, "unrelated.module:list.endpoint"), "undefined", action)
            end
        end)
    end)
end
local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

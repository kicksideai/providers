local test = require("test")
local funcs = require("funcs")
local security = require("security")
local registry = require("registry")
local json = require("json")

local function caller(): any
    local actor, actor_err = security.new_actor("fixture", {})
    if actor_err then error(tostring(actor_err)) end
    local policies = {}
    for _, id in ipairs({ "app:request_scope", "app:private_scope" }) do
        local policy, err = security.policy(id)
        if err then error(tostring(err)) end
        policies[#policies + 1] = policy
    end
    local scope, scope_err = security.new_scope(policies)
    if scope_err then error(tostring(scope_err)) end
    return funcs.new():with_actor(actor):with_scope(scope)
end

local function define_tests()
    test.describe("subject-only WebScout agent calls", function()
        test.it("declares only the subject as required on each tool", function()
            for tool, subject in pairs({ read = "url", links = "url", search = "query" }) do
                local entry, err = registry.get("kickside.webscout.traits:" .. tool)
                test.is_nil(err)
                local schema, decode_err = json.decode(entry.meta.input_schema)
                test.is_nil(decode_err)
                test.eq(#schema.required, 1)
                test.eq(schema.required[1], subject)
            end
        end)

        test.it("reads a native page when the agent supplies only its URL", function()
            local entry, entry_err = registry.get("app:fixture")
            test.is_nil(entry_err)
            local content, err = caller():call("kickside.webscout.traits:read", { url = entry.data.url })
            test.is_nil(err)
            test.contains(content, "NORTHWIND-NATIVE-731")
        end)

        test.it("declares read, links, and search on the web_researcher trait", function()
            local trait, err = registry.get("kickside.webscout.traits:web_researcher")
            test.is_nil(err)
            local declared = {}
            for _, id in ipairs(trait.data.tools) do
                declared[id] = true
            end
            test.is_true(declared["kickside.webscout.traits:read"])
            test.is_true(declared["kickside.webscout.traits:links"])
            test.is_true(declared["kickside.webscout.traits:search"])
        end)

        test.it("extracts unique native links without fragments when the agent supplies only the page URL", function()
            local entry, entry_err = registry.get("app:fixture")
            test.is_nil(entry_err)
            local links, err = caller():call("kickside.webscout.traits:links", { url = entry.data.url })
            test.is_nil(err)
            local origin = entry.data.url:match("^https?://[^/]+")
            test.is_true(links.absolute_only)
            test.eq(links.total_links, 2)
            local seen = {}
            for _, link in ipairs(links.links) do
                test.is_nil(link:find("#", 1, true))
                seen[link] = true
            end
            test.is_true(seen[origin .. "/orders"])
            test.is_true(seen[origin .. "/suppliers"])
        end)
    end)
end

return { run = test.run_cases(define_tests) }

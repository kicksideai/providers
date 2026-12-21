-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local contract = require("contract")
local funcs = require("funcs")
local security = require("security")

local SETTINGS_NS = "kickside.webscout"
local API_KEY = "fixture-google-key"
local ENGINE_ID = "fixture-engine-id"

local function caller(): any
    local actor, actor_err = security.new_actor("fixture", {})
    if actor_err then error(tostring(actor_err)) end
    local policies = {}
    for _, id in ipairs({ "app:admin", "app:private_scope" }) do
        local policy, err = security.policy(id)
        if err then error(tostring(err)) end
        policies[#policies + 1] = policy
    end
    local scope, scope_err = security.new_scope(policies)
    if scope_err then error(tostring(scope_err)) end
    return funcs.new():with_actor(actor):with_scope(scope)
end

local function settings_client(): any
    local actor, actor_err = security.new_actor("settings-admin", {})
    if actor_err then error(tostring(actor_err)) end
    local policy, pol_err = security.policy("app:admin")
    if pol_err then error(tostring(pol_err)) end
    local scope, scope_err = security.new_scope({ policy })
    if scope_err then error(tostring(scope_err)) end
    local def, def_err = contract.get("kickside.settings:settings")
    if def_err or not def then error("settings contract unavailable: " .. tostring(def_err)) end
    local inst, open_err = (def :: any):with_actor(actor):with_scope(scope):open()
    if open_err or not inst then error("settings contract open failed: " .. tostring(open_err)) end
    return inst
end

local function define_tests()
    test.describe("WebScout Google origin search", function()
        local saved = {}

        test.before_each(function()
            saved = {}
            local settings = settings_client()
            for _, key in ipairs({ "search_provider", "google_search_api_key", "google_search_engine_id" }) do
                local prev = settings:get({ namespace = SETTINGS_NS, key = key })
                saved[key] = prev and prev.success and prev.value or nil
            end
        end)

        test.after_each(function()
            local settings = settings_client()
            for key, prev in pairs(saved) do
                if prev ~= nil then
                    settings:set({ namespace = SETTINGS_NS, key = key, value = prev })
                elseif settings.delete then
                    settings:delete({ namespace = SETTINGS_NS, key = key })
                else
                    settings:set({ namespace = SETTINGS_NS, key = key, value = "" })
                end
            end
        end)

        test.it("reads persisted Google settings and searches through endpoint_api over loopback HTTP", function()
            local settings = settings_client()
            for key, value in pairs({
                search_provider = "google",
                google_search_api_key = API_KEY,
                google_search_engine_id = ENGINE_ID,
            }) do
                local res, err = settings:set({ namespace = SETTINGS_NS, key = key, value = value })
                test.is_nil(err)
                test.is_true(res and res.success)
            end

            local out, err = caller():call("kickside.webscout.traits:search", { query = "sample orders" })
            test.is_nil(err)
            test.eq(out.count, 1)
            test.eq(out.results[1].title, "Result for sample orders")
            test.eq(out.results[1].link, "https://example.invalid/orders")
        end)
    end)
end

return { run = test.run_cases(define_tests) }

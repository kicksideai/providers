-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local contract = require("contract")
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")

local SETTINGS_NS = "kickside.webscout"
local PROVIDER_ID = "kickside.webscout.providers.google:provider"
local LOOPBACK_URL = "http://127.0.0.1:19134/customsearch/v1"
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
        local original_provider = nil

        test.before_each(function()
            saved = {}
            original_provider = assert(registry.get(PROVIDER_ID))
            local overridden = assert(registry.get(PROVIDER_ID))
            overridden.data.endpoints.api = LOOPBACK_URL
            local change = assert(registry.snapshot()):changes()
            assert(change:update(overridden))
            local _, change_err = change:apply()
            assert(not change_err, tostring(change_err))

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
            if original_provider then
                local restore = assert(registry.snapshot()):changes()
                assert(restore:update(original_provider))
                local _, restore_err = restore:apply()
                assert(not restore_err, tostring(restore_err))
                original_provider = nil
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

        test.it("redacts api key and engine id on real loopback transport errors", function()
            local unreachable = assert(registry.get(PROVIDER_ID))
            unreachable.data.endpoints.api = "http://127.0.0.1:19139/customsearch/v1"
            local change = assert(registry.snapshot()):changes()
            assert(change:update(unreachable))
            local _, change_err = change:apply()
            assert(not change_err, tostring(change_err))

            local settings = settings_client()
            local secret_key = "live-secret-google-key-98765"
            local secret_engine = "live-secret-engine-id-54321"
            for key, value in pairs({
                search_provider = "google",
                google_search_api_key = secret_key,
                google_search_engine_id = secret_engine,
            }) do
                local res, err = settings:set({ namespace = SETTINGS_NS, key = key, value = value })
                test.is_nil(err)
                test.is_true(res and res.success)
            end

            local out, err = caller():call("kickside.webscout.traits:search", { query = "unreachable test", timeout = 2 })
            test.is_nil(out)
            test.not_nil(err)
            test.is_true(errors.is(err, errors.UNAVAILABLE))
            local text = tostring(err)
            test.contains(text, "Search request failed")
            test.is_nil((text:find(secret_key, 1, true)))
            test.is_nil((text:find(secret_engine, 1, true)))
        end)

        test.it("denies cloud metadata endpoint_api even under admin wildcard-allow scope", function()
            local metadata_target = assert(registry.get(PROVIDER_ID))
            metadata_target.data.endpoints.api = "http://169.254.169.254/latest/meta-data/"
            local change = assert(registry.snapshot()):changes()
            assert(change:update(metadata_target))
            local _, change_err = change:apply()
            assert(not change_err, tostring(change_err))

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

            local out, err = caller():call("kickside.webscout.traits:search", { query = "metadata ssrf probe", timeout = 2 })
            test.is_nil(out)
            test.not_nil(err)
            test.is_true(errors.is(err, errors.UNAVAILABLE))
            local text = tostring(err)
            test.contains(text, "not allowed")
            test.contains(text, "169.254.169.254")
        end)
    end)
end

return { run = test.run_cases(define_tests) }

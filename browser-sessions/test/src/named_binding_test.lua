-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- An app that names its own session store keeps the page and the card of this module, and nothing goes to the table.
local registry = require("registry")
local test = require("test")
local helper = require("helper")
local contract = require("contract")
local security = require("security")

local run = test.run_cases(function()
    test.describe("another session store", function()
        test.it("the store that the app names takes the place of the encrypted table", function()
            test.eq(registry.get("wippy.browser.store:config").data.binding, "wippy.browser.store:memory_binding")
            test.eq(registry.get("wippy.browser.notice:config").data.binding, "kickside.browser_sessions.notice:binding")
        end)

        test.it("a browser shows the sign-in that the other store has", function()
            local ann = "ann-elsewhere"
            local made = assert(helper.browsers(ann, "create", { title = "Shop", start_url = "https://shop.example/" }))
            test.is_false(assert(helper.browsers(ann, "get", { browser_id = made.browser_id })).signed_in)
            local def = assert(contract.get("wippy.browser:session_store"))
            local store: any = assert(def:with_actor(security.new_actor(ann, {})):with_scope(assert(security.named_scope("app:member")):with(assert(security.policy("app:allow_funcs")))):open("wippy.browser.store:memory_binding"))
            assert(store:save({ name = made.name, state = "{}", cookies = 1, origins = 0 }))
            local seen = assert(helper.browsers(ann, "get", { browser_id = made.browser_id }))
            test.is_true(seen.signed_in)
            test.is_true(#seen.saved_at > 0)
        end)
    end)
end)

return { run = function(o) return run(o) end }

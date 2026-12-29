-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local registry = require("registry")
local json = require("json")
local fs = require("fs")

local MODULE = "kickside.browser_sessions"

local function named(text: string, name: string): boolean
    return string.find(text, "- `" .. name .. "`", 1, true) ~= nil
end

-- Each page starts with the licence of its source, which no reader sees, and then with its title.
local LICENCE_LINE = "<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->\n"

local function define_tests()
    test.describe("the README and the guides", function()
        test.it("the wiki of the Hub and the documentation of the app have the same pages", function()
            local wiki = assert(registry.get(MODULE .. ":definition")).data.wiki
            local pages: { [string]: string } = {}
            for _, entry in ipairs(assert(registry.find({ ["meta.type"] = "wippy.documentation.page" }))) do
                if string.find(entry.id, MODULE .. ".docs:", 1, true) == 1 then pages[entry.data.path] = entry.data.content end
            end
            local count = 0
            for path, text in pairs(wiki) do
                count = count + 1
                test.ok(#text > 200)
                test.eq(string.sub(text, 1, #LICENCE_LINE + 2), LICENCE_LINE .. "# ")
                test.eq(pages[path], text)
                pages[path] = nil
            end
            test.eq(count, 8)
            test.is_nil(next(pages))
        end)

        test.it("the files of the page come with the module", function()
            local files = assert(fs.get(MODULE .. ":ui_fs"))
            local meta = assert(json.decode(assert(files:readfile("wippy-meta.json"))))
            test.eq(meta.wippy.tagName, "kickside-browser")
            local chunks = 0
            for entry in assert(files:readdir("/")) do
                if string.match(entry.name, "%.js$") then
                    chunks = chunks + 1
                    test.ok(#assert(files:readfile(entry.name)) > 0)
                end
            end
            test.ok(chunks >= 6)
        end)

        test.it("the README links each guide and names each parameter of the install", function()
            local data = assert(registry.get(MODULE .. ":definition")).data
            for path in pairs(data.wiki) do test.contains(data.readme, "/wiki/" .. path) end
            local seen = 0
            for _, entry in ipairs(assert(registry.find({ [".kind"] = "ns.requirement" }))) do
                if string.find(entry.id, MODULE, 1, true) == 1 then
                    seen = seen + 1
                    local name = string.match(entry.id, ":(.+)$")
                    if not named(data.readme, name) then test.eq(entry.id, "in the README") end
                end
            end
            test.ok(seen >= 8)
        end)

        test.it("the app connects the settings of wippy/browser as the README says", function()
            test.eq(assert(registry.get("wippy.browser.admin:status.endpoint")).meta.router, "app:api")
            test.eq(assert(registry.get("wippy.browser.admin:ui_static")).meta.server, "app:gateway")
            test.eq(assert(registry.get("wippy.browser.security:manage")).data.groups[1], "app:admins")
            test.eq(assert(registry.get("wippy.browser.store:config")).data.binding, MODULE .. ".store:binding")
        end)

        test.it("the guide for agents names each action of the tools", function()
            local guide = assert(registry.get(MODULE .. ":definition")).data.wiki["guides/agents.md"]
            for _, name in ipairs({ "sessions_read", "sessions_manage" }) do
                local meta = assert(registry.get(MODULE .. ".traits:" .. name)).meta
                test.contains(guide, "`" .. meta.llm_alias .. "`")
                for _, action in ipairs(assert(json.decode(meta.input_schema)).properties.action.enum) do test.contains(guide, "`" .. action .. "`") end
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }

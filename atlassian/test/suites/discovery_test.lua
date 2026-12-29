local test = require("test")
local connection = require("connection")
local function run(jira: any, confluence: any): any
    return connection.discover_resources({}, {
        open = function() return { jira_base = "jira", confluence_base = "confluence", deployment = "cloud" }, nil end,
        get = function(_conn: any, url: string) return url:sub(1, 4) == "jira" and jira or confluence end,
    })
end
local function define_tests()
    test.describe("Atlassian resource discovery", function()
        test.it("reports both inaccessible products with their provider status", function()
            local result = run({ success = false, error = "bad credential", status_code = 401 },
                { success = false, error = "forbidden", status_code = 403 })
            test.is_false(result.success)
            test.eq(result.error, "Jira: bad credential (HTTP 401); Confluence: forbidden (HTTP 403)")
        end)
        test.it("fails with the typed connection and transport errors", function()
            local failure = errors.new({ kind = errors.UNAVAILABLE, message = "connection reset" })
            local opened, open_err = connection.discover_resources({}, { open = function() return nil, failure end })
            test.is_nil(opened)
            test.eq(open_err, failure)
            local sent, send_err = connection.discover_resources({}, {
                open = function() return { deployment = "cloud", jira_base = "j", confluence_base = "c" }, nil end,
                get = function() return nil, failure end,
            })
            test.is_nil(sent)
            test.eq(send_err, failure)
        end)
        test.it("accepts an empty accessible product while the other refuses", function()
            local result = run({ success = true, data = { values = {} } }, { success = false, error = "not enabled" })
            test.is_true(result.success)
            test.eq(#result.resources, 0)
        end)
        test.it("returns each accessible product's typed resources marked selectable", function()
            local result = run({ success = true, data = { values = { { id = "1", key = "PROJ", name = "Project" } } } },
                { success = true, data = { results = { { id = "2", key = "SPACE", name = "Space" } } } })
            test.is_true(result.success)
            test.eq(#result.resources, 2)
            test.eq(result.resources[1].type, "jira_project")
            test.is_true(result.resources[1].selectable)
            test.eq(result.resources[2].type, "confluence_space")
            test.is_true(result.resources[2].selectable)
            test.is_nil(result.next_cursor)
        end)
        test.it("paginates Jira projects and Confluence spaces beyond 100 via cursor", function()
            local urls: { string } = {}
            local deps = {
                open = function() return { jira_base = "jira", confluence_base = "confluence", deployment = "cloud" }, nil end,
                get = function(_conn: any, url: string)
                    urls[#urls + 1] = url
                    if url:sub(1, 4) == "jira" then
                        if url:find("startAt=1", 1, true) then
                            return { success = true, data = { startAt = 1, total = 2, isLast = true, values = { { id = "p2", key = "P2", name = "Two" } } } }
                        end
                        return { success = true, data = { startAt = 0, total = 2, isLast = false, values = { { id = "p1", key = "P1", name = "One" } } } }
                    end
                    if url:find("start=1", 1, true) then
                        return { success = true, data = { start = 1, results = { { id = "s2", key = "S2", name = "Space 2" } }, _links = {} } }
                    end
                    return { success = true, data = { start = 0, results = { { id = "s1", key = "S1", name = "Space 1" } }, _links = { next = "/space?start=1&limit=100" } } }
                end,
            }
            local page1 = connection.discover_resources({}, deps)
            test.is_true(page1.success)
            test.eq(#page1.resources, 2)
            test.not_nil(page1.next_cursor)
            local page2 = connection.discover_resources({ cursor = page1.next_cursor }, deps)
            test.is_true(page2.success)
            test.eq(#page2.resources, 2)
            test.eq(page2.resources[1].key, "P2")
            test.eq(page2.resources[2].key, "S2")
            test.is_nil(page2.next_cursor)
            local bad = connection.discover_resources({ cursor = "bad-cursor" }, deps)
            test.is_false(bad.success)
        end)
    end)
end
return { run = test.run_cases(define_tests) }

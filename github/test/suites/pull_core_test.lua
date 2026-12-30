local test = require("test")
local errors = require("errors")
local pull_core = require("pull_core")

local function fake_transport(rows: any, opts: any?): any
    opts = opts or {}
    return {
        connect = function(_id: any): (any?, any?)
            if opts.connect_error then return nil, opts.connect_error end
            return { token = "t" }, nil
        end,
        list_issues = function(_conn: any, owner: string, repo: string, query: any): any
            if opts.seen then opts.seen.owner, opts.seen.repo, opts.seen.query = owner, repo, query end
            if opts.list_typed_error then return nil, opts.list_typed_error end
            if opts.list_error then return { success = false, error = opts.list_error, status_code = 403 } end
            return { success = true, data = rows, owner = owner, repo = repo, query = query }
        end,
    }
end

local ROWS = {
    { id = 1, number = 7, title = "Bug", body = "Fix it", state = "open", html_url = "https://github.com/o/r/issues/7", updated_at = "2026-01-02T00:00:00Z", created_at = "2026-01-01T00:00:00Z", user = { login = "ada" }, labels = { { name = "bug" } } },
    { id = 2, number = 8, title = "PR", body = "Merge it", state = "open", html_url = "https://github.com/o/r/pull/8", updated_at = "2026-01-03T00:00:00Z", pull_request = { url = "x" }, user = { login = "grace" } },
}

local function define_tests()
    test.describe("github source", function()
        test.it("shapes issues and pull requests into pullable items", function()
            local page = pull_core.pull({
                config = { owner = "o", repo = "r", connection_id = "conn", item_type = "all" },
                limit = 50,
            }, nil, { transport = fake_transport(ROWS) })
            test.is_true(page.success)
            test.eq(#page.items, 2)
            test.eq(page.items[1].item_key, "github:o/r:issue:7")
            test.eq(page.items[1].payload.author, "ada")
            test.eq(page.items[1].payload.labels[1], "bug")
            test.eq(page.items[2].payload.item_type, "pull_request")
        end)

        test.it("filters to pull requests when configured", function()
            local page = pull_core.pull({ config = { owner = "o", repo = "r", item_type = "pull_requests" } }, nil, { transport = fake_transport(ROWS), component_id = "conn" })
            test.is_true(page.success)
            test.eq(#page.items, 1)
            test.eq(page.items[1].payload.number, 8)
        end)

        test.it("reports invalid config loudly", function()
            local page = pull_core.pull({ config = { repo = "r" } }, nil, { transport = fake_transport(ROWS) })
            test.is_false(page.success)
            test.eq(page.error.code, "invalid_config")
        end)

        test.it("passes backfill, cursor, and clamped limit to GitHub", function()
            local seen: any = {}
            local page = pull_core.pull({
                config = { owner = "o", repo = "r", backfill_since = "2026-01-01T00:00:00Z" },
                cursor = { page = 2 },
                limit = 999,
            }, nil, { transport = fake_transport(ROWS, { seen = seen }), component_id = "conn" })
            test.is_true(page.success)
            test.eq(seen.owner, "o")
            test.eq(seen.repo, "r")
            test.eq(seen.query.per_page, 100)
            test.eq(seen.query.page, 2)
            test.eq(seen.query.since, "2026-01-01T00:00:00Z")
            test.eq(seen.query.state, "all")
        end)

        test.it("emits keys-only pages for reconcile without applying backfill_since", function()
            local seen: any = {}
            local page = pull_core.pull_keys({
                config = { owner = "o", repo = "r", backfill_since = "2026-01-01T00:00:00Z" },
            }, nil, { transport = fake_transport(ROWS, { seen = seen }), component_id = "conn" })
            test.is_true(page.success)
            test.is_nil(page.items)
            test.is_nil(seen.query.since)
            test.eq(#page.keys, 2)
            test.eq(page.keys[1].item_key, "github:o/r:issue:7")
        end)

        test.it("advances since watermark on pages of filtered-out items and honors Link pagination", function()
            local pr_only = {
                { id = 2, number = 8, title = "PR", body = "Merge it", state = "open", html_url = "https://github.com/o/r/pull/8", updated_at = "2026-01-05T00:00:00Z", pull_request = { url = "x" }, user = { login = "grace" } },
            }
            local tp = {
                connect = function(): (any, any?) return { token = "t" }, nil end,
                list_issues = function(): any
                    return {
                        success = true,
                        data = pr_only,
                        headers = { Link = '<https://api.github.com/repos/o/r/issues?page=2>; rel="next"' },
                    }
                end,
                has_next_page = function(headers: any): boolean
                    return type(headers) == "table" and type(headers.Link) == "string" and headers.Link:find('rel="next"', 1, true) ~= nil
                end,
            }
            local page1 = pull_core.pull({
                config = { owner = "o", repo = "r", item_type = "issues", backfill_since = "2026-01-01T00:00:00Z" },
                limit = 1,
            }, nil, { transport = tp, component_id = "conn" })
            test.is_true(page1.success)
            test.eq(#page1.items, 0)
            test.is_true(page1.has_more)
            test.eq(page1.retry_after_ms, 0)
            test.eq(page1.next_cursor.since, "2026-01-05T00:00:00Z")

            -- Last page without Link rel="next" does not emit has_more=true even when #rows == limit.
            tp.list_issues = function(): any
                return { success = true, data = pr_only, headers = {} }
            end
            local page2 = pull_core.pull({
                config = { owner = "o", repo = "r", item_type = "issues" },
                cursor = page1.next_cursor,
                limit = 1,
            }, nil, { transport = tp, component_id = "conn" })
            test.is_true(page2.success)
            test.is_false(page2.has_more)
            test.eq(page2.next_cursor.since, "2026-01-05T00:00:00Z")

            -- A row missing timestamps with a large numeric ID must never poison cursor.since.
            local mixed_rows = {
                { id = 9999999, number = 99, title = "No timestamp", state = "open", html_url = "https://github.com/o/r/issues/99" },
                { id = 10, number = 10, title = "Valid", state = "open", updated_at = "2026-01-05T00:00:00Z", html_url = "https://github.com/o/r/issues/10" },
            }
            local page3 = pull_core.pull({
                config = { owner = "o", repo = "r", item_type = "all", backfill_since = "2026-01-01T00:00:00Z" },
                limit = 50,
            }, nil, { transport = fake_transport(mixed_rows), component_id = "conn" })
            test.is_true(page3.success)
            test.eq(page3.next_cursor.since, "2026-01-05T00:00:00Z")
        end)

        -- Repository issues served as GitHub serves them: since is inclusive, ordered and paged per request.
        local function repository(issues: { any }, seen: any?): any
            return {
                connect = function(): (any, any?) return { token = "t" }, nil end,
                list_issues = function(_conn: any, _owner: string, _repo: string, query: any): any
                    if seen then seen[#seen + 1] = query end
                    local matching: { any } = {}
                    for _, issue in ipairs(issues) do
                        if query.since == nil or issue.updated_at >= query.since then matching[#matching + 1] = issue end
                    end
                    local field = query.sort .. "_at"
                    table.sort(matching, function(a: any, b: any): boolean
                        if a[field] ~= b[field] then return a[field] < b[field] end
                        return a.number < b.number
                    end)
                    local rows: { any } = {}
                    local first = (query.page - 1) * query.per_page + 1
                    for i = first, math.min(#matching, first + query.per_page - 1) do rows[#rows + 1] = matching[i] end
                    local more = first + query.per_page <= #matching
                    return { success = true, data = rows, headers = { Link = more and 'rel="next"' or "" } }
                end,
                has_next_page = function(headers: any): boolean return headers.Link == 'rel="next"' end,
            }
        end

        local function issues_at(times: { string }): { any }
            local issues: { any } = {}
            for i, at in ipairs(times) do
                issues[i] = { id = i, number = i, title = "Issue", state = "open", html_url = "https://github.com/o/r/issues/" .. i,
                    created_at = "2026-01-0" .. i .. "T00:00:00Z", updated_at = at }
            end
            return issues
        end

        local function sweep(read: any, tp: any, field: string, between: (integer) -> ()): { [string]: boolean }
            local listed: { [string]: boolean } = {}
            local cursor: any = nil
            for n = 1, 20 do
                local page = read({ config = { owner = "o", repo = "r" }, cursor = cursor, limit = 2 }, nil,
                    { transport = tp, component_id = "conn" })
                test.is_true(page.success)
                for _, entry in ipairs(page[field]) do listed[entry.item_key] = true end
                if not page.has_more then return listed end
                cursor = page.next_cursor
                between(n)
            end
            error("sweep does not finish")
        end

        for _, case in ipairs({ { pull_core.pull_keys, "keys" }, { pull_core.pull, "items" } }) do
            test.it("delivers every issue in " .. case[2] .. " while one is edited between pages", function()
                local issues = issues_at({ "2026-02-01T00:00:00Z", "2026-02-02T00:00:00Z", "2026-02-03T00:00:00Z",
                    "2026-02-04T00:00:00Z", "2026-02-05T00:00:00Z" })
                local listed = sweep(case[1], repository(issues), case[2], function(n: integer)
                    if n == 1 then issues[1].updated_at = "2026-03-01T00:00:00Z" end
                end)
                for i = 1, 5 do test.is_true(listed["github:o/r:issue:" .. i], "issue " .. i) end
            end)
        end

        test.it("moves through a group of issues sharing one update time", function()
            local at = "2026-02-01T00:00:00Z"
            local listed = sweep(pull_core.pull, repository(issues_at({ at, at, at, at, at })), "items", function() end)
            for i = 1, 5 do test.is_true(listed["github:o/r:issue:" .. i], "issue " .. i) end
        end)

        test.it("restarts a key listing saved under another order", function()
            local seen: any = {}
            local tp = repository(issues_at({ "2026-02-01T00:00:00Z", "2026-02-02T00:00:00Z", "2026-02-03T00:00:00Z" }), seen)
            local deps = { transport = tp, component_id = "conn" }
            local first = pull_core.pull_keys({ config = { owner = "o", repo = "r" }, cursor = { page = 2 }, limit = 2 }, nil, deps)
            test.eq(seen[1].page, 1)
            test.eq(seen[1].sort, "created")
            pull_core.pull_keys({ config = { owner = "o", repo = "r" }, cursor = first.next_cursor, limit = 2 }, nil, deps)
            test.eq(seen[2].page, 2)
        end)

        test.it("passes typed list failures through pull and reconcile keys", function()
            for _, read in ipairs({ pull_core.pull, pull_core.pull_keys }) do
                local expected = errors.new({ kind = errors.UNAVAILABLE, message = "GitHub request unavailable" })
                local page, err = read({ config = { owner = "o", repo = "r" } }, nil,
                    { transport = fake_transport(ROWS, { list_typed_error = expected }), component_id = "conn" })
                test.is_nil(page)
                test.eq(err:kind(), errors.UNAVAILABLE)
                test.eq(err:message(), "GitHub request unavailable")
            end
        end)

        test.it("classifies connection failures and GitHub rejections as source errors", function()
            local page = pull_core.pull({ config = { owner = "o", repo = "r" } }, nil, { transport = fake_transport(ROWS, { connect_error = "expired" }) })
            test.is_false(page.success)
            test.eq(page.error.code, "auth_expired")

            page = pull_core.pull({ config = { owner = "o", repo = "r" } }, nil, { transport = fake_transport(ROWS, { list_error = "forbidden" }), component_id = "conn" })
            test.is_false(page.success)
            test.eq(page.error.code, "permission_denied")
            test.eq(page.error.message, "list GitHub issues: forbidden")
        end)

        test.it("returns the refusal of a connection its caller may not use", function()
            local refusal = errors.new({ kind = errors.PERMISSION_DENIED, message = "ask the owner" })
            local page, err = pull_core.pull({ config = { owner = "o", repo = "r" } }, nil,
                { transport = fake_transport(ROWS, { connect_error = refusal }) })
            test.is_nil(page)
            test.eq(err, refusal)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

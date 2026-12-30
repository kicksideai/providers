-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Offline mocked tests for Sentry REST API v0 service: all 8 read methods,
-- all 4 write methods, test_connection details envelope, single-load
-- discover_resources with type/q/limit/additionalProperties conformance,
-- fail-closed empty/malformed/wrong-shape 2xx handling, read_only refusal,
-- allowed_projects enforcement, Link cursor pagination, 5xx & token redaction,
-- 429 Retry-After parsing, and constant-time HMAC-SHA256 webhook verification.

local test = require("test")
local json = require("json")
local hash = require("hash")
local time = require("time")
local api = require("api")
local service = require("service")
local capacity_http = require("capacity_http")
local pull_core = require("pull_core")

local function with_mocks(cfg: any, http_fn: (string, string, any) -> (any?, error?), fn: ({ number }) -> ())
    local orig_cmp = service._component
    local orig_http = api._http
    local orig_cap = api._capacity
    local seen_access: { number } = {}
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        get_runtime_context = function(_id: string, access: number)
            seen_access[#seen_access + 1] = access
            return cfg, nil
        end,
    }
    -- Pass-through capacity wrapper by default so offline mocks with synthetic connection IDs
    -- do not require a DB component row; dedicated cooldown test below wires a real floor tracker.
    api._capacity = {
        invoke = function(_cid: string?, op: () -> (any?, error?))
            return op()
        end,
    }
    api._http = {
        request = function(method: string, url: string, opts: any)
            local reply, err = http_fn(method, url, opts)
            if type(reply) == "table" then
                if reply._omit_url then
                    reply.url = nil
                elseif reply.url == nil then
                    reply.url = url
                end
            end
            return reply, err
        end,
    }
    local ok, err = pcall(fn, seen_access)
    service._component = orig_cmp
    api._http = orig_http
    api._capacity = orig_cap
    if not ok then error(err) end
end

local function define_tests()
    local stub_token = "sntrys_" .. "stubOfflineToken000011112222"
    local stub_webhook_secret = "whsec_stub_sentry_secret_445566"

    test.describe("sentry REST v0 service", function()
        test.it("tests connection ({success, details}), discovers projects in a single load with filters, and reads all 8 endpoints", function()
            local cfg = {
                auth_token = stub_token,
                organization_slug = "acme-corp",
                region_url = "https://de.sentry.io",
                access_mode = "read_only",
                allowed_projects = "backend-api, web-app",
                timeout_seconds = "20",
            }
            local seen_project_issues_url: string? = nil
            with_mocks(cfg, function(method, url, opts)
                test.eq(method, "GET")
                test.eq(opts.headers.Authorization, "Bearer " .. stub_token)
                test.eq(opts.timeout, "20s")
                test.is_true(url:sub(1, 20) == "https://de.sentry.io")

                if url == "https://de.sentry.io/api/0/organizations/acme-corp/" then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "10", slug = "acme-corp", name = "Acme Corp", status = { name = "active" } }),
                    }, nil
                elseif url == "https://de.sentry.io/api/0/organizations/acme-corp/projects/" then
                    return {
                        status_code = 200,
                        headers = {
                            Link = '<https://de.sentry.io/api/0/organizations/acme-corp/projects/?cursor=0:100:0>; rel="next"; results="true"; cursor="0:100:0"',
                        },
                        body = json.encode({
                            { id = "1", slug = "backend-api", name = "Backend API", platform = "python" },
                            { id = "2", slug = "secret-internal", name = "Secret Internal", platform = "go" },
                            { id = "3", slug = "web-app", name = "Web App", platform = "javascript" },
                        }),
                    }, nil
                elseif url:find("/api/0/organizations/acme-corp/issues/?", 1, true) then
                    if url:find("project=", 1, true) then
                        seen_project_issues_url = url
                    end
                    return {
                        status_code = 200,
                        headers = {
                            Link = '<https://de.sentry.io/api/0/organizations/acme-corp/issues/?cursor=0:0:1>; rel="previous"; results="false"; cursor="0:0:1", <https://de.sentry.io/api/0/organizations/acme-corp/issues/?cursor=0:25:0>; rel="next"; results="true"; cursor="0:25:0"',
                        },
                        body = json.encode({
                            {
                                id = "9001",
                                shortId = "BACK-1",
                                title = "ZeroDivisionError: division by zero",
                                culprit = "app.billing.charge",
                                level = "error",
                                status = "unresolved",
                                count = "42",
                                userCount = 12,
                                isUnhandled = true,
                                firstSeen = "2026-12-28T01:00:00Z",
                                lastSeen = "2026-12-28T02:00:00Z",
                                permalink = "https://de.sentry.io/organizations/acme-corp/issues/9001/",
                                project = { id = "1", slug = "backend-api", name = "Backend API" },
                            },
                            {
                                id = "9002",
                                shortId = "SEC-9",
                                title = "Filtered out project issue",
                                level = "error",
                                status = "unresolved",
                                count = "5",
                                userCount = 2,
                                project = { id = "2", slug = "secret-internal", name = "Secret Internal" },
                            },
                        }),
                    }, nil
                elseif url == "https://de.sentry.io/api/0/organizations/acme-corp/issues/9001/" then
                    return {
                        status_code = 200,
                        body = json.encode({
                            id = "9001",
                            shortId = "BACK-1",
                            title = "ZeroDivisionError: division by zero",
                            culprit = "app.billing.charge",
                            level = "error",
                            status = "unresolved",
                            count = "42",
                            userCount = 12,
                            isUnhandled = true,
                            project = { id = "1", slug = "backend-api", name = "Backend API" },
                        }),
                    }, nil
                elseif url == "https://de.sentry.io/api/0/organizations/acme-corp/issues/9001/events/latest/" then
                    return {
                        status_code = 200,
                        body = json.encode({
                            eventID = "ev-abc123",
                            groupID = "9001",
                            title = "ZeroDivisionError: division by zero",
                            culprit = "app.billing.charge",
                            platform = "python",
                            dateCreated = "2026-12-28T02:00:00Z",
                            release = { version = "backend@2.4.0" },
                            tags = { { key = "environment", value = "production" } },
                            entries = {
                                {
                                    type = "exception",
                                    data = {
                                        values = {
                                            {
                                                type = "ZeroDivisionError",
                                                value = "division by zero",
                                                mechanism = { handled = false },
                                                stacktrace = {
                                                    frames = {
                                                        { filename = "billing/charge.py", ["function"] = "compute_rate", lineNo = 88, inApp = true },
                                                    },
                                                },
                                            },
                                        },
                                    },
                                },
                                {
                                    type = "breadcrumbs",
                                    data = { values = { { category = "http", level = "info", message = "POST /charge" } } },
                                },
                            },
                        }),
                    }, nil
                elseif url:find("/api/0/organizations/acme-corp/releases/", 1, true) then
                    return {
                        status_code = 200,
                        body = json.encode({
                            {
                                version = "backend@2.4.0",
                                shortVersion = "2.4.0",
                                dateCreated = "2026-12-28T00:00:00Z",
                                dateReleased = "2026-12-28T00:30:00Z",
                                newGroups = 3,
                                commitCount = 14,
                                deployCount = 2,
                                projects = { { slug = "backend-api" }, { slug = "secret-internal" } },
                                lastDeploy = { id = "d-1", environment = "production", dateFinished = "2026-12-28T00:31:00Z" },
                            },
                            {
                                version = "secret@1.0.0",
                                projects = { { slug = "secret-internal" } },
                            },
                        }),
                    }, nil
                elseif url:find("/api/0/organizations/acme-corp/sessions/", 1, true) then
                    -- Sentry /sessions/ MUST receive numeric project ID (1), NEVER slug (backend-api)
                    test.is_true(url:find("project=1", 1, true) ~= nil, "expected numeric project=1 in " .. url)
                    test.is_true(url:find("project=backend-api", 1, true) == nil, "slug must not be sent to /sessions/: " .. url)
                    return {
                        status_code = 200,
                        body = json.encode({
                            intervals = { "2026-12-28T00:00:00Z", "2026-12-28T01:00:00Z" },
                            groups = {
                                {
                                    totals = {
                                        ["sum(session)"] = 12000,
                                        ["crash_free_rate(session)"] = 0.996,
                                        ["crash_free_rate(user)"] = 0.994,
                                    },
                                },
                            },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function(seen_access)
                -- test_connection conforms strictly to { success, details }
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.not_nil(tc.details)
                test.eq(tc.details.organization.slug, "acme-corp")
                test.eq(tc.details.region_url, "https://de.sentry.io")

                -- discover_resources loads connection ONCE, respects allowed_projects, and emits only allowed schema keys
                local before_loads = #seen_access
                local disc, d_err = service.discover_resources("conn-1", {})
                test.is_nil(d_err)
                test.eq(#seen_access - before_loads, 1)
                test.is_true(disc.success)
                test.eq(#disc.resources, 2)
                test.eq(disc.resources[1].id, "backend-api")
                test.eq(disc.resources[2].id, "web-app")
                test.eq(disc.next_cursor, "0:100:0")
                local allowed_top = { success = true, resources = true, next_cursor = true, error = true }
                for k, _ in pairs(disc) do
                    test.is_true(allowed_top[k] == true, "undeclared discover_resources key: " .. tostring(k))
                end

                -- discover_resources supports q, limit, and type filtering
                local q_disc, q_err = service.discover_resources("conn-1", { q = "web", limit = 1 })
                test.is_nil(q_err)
                test.eq(#q_disc.resources, 1)
                test.eq(q_disc.resources[1].id, "web-app")

                local t_disc, t_err = service.discover_resources("conn-1", { type = "other_type" })
                test.is_nil(t_err)
                test.is_true(t_disc.success)
                test.eq(#t_disc.resources, 0)

                local issues, i_err = service.list_issues("conn-1", { limit = 25 })
                test.is_nil(i_err)
                test.eq(#issues.issues, 1)
                test.eq(issues.issues[1].id, "9001")
                test.eq(issues.next_cursor, "0:25:0")
                -- Public list_issues must NOT leak raw_count of disallowed projects
                test.is_nil(issues.raw_count)

                -- Project-filtered list_issues uses canonical /api/0/organizations/{org}/issues/?project=... (never deprecated /projects/.../issues/)
                local proj_issues, pi_err = service.list_issues("conn-1", { project = "backend-api", limit = 10 })
                test.is_nil(pi_err)
                test.eq(#proj_issues.issues, 1)
                test.eq(proj_issues.issues[1].id, "9001")
                test.not_nil(seen_project_issues_url)
                test.is_true((seen_project_issues_url :: string):find("/api/0/organizations/acme-corp/issues/?", 1, true) ~= nil)
                test.is_true((seen_project_issues_url :: string):find("project=backend-api", 1, true) ~= nil)

                local issue, gi_err = service.get_issue("conn-1", { issue_id = "9001" })
                test.is_nil(gi_err)
                test.eq(issue.issue.short_id, "BACK-1")

                local ev, ev_err = service.get_latest_event("conn-1", { issue_id = "9001" })
                test.is_nil(ev_err)
                test.eq(ev.event.event_id, "ev-abc123")
                test.eq(ev.event.release, "backend@2.4.0")
                test.eq(ev.event.environment, "production")
                test.eq(ev.event.exceptions[1].type, "ZeroDivisionError")
                test.eq(ev.event.exceptions[1].frames[1].filename, "billing/charge.py")
                test.eq(#ev.event.breadcrumbs, 1)

                local rels, rel_err = service.list_releases("conn-1", {})
                test.is_nil(rel_err)
                test.eq(#rels.releases, 1)
                test.eq(rels.releases[1].version, "backend@2.4.0")
                -- Disallowed sibling project slug must be filtered out of rel.projects
                test.eq(#rels.releases[1].projects, 1)
                test.eq(rels.releases[1].projects[1], "backend-api")
                test.eq(rels.releases[1].last_deploy.environment, "production")
                -- Public list_releases must NOT leak raw_count of disallowed projects
                test.is_nil(rels.raw_count)

                local rh, rh_err = service.get_release_health("conn-1", { release = "backend@2.4.0", project = "backend-api" })
                test.is_nil(rh_err)
                test.eq(rh.project, "backend-api")
                test.eq(rh.project_id, "1")
                test.eq(rh.total_sessions, 12000)
                test.eq(rh.crash_free_session_rate, 0.996)

                -- Numeric project ID lookup also resolves allowed project cleanly
                local rh_id, rh_id_err = service.get_release_health("conn-1", { release = "backend@2.4.0", project = "1" })
                test.is_nil(rh_id_err)
                test.eq(rh_id.project, "backend-api")
                test.eq(rh_id.project_id, "1")

                -- Smuggled mismatched project_id for a disallowed project is blocked with PERMISSION_DENIED
                local _, smuggle_err = service.get_release_health("conn-1", {
                    release = "backend@2.4.0",
                    project = "backend-api",
                    project_id = "2",
                })
                test.not_nil(smuggle_err)
                test.eq(smuggle_err:kind(), errors.PERMISSION_DENIED)

                -- Disallowed numeric project ID ("2" -> secret-internal) is blocked with PERMISSION_DENIED
                local _, forb_id_err = service.get_release_health("conn-1", { release = "backend@2.4.0", project = "2" })
                test.not_nil(forb_id_err)
                test.eq(forb_id_err:kind(), errors.PERMISSION_DENIED)
            end)
        end)

        test.it("fails closed on empty 200, malformed HTML 200, wrong-shape JSON 200, and 403/500 discovery errors", function()
            local cfg = { auth_token = stub_token, organization_slug = "acme-corp", access_mode = "read_only" }
            local cases = {
                { label = "empty 200", status = 200, body = "" },
                { label = "html 200", status = 200, body = "<html><body>Proxy OK</body></html>" },
                { label = "empty JSON object 200 {}", status = 200, body = "{}" },
                { label = "object instead of array 200", status = 200, body = '{"detail":"unexpected"}' },
            }
            for _, c in ipairs(cases) do
                with_mocks(cfg, function()
                    return { status_code = c.status, body = c.body }, nil
                end, function()
                    local li, li_err = service.list_issues("conn-1", {})
                    test.is_nil(li_err, c.label)
                    test.is_false(li.success, c.label)
                    test.eq(li.error_kind, "invalid_response", c.label)
                    test.is_true(li.retryable, c.label)

                    local disc, d_err = service.discover_resources("conn-1", {})
                    test.is_nil(d_err, c.label)
                    test.is_false(disc.success, c.label)
                    test.not_nil(disc.error, c.label)
                end)
            end

            -- Empty or array 200 on get_organization / test_connection fails closed
            with_mocks(cfg, function()
                return { status_code = 200, body = "[]" }, nil
            end, function()
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_false(tc.success)
                test.not_nil(tc.error)
            end)

            -- 403 on discover_resources fails cleanly with { success = false, error }
            with_mocks(cfg, function()
                return { status_code = 403, body = json.encode({ detail = "Missing project:read scope" }) }, nil
            end, function()
                local disc, d_err = service.discover_resources("conn-1", {})
                test.is_nil(d_err)
                test.is_false(disc.success)
                test.is_true(tostring(disc.error):find("403", 1, true) ~= nil)
                for k, _ in pairs(disc) do
                    test.is_true(k == "success" or k == "error", "unexpected error key: " .. tostring(k))
                end
            end)

            -- Reject missing/empty reply.url, 3xx redirect responses, and cross-origin / subdomain reply.url redirects
            with_mocks(cfg, function()
                return { status_code = 200, _omit_url = true, body = json.encode({ id = "10", slug = "acme-corp" }) }, nil
            end, function()
                local _, miss_url_err = service.get_organization("conn-1")
                test.not_nil(miss_url_err)
                test.eq(miss_url_err:kind(), errors.PERMISSION_DENIED)
                test.is_true(tostring(miss_url_err):find("Response URL missing", 1, true) ~= nil)
            end)

            with_mocks(cfg, function()
                return { status_code = 200, url = "", body = json.encode({ id = "10", slug = "acme-corp" }) }, nil
            end, function()
                local _, empty_url_err = service.get_organization("conn-1")
                test.not_nil(empty_url_err)
                test.eq(empty_url_err:kind(), errors.PERMISSION_DENIED)
            end)

            with_mocks(cfg, function()
                return { status_code = 302, body = "" }, nil
            end, function()
                local _, redir_err = service.get_organization("conn-1")
                test.not_nil(redir_err)
                test.eq(redir_err:kind(), errors.PERMISSION_DENIED)
            end)

            with_mocks(cfg, function()
                return {
                    status_code = 200,
                    url = "https://evil.sentry.io/api/0/organizations/acme-corp/",
                    body = json.encode({ id = "10", slug = "acme-corp" }),
                }, nil
            end, function()
                local _, sub_err = service.get_organization("conn-1")
                test.not_nil(sub_err)
                test.eq(sub_err:kind(), errors.PERMISSION_DENIED)
            end)
        end)

        test.it("refuses all 4 mutating calls with PERMISSION_DENIED when access_mode is read_only or unset", function()
            for _, mode in ipairs({ "read_only", nil }) do
                local cfg = { auth_token = stub_token, organization_slug = "acme-corp", access_mode = mode }
                local http_called = false
                with_mocks(cfg, function()
                    http_called = true
                    return { status_code = 200, body = "{}" }, nil
                end, function()
                    local r1, e1 = service.update_issue_status("conn-1", { issue_id = "9001", status = "resolved" })
                    test.is_nil(r1); test.eq(e1:kind(), errors.PERMISSION_DENIED)

                    local r2, e2 = service.assign_issue("conn-1", { issue_id = "9001", assigned_to = "dev@acme.com" })
                    test.is_nil(r2); test.eq(e2:kind(), errors.PERMISSION_DENIED)

                    local r3, e3 = service.add_issue_comment("conn-1", { issue_id = "9001", text = "Triaging" })
                    test.is_nil(r3); test.eq(e3:kind(), errors.PERMISSION_DENIED)

                    local r4, e4 = service.create_deploy("conn-1", { version = "1.0.0", environment = "production" })
                    test.is_nil(r4); test.eq(e4:kind(), errors.PERMISSION_DENIED)

                    test.is_false(http_called)
                end)
            end
        end)

        test.it("enforces allowed_projects on reads and writes and blocks cross-project mutations", function()
            local cfg = {
                auth_token = stub_token,
                organization_slug = "acme-corp",
                access_mode = "read_write",
                allowed_projects = "backend-api",
            }
            local wrote_anything = false
            with_mocks(cfg, function(method, url)
                if method ~= "GET" then wrote_anything = true end
                if method == "GET" and url == "https://sentry.io/api/0/organizations/acme-corp/issues/7777/" then
                    return {
                        status_code = 200,
                        body = json.encode({
                            id = "7777",
                            title = "Disallowed project issue",
                            project = { id = "9", slug = "forbidden-proj", name = "Forbidden" },
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local _, li_err = service.list_issues("conn-1", { project = "forbidden-proj" })
                test.eq(li_err:kind(), errors.PERMISSION_DENIED)

                local _, gi_err = service.get_issue("conn-1", { issue_id = "7777" })
                test.eq(gi_err:kind(), errors.PERMISSION_DENIED)

                local _, ev_err = service.get_latest_event("conn-1", { issue_id = "7777" })
                test.eq(ev_err:kind(), errors.PERMISSION_DENIED)

                local _, up_err = service.update_issue_status("conn-1", { issue_id = "7777", status = "resolved" })
                test.eq(up_err:kind(), errors.PERMISSION_DENIED)

                local _, as_err = service.assign_issue("conn-1", { issue_id = "7777", assigned_to = "dev@acme.com" })
                test.eq(as_err:kind(), errors.PERMISSION_DENIED)

                local _, cm_err = service.add_issue_comment("conn-1", { issue_id = "7777", text = "hi" })
                test.eq(cm_err:kind(), errors.PERMISSION_DENIED)

                local _, dp1_err = service.create_deploy("conn-1", { version = "1.0.0", environment = "production" })
                test.eq(dp1_err:kind(), errors.PERMISSION_DENIED)

                local _, dp2_err = service.create_deploy("conn-1", { version = "1.0.0", environment = "production", projects = { "forbidden-proj" } })
                test.eq(dp2_err:kind(), errors.PERMISSION_DENIED)

                -- get_release_health without project must fail closed with PERMISSION_DENIED when allowed_projects is set
                local _, rh_miss_err = service.get_release_health("conn-1", { release = "1.0.0" })
                test.eq(rh_miss_err:kind(), errors.PERMISSION_DENIED)

                local _, rh_forb_err = service.get_release_health("conn-1", { release = "1.0.0", project = "forbidden-proj" })
                test.eq(rh_forb_err:kind(), errors.PERMISSION_DENIED)

                test.is_false(wrote_anything)
            end)
        end)

        test.it("executes all 4 write operations with WRITE access, redacts 5xx bodies & tokens, and parses 429 Retry-After", function()
            local cfg = {
                auth_token = stub_token,
                organization_slug = "acme-corp",
                access_mode = "read_write",
                allowed_projects = "backend-api",
            }
            local captured_unassign_body: string? = nil
            with_mocks(cfg, function(method, url, opts)
                if method == "GET" and url == "https://sentry.io/api/0/organizations/acme-corp/issues/9001/" then
                    return {
                        status_code = 200,
                        body = json.encode({ id = "9001", project = { slug = "backend-api" } }),
                    }, nil
                elseif method == "PUT" and url == "https://sentry.io/api/0/organizations/acme-corp/issues/9001/" then
                    local raw_body = tostring(opts.body or "")
                    if raw_body:match('"assignedTo"%s*:%s*null') then
                        return { status_code = 400, body = json.encode({ assignedTo = { "This field may not be null." } }) }, nil
                    end
                    if raw_body:match('"assignedTo"%s*:%s*""') then
                        captured_unassign_body = raw_body
                        return { status_code = 200, body = json.encode({ id = "9001", project = { slug = "backend-api" } }) }, nil
                    end
                    local decoded = json.decode(raw_body)
                    if decoded.status then
                        return { status_code = 200, body = json.encode({ id = "9001", status = decoded.status, project = { slug = "backend-api" } }) }, nil
                    end
                    return { status_code = 200, body = json.encode({ id = "9001", assignedTo = { email = decoded.assignedTo }, project = { slug = "backend-api" } }) }, nil
                elseif method == "POST" and url == "https://sentry.io/api/0/organizations/acme-corp/issues/9001/comments/" then
                    return { status_code = 201, body = json.encode({ id = "c-55", data = { text = "Root cause identified" }, dateCreated = "2026-12-28T03:00:00Z" }) }, nil
                elseif method == "POST" and url == "https://sentry.io/api/0/organizations/acme-corp/releases/backend%402.4.1/deploys/" then
                    return { status_code = 201, body = json.encode({ id = "dep-7", environment = "production", name = "rollout-42" }) }, nil
                elseif method == "POST" and url == "https://sentry.io/api/0/organizations/acme-corp/releases/org%2Fservice%401.2.3/deploys/" then
                    return { status_code = 201, body = json.encode({ id = "dep-8", environment = "staging", name = "scoped-rollout" }) }, nil
                elseif url == "https://sentry.io/api/0/organizations/acme-corp/issues/500/" then
                    return { status_code = 502, body = "<html>INTERNAL SECRET TRACE " .. stub_token .. "</html>" }, nil
                elseif url == "https://sentry.io/api/0/organizations/acme-corp/issues/429/" then
                    return { status_code = 429, headers = { ["Retry-After"] = "12" }, body = json.encode({ detail = "Rate limited Bearer " .. stub_token }) }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function(seen_access)
                local st, st_err = service.update_issue_status("conn-1", { issue_id = "9001", status = "resolved" })
                test.is_nil(st_err)
                test.eq(st.issue.status, "resolved")

                local asg, asg_err = service.assign_issue("conn-1", { issue_id = "9001", assigned_to = "alice@acme.com" })
                test.is_nil(asg_err)
                test.eq(asg.issue.assigned_to.email, "alice@acme.com")

                local unasg, unasg_err = service.assign_issue("conn-1", { issue_id = "9001", assigned_to = "" })
                test.is_nil(unasg_err)
                test.is_true(unasg.success)
                test.not_nil(captured_unassign_body)

                local cm, cm_err = service.add_issue_comment("conn-1", { issue_id = "9001", text = "Root cause identified" })
                test.is_nil(cm_err)
                test.eq(cm.comment.id, "c-55")

                local dp, dp_err = service.create_deploy("conn-1", {
                    version = "backend@2.4.1",
                    environment = "production",
                    name = "rollout-42",
                    projects = { "backend-api" },
                })
                test.is_nil(dp_err)
                test.eq(dp.deploy.id, "dep-7")

                -- Scoped release version containing '/' ("org/service@1.2.3") encodes %2F cleanly
                local dp_slash, dps_err = service.create_deploy("conn-1", {
                    version = "org/service@1.2.3",
                    environment = "staging",
                    name = "scoped-rollout",
                    projects = { "backend-api" },
                })
                test.is_nil(dps_err)
                test.eq(dp_slash.deploy.id, "dep-8")

                -- create_deploy fails closed with INVALID on wrong types for url/date_started/date_finished/projects
                for _, bad_args in ipairs({
                    { version = "1.0.0", environment = "production", url = 123, projects = { "backend-api" } },
                    { version = "1.0.0", environment = "production", date_started = 123, projects = { "backend-api" } },
                    { version = "1.0.0", environment = "production", date_finished = true, projects = { "backend-api" } },
                    { version = "1.0.0", environment = "production", projects = "backend-api" },
                }) do
                    local _, bad_dp_err = service.create_deploy("conn-1", bad_args)
                    test.not_nil(bad_dp_err)
                    test.eq(bad_dp_err:kind(), errors.INVALID)
                end

                -- 5xx upstream body completely redacted
                local f500, e500 = service.get_issue("conn-1", { issue_id = "500" })
                test.is_nil(e500)
                test.is_false(f500.success)
                test.eq(f500.status_code, 502)
                test.is_true(tostring(f500.error):find("INTERNAL SECRET TRACE", 1, true) == nil)
                test.is_true(tostring(f500.details):find("INTERNAL SECRET TRACE", 1, true) == nil)
                test.is_true(tostring(f500.details):find(stub_token, 1, true) == nil)
                test.is_true(tostring(f500.details):find("REDACTED", 1, true) ~= nil)

                -- 429 retry_after_ms parsed & token redacted
                local f429, e429 = service.get_issue("conn-1", { issue_id = "429" })
                test.is_nil(e429)
                test.is_false(f429.success)
                test.eq(f429.retry_after_ms, 12000)
                test.is_true(tostring(f429.error):find(stub_token, 1, true) == nil)

                local saw_write = false
                for _, m in ipairs(seen_access) do
                    if m == service._component.ACCESS.WRITE then saw_write = true end
                end
                test.is_true(saw_write)
            end)
        end)

        test.it("verifies Sentry-Hook-Signature using constant-time HMAC-SHA256 without leaking secret", function()
            local cfg = {
                auth_token = stub_token,
                organization_slug = "acme-corp",
                webhook_secret = stub_webhook_secret,
            }
            local payload = '{"action":"created","data":{"issue":{"id":"9001"}}}'
            local valid_sig = assert(hash.hmac_sha256(payload, stub_webhook_secret))

            with_mocks(cfg, function()
                return nil, errors.new({ kind = errors.INTERNAL, message = "HTTP must not be called for webhook verification" })
            end, function()
                local ok_res, ok_err = service.verify_webhook_signature("conn-1", {
                    raw_body = payload,
                    signature = valid_sig,
                })
                test.is_nil(ok_err)
                test.is_true(ok_res.success)
                test.is_true(ok_res.verified)
                test.is_true(tostring(json.encode(ok_res)):find(stub_webhook_secret, 1, true) == nil)

                -- Uppercase hex also accepted
                local up_res, up_err = service.verify_webhook_signature("conn-1", {
                    raw_body = payload,
                    signature = string.upper(valid_sig),
                })
                test.is_nil(up_err)
                test.is_true(up_res.verified)

                -- Tampered body -> false
                local bad_body, bb_err = service.verify_webhook_signature("conn-1", {
                    raw_body = payload .. " ",
                    signature = valid_sig,
                })
                test.is_nil(bb_err)
                test.is_false(bad_body.verified)

                -- Tampered signature -> false
                local bad_sig = (valid_sig:sub(1, 1) == "a" and "b" or "a") .. valid_sig:sub(2)
                local bs_res, bs_err = service.verify_webhook_signature("conn-1", {
                    raw_body = payload,
                    signature = bad_sig,
                })
                test.is_nil(bs_err)
                test.is_false(bs_res.verified)

                -- Short / malformed signature -> false
                local short_res, sh_err = service.verify_webhook_signature("conn-1", {
                    raw_body = payload,
                    signature = "not-a-valid-hex-sig",
                })
                test.is_nil(sh_err)
                test.is_false(short_res.verified)
            end)

            -- Missing webhook_secret -> INVALID error
            with_mocks({ auth_token = stub_token, organization_slug = "acme-corp" }, function()
                return nil, nil
            end, function()
                local _, miss_err = service.verify_webhook_signature("conn-1", {
                    raw_body = payload,
                    signature = valid_sig,
                })
                test.not_nil(miss_err)
                test.eq(miss_err:kind(), errors.INVALID)
            end)
        end)

        test.it("parses RFC 1123 HTTP-date Retry-After headers and coordinates 429 cooldown via capacity_http", function()
            -- RFC 1123 HTTP-date Retry-After ~30s in the future
            local future_date = time.unix(time.now():unix() + 30, 0):utc():format(time.RFC1123)
            local parsed_ms = api.parse_retry_after_ms({ ["Retry-After"] = future_date })
            test.not_nil(parsed_ms)
            test.is_true(parsed_ms >= 20000 and parsed_ms <= 35000)

            -- Numeric Retry-After and ceiling clamp
            test.eq(api.parse_retry_after_ms({ ["retry-after"] = "7" }), 7000)
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "999999999" }), api.MAX_RETRY_AFTER_MS)

            -- Invalid or non-finite Retry-After falls back safely to DEFAULT_RATE_LIMIT_MS
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "not-a-date" }), api.DEFAULT_RATE_LIMIT_MS)
            test.eq(api.parse_retry_after_ms({ ["Retry-After"] = "1e309" }), api.DEFAULT_RATE_LIMIT_MS)

            -- Shared capacity_http cooldown: 429 records retry floor, blocking subsequent call before HTTP
            local floors: { [string]: number } = {}
            local now_ms = 1000000
            local fake_owner = {
                invoke = function(cid: string?, op: () -> (any?, error?))
                    if cid and floors[cid] and now_ms < floors[cid] then
                        return nil, errors.new({
                            kind = errors.RATE_LIMITED,
                            retryable = true,
                            message = "connection capacity is unavailable until its retry floor",
                            details = { code = "connection_capacity_wait", scope = "capacity", retry_after_ms = floors[cid] - now_ms },
                        })
                    end
                    return op()
                end,
                record = function(cid: string, failure: error)
                    local det = failure:details()
                    floors[cid] = det.retry_at_ms
                    return det.retry_at_ms, nil
                end,
            }

            local cfg = { auth_token = stub_token, organization_slug = "acme-corp" }
            local http_calls = 0
            with_mocks(cfg, function()
                http_calls = http_calls + 1
                return {
                    status_code = 429,
                    headers = { ["Retry-After"] = "15" },
                    body = json.encode({ detail = "Rate limit exceeded" }),
                }, nil
            end, function()
                api._capacity = capacity_http.new({
                    owner = fake_owner,
                    now_ms = function() return now_ms end,
                })
                local r1, e1 = service.get_organization("conn-cap")
                test.is_nil(e1)
                test.is_false(r1.success)
                test.eq(r1.status_code, 429)
                test.eq(r1.retry_after_ms, 15000)
                test.eq(http_calls, 1)
                test.eq(floors["conn-cap"], 1015000)

                -- Second call during cooldown is rejected by capacity_http WITHOUT sending HTTP!
                local r2, e2 = service.get_organization("conn-cap")
                test.is_nil(r2)
                test.not_nil(e2)
                test.eq(e2:kind(), errors.RATE_LIMITED)
                test.eq(http_calls, 1)
            end)
        end)

        test.it("lists alerts through the organization workflows endpoint, scoped by project and cursor", function()
            local workflow = {
                id = "123", name = "Send a notification for high priority issues", type = "alert",
                organizationId = "1", dateCreated = "2025-03-18T20:48:55.495059Z", environment = json.null,
                triggers = { id = "12345", logicType = "any-short", conditions = { { id = "2345", type = "new_high_priority_issue" } }, actions = {} },
                actionFilters = { { id = "5678", logicType = "all", conditions = {}, actions = { { id = "234", type = "email" } } } },
                config = { frequency = 30 }, detectorIds = {}, enabled = true, owner = "user:123456",
            }
            local seen: { string } = {}
            local base = "https://sentry.io/api/0/organizations/acme-corp/workflows/"
            local function answer(_method, url)
                seen[#seen + 1] = url
                if url:sub(1, #base) ~= base then
                    return { status_code = 404, body = json.encode({ detail = "The requested resource does not exist" }) }, nil
                end
                return {
                    status_code = 200,
                    headers = { Link = '<' .. base .. '?cursor=0:100:0>; rel="next"; results="true"; cursor="0:100:0"' },
                    body = json.encode({ workflow }),
                }, nil
            end

            with_mocks({ auth_token = stub_token, organization_slug = "acme-corp", allowed_projects = "backend-api, web-app" }, answer, function()
                local one = assert(service.list_alert_rules("conn-1", { project = "backend-api" }))
                test.eq(seen[#seen], base .. "?project=backend-api")
                test.eq(one.alert_rules[1].id, "123")
                test.eq(one.alert_rules[1].name, "Send a notification for high priority issues")
                test.eq(one.alert_rules[1].frequency, 30)
                test.is_true(one.alert_rules[1].enabled)
                test.eq(one.alert_rules[1].action_filters[1].actions[1].type, "email")
                test.eq(one.next_cursor, "0:100:0")

                assert(service.list_alert_rules("conn-1", { cursor = "0:100:0" }))
                test.eq(seen[#seen], base .. "?project=backend-api&project=web-app&cursor=0%3A100%3A0")
            end)

            with_mocks({ auth_token = stub_token, organization_slug = "acme-corp" }, answer, function()
                assert(service.list_alert_rules("conn-1", {}))
                test.eq(seen[#seen], base .. "?project=-1")
            end)
        end)

        test.it("reads source lines from the documented frame context pairs", function()
            with_mocks({ auth_token = stub_token, organization_slug = "acme-corp" }, function()
                return {
                    status_code = 200,
                    body = json.encode({
                        eventID = "ev-1",
                        entries = { { type = "exception", data = { values = { { type = "Error", stacktrace = { frames = {
                            { filename = "a.py", lineNo = 42, context = { { 41, "def f():" }, { 42, "    return 1 / 0" }, { 43, "" } } },
                        } } } } } } },
                    }),
                }, nil
            end, function()
                local ev = assert(service.get_latest_event("conn-1", { issue_id = "9001" }))
                test.eq(ev.event.exceptions[1].frames[1].context_line, "    return 1 / 0")
            end)
        end)

        test.it("reports an unconfirmed write as not retryable and an unconfirmed read as retryable", function()
            local cfg = { auth_token = stub_token, organization_slug = "acme-corp", access_mode = "read_write" }
            with_mocks(cfg, function()
                return { status_code = 502, body = "" }, nil
            end, function()
                test.is_false(assert(service.add_issue_comment("conn-1", { issue_id = "9001", text = "x" })).retryable)
                test.is_true(assert(service.get_issue("conn-1", { issue_id = "9001" })).retryable)
            end)
            for _, body in ipairs({ "", "<html></html>", "[]", "{}" }) do
                with_mocks(cfg, function()
                    return { status_code = 201, body = body }, nil
                end, function()
                    local res = assert(service.add_issue_comment("conn-1", { issue_id = "9001", text = "x" }))
                    test.is_false(res.success, body)
                    test.is_false(res.retryable, body)
                end)
            end
            with_mocks(cfg, function()
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "connection reset" })
            end, function()
                local _, w_err = service.add_issue_comment("conn-1", { issue_id = "9001", text = "x" })
                test.is_false(w_err:retryable())
                local _, r_err = service.get_issue("conn-1", { issue_id = "9001" })
                test.is_true(r_err:retryable())
            end)
        end)

        test.it("lists every release of the organization for reconciliation", function()
            local seen: { string } = {}
            with_mocks({ auth_token = stub_token, organization_slug = "acme-corp" }, function(_method, url)
                seen[#seen + 1] = url
                return { status_code = 200, body = json.encode({ { version = "old@0.1.0", dateCreated = "2020-01-01T00:00:00Z", projects = { { slug = "backend-api" } } } }) }, nil
            end, function()
                local page = assert(pull_core.pull_releases_keys({
                    cursor = {}, limit = 100,
                    config = { connection_id = "conn-1", project = "backend-api", query = "2.4", backfill_since = "2026-01-01T00:00:00Z" },
                }))
                test.eq(seen[1], "https://sentry.io/api/0/organizations/acme-corp/releases/?project=-1&status=&per_page=100")
                test.eq(#page.keys, 1)
                test.eq(page.keys[1].item_key, "sentry:release:acme-corp:old@0.1.0")
                test.is_false(page.has_more)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

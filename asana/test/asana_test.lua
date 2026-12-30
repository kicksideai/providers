-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit & integration tests for Asana HTTP transport, service
-- read/write methods, allowlist guardrails, single 401 OAuth refresh retry,
-- post-2xx mutation non-retryability, webhook HMAC-SHA256 verification,
-- X-Hook-Secret handshake, and pure webhook payload normalization.

local test = require("test")
local hash = require("hash")
local json = require("json")
local uuid = require("uuid")
local api = require("api")
local service = require("service")
local webhook_lib = require("webhook_lib")
local webhook_normalize_lib = require("webhook_normalize_lib")

local WS_1 = "1200000000000001"
local WS_2 = "1200000000000002"
local PROJ_1 = "1200000000000101"
local PROJ_2 = "1200000000000102"
local SEC_1 = "1200000000000201"
local TASK_1 = "1200000000000301"
local STORY_1 = "1200000000000401"
local USER_1 = "1200000000000501"
local TAG_1 = "1200000000000601"

local function define_tests()
    test.describe("asana transport, service, allowlists, and webhooks", function()
        test.it("enforces 3xx refusal, reply.url parity, 5xx redaction, 429 Retry-After, single 401 OAuth retry, and non-retryable post-2xx mutation failures", function()
            local orig_http = api._http

            local pat_conn = {
                component_id = uuid.v4(),
                auth_mode = "pat",
                access_token = "test-pat-secret-value-0001",
                timeout_seconds = 30,
            }

            -- 1) 3xx redirect refused
            api._http = {
                request = function()
                    return { status_code = 302, body = "", headers = { Location = "https://evil.example/steal" } }, nil
                end,
            }
            local r302, e302 = api.raw_request(pat_conn, "GET", "/api/1.0/workspaces", nil, nil, nil, nil, nil)
            test.is_nil(r302)
            test.is_true(errors.is(e302, errors.PERMISSION_DENIED))

            -- 2) reply.url cross-origin / path-mismatch refused
            api._http = {
                request = function()
                    return { status_code = 200, url = "https://app.asana.com/api/1.0/other", body = '{"data":[]}' }, nil
                end,
            }
            local rurl, eurl = api.raw_request(pat_conn, "GET", "/api/1.0/workspaces", nil, nil, nil, nil, nil)
            test.is_nil(rurl)
            test.is_true(errors.is(eurl, errors.PERMISSION_DENIED))

            -- 3) 5xx body completely suppressed
            api._http = {
                request = function()
                    return { status_code = 502, body = "internal stack trace with sensitive backend info" }, nil
                end,
            }
            local r502, e502 = api.raw_request(pat_conn, "GET", "/api/1.0/workspaces", nil, nil, nil, nil, nil)
            test.is_nil(e502)
            test.is_false(r502.success)
            test.eq(r502.details, "[5xx response body redacted]")
            test.is_true(r502.retryable)

            -- 4) 429 Retry-After parsed cleanly
            api._http = {
                request = function()
                    return {
                        status_code = 429,
                        headers = { ["Retry-After"] = "12" },
                        body = '{"errors":[{"message":"Rate Limit Enforced"}]}',
                    }, nil
                end,
            }
            local r429, e429 = api.raw_request(pat_conn, "GET", "/api/1.0/workspaces", nil, nil, nil, nil, nil)
            test.is_nil(e429)
            test.is_false(r429.success)
            test.eq(r429.error_kind, "rate_limited")
            test.eq(r429.retry_after_ms, 12000)

            -- 5) Malformed 2xx JSON: retryable=true for GET, retryable=false + post_2xx_ambiguous=true for POST!
            api._http = {
                request = function()
                    return { status_code = 200, body = "{truncated-json" }, nil
                end,
            }
            local r_get_bad = assert(api.raw_request(pat_conn, "GET", "/api/1.0/workspaces", nil, nil, nil, nil, nil))
            test.is_false(r_get_bad.success)
            test.is_true(r_get_bad.retryable)
            test.is_false(r_get_bad.post_2xx_ambiguous)

            local r_post_bad = assert(api.raw_request(pat_conn, "POST", "/api/1.0/tasks", nil, { data = { name = "X" } }, nil, nil, nil))
            test.is_false(r_post_bad.success)
            test.is_false(r_post_bad.retryable)
            test.is_true(r_post_bad.post_2xx_ambiguous)

            -- 6) Single 401 OAuth token refresh retry
            local token_calls = 0
            local seen_rejected: string? = nil
            local seen_auth_headers: { string } = {}
            local oauth_conn = {
                component_id = uuid.v4(),
                auth_mode = "oauth",
                timeout_seconds = 30,
                oauth_conn = {
                    get_access_token = function(_self: any, dto: any)
                        token_calls = token_calls + 1
                        if type(dto) == "table" and dto.rejected_access_token then
                            seen_rejected = dto.rejected_access_token
                            return { success = true, access_token = "test-refreshed-oauth-token-002" }, nil
                        end
                        return { success = true, access_token = "test-initial-oauth-token-001" }, nil
                    end,
                },
            }
            api._http = {
                request = function(_m: string, _u: string, opts: any)
                    seen_auth_headers[#seen_auth_headers + 1] = opts.headers.Authorization
                    if #seen_auth_headers == 1 then
                        return { status_code = 401, body = '{"errors":[{"message":"Not Authorized"}]}' }, nil
                    end
                    return { status_code = 200, body = '{"data":[{"gid":"' .. WS_1 .. '","name":"Acme"}]}' }, nil
                end,
            }
            local r_ok, e_ok = api.raw_request(oauth_conn, "GET", "/api/1.0/workspaces", nil, nil, nil, nil, nil)
            api._http = orig_http

            test.is_nil(e_ok)
            test.is_true(r_ok.success)
            test.eq(token_calls, 2)
            test.eq(seen_rejected, "test-initial-oauth-token-001")
            test.eq(seen_auth_headers[1], "Bearer test-initial-oauth-token-001")
            test.eq(seen_auth_headers[2], "Bearer test-refreshed-oauth-token-002")
        end)

        test.it("executes read/write Asana service operations and enforces confirm=true, read_only, and workspace/project allowlists", function()
            local orig_cfg = service._config
            local orig_api = service._api

            local active_conn: any = {
                component_id = uuid.v4(),
                auth_mode = "pat",
                access_token = "test-pat-service-0001",
                default_workspace_gid = WS_1,
                allowed_workspace_gids = { [WS_1] = true },
                allowed_project_gids = { [PROJ_1] = true },
                access_mode = "read_write",
                timeout_seconds = 30,
            }
            local last_method = ""
            local last_path = ""
            local last_body: any = nil
            local api_calls = 0

            service._config = {
                load_connection = function(_cid: string, write: boolean)
                    if write and active_conn.access_mode ~= "read_write" then
                        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Asana connection is configured in read-only mode" })
                    end
                    return active_conn, nil
                end,
            }
            service._api = {
                get = function(_conn: any, path: string, params: any)
                    api_calls = api_calls + 1
                    last_method = "GET"
                    last_path = path
                    if path == "/api/1.0/users/me" then
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                data = {
                                    gid = USER_1,
                                    name = "Ada Lovelace",
                                    email = "ada@example.test",
                                    workspaces = {
                                        { gid = WS_1, name = "Allowed WS" },
                                        { gid = WS_2, name = "Blocked WS" },
                                    },
                                },
                            },
                        }, nil
                    elseif path == "/api/1.0/workspaces" then
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                data = {
                                    { gid = WS_1, name = "Allowed WS", is_organization = true },
                                    { gid = WS_2, name = "Blocked WS", is_organization = false },
                                },
                            },
                        }, nil
                    elseif path == "/api/1.0/workspaces/" .. WS_1 .. "/projects" then
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                data = {
                                    { gid = PROJ_1, name = "Allowed Project", workspace = { gid = WS_1 }, modified_at = "2026-03-01T12:00:00.000Z" },
                                    { gid = PROJ_2, name = "Blocked Project", workspace = { gid = WS_1 }, modified_at = "2026-03-01T12:00:00.000Z" },
                                },
                            },
                        }, nil
                    elseif path == "/api/1.0/projects/" .. PROJ_1 then
                        return {
                            success = true,
                            status_code = 200,
                            data = { data = { gid = PROJ_1, name = "Allowed Project", workspace = { gid = WS_1 } } },
                        }, nil
                    elseif path == "/api/1.0/projects/" .. PROJ_1 .. "/sections" then
                        return {
                            success = true,
                            status_code = 200,
                            data = { data = { { gid = SEC_1, name = "In Progress", project = { gid = PROJ_1 } } } },
                        }, nil
                    elseif path == "/api/1.0/tasks" then
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                data = {
                                    { gid = TASK_1, name = "Ship connector", workspace = { gid = WS_1 }, projects = { { gid = PROJ_1 } }, modified_at = "2026-03-02T09:00:00.000Z" },
                                },
                            },
                        }, nil
                    elseif path == "/api/1.0/workspaces/" .. WS_1 .. "/tasks/search" then
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                data = {
                                    { gid = TASK_1, name = "Ship connector", workspace = { gid = WS_1 }, projects = { { gid = PROJ_1 } } },
                                    { gid = "1200000000000399", name = "Hidden task", workspace = { gid = WS_1 }, projects = { { gid = PROJ_2 } } },
                                },
                            },
                        }, nil
                    elseif path == "/api/1.0/tasks/" .. TASK_1 then
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                data = {
                                    gid = TASK_1,
                                    name = "Ship connector",
                                    workspace = { gid = WS_1 },
                                    projects = { { gid = PROJ_1 } },
                                    modified_at = "2026-03-02T09:00:00.000Z",
                                },
                            },
                        }, nil
                    elseif path == "/api/1.0/tasks/1200000000000399" then
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                data = {
                                    gid = "1200000000000399",
                                    name = "Forbidden task",
                                    workspace = { gid = WS_1 },
                                    projects = { { gid = PROJ_2 } },
                                },
                            },
                        }, nil
                    elseif path == "/api/1.0/tasks/" .. TASK_1 .. "/stories" then
                        return {
                            success = true,
                            status_code = 200,
                            data = { data = { { gid = STORY_1, text = "Ready for review", type = "comment" } } },
                        }, nil
                    elseif path == "/api/1.0/users" and params.workspace == WS_1 then
                        return {
                            success = true,
                            status_code = 200,
                            data = { data = { { gid = USER_1, name = "Ada Lovelace", email = "ada@example.test" } } },
                        }, nil
                    elseif path == "/api/1.0/workspaces/" .. WS_1 .. "/tags" then
                        return {
                            success = true,
                            status_code = 200,
                            data = { data = { { gid = TAG_1, name = "priority", workspace = { gid = WS_1 } } } },
                        }, nil
                    elseif path == "/api/1.0/sections/" .. SEC_1 then
                        return {
                            success = true,
                            status_code = 200,
                            data = { data = { gid = SEC_1, name = "In Progress", project = { gid = PROJ_1, workspace = { gid = WS_1 } } } },
                        }, nil
                    end
                    return { success = false, status_code = 404, error = "not found" }, nil
                end,
                post = function(_conn: any, path: string, body: any)
                    api_calls = api_calls + 1
                    last_method = "POST"
                    last_path = path
                    last_body = body
                    if path == "/api/1.0/tasks" then
                        return {
                            success = true,
                            status_code = 201,
                            data = { data = { gid = TASK_1, name = body.data.name, workspace = { gid = WS_1 }, modified_at = "2026-03-03T10:00:00.000Z" } },
                        }, nil
                    elseif path == "/api/1.0/tasks/" .. TASK_1 .. "/stories" then
                        return {
                            success = true,
                            status_code = 201,
                            data = { data = { gid = STORY_1, text = body.data.text, type = "comment" } },
                        }, nil
                    elseif path == "/api/1.0/tasks/" .. TASK_1 .. "/addProject" then
                        return { success = true, status_code = 200, data = { data = {} } }, nil
                    end
                    return { success = false, status_code = 404, error = "not found" }, nil
                end,
                put = function(_conn: any, path: string, body: any)
                    api_calls = api_calls + 1
                    last_method = "PUT"
                    last_path = path
                    last_body = body
                    return {
                        success = true,
                        status_code = 200,
                        data = { data = { gid = TASK_1, name = body.data.name or "Updated", completed = body.data.completed == true, workspace = { gid = WS_1 }, modified_at = "2026-03-03T11:00:00.000Z" } },
                    }, nil
                end,
            }

            local cid = active_conn.component_id

            -- Read operations filter by allowlists
            local tc = assert(service.test_connection(cid))
            test.is_true(tc.success)
            test.eq(tc.details.workspace_count, 1)

            local ws = assert(service.list_workspaces(cid))
            test.eq(ws.count, 1)
            test.eq(ws.workspaces[1].gid, WS_1)

            local projs = assert(service.list_projects(cid))
            test.eq(projs.count, 1)
            test.eq(projs.projects[1].gid, PROJ_1)

            -- Blocked workspace fails closed with PERMISSION_DENIED (0 API calls)
            local before = api_calls
            local _, ws_deny = service.list_projects(cid, { workspace_gid = WS_2 })
            test.is_true(errors.is(ws_deny, errors.PERMISSION_DENIED))
            test.eq(api_calls, before)

            -- Blocked project fails closed with PERMISSION_DENIED (0 API calls)
            local _, proj_deny = service.get_project(cid, { project_gid = PROJ_2 })
            test.is_true(errors.is(proj_deny, errors.PERMISSION_DENIED))
            test.eq(api_calls, before)

            -- Allowed project, sections, tasks, search, stories, users, tags succeed
            test.is_true(assert(service.get_project(cid, { project_gid = PROJ_1 })).success)
            test.eq(assert(service.list_sections(cid, { project_gid = PROJ_1 })).count, 1)
            test.eq(assert(service.list_tasks(cid, { project_gid = PROJ_1 })).count, 1)
            local searched = assert(service.search_tasks(cid, { text = "Ship" }))
            test.eq(searched.count, 1)
            test.eq(searched.tasks[1].gid, TASK_1)
            test.eq(assert(service.get_task(cid, { task_gid = TASK_1 })).task.gid, TASK_1)
            test.eq(assert(service.list_task_stories(cid, { task_gid = TASK_1 })).count, 1)
            test.eq(assert(service.list_users(cid)).count, 1)
            test.eq(assert(service.list_tags(cid)).count, 1)
            test.eq(assert(service.discover_resources(cid)).count, 2)

            -- Confirm=true gate
            local _, cf_err = service.create_task(cid, { name = "No confirm", project_gid = PROJ_1 })
            test.is_true(errors.is(cf_err, errors.INVALID))

            -- Create task into blocked project fails closed before POST
            local _, create_deny = service.create_task(cid, { name = "Blocked", project_gid = PROJ_2, confirm = true })
            test.is_true(errors.is(create_deny, errors.PERMISSION_DENIED))

            -- Create task into allowed project + section succeeds
            local created = assert(service.create_task(cid, {
                name = "Ship Asana",
                project_gid = PROJ_1,
                section_gid = SEC_1,
                confirm = true,
            }))
            test.is_true(created.success)
            test.eq(last_method, "POST")
            test.eq(last_path, "/api/1.0/tasks")
            test.eq(last_body.data.memberships[1].section, SEC_1)

            -- Update task in blocked project fails closed BEFORE PUT!
            local _, upd_deny = service.update_task(cid, { task_gid = "1200000000000399", completed = true, confirm = true })
            test.is_true(errors.is(upd_deny, errors.PERMISSION_DENIED))

            -- Update allowed task, add comment, and move task succeed
            local updated = assert(service.update_task(cid, { task_gid = TASK_1, completed = true, confirm = true }))
            test.is_true(updated.success)
            test.eq(last_method, "PUT")

            local commented = assert(service.add_comment(cid, { task_gid = TASK_1, text = "Done!", confirm = true }))
            test.is_true(commented.success)
            test.eq(commented.story.gid, STORY_1)

            local moved = assert(service.add_task_to_project_section(cid, {
                task_gid = TASK_1,
                project_gid = PROJ_1,
                section_gid = SEC_1,
                confirm = true,
            }))
            test.is_true(moved.success)

            -- Read-only mode blocks writes
            active_conn.access_mode = "read_only"
            local _, ro_err = service.create_task(cid, { name = "Blocked RO", project_gid = PROJ_1, confirm = true })
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))

            -- Defect 2 regression: mutually exclusive scopes in list_tasks MUST fail closed with INVALID (0 API calls)
            local before_lt = api_calls
            local _, lt_ps = service.list_tasks(cid, { project_gid = PROJ_1, section_gid = SEC_1 })
            test.is_true(errors.is(lt_ps, errors.INVALID))
            local _, lt_pa = service.list_tasks(cid, { project_gid = PROJ_1, assignee = "me" })
            test.is_true(errors.is(lt_pa, errors.INVALID))
            local _, lt_sa = service.list_tasks(cid, { section_gid = SEC_1, assignee = "me" })
            test.is_true(errors.is(lt_sa, errors.INVALID))
            local _, lt_pw = service.list_tasks(cid, { project_gid = PROJ_1, workspace_gid = WS_1 })
            test.is_true(errors.is(lt_pw, errors.INVALID))
            test.eq(api_calls, before_lt)

            -- Defect 1 regression: discover_resources MUST NOT swallow errors, MUST set selectable=true,
            -- and MUST paginate workspaces & projects beyond page 1.
            local _, dr_bad = service.discover_resources(cid, { workspace_gid = "not-a-gid" })
            test.is_true(errors.is(dr_bad, errors.INVALID))
            local _, dr_deny = service.discover_resources(cid, { workspace_gid = WS_2 })
            test.is_true(errors.is(dr_deny, errors.PERMISSION_DENIED))
            local dr_ok = assert(service.discover_resources(cid))
            for _, row in ipairs(dr_ok.resources) do
                test.is_true(row.selectable, "discover_resources row must set selectable=true")
            end

            -- Defect 5 regression: add_task_to_project_section with allowed_workspace_gids set and
            -- allowed_project_gids=nil MUST pre-check target project_gid's workspace BEFORE POST!
            active_conn.access_mode = "read_write"
            active_conn.allowed_project_gids = nil
            local orig_get = service._api.get
            local orig_post = service._api.post
            local post_attempted = false
            service._api.get = function(conn: any, path: string, params: any)
                if path == "/api/1.0/projects/" .. PROJ_2 then
                    return {
                        success = true,
                        status_code = 200,
                        data = { data = { gid = PROJ_2, workspace = { gid = WS_2 } } },
                    }, nil
                end
                return orig_get(conn, path, params)
            end
            service._api.post = function(conn: any, path: string, body: any)
                post_attempted = true
                return orig_post(conn, path, body)
            end
            local _, cross_ws_proj_err = service.add_task_to_project_section(cid, {
                task_gid = TASK_1,
                project_gid = PROJ_2,
                confirm = true,
            })
            test.is_true(errors.is(cross_ws_proj_err, errors.PERMISSION_DENIED))
            test.is_false(post_attempted, "POST must not execute when target project belongs to disallowed workspace")

            -- Defect 1 regression: upstream 500 on list_projects in discover_resources fails closed,
            -- and multi-page workspace/project pagination works cleanly across pages.
            local multi_conn = {
                component_id = cid,
                auth_mode = "pat",
                access_token = "test-pat-multi-0001",
                default_workspace_gid = nil,
                allowed_workspace_gids = nil,
                allowed_project_gids = nil,
                access_mode = "read_only",
                timeout_seconds = 30,
            }
            service._config = {
                load_connection = function() return multi_conn, nil end,
            }
            service._api = {
                get = function(_conn: any, path: string, params: any)
                    if path == "/api/1.0/workspaces" then
                        if params and params.offset == "ws-p2" then
                            return {
                                success = true,
                                status_code = 200,
                                data = { data = { { gid = WS_2, name = "WS Page 2" } } },
                            }, nil
                        end
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                data = { { gid = WS_1, name = "WS Page 1" } },
                                next_page = { offset = "ws-p2" },
                            },
                        }, nil
                    elseif path == "/api/1.0/workspaces/" .. WS_1 .. "/projects" then
                        if params and params.offset == "proj-p2" then
                            return {
                                success = true,
                                status_code = 200,
                                data = { data = { { gid = PROJ_2, name = "Proj Page 2", workspace = { gid = WS_1 } } } },
                            }, nil
                        end
                        return {
                            success = true,
                            status_code = 200,
                            data = {
                                data = { { gid = PROJ_1, name = "Proj Page 1", workspace = { gid = WS_1 } } },
                                next_page = { offset = "proj-p2" },
                            },
                        }, nil
                    elseif path == "/api/1.0/workspaces/" .. WS_2 .. "/projects" then
                        return {
                            success = false,
                            status_code = 502,
                            error_kind = "server_error",
                            error = "Asana API server error (HTTP 502)",
                        }, nil
                    end
                    return { success = false, status_code = 404, error = "not found" }, nil
                end,
            }
            -- resolve_workspace_gid paginates to page 2 and detects >1 workspace -> fails closed with INVALID
            local _, _, rw_err = service.resolve_workspace_gid(multi_conn, nil)
            test.is_true(errors.is(rw_err, errors.INVALID))
            -- discover_resources paginates both workspaces (2 pages) and projects (2 pages)
            local dr_multi = assert(service.discover_resources(cid, { workspace_gid = WS_1 }))
            test.eq(dr_multi.count, 4)
            -- discover_resources propagates upstream 502 from list_projects as UNAVAILABLE (no silent swallow!)
            local dr_502, dr_502_err = service.discover_resources(cid, { workspace_gid = WS_2 })
            test.is_nil(dr_502)
            test.is_true(errors.is(dr_502_err, errors.UNAVAILABLE))

            service._config = orig_cfg
            service._api = orig_api
        end)

        test.it("verifies Asana X-Hook-Signature (HMAC-SHA256 hex), X-Hook-Secret handshake, and pure webhook payload normalization", function()
            local secret = "test-asana-webhook-secret-0001"
            local payload = '{"events":[{"action":"changed","created_at":"2026-03-01T12:00:00.000Z","resource":{"gid":"1200000000000301","resource_type":"task"},"parent":{"gid":"1200000000000101","resource_type":"project"},"user":{"gid":"1200000000000501","resource_type":"user"},"change":{"field":"completed","action":"changed"}}]}'
            local sig = assert(hash.hmac_sha256(payload, secret))

            local ok_valid, err_valid = webhook_lib.verify_signature(secret, payload, sig)
            test.is_nil(err_valid)
            test.is_true(ok_valid)

            -- Uppercase hex accepted via normalization
            local ok_upper, err_upper = webhook_lib.verify_signature(secret, payload, sig:upper())
            test.is_nil(err_upper)
            test.is_true(ok_upper)

            -- Tampered payload rejected
            local ok_bad, err_bad = webhook_lib.verify_signature(secret, payload .. " ", sig)
            test.is_nil(err_bad)
            test.is_false(ok_bad)

            -- Non-64-hex rejected cleanly
            local ok_short, err_short = webhook_lib.verify_signature(secret, payload, "deadbeef")
            test.is_nil(err_short)
            test.is_false(ok_short)

            -- Handshake validation
            local hs, hs_err = webhook_lib.validate_handshake("test-handshake-secret-token-0123456789")
            test.is_nil(hs_err)
            test.is_true(hs.handshake)
            test.eq(hs.response_headers["X-Hook-Secret"], "test-handshake-secret-token-0123456789")

            local _, bad_hs = webhook_lib.validate_handshake("too-short")
            test.not_nil(bad_hs)

            -- Pure webhook payload normalization (event list + empty heartbeat + invalid)
            local norm, norm_err = webhook_normalize_lib.normalize_payload({ payload = payload })
            test.is_nil(norm_err)
            test.is_true(norm.success)
            test.is_false(norm.is_heartbeat)
            test.eq(norm.count, 1)
            test.eq(norm.events[1].action, "changed")
            test.eq(norm.events[1].resource.gid, TASK_1)
            test.eq(norm.events[1].parent.gid, PROJ_1)
            test.eq(norm.events[1].change.field, "completed")

            local hb, hb_err = webhook_normalize_lib.normalize_payload({ payload = '{"events":[]}' })
            test.is_nil(hb_err)
            test.is_true(hb.is_heartbeat)
            test.eq(hb.count, 0)

            local _, bad_norm = webhook_normalize_lib.normalize_payload({ payload = '{"no_events":true}' })
            test.not_nil(bad_norm)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

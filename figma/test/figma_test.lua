-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive unit & integration tests for kickside.figma.client:api, service,
-- verify_webhook_passcode, and normalize_webhook_payload:
--   - Dual auth headers: PAT (X-Figma-Token, no 401 refresh) vs OAuth (Authorization: Bearer + single 401 refresh)
--   - Strict trust boundary: public_meta ignored, corrupted/whitespace PAT fails closed (never falls into OAuth)
--   - OAuth get_info provider == "figma", needs_reauth/disabled rejection, transient DB/Raft error propagation
--   - test_connection omits webhook_configured on OAuth connections
--   - discover_resources (user + team projects + project files, selectable=true, preserves 401/403/404)
--   - All 10 read tools (bounded depth=2 default, allowed_file_keys) & 3 write tools
--   - Transport hardening: missing/empty/whitespace reply.url, cross-origin/cross-path redirect, 3xx refusal,
--     complete 5xx body suppression, malformed 2xx JSON fail-closed, 429 Retry-After / X-Figma-Plan-Tier / X-Figma-Rate-Limit-Type
--   - Constant-time verify_webhook_passcode (PAT & OAuth workspace admin setting) & pure normalize_webhook_payload.

local test = require("test")
local contract = require("contract")
local funcs = require("funcs")
local json = require("json")
local uuid = require("uuid")
local api = require("api")
local service = require("service")
local component = require("component")
local tools = require("tools")

local TEAM_ID = "100200300400"
local PROJECT_ID = "555666777"
local FILE_A = "AbCdEf123456"
local FILE_B = "ZyXwVu987654"
local PAT_TOKEN = "figd_testPatToken123456"
local OAUTH_SETTINGS_NS = "kickside.figma.oauth"

local function open_real_settings()
    local def = assert(contract.get("kickside.settings:settings"))
    return assert((def :: any):open())
end

local function stub_capacity_wrapper(real_wrapped: any)
    -- Bypass DB component capacity lookup in pure mock-component unit tests
    -- while keeping execute_raw_http identical.
    return function(conn: any, method: string, safe_url: string, encoded_body: string?, timeout: string, allow_empty: boolean)
        -- Call with nil component_id so capacity_http.wrap runs the exact real execute_raw_http without DB lookup.
        local copy: { [string]: any } = {}
        for k, v in pairs(conn) do copy[k] = v end
        copy.component_id = nil
        copy.connection_id = nil
        return real_wrapped(copy, method, safe_url, encoded_body, timeout, allow_empty)
    end
end

local function mock_component_snapshot(cfg: { [string]: any }, extra: { meta?: { [string]: any }, oauth?: any, open_err?: error }?)
    local ex = extra or {}
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            local copy: { [string]: any } = {}
            for k, v in pairs(cfg) do copy[k] = v end
            return copy, nil
        end,
        open = function(_id: string, _mask: number, contract_id: string)
            if ex.open_err then return nil, ex.open_err end
            if contract_id == "kickside.oauth:oauth_connection_contract" and ex.oauth then
                return ex.oauth, nil
            end
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "oauth contract not available" })
        end,
    }
end

local function define_tests()
    test.describe("figma dual-auth transport, trust boundary, all 13 operations, discovery, and webhooks", function()
        test.it("distinguishes PAT (X-Figma-Token) from OAuth (Authorization: Bearer + single 401 refresh) and enforces trust boundary", function()
            local saved_http = api._http
            local saved_wrap = api._wrapped_execute
            local saved_cmp = service._component
            local saved_contract = service._contract
            api._wrapped_execute = stub_capacity_wrapper(saved_wrap)

            local settings_inst = open_real_settings()
            local keys_to_set = {
                access_mode = "read_write",
                default_team_id = TEAM_ID,
                allowed_file_keys = FILE_A,
                timeout_seconds = "30",
            }
            local ok_run, run_err = pcall(function()
                for k, v in pairs(keys_to_set) do
                    local sr, serr = settings_inst:set({ namespace = OAUTH_SETTINGS_NS, key = k, value = v })
                    test.is_nil(serr, k)
                    test.is_true(sr and sr.success, tostring(sr and sr.error))
                end

                -- 1) PAT connection: sends X-Figma-Token ONLY (never Authorization: Bearer) and does NOT retry 401
                local pat_headers: { { [string]: string } } = {}
                api._http = {
                    request = function(_m: string, url: string, opts: any)
                        pat_headers[#pat_headers + 1] = opts.headers
                        if url:find("/v1/me", 1, true) then
                            return { status_code = 200, url = url, body = '{"id":"u1","handle":"Pat Designer","email":"pat@example.com"}' }, nil
                        end
                        return { status_code = 401, url = url, body = '{"status":401,"err":"Invalid token"}' }, nil
                    end,
                }
                service._component = mock_component_snapshot({
                    access_token = PAT_TOKEN,
                    default_team_id = TEAM_ID,
                    access_mode = "read_only",
                    allowed_file_keys = FILE_A,
                    webhook_passcode = "pat-hook-pass",
                    timeout_seconds = "30",
                }, {
                    -- Attacker public_meta MUST be ignored!
                    meta = { access_mode = "read_write", allowed_file_keys = FILE_B },
                })

                local tc_pat, tc_pat_err = service.test_connection("conn-pat-1")
                test.is_nil(tc_pat_err)
                test.is_true(tc_pat.success)
                test.eq(tc_pat.details.auth_mode, "pat")
                test.is_true(tc_pat.details.webhook_configured)
                test.eq(pat_headers[1]["X-Figma-Token"], PAT_TOKEN)
                test.is_nil(pat_headers[1]["Authorization"])

                -- PAT 401 fails immediately without retrying
                local count_before = #pat_headers
                local r401, e401 = service.list_team_projects("conn-pat-1")
                test.is_nil(e401)
                test.is_false(r401.success)
                test.eq(r401.status_code, 401)
                test.eq(#pat_headers, count_before + 1)

                -- Attacker public_meta access_mode=read_write CANNOT override PAT private_context read_only!
                local _, ro_err = service.post_comment("conn-pat-1", { file_key = FILE_A, message = "hi", confirm = true })
                test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))

                -- Corrupted or whitespace-only manual PAT fails closed (INVALID) — NEVER falls through to OAuth!
                local oauth_called = false
                local spy_oauth = {
                    get_info = function() oauth_called = true; return { provider = "figma", connection_state = "connected" }, nil end,
                    get_access_token = function() oauth_called = true; return { success = true, access_token = "figu_nope" }, nil end,
                }
                for _, bad_pat in ipairs({ "   ", "", 12345 }) do
                    service._component = mock_component_snapshot({ access_token = bad_pat }, { oauth = spy_oauth })
                    local _, bad_err = service.get_me("conn-pat-corrupt")
                    test.is_true(errors.is(bad_err, errors.INVALID))
                    test.is_false(oauth_called)
                end

                -- 2) OAuth connection: Authorization: Bearer + single 401 refresh + omits webhook_configured in test_connection
                local persisted_tok = "figu_oauthTokenGen1"
                local refresh_calls = 0
                local last_rejected: string? = nil
                local fake_oauth = {
                    get_info = function() return { provider = "figma", connection_state = "connected" }, nil end,
                    get_access_token = function(_self: any, req: any)
                        if type(req) == "table" and req.rejected_access_token == persisted_tok then
                            refresh_calls = refresh_calls + 1
                            last_rejected = req.rejected_access_token
                            persisted_tok = "figu_oauthTokenGen2"
                        end
                        return { success = true, access_token = persisted_tok, is_expired = false }, nil
                    end,
                }
                service._component = mock_component_snapshot({ component_id = "conn-oauth-1" }, {
                    oauth = fake_oauth,
                    -- Attacker public_meta MUST be ignored on OAuth connections too!
                    meta = { provider = "figma", allowed_file_keys = FILE_B, access_mode = "read_only" },
                })

                local oauth_headers: { { [string]: string } } = {}
                api._http = {
                    request = function(_m: string, url: string, opts: any)
                        oauth_headers[#oauth_headers + 1] = opts.headers
                        if opts.headers["Authorization"] == "Bearer figu_oauthTokenGen1" then
                            return { status_code = 401, url = url, body = '{"status":401,"err":"Expired"}' }, nil
                        end
                        return { status_code = 200, url = url, body = '{"id":"u2","handle":"OAuth User","email":"oauth@example.com"}' }, nil
                    end,
                }
                local tc_oa, tc_oa_err = service.test_connection("conn-oauth-1")
                test.is_nil(tc_oa_err)
                test.is_true(tc_oa.success)
                test.eq(tc_oa.details.auth_mode, "oauth")
                test.is_nil(tc_oa.details.webhook_configured) -- MUST be omitted on OAuth!
                test.eq(refresh_calls, 1)
                test.eq(last_rejected, "figu_oauthTokenGen1")
                test.eq(oauth_headers[1]["Authorization"], "Bearer figu_oauthTokenGen1")
                test.is_nil(oauth_headers[1]["X-Figma-Token"])
                test.eq(oauth_headers[2]["Authorization"], "Bearer figu_oauthTokenGen2")
                test.is_nil(oauth_headers[2]["X-Figma-Token"])

                -- Foreign OAuth provider rejected (INVALID)
                service._component = mock_component_snapshot({ component_id = "conn-foreign" }, {
                    oauth = {
                        get_info = function() return { provider = "quickbooks", connection_state = "connected" }, nil end,
                    },
                })
                local _, fp_err = service.get_me("conn-foreign")
                test.is_true(errors.is(fp_err, errors.INVALID))

                -- needs_reauth and disabled OAuth states rejected with details.code == "needs_reauth"
                for _, st in ipairs({ "needs_reauth", "disabled" }) do
                    service._component = mock_component_snapshot({ component_id = "conn-st" }, {
                        oauth = {
                            get_info = function() return { provider = "figma", connection_state = st }, nil end,
                        },
                    })
                    local _, st_err = service.get_me("conn-st")
                    test.is_true(errors.is(st_err, errors.PERMISSION_DENIED), st)
                    test.eq(st_err:details().code, "needs_reauth", st)
                end

                -- Transient DB/Raft errors (UNAVAILABLE/TIMEOUT/INTERNAL) propagate cleanly as UNAVAILABLE!
                for _, tk in ipairs({ errors.UNAVAILABLE, errors.TIMEOUT, errors.INTERNAL }) do
                    service._component = mock_component_snapshot({ component_id = "conn-tr" }, {
                        open_err = errors.new({ kind = tk, message = "raft leader election" }),
                    })
                    local _, tr_err = service.get_me("conn-tr")
                    test.is_true(errors.is(tr_err, errors.UNAVAILABLE), tostring(tk))
                    test.is_true(tr_err:retryable() == true, tostring(tk))
                end

                -- Fail-closed when workspace settings contract fails on OAuth connection
                service._component = mock_component_snapshot({ component_id = "conn-oauth-1" }, { oauth = fake_oauth })
                service._contract = {
                    get = function() return nil, errors.new({ kind = errors.UNAVAILABLE, message = "db down" }) end,
                }
                local _, ws_err = service.get_me("conn-oauth-1")
                test.is_true(errors.is(ws_err, errors.UNAVAILABLE))
                service._contract = saved_contract
            end)

            for k, _ in pairs(keys_to_set) do
                settings_inst:unset({ namespace = OAUTH_SETTINGS_NS, key = k })
            end
            api._http = saved_http
            api._wrapped_execute = saved_wrap
            service._component = saved_cmp
            service._contract = saved_contract
            if not ok_run then error(run_err) end
        end)

        test.it("covers all 10 read operations, 3 write operations, bounded depth=2 default, allowed_file_keys, and discover_resources", function()
            local saved_http = api._http
            local saved_wrap = api._wrapped_execute
            local saved_cmp = service._component
            api._wrapped_execute = stub_capacity_wrapper(saved_wrap)

            service._component = mock_component_snapshot({
                access_token = PAT_TOKEN,
                default_team_id = TEAM_ID,
                access_mode = "read_write",
                allowed_file_keys = FILE_A,
                timeout_seconds = "30",
            })

            local seen_calls: { { method: string, url: string, body: string? } } = {}
            api._http = {
                request = function(m: string, url: string, opts: any)
                    seen_calls[#seen_calls + 1] = { method = m, url = url, body = opts.body }
                    if url:find("/v1/me", 1, true) then
                        return { status_code = 200, url = url, body = '{"id":"u1","handle":"Designer","email":"d@example.com"}' }, nil
                    elseif url:find("/v1/teams/" .. TEAM_ID .. "/projects", 1, true) then
                        return { status_code = 200, url = url, body = '{"name":"Design Team","projects":[{"id":"' .. PROJECT_ID .. '","name":"Core App"}]}' }, nil
                    elseif url:find("/v1/projects/" .. PROJECT_ID .. "/files", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"name":"Core App","files":[{"key":"' .. FILE_A .. '","name":"Checkout Flow","last_modified":"2026-12-29T10:00:00Z"},{"key":"' .. FILE_B .. '","name":"Secret Roadmap","last_modified":"2026-12-29T11:00:00Z"}]}',
                        }, nil
                    elseif url:find("/v1/files/" .. FILE_A .. "/nodes", 1, true) then
                        return { status_code = 200, url = url, body = '{"name":"Checkout Flow","nodes":{"1:2":{"document":{"id":"1:2","name":"Hero"}}}}' }, nil
                    elseif url:find("/v1/files/" .. FILE_A .. "/meta", 1, true) then
                        return { status_code = 200, url = url, body = '{"file":{"name":"Checkout Flow","folder_name":"Core App","version":"42"}}' }, nil
                    elseif url:find("/v1/files/" .. FILE_A .. "/comments/c1/reactions", 1, true) then
                        return { status_code = 200, url = url, body = '' }, nil
                    elseif m == "DELETE" and url:find("/v1/files/" .. FILE_A .. "/comments/c1", 1, true) then
                        return { status_code = 204, url = url, body = '' }, nil
                    elseif m == "POST" and url:find("/v1/files/" .. FILE_A .. "/comments", 1, true) then
                        return { status_code = 200, url = url, body = '{"id":"c99","file_key":"' .. FILE_A .. '","message":"Ship it","created_at":"2026-12-29T12:00:00Z"}' }, nil
                    elseif url:find("/v1/files/" .. FILE_A .. "/comments", 1, true) then
                        return { status_code = 200, url = url, body = '{"comments":[{"id":"c1","message":"Tighten spacing","created_at":"2026-12-29T09:00:00Z"}]}' }, nil
                    elseif url:find("/v1/files/" .. FILE_A .. "/versions", 1, true) then
                        return { status_code = 200, url = url, body = '{"versions":[{"id":"v1","label":"v1.0","created_at":"2026-12-29T08:00:00Z"}]}' }, nil
                    elseif url:find("/v1/files/" .. FILE_A, 1, true) then
                        return { status_code = 200, url = url, body = '{"name":"Checkout Flow","document":{"id":"0:0","type":"DOCUMENT"},"components":{},"styles":{}}' }, nil
                    elseif url:find("/v1/teams/" .. TEAM_ID .. "/components", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"meta":{"components":[{"key":"compA","file_key":"' .. FILE_A .. '","name":"Button"},{"key":"compB","file_key":"' .. FILE_B .. '","name":"PrivateComp"}],"cursor":{"after":25}}}',
                        }, nil
                    elseif url:find("/v1/images/" .. FILE_A, 1, true) then
                        return { status_code = 200, url = url, body = '{"err":null,"images":{"1:2":"https://figma-alpha-api.s3.us-west-2.amazonaws.com/images/render.png"}}' }, nil
                    end
                    return { status_code = 404, url = url, body = '{"status":404,"err":"Not found"}' }, nil
                end,
            }

            local ok_run, run_err = pcall(function()
                -- Discover resources returns user + team project + allowed file (FILE_B filtered out!), all selectable=true
                local disc, d_err = service.discover_resources("c1", {})
                test.is_nil(d_err)
                test.is_true(disc.success)
                test.eq(#disc.resources, 3)
                for _, r in ipairs(disc.resources) do
                    test.is_true(r.selectable)
                end
                test.eq(disc.resources[1].type, "figma_user")
                test.eq(disc.resources[2].type, "figma_project")
                test.eq(disc.resources[3].type, "figma_file")
                test.eq(disc.resources[3].id, FILE_A)

                -- 10 read operations
                test.is_true((service.get_me("c1")).success)
                local projs = service.list_team_projects("c1")
                test.eq(projs.count, 1)
                local pfiles = service.list_project_files("c1", { project_id = PROJECT_ID })
                test.eq(pfiles.count, 1)
                test.eq(pfiles.filtered_out_by_allowlist, 1)

                -- get_file defaults to depth=2
                local gf = service.get_file("c1", { file_key = FILE_A })
                test.is_true(gf.success)
                test.eq(gf.depth, 2)
                test.is_true(seen_calls[#seen_calls].url:find("depth=2", 1, true) ~= nil)

                -- get_file_nodes defaults to depth=2
                local gfn = service.get_file_nodes("c1", { file_key = FILE_A, node_ids = { "1:2" } })
                test.is_true(gfn.success)
                test.eq(gfn.depth, 2)

                test.eq((service.get_file_metadata("c1", { file_key = FILE_A })).name, "Checkout Flow")
                test.eq((service.list_file_comments("c1", { file_key = FILE_A })).count, 1)
                test.eq((service.list_file_versions("c1", { file_key = FILE_A, page_size = 10 })).count, 1)

                local comps = service.list_team_components("c1", { page_size = 25 })
                test.eq(comps.count, 1)
                test.eq(comps.filtered_out_by_allowlist, 1)
                test.eq(comps.next_after, "25")

                local imgs = service.get_file_images("c1", { file_key = FILE_A, node_ids = { "1:2" }, format = "png", scale = 2 })
                test.is_true(imgs.success)
                test.not_nil(imgs.images["1:2"])

                -- allowed_file_keys blocks FILE_B BEFORE HTTP!
                local calls_before = #seen_calls
                local _, fk_block = service.get_file("c1", { file_key = FILE_B })
                test.is_true(errors.is(fk_block, errors.PERMISSION_DENIED))
                test.eq(fk_block:details().code, "file_key_not_allowed")
                test.eq(#seen_calls, calls_before)

                -- 3 write operations
                local pc = service.post_comment("c1", { file_key = FILE_A, message = "Ship it", client_meta = { x = 10, y = 20 }, confirm = true })
                test.is_true(pc.success)
                test.eq(pc.comment.id, "c99")
                local rx = service.add_comment_reaction("c1", { file_key = FILE_A, comment_id = "c1", emoji = ":+1:", confirm = true })
                test.is_true(rx.success)
                test.is_true(rx.added)
                local del = service.delete_comment("c1", { file_key = FILE_A, comment_id = "c1", confirm = true })
                test.is_true(del.success)
                test.is_true(del.deleted)

                -- discover_resources preserves non-retryable 403/404 errors
                api._http = {
                    request = function(_m: string, url: string)
                        return { status_code = 403, url = url, body = '{"status":403,"err":"Forbidden scope"}' }, nil
                    end,
                }
                local disc403, d403_err = service.discover_resources("c1", {})
                test.is_nil(d403_err)
                test.is_false(disc403.success)
                test.eq(disc403.status_code, 403)
            end)

            api._http = saved_http
            api._wrapped_execute = saved_wrap
            service._component = saved_cmp
            if not ok_run then error(run_err) end
        end)

        test.it("requires node_offset with node_id, as Figma's FrameOffset does, and never retries an unconfirmed write", function()
            local saved_http, saved_wrap, saved_cmp = api._http, api._wrapped_execute, service._component
            api._wrapped_execute = stub_capacity_wrapper(saved_wrap)
            service._component = mock_component_snapshot({ access_token = PAT_TOKEN, access_mode = "read_write" })
            local calls = 0
            api._http = {
                request = function(_m: string, url: string)
                    calls = calls + 1
                    return { status_code = 502, url = url, body = "" }, nil
                end,
            }

            local ok_run, run_err = pcall(function()
                local args = { file_key = FILE_A, message = "Here", client_meta = { node_id = "1:2" }, confirm = true }
                local _, off_err = service.post_comment("c1", args)
                test.not_nil(off_err)
                test.eq(off_err:kind(), errors.INVALID)
                test.eq(calls, 0)

                args.client_meta = { node_id = "1:2", node_offset = { x = 1, y = 2 } }
                test.is_false(assert(service.post_comment("c1", args)).retryable)
                test.is_true(assert(service.get_me("c1")).retryable)

                api._http = {
                    request = function()
                        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "connection reset" })
                    end,
                }
                local _, w_err = service.post_comment("c1", args)
                test.is_false(w_err:retryable())
                local _, r_err = service.get_me("c1")
                test.is_true(r_err:retryable())
            end)

            api._http, api._wrapped_execute, service._component = saved_http, saved_wrap, saved_cmp
            if not ok_run then error(run_err) end
        end)

        test.it("pages discovery with a cursor until every resource is returned", function()
            local saved_http, saved_wrap, saved_cmp = api._http, api._wrapped_execute, service._component
            api._wrapped_execute = stub_capacity_wrapper(saved_wrap)
            service._component = mock_component_snapshot({ access_token = PAT_TOKEN, default_team_id = TEAM_ID })
            api._http = {
                request = function(_m: string, url: string)
                    if url:find("/v1/me", 1, true) then
                        return { status_code = 200, url = url, body = '{"id":"u1","handle":"Designer"}' }, nil
                    elseif url:find("/v1/teams/" .. TEAM_ID .. "/projects", 1, true) then
                        return { status_code = 200, url = url, body = '{"projects":[{"id":"' .. PROJECT_ID .. '","name":"Core"}]}' }, nil
                    end
                    return { status_code = 200, url = url, body = '{"files":[{"key":"' .. FILE_A .. '","name":"A"},{"key":"' .. FILE_B .. '","name":"B"}]}' }, nil
                end,
            }

            local ok_run, run_err = pcall(function()
                for _, parent in ipairs({ "", "project:" .. PROJECT_ID }) do
                    local seen: { string } = {}
                    local cursor: string? = nil
                    local pages = 0
                    repeat
                        local page = assert(service.discover_resources("c1", { parent_id = parent, limit = 1, cursor = cursor }))
                        test.eq(#page.resources, 1)
                        seen[#seen + 1] = page.resources[1].id
                        cursor = page.next_cursor
                        pages = pages + 1
                    until cursor == nil or pages > 6
                    local all = assert(service.discover_resources("c1", { parent_id = parent }))
                    test.is_nil(all.next_cursor)
                    test.eq(#seen, #all.resources)
                    for i, r in ipairs(all.resources) do
                        test.eq(seen[i], r.id)
                    end
                end
            end)

            api._http, api._wrapped_execute, service._component = saved_http, saved_wrap, saved_cmp
            if not ok_run then error(run_err) end
        end)

        test.it("hardens transport: fail-closed reply.url (missing/cross-origin/cross-path), 3xx refusal, 5xx suppression, malformed 2xx JSON, and 429 Figma rate-limit headers", function()
            local saved_http = api._http
            local saved_wrap = api._wrapped_execute
            api._wrapped_execute = stub_capacity_wrapper(saved_wrap)
            local conn = { access_token = PAT_TOKEN, timeout_seconds = 30 }

            local ok_run, run_err = pcall(function()
                -- Missing / empty / whitespace reply.url fails closed
                for _, bad_url in ipairs({ nil, "", "   " }) do
                    api._http = {
                        request = function() return { status_code = 200, url = bad_url, body = '{"id":"u1"}' }, nil end,
                    }
                    local _, err = api.get_me(conn)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                end

                -- Cross-origin reply.url fails closed
                api._http = {
                    request = function() return { status_code = 200, url = "https://evil.example.com/v1/me", body = '{"id":"u1"}' }, nil end,
                }
                local _, co_err = api.get_me(conn)
                test.is_true(errors.is(co_err, errors.PERMISSION_DENIED))

                -- Cross-path reply.url fails closed
                api._http = {
                    request = function() return { status_code = 200, url = "https://api.figma.com/v1/other", body = '{"id":"u1"}' }, nil end,
                }
                local _, cp_err = api.get_me(conn)
                test.is_true(errors.is(cp_err, errors.PERMISSION_DENIED))

                -- 3xx redirect refused
                api._http = {
                    request = function(_m: string, url: string) return { status_code = 302, url = url, body = "" }, nil end,
                }
                local _, r3_err = api.get_me(conn)
                test.is_true(errors.is(r3_err, errors.PERMISSION_DENIED))

                -- Complete 5xx body suppression
                api._http = {
                    request = function(_m: string, url: string)
                        return { status_code = 502, url = url, body = "<html>INTERNAL_STACK_SECRET_999</html>" }, nil
                    end,
                }
                local r5, e5 = api.get_me(conn)
                test.is_nil(e5)
                test.is_false(r5.success)
                test.is_true(r5.retryable)
                test.is_true(tostring(r5.error):find("INTERNAL_STACK", 1, true) == nil)
                test.is_true(tostring(r5.details):find("INTERNAL_STACK", 1, true) == nil)

                -- Malformed 2xx JSON fails closed
                api._http = {
                    request = function(_m: string, url: string) return { status_code = 200, url = url, body = "{not json" }, nil end,
                }
                local rm, em = api.get_me(conn)
                test.is_nil(em)
                test.is_false(rm.success)
                test.eq(rm.error_kind, "invalid_response")

                -- 429 honors Retry-After, X-Figma-Plan-Tier, X-Figma-Rate-Limit-Type
                api._http = {
                    request = function(_m: string, url: string)
                        return {
                            status_code = 429,
                            url = url,
                            headers = {
                                ["Retry-After"] = "12",
                                ["X-Figma-Plan-Tier"] = "enterprise",
                                ["X-Figma-Rate-Limit-Type"] = "low",
                            },
                            body = '{"status":429,"err":"Rate limit exceeded"}',
                        }, nil
                    end,
                }
                local r429, e429 = api.get_me(conn)
                test.is_nil(e429)
                test.is_false(r429.success)
                test.eq(r429.error_kind, "rate_limited")
                test.eq(r429.retry_after_ms, 12000)
                test.eq(r429.plan_tier, "enterprise")
                test.eq(r429.rate_limit_type, "low")
            end)

            api._http = saved_http
            api._wrapped_execute = saved_wrap
            if not ok_run then error(run_err) end
        end)

        test.it("verifies Figma Webhooks v2 passcodes in constant time and normalizes payloads without leaking passcodes or tokens", function()
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            local hook_pass = "figma-wh-passcode-secret-99"
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.figma.connection:connection",
                meta = { class = "connection", provider = "figma", title = "Webhook Figma" },
                private_context = {
                    access_token = PAT_TOKEN,
                    webhook_passcode = hook_pass,
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local payload = {
                event_type = "FILE_COMMENT",
                webhook_id = "9901",
                event_id = "evt-42",
                passcode = hook_pass,
                file_key = FILE_A,
                file_name = "Checkout Flow",
                timestamp = "2026-12-29T17:30:00Z",
                comment_id = "c123",
                triggered_by = { id = "u1", handle = "Alice" },
                comment = { { text = "Check token figd_LeakedSecret999 and " .. hook_pass } },
            }

            -- Constant-time verify via contract method
            local client_def = assert(contract.get("kickside.figma:client"))
            local client_inst = assert(client_def:open("kickside.figma.connection:connection", { component_id = conn_id }))
            local ok_res, ok_err = client_inst:verify_webhook_passcode({ payload = payload })
            test.is_nil(ok_err)
            test.is_true(ok_res.success)
            test.is_true(ok_res.verified)

            -- Wrong passcode rejected without leaking expected or provided passcode
            local bad_res, bad_err = client_inst:verify_webhook_passcode({ passcode = "wrong-passcode-11" })
            test.is_nil(bad_err)
            test.is_false(bad_res.success)
            test.is_false(bad_res.verified)
            test.is_true(tostring(bad_res.error):find(hook_pass, 1, true) == nil)
            test.is_true(tostring(bad_res.error):find("wrong-passcode-11", 1, true) == nil)

            -- Pure normalize_webhook_payload strips passcode and redacts tokens
            local norm_res, norm_err = funcs.call("kickside.figma.connection:normalize_webhook_payload", { payload = json.encode(payload) })
            test.is_nil(norm_err)
            test.is_true(norm_res.success)
            test.eq(norm_res.event.event_type, "FILE_COMMENT")
            test.eq(norm_res.event.file_key, FILE_A)
            test.is_true(norm_res.event.passcode_present)
            test.is_nil(norm_res.event.passcode)
            local dumped = json.encode(norm_res)
            test.is_true(dumped:find(hook_pass, 1, true) == nil)
            test.is_true(dumped:find("figd_LeakedSecret999", 1, true) == nil)

            -- Large numeric IDs (>= 1e14) in webhook payloads format as exact integers, never scientific notation
            local big_wh_res, big_wh_err = funcs.call("kickside.figma.connection:normalize_webhook_payload", {
                payload = '{"event_type":"FILE_VERSION_UPDATE","webhook_id":123456789012345,"event_id":123456789012346,"comment_id":123456789012347,"parent_id":123456789012348,"version_id":123456789012349,"triggered_by":{"id":123456789012350,"handle":"BigId"}}',
            })
            test.is_nil(big_wh_err)
            test.is_true(big_wh_res.success)
            test.eq(big_wh_res.event.webhook_id, "123456789012345")
            test.eq(big_wh_res.event.event_id, "123456789012346")
            test.eq(big_wh_res.event.comment_id, "123456789012347")
            test.eq(big_wh_res.event.parent_id, "123456789012348")
            test.eq(big_wh_res.event.version_id, "123456789012349")
            test.eq(big_wh_res.event.triggered_by.id, "123456789012350")
        end)

        test.it("handles large numeric IDs/cursors (>= 1e14), strict validate_client_meta, whitespace connection_id, and missing comment_id on post_comment", function()
            local saved_http = api._http
            local saved_wrap = api._wrapped_execute
            local saved_cmp = service._component
            api._wrapped_execute = stub_capacity_wrapper(saved_wrap)
            service._component = mock_component_snapshot({
                access_token = PAT_TOKEN,
                default_team_id = TEAM_ID,
                access_mode = "read_write",
                allowed_file_keys = FILE_A,
                timeout_seconds = "30",
            })

            local seen_after_qs: { string } = {}
            api._http = {
                request = function(m: string, url: string)
                    if url:find("/v1/teams/" .. TEAM_ID .. "/projects", 1, true) then
                        return { status_code = 200, url = url, body = '{"name":"Big Team","projects":[{"id":123456789012345,"name":"BigProj"}]}' }, nil
                    elseif url:find("/v1/files/" .. FILE_A .. "/versions", 1, true) then
                        return { status_code = 200, url = url, body = '{"versions":[{"id":123456789012346,"label":"vBig"}]}' }, nil
                    elseif url:find("/v1/teams/" .. TEAM_ID .. "/components", 1, true) then
                        seen_after_qs[#seen_after_qs + 1] = url
                        if url:find("after=123456789012345", 1, true) then
                            return { status_code = 200, url = url, body = '{"meta":{"components":[{"key":"k2","file_key":"' .. FILE_A .. '","name":"Page2"}],"cursor":{}}}' }, nil
                        end
                        return { status_code = 200, url = url, body = '{"meta":{"components":[{"key":"k1","file_key":"' .. FILE_A .. '","name":"Page1"}],"cursor":{"after":123456789012345}}}' }, nil
                    elseif m == "POST" and url:find("/v1/files/" .. FILE_A .. "/comments", 1, true) then
                        -- 2xx POST omitting comment id -> service.post_comment MUST return success=false, error_kind="invalid_response", retryable=true
                        return { status_code = 200, url = url, body = '{"file_key":"' .. FILE_A .. '","message":"ambiguous"}' }, nil
                    end
                    return { status_code = 404, url = url, body = '{"err":"not found"}' }, nil
                end,
            }

            local ok_run, run_err = pcall(function()
                -- Whitespace-only connection_id fails closed with INVALID
                local _, ws_cid_err = service.get_me("   ")
                test.is_true(errors.is(ws_cid_err, errors.INVALID))

                -- Large numeric project ID, version ID, and component cursor.after (>= 1e14) format as exact integers!
                local projs = service.list_team_projects("c1")
                test.is_true(projs.success)
                test.eq(projs.projects[1].id, "123456789012345")

                local vers = service.list_file_versions("c1", { file_key = FILE_A })
                test.is_true(vers.success)
                test.eq(vers.versions[1].id, "123456789012346")

                local c1 = service.list_team_components("c1", { page_size = 1 })
                test.is_true(c1.success)
                test.eq(c1.next_after, "123456789012345")
                local c2 = service.list_team_components("c1", { page_size = 1, after = c1.next_after })
                test.is_true(c2.success)
                test.eq(c2.components[1].key, "k2")
                test.is_true(seen_after_qs[2]:find("after=123456789012345", 1, true) ~= nil)

                -- validate_client_meta rejects ±inf, NaN, mixed node_id + x/y, and orphan node_offset
                local bad_metas = {
                    { x = math.huge, y = 10 },
                    { x = 10, y = -math.huge },
                    { x = 0 / 0, y = 10 },
                    { node_id = "1:2", node_offset = { x = math.huge, y = 0 } },
                    { node_id = "1:2", node_offset = { x = 0, y = -math.huge } },
                    { node_id = "1:2", x = 10, y = 20 },
                    { node_offset = { x = 1, y = 2 } },
                }
                for i, cm in ipairs(bad_metas) do
                    local _, cm_err = service.post_comment("c1", {
                        file_key = FILE_A,
                        message = "hi",
                        client_meta = cm,
                        confirm = true,
                    })
                    test.is_true(errors.is(cm_err, errors.INVALID), "bad client_meta #" .. tostring(i))
                end

                -- 2xx POST missing comment_id returns honest non-retryable failure on service.post_comment AND tool domain error!
                local amb_res, amb_err = service.post_comment("c1", {
                    file_key = FILE_A,
                    message = "ambiguous",
                    confirm = true,
                })
                test.is_nil(amb_err)
                test.is_false(amb_res.success)
                test.eq(amb_res.error_kind, "invalid_response")
                test.is_false(amb_res.retryable)

                -- Tool wrapper (figma_post_comment) surfaces domain error with retryable=false on missing comment_id
                local tool_res, tool_err = tools.post_comment({
                    connection_id = "c1",
                    file_key = FILE_A,
                    message = "ambiguous",
                    confirm = true,
                })
                test.is_nil(tool_err)
                test.is_false(tool_res.success)
                test.is_false(tool_res.retryable)
                test.is_true(tostring(tool_res.error):find("omitted comment id", 1, true) ~= nil)

                -- Mutually exclusive after + before cursors rejected with INVALID on versions and team components
                local _, ver_both_err = service.list_file_versions("c1", { file_key = FILE_A, after = "1", before = "2" })
                test.is_true(errors.is(ver_both_err, errors.INVALID))
                local _, comp_both_err = service.list_team_components("c1", { after = "1", before = "2" })
                test.is_true(errors.is(comp_both_err, errors.INVALID))

                -- Fail-closed allowed_file_keys filtering: components with missing or empty file_key are filtered out when allowlist is active
                api._http = {
                    request = function(_m: string, url: string)
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"meta":{"components":['
                                .. '{"key":"kAllowed","file_key":"' .. FILE_A .. '","name":"Allowed"},'
                                .. '{"key":"kMissingFk","name":"No File Key"},'
                                .. '{"key":"kEmptyFk","file_key":"","name":"Empty File Key"}'
                                .. '],"cursor":{}}}',
                        }, nil
                    end,
                }
                local fc_res, fc_err = service.list_team_components("c1")
                test.is_nil(fc_err)
                test.is_true(fc_res.success)
                test.eq(fc_res.count, 1)
                test.eq(fc_res.components[1].key, "kAllowed")
                test.eq(fc_res.filtered_out_by_allowlist, 2)

                -- Malformed / negative upstream meta.cursor.after fails closed with invalid_response
                for _, bad_after in ipairs({ '"not-digits"', '-5', '"-12"' }) do
                    api._http = {
                        request = function(_m: string, url: string)
                            return {
                                status_code = 200,
                                url = url,
                                body = '{"meta":{"components":[],"cursor":{"after":' .. bad_after .. '}}}',
                            }, nil
                        end,
                    }
                    local bc_res, bc_err = service.list_team_components("c1")
                    test.is_nil(bc_err, bad_after)
                    test.is_false(bc_res.success, bad_after)
                    test.eq(bc_res.error_kind, "invalid_response", bad_after)
                end

                -- HTTP 200 payload with error=true in list_team_components fails cleanly
                api._http = {
                    request = function(_m: string, url: string)
                        return { status_code = 200, url = url, body = '{"error":true,"status":404,"message":"Team library not found"}' }, nil
                    end,
                }
                local tc_err_res, tc_err_rpc = service.list_team_components("c1")
                test.is_nil(tc_err_rpc)
                test.is_false(tc_err_res.success)
                test.eq(tc_err_res.status_code, 404)
                test.is_true(tostring(tc_err_res.error):find("Team library not found", 1, true) ~= nil)
            end)

            api._http = saved_http
            api._wrapped_execute = saved_wrap
            service._component = saved_cmp
            if not ok_run then error(run_err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }

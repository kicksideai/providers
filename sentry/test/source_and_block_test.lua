-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for kickside.data:pullable Sentry automation sources (sentry_issues,
-- sentry_releases) — including component_id precedence, req.deadline fallback,
-- DataError retry_after_ms placement, empty-page has_more retry_after_ms,
-- fail-closed invalid_response protection for reconcile pull_keys, and
-- output_schema conformance — plus the composite kickside.block/v1 block.triage_issue.

local test = require("test")
local json = require("json")
local registry = require("registry")
local funcs = require("funcs")
local pull_core = require("pull_core")
local triage_issue = require("triage_issue")

local function assert_matches_output_schema(port_id: string, payload: { [string]: any })
    local port = assert(registry.get(port_id), port_id)
    local schema = assert(json.decode(port.data.output_schema))
    for _, req_key in ipairs(schema.required or {}) do
        test.not_nil(payload[req_key], port_id .. " missing required payload key: " .. tostring(req_key))
    end
    for k, _ in pairs(payload) do
        test.not_nil(schema.properties[k], port_id .. " emitted undeclared payload key: " .. tostring(k))
    end
end

local function define_tests()
    test.describe("sentry pullable automation sources", function()
        test.it("registers sentry_issues and sentry_releases automation ports and pullable bindings", function()
            local issues_port = assert(registry.get("kickside.sentry.source:sentry_issues"))
            test.eq(issues_port.meta.type, "kickside.automation.port")
            test.eq(issues_port.data.binding, "kickside.sentry.source:sentry_issues_source")
            test.eq(issues_port.data.reconcile.pull_keys, "kickside.sentry.source:pull_issues_keys")

            local releases_port = assert(registry.get("kickside.sentry.source:sentry_releases"))
            test.eq(releases_port.meta.type, "kickside.automation.port")
            test.eq(releases_port.data.binding, "kickside.sentry.source:sentry_releases_source")
            test.eq(releases_port.data.reconcile.pull_keys, "kickside.sentry.source:pull_releases_keys")

            local is_src = assert(registry.get("kickside.sentry.source:sentry_issues_source"))
            test.eq(is_src.meta.class[1], "kickside.issues")
            local rel_src = assert(registry.get("kickside.sentry.source:sentry_releases_source"))
            test.is_nil(rel_src.meta.class)
        end)

        test.it("enforces ambient component_id precedence (deps > ctx > req > config) and req.deadline fallback", function()
            local seen_cid: string? = nil
            local seen_deadline: string? = nil
            local fake_service = {
                list_issues = function(cid, _opts, deadline)
                    seen_cid = cid
                    seen_deadline = deadline
                    return { success = true, organization = "acme", issues = {}, raw_count = 0 }, nil
                end,
            }

            -- 1. config.connection_id used when higher sources absent
            pull_core.pull_issues({
                config = { connection_id = "from-config" },
                deadline = "2026-12-30T00:00:00Z",
            }, { service = fake_service })
            test.eq(seen_cid, "from-config")
            test.eq(seen_deadline, "2026-12-30T00:00:00Z")

            -- 2. req.component_id overrides config.connection_id
            pull_core.pull_issues({
                component_id = "from-req",
                config = { connection_id = "from-config" },
            }, { service = fake_service })
            test.eq(seen_cid, "from-req")

            -- 3. ambient ctx component_id overrides req.component_id and config.connection_id
            local orig_ctx = pull_core._ctx
            pull_core._ctx = {
                get = function(k: string)
                    if k == "component_id" then return "from-ctx" end
                    if k == "deadline" then return "2026-12-31T00:00:00Z" end
                    return nil
                end,
            }
            local ok_ctx, ctx_err = pcall(function()
                pull_core.pull_issues({
                    component_id = "from-req",
                    config = { connection_id = "from-config" },
                    deadline = "2026-12-30T00:00:00Z",
                }, { service = fake_service })
                test.eq(seen_cid, "from-ctx")
                test.eq(seen_deadline, "2026-12-31T00:00:00Z")

                -- 4. deps.component_id overrides ambient ctx, req, and config
                pull_core.pull_issues({
                    component_id = "from-req",
                    config = { connection_id = "from-config" },
                }, { component_id = "from-deps", service = fake_service })
                test.eq(seen_cid, "from-deps")
            end)
            pull_core._ctx = orig_ctx
            if not ok_ctx then error(ctx_err) end

            -- 5. Falsifying cross-VM funcs:call test: invalid ctx component_id must override config.connection_id
            --    (returning not_found rather than invalid_config or auth_expired).
            local page, call_err = funcs.new()
                :with_context({ component_id = "nonexistent-ctx-conn" })
                :call("kickside.sentry.source:pull_issues", {
                    cursor = nil,
                    config = { connection_id = "" },
                })
            test.is_nil(call_err)
            test.is_false(page.success)
            -- If ctx had been ignored, empty config.connection_id would have yielded invalid_config instead of not_found!
            test.eq(page.error.code, "not_found")
            test.is_nil(page.error.auth_expired)
        end)

        test.it("pulls Sentry issues matching output_schema, backfill_since, empty-page retry_after_ms, and reconcile keys", function()
            local fake_service = {
                list_issues = function(_cid, opts)
                    test.eq(opts.project, "backend-api")
                    return {
                        success = true,
                        organization = "acme-corp",
                        next_cursor = "0:50:0",
                        raw_count = 2,
                        issues = {
                            {
                                id = "101",
                                short_id = "BACK-101",
                                title = "TimeoutError in worker",
                                culprit = "worker.jobs.run",
                                level = "error",
                                status = "unresolved",
                                count = 18,
                                user_count = 4,
                                first_seen = "2026-12-28T01:00:00Z",
                                last_seen = "2026-12-28T02:00:00Z",
                                permalink = "https://sentry.io/organizations/acme-corp/issues/101/",
                                is_unhandled = true,
                                project = { id = "1", slug = "backend-api", name = "Backend API" },
                            },
                            {
                                id = "100",
                                short_id = "BACK-100",
                                title = "Old issue predating backfill",
                                culprit = "worker.old",
                                level = "warning",
                                status = "unresolved",
                                count = 1,
                                user_count = 1,
                                first_seen = "2026-12-01T00:00:00Z",
                                last_seen = "2026-12-01T01:00:00Z",
                                project = { id = "1", slug = "backend-api", name = "Backend API" },
                            },
                        },
                    }, nil
                end,
            }

            local page, err = pull_core.pull_issues({
                config = {
                    connection_id = "conn-1",
                    project = "backend-api",
                    backfill_since = "2026-12-20T00:00:00Z",
                },
                limit = 50,
            }, { service = fake_service })
            test.is_nil(err)
            test.is_true(page.success)
            test.eq(#page.items, 1)
            test.eq(page.items[1].item_key, "sentry:issue:acme-corp:101")
            test.eq(page.items[1].source_version, "2026-12-28T02:00:00.000000000Z")
            test.is_true(page.items[1].dedup_key:find("2026-12-28T02:00:00.000000000Z", 1, true) ~= nil)
            test.eq(page.items[1].op, "upsert")
            assert_matches_output_schema("kickside.sentry.source:sentry_issues", page.items[1].payload)
            test.is_true(page.has_more)
            test.eq(page.next_cursor.page_cursor, "0:50:0")

            -- Empty page filtered by allowed_projects (raw_count > 0, next_cursor present) must include top-level retry_after_ms
            local empty_more, em_err = pull_core.pull_issues({
                config = { connection_id = "conn-1" },
            }, {
                service = {
                    list_issues = function()
                        return { success = true, organization = "acme-corp", issues = {}, raw_count = 25, next_cursor = "0:25:0" }, nil
                    end,
                },
            })
            test.is_nil(em_err)
            test.is_true(empty_more.success)
            test.is_true(empty_more.has_more)
            test.eq(#empty_more.items, 0)
            test.is_true(type(empty_more.retry_after_ms) == "number" and empty_more.retry_after_ms >= 0)

            -- Reconcile keys fail closed on invalid_response (never wipes receipts with empty keys)
            local inv_keys, ik_err = pull_core.pull_issues_keys({
                config = { connection_id = "conn-1" },
            }, {
                service = {
                    list_issues = function()
                        return { success = false, status_code = 200, error_kind = "invalid_response", error = "malformed JSON", retryable = true }, nil
                    end,
                },
            })
            test.is_nil(ik_err)
            test.is_false(inv_keys.success)
            test.is_nil(inv_keys.keys)
            test.eq(inv_keys.error.code, "provider_error")
            test.is_true(inv_keys.error.retriable)

            local keys_page, k_err = pull_core.pull_issues_keys({
                config = {
                    connection_id = "conn-1",
                    project = "backend-api",
                    backfill_since = "2026-12-20T00:00:00Z",
                },
            }, { service = fake_service })
            test.is_nil(k_err)
            test.is_true(keys_page.success)
            test.is_nil(keys_page.items)
            test.eq(#keys_page.keys, 1)
            test.eq(keys_page.keys[1].item_key, "sentry:issue:acme-corp:101")
            test.not_nil(keys_page.keys[1].dedup_key)
        end)

        test.it("preserves descending high-water mark across multi-page issue pulls and catches older releases with newer deploys", function()
            -- 3-page descending issue sequence: Page 1 has newest T3, Page 2 has T2, Page 3 has only older T1 < backfill_since
            local pages_service = {
                list_issues = function(_cid, opts, _deadline, internal_opts)
                    test.is_true(type(internal_opts) == "table" and internal_opts.include_cursor_meta == true)
                    if opts.cursor == nil then
                        return {
                            success = true,
                            organization = "acme-corp",
                            next_cursor = "p2",
                            raw_count = 1,
                            issues = {
                                {
                                    id = "303", short_id = "B-3", title = "Newest issue", culprit = "a", level = "error",
                                    status = "unresolved", count = 5, user_count = 2,
                                    first_seen = "2026-12-28T09:00:00Z", last_seen = "2026-12-28T10:00:00Z",
                                    project = { id = "1", slug = "backend-api", name = "Backend API" },
                                },
                            },
                        }, nil
                    elseif opts.cursor == "p2" then
                        return {
                            success = true,
                            organization = "acme-corp",
                            next_cursor = "p3",
                            raw_count = 1,
                            issues = {
                                {
                                    id = "302", short_id = "B-2", title = "Mid issue", culprit = "b", level = "error",
                                    status = "unresolved", count = 3, user_count = 1,
                                    first_seen = "2026-12-25T09:00:00Z", last_seen = "2026-12-25T10:00:00Z",
                                    project = { id = "1", slug = "backend-api", name = "Backend API" },
                                },
                            },
                        }, nil
                    else
                        return {
                            success = true,
                            organization = "acme-corp",
                            next_cursor = "p4",
                            raw_count = 1,
                            issues = {
                                {
                                    id = "301", short_id = "B-1", title = "Too old issue", culprit = "c", level = "error",
                                    status = "unresolved", count = 1, user_count = 1,
                                    first_seen = "2026-12-01T00:00:00Z", last_seen = "2026-12-01T01:00:00Z",
                                    project = { id = "1", slug = "backend-api", name = "Backend API" },
                                },
                            },
                        }, nil
                    end
                end,
            }

            local cfg = { connection_id = "conn-1", backfill_since = "2026-12-20T00:00:00Z" }
            local p1 = assert(pull_core.pull_issues({ cursor = nil, config = cfg }, { service = pages_service }))
            test.is_true(p1.has_more)
            test.eq(p1.next_cursor.page_cursor, "p2")
            test.eq(p1.next_cursor.hw, "2026-12-28T10:00:00.000000000Z")

            local p2 = assert(pull_core.pull_issues({ cursor = p1.next_cursor, config = cfg }, { service = pages_service }))
            test.is_true(p2.has_more)
            test.eq(p2.next_cursor.page_cursor, "p3")
            test.eq(p2.next_cursor.hw, "2026-12-28T10:00:00.000000000Z")

            local p3 = assert(pull_core.pull_issues({ cursor = p2.next_cursor, config = cfg }, { service = pages_service }))
            test.is_false(p3.has_more)
            test.eq(#p3.items, 0)
            -- Final committed watermark MUST preserve Page 1's newest timestamp T3!
            test.eq(p3.next_cursor.since, "2026-12-28T10:00:00.000000000Z")
            test.is_nil(p3.next_cursor.page_cursor)

            -- Fractional-second RFC3339 comparison: .500Z MUST sort strictly greater than whole-second Z
            test.is_true(pull_core.normalize_iso("2026-12-28T10:00:00.500Z") > pull_core.normalize_iso("2026-12-28T10:00:00Z"))
            test.eq(pull_core.normalize_iso("2026-12-28T12:00:00+02:00"), "2026-12-28T10:00:00.000000000Z")

            -- 3-page pull_releases: Page 2 has ONLY old releases (< since), Page 3 has an older release
            -- with last_deploy.date_finished >= since -> Page 2 MUST NOT early-stop, and Page 3 MUST be emitted!
            local rel_pages_service = {
                list_releases = function(_cid, opts)
                    if opts.cursor == nil then
                        return {
                            success = true,
                            organization = "acme-corp",
                            next_cursor = "rp2",
                            raw_count = 1,
                            releases = {
                                {
                                    version = "backend@2.6.0", short_version = "2.6.0",
                                    date_created = "2026-12-28T01:00:00Z", date_released = "2026-12-28T01:00:00Z",
                                    new_groups = 1, commit_count = 3, deploy_count = 1, projects = { "backend-api" },
                                },
                            },
                        }, nil
                    elseif opts.cursor == "rp2" then
                        return {
                            success = true,
                            organization = "acme-corp",
                            next_cursor = "rp3",
                            raw_count = 1,
                            releases = {
                                {
                                    version = "backend@2.0.0", short_version = "2.0.0",
                                    date_created = "2026-12-05T00:00:00Z", date_released = "2026-12-05T00:00:00Z",
                                    new_groups = 0, commit_count = 2, deploy_count = 0, projects = { "backend-api" },
                                },
                            },
                        }, nil
                    else
                        return {
                            success = true,
                            organization = "acme-corp",
                            next_cursor = nil,
                            raw_count = 1,
                            releases = {
                                {
                                    version = "backend@1.9.0", short_version = "1.9.0",
                                    date_created = "2026-12-01T00:00:00Z", date_released = "2026-12-01T00:05:00Z",
                                    new_groups = 0, commit_count = 4, deploy_count = 2, projects = { "backend-api" },
                                    last_deploy = { environment = "production", date_finished = "2026-12-28T05:00:00.500Z" },
                                },
                            },
                        }, nil
                    end
                end,
            }
            local rcfg = { connection_id = "conn-1" }
            local rp1 = assert(pull_core.pull_releases({ cursor = { since = "2026-12-20T00:00:00Z" }, config = rcfg }, { service = rel_pages_service }))
            test.is_true(rp1.has_more)
            test.eq(#rp1.items, 1)
            test.eq(rp1.next_cursor.page_cursor, "rp2")

            local rp2 = assert(pull_core.pull_releases({ cursor = rp1.next_cursor, config = rcfg }, { service = rel_pages_service }))
            test.is_true(rp2.has_more)
            test.eq(#rp2.items, 0)
            test.eq(rp2.retry_after_ms, 250)
            test.eq(rp2.next_cursor.page_cursor, "rp3")

            local rp3 = assert(pull_core.pull_releases({ cursor = rp2.next_cursor, config = rcfg }, { service = rel_pages_service }))
            test.is_false(rp3.has_more)
            test.eq(#rp3.items, 1)
            test.eq(rp3.items[1].payload.version, "backend@1.9.0")
            test.eq(rp3.next_cursor.since, "2026-12-28T05:00:00.500000000Z")

            -- Incremental pull_releases bounds consecutive empty historical pages to MAX_INCREMENTAL_EMPTY_PAGES (3)
            -- while pull_releases_keys (reconcile) continues full pagination.
            local ancient_service = {
                list_releases = function(_cid, opts)
                    local n = tonumber(opts.cursor) or 1
                    return {
                        success = true,
                        organization = "acme-corp",
                        next_cursor = tostring(n + 1),
                        raw_count = 1,
                        releases = {
                            {
                                version = "old@" .. tostring(n),
                                short_version = tostring(n),
                                date_created = "2025-01-01T00:00:00Z",
                                date_released = "2025-01-01T00:00:00Z",
                                new_groups = 0, commit_count = 1, deploy_count = 0, projects = { "backend-api" },
                            },
                        },
                    }, nil
                end,
            }
            local cur: any = { since = "2026-12-20T00:00:00Z" }
            local steps = 0
            local last_page: any = nil
            repeat
                steps = steps + 1
                last_page = assert(pull_core.pull_releases({ cursor = cur, config = rcfg }, { service = ancient_service }))
                cur = last_page.next_cursor
            until not last_page.has_more or steps > 10
            test.eq(steps, pull_core.MAX_INCREMENTAL_EMPTY_PAGES)
            test.is_false(last_page.has_more)
            test.eq(last_page.next_cursor.since, "2026-12-20T00:00:00.000000000Z")
            test.is_nil(last_page.next_cursor.page_cursor)

            -- Reconcile pull_releases_keys does NOT early-stop at MAX_INCREMENTAL_EMPTY_PAGES
            local rec_page = assert(pull_core.pull_releases_keys({
                cursor = { since = "2026-12-20T00:00:00Z", page_cursor = "4", empty_pages = 3 },
                config = rcfg,
            }, { service = ancient_service }))
            test.is_true(rec_page.has_more)

            -- 4-page pull_releases where pages 1-3 contain ONLY disallowed-project releases
            -- (raw_count > 0, #releases == 0, filtered_by_since == 0) and page 4 has an allowed
            -- release >= since: MUST drain pages 1-3 without tripping MAX_INCREMENTAL_EMPTY_PAGES and emit page 4!
            local filtered_proj_service = {
                list_releases = function(_cid, opts)
                    local n = tonumber(opts.cursor) or 1
                    if n <= 3 then
                        return {
                            success = true,
                            organization = "acme-corp",
                            next_cursor = tostring(n + 1),
                            raw_count = 5,
                            releases = {},
                        }, nil
                    end
                    return {
                        success = true,
                        organization = "acme-corp",
                        next_cursor = nil,
                        raw_count = 1,
                        releases = {
                            {
                                version = "backend@4.0.0",
                                short_version = "4.0.0",
                                date_created = "2026-12-28T09:00:00Z",
                                date_released = "2026-12-28T09:00:00Z",
                                new_groups = 1,
                                commit_count = 2,
                                deploy_count = 1,
                                projects = { "backend-api" },
                            },
                        },
                    }, nil
                end,
            }
            local fcur: any = { since = "2026-12-20T00:00:00Z" }
            local emitted_versions: { string } = {}
            local drained_pages = 0
            local fp: any = nil
            repeat
                drained_pages = drained_pages + 1
                fp = assert(pull_core.pull_releases({ cursor = fcur, config = rcfg }, { service = filtered_proj_service }))
                test.is_true(fp.success)
                if drained_pages <= 3 then
                    test.is_true(fp.has_more)
                    test.eq(#fp.items, 0)
                    test.eq(fp.retry_after_ms, 250)
                end
                for _, it in ipairs(fp.items) do
                    emitted_versions[#emitted_versions + 1] = it.payload.version
                end
                fcur = fp.next_cursor
            until not fp.has_more or drained_pages > 10
            test.eq(drained_pages, 4)
            test.eq(#emitted_versions, 1)
            test.eq(emitted_versions[1], "backend@4.0.0")
            test.eq(fp.next_cursor.since, "2026-12-28T09:00:00.000000000Z")

            -- Invalid backfill_since / cursor.since fail closed with invalid_config on BOTH pull_issues and pull_releases
            local never_called = {
                list_issues = function() error("list_issues must not be called on invalid since") end,
                list_releases = function() error("list_releases must not be called on invalid since") end,
            }
            for _, bad_since in ipairs({ "not-a-date", "2026/12/01" }) do
                local bi1 = assert(pull_core.pull_issues({
                    config = { connection_id = "conn-1", backfill_since = bad_since },
                }, { service = never_called }))
                test.is_false(bi1.success, "pull_issues backfill_since " .. bad_since)
                test.eq(bi1.error.code, "invalid_config")
                test.is_false(bi1.error.retriable)
                test.eq(bi1.error.scope, "flow")

                local bi2 = assert(pull_core.pull_issues({
                    cursor = { since = bad_since },
                    config = { connection_id = "conn-1" },
                }, { service = never_called }))
                test.is_false(bi2.success, "pull_issues cursor.since " .. bad_since)
                test.eq(bi2.error.code, "invalid_config")

                local br1 = assert(pull_core.pull_releases({
                    config = { connection_id = "conn-1", backfill_since = bad_since },
                }, { service = never_called }))
                test.is_false(br1.success, "pull_releases backfill_since " .. bad_since)
                test.eq(br1.error.code, "invalid_config")
                test.is_false(br1.error.retriable)
                test.eq(br1.error.scope, "flow")

                local br2 = assert(pull_core.pull_releases({
                    cursor = { since = bad_since },
                    config = { connection_id = "conn-1" },
                }, { service = never_called }))
                test.is_false(br2.success, "pull_releases cursor.since " .. bad_since)
                test.eq(br2.error.code, "invalid_config")
            end
        end)

        test.it("pulls Sentry releases matching output_schema and places retry_after_ms inside DataError", function()
            local fake_service = {
                list_releases = function()
                    return {
                        success = true,
                        organization = "acme-corp",
                        next_cursor = nil,
                        raw_count = 1,
                        releases = {
                            {
                                version = "backend@2.5.0",
                                short_version = "2.5.0",
                                date_created = "2026-12-28T03:00:00Z",
                                date_released = "2026-12-28T03:05:00Z",
                                new_groups = 2,
                                commit_count = 9,
                                deploy_count = 1,
                                projects = { "backend-api" },
                                last_deploy = { environment = "production", date_finished = "2026-12-28T03:06:00Z" },
                            },
                        },
                    }, nil
                end,
            }

            local page, err = pull_core.pull_releases({
                config = { connection_id = "conn-1" },
            }, { service = fake_service })
            test.is_nil(err)
            test.is_true(page.success)
            test.is_false(page.has_more)
            test.eq(#page.items, 1)
            test.eq(page.items[1].item_key, "sentry:release:acme-corp:backend@2.5.0")
            test.eq(page.items[1].source_version, "2026-12-28T03:06:00.000000000Z")
            assert_matches_output_schema("kickside.sentry.source:sentry_releases", page.items[1].payload)

            local rl_page, rl_err = pull_core.pull_releases({
                config = { connection_id = "conn-1" },
            }, {
                service = {
                    list_releases = function()
                        return { success = false, status_code = 429, error = "Too many requests", error_kind = "rate_limited", retry_after_ms = 5000 }, nil
                    end,
                },
            })
            test.is_nil(rl_err)
            test.is_false(rl_page.success)
            test.eq(rl_page.error.code, "rate_limited")
            test.is_true(rl_page.error.retriable)
            test.eq(rl_page.error.retry_after_ms, 5000)
            test.is_nil(rl_page.retry_after_ms)
            test.is_nil(rl_page.items)
            test.is_nil(rl_page.next_cursor)
        end)
    end)

    test.describe("sentry composite block.triage_issue", function()
        test.it("declares valid kickside.block/v1 metadata with critical, standard, noise, and failed ports", function()
            local blk = assert(registry.get("kickside.sentry.block:block.triage_issue"))
            test.eq(blk.meta.type, "kickside.block")
            test.is_true(blk.meta.public)
            local spec = blk.data.block
            test.eq(spec.api_version, "kickside.block/v1")
            test.eq(spec.execution.kind, "function")
            test.eq(spec.execution.function_id, "kickside.sentry.block:triage_issue_fn")
            test.eq(#spec.ports, 4)
            test.eq(spec.ports[1].id, "critical")
            test.eq(spec.ports[2].id, "standard")
            test.eq(spec.ports[3].id, "noise")
            test.eq(spec.ports[4].id, "failed")
        end)

        test.it("classifies critical production crash with stack trace and degraded release health", function()
            local fake_service = {
                get_issue = function()
                    return {
                        success = true,
                        issue = {
                            id = "9001",
                            short_id = "BACK-9001",
                            title = "DatabaseConnectionError: pool exhausted",
                            culprit = "db.pool.acquire",
                            level = "error",
                            status = "unresolved",
                            count = 240,
                            user_count = 48,
                            is_unhandled = true,
                            permalink = "https://sentry.io/organizations/acme/issues/9001/",
                            project = { id = "1", slug = "backend-api", name = "Backend API" },
                        },
                    }, nil
                end,
                get_latest_event = function()
                    return {
                        success = true,
                        event = {
                            event_id = "ev-crit-1",
                            release = "backend@3.0.0",
                            environment = "production",
                            platform = "python",
                            date_created = "2026-12-28T04:00:00Z",
                            culprit = "db.pool.acquire",
                            exceptions = {
                                {
                                    type = "DatabaseConnectionError",
                                    value = "pool exhausted",
                                    frames = {
                                        { filename = "vendor/sqlalchemy.py", ["function"] = "connect", lineno = 12, in_app = false },
                                        { filename = "app/db/pool.py", ["function"] = "acquire", lineno = 64, in_app = true },
                                    },
                                },
                            },
                        },
                    }, nil
                end,
                get_release_health = function(_cid, args)
                    test.eq(args.project, "backend-api")
                    test.eq(args.project_id, "1")
                    return {
                        success = true,
                        release = "backend@3.0.0",
                        stats_period = "24h",
                        total_sessions = 5000,
                        crash_free_session_rate = 0.962,
                        crash_free_user_rate = 0.955,
                    }, nil
                end,
            }

            local out, err = triage_issue.triage({
                input = { issue_id = "9001" },
                config = { connection_id = "conn-1", critical_user_threshold = 25, critical_event_threshold = 100 },
            }, { service = fake_service })
            test.is_nil(err)
            test.eq(out.severity, "critical")
            test.eq(out.recommended_action, "page_and_review")
            test.eq(out.latest_event.top_frame.filename, "app/db/pool.py")
            test.eq(out.release_health.crash_free_session_rate, 0.962)
            test.is_true(out.triage_markdown:find("[CRITICAL]", 1, true) ~= nil)
            test.is_true(out.triage_markdown:find("app/db/pool.py:64", 1, true) ~= nil)
        end)

        test.it("classifies standard unresolved error and noise (ignored or low-volume staging warning)", function()
            local std_out, std_err = triage_issue.triage({
                input = { issue_id = "5001", connection_id = "conn-1" },
                config = { include_release_health = false },
            }, {
                service = {
                    get_issue = function()
                        return {
                            success = true,
                            issue = {
                                id = "5001",
                                short_id = "WEB-5001",
                                title = "TypeError: Cannot read properties of undefined",
                                culprit = "components/Checkout.tsx",
                                level = "error",
                                status = "unresolved",
                                count = 7,
                                user_count = 3,
                                is_unhandled = false,
                                project = { id = "2", slug = "web-app", name = "Web App" },
                            },
                        }, nil
                    end,
                    get_latest_event = function()
                        return {
                            success = true,
                            event = { event_id = "ev-std-1", environment = "production", exceptions = {} },
                        }, nil
                    end,
                },
            })
            test.is_nil(std_err)
            test.eq(std_out.severity, "standard")
            test.eq(std_out.recommended_action, "create_ticket")

            local noise_out, noise_err = triage_issue.triage({
                input = { issue_id = "6001", connection_id = "conn-1" },
                config = { include_release_health = false },
            }, {
                service = {
                    get_issue = function()
                        return {
                            success = true,
                            issue = {
                                id = "6001",
                                short_id = "WEB-6001",
                                title = "DeprecationWarning: legacy header",
                                level = "warning",
                                status = "unresolved",
                                count = 2,
                                user_count = 1,
                                project = { id = "2", slug = "web-app", name = "Web App" },
                            },
                        }, nil
                    end,
                    get_latest_event = function()
                        return {
                            success = true,
                            event = { event_id = "ev-noise-1", environment = "staging", exceptions = {} },
                        }, nil
                    end,
                },
            })
            test.is_nil(noise_err)
            test.eq(noise_out.severity, "noise")
            test.eq(noise_out.recommended_action, "ignore_or_batch")
        end)

        test.it("routes to failed port on get_latest_event 500/429 and get_release_health 502, and records enrichment_warnings on 403/404", function()
            local base_issue = {
                success = true,
                issue = {
                    id = "9100",
                    short_id = "BACK-9100",
                    title = "RuntimeError",
                    level = "error",
                    status = "unresolved",
                    count = 12,
                    user_count = 6,
                    is_unhandled = true,
                    project = { id = "1", slug = "backend-api", name = "Backend API" },
                },
            }

            -- get_latest_event 500 -> fails (routes to failed port, never silently downgrades)
            for _, status in ipairs({ 500, 429 }) do
                local out, err = triage_issue.triage({
                    input = { issue_id = "9100", connection_id = "conn-1" },
                }, {
                    service = {
                        get_issue = function() return base_issue, nil end,
                        get_latest_event = function()
                            return { success = false, status_code = status, error = "upstream failure " .. tostring(status) }, nil
                        end,
                    },
                })
                test.is_nil(out, "must fail on get_latest_event HTTP " .. tostring(status))
                test.not_nil(err)
            end

            -- get_latest_event 404 (no events yet) -> succeeds with enrichment_warnings
            local no_ev_out, no_ev_err = triage_issue.triage({
                input = { issue_id = "9100", connection_id = "conn-1" },
            }, {
                service = {
                    get_issue = function() return base_issue, nil end,
                    get_latest_event = function() return { success = false, status_code = 404, error = "not found" }, nil end,
                },
            })
            test.is_nil(no_ev_err)
            test.eq(#no_ev_out.enrichment_warnings, 1)

            -- get_release_health 403 -> non-fatal, recorded in enrichment_warnings
            local rh403_out, rh403_err = triage_issue.triage({
                input = { issue_id = "9100", connection_id = "conn-1" },
            }, {
                service = {
                    get_issue = function() return base_issue, nil end,
                    get_latest_event = function()
                        return { success = true, event = { event_id = "ev-1", release = "backend@2.0.0", environment = "production", exceptions = {} } }, nil
                    end,
                    get_release_health = function()
                        return { success = false, status_code = 403, error = "Missing sessions scope" }, nil
                    end,
                },
            })
            test.is_nil(rh403_err)
            test.eq(rh403_out.severity, "critical")
            test.eq(#rh403_out.enrichment_warnings, 1)
            test.is_true(rh403_out.enrichment_warnings[1]:find("403", 1, true) ~= nil)

            -- get_release_health 502 -> fails (routes to failed port)
            local rh502_out, rh502_err = triage_issue.triage({
                input = { issue_id = "9100", connection_id = "conn-1" },
            }, {
                service = {
                    get_issue = function() return base_issue, nil end,
                    get_latest_event = function()
                        return { success = true, event = { event_id = "ev-1", release = "backend@2.0.0", environment = "production", exceptions = {} } }, nil
                    end,
                    get_release_health = function()
                        return { success = false, status_code = 502, error = "upstream 502" }, nil
                    end,
                },
            })
            test.is_nil(rh502_out)
            test.not_nil(rh502_err)
        end)

        test.it("enforces ambient bound connection_id and config > input precedence in block.triage_issue", function()
            local seen_cid: string? = nil
            local fake_svc = {
                get_issue = function(cid)
                    seen_cid = cid
                    return {
                        success = true,
                        issue = {
                            id = "9200", short_id = "B-9200", title = "Err", level = "error",
                            status = "unresolved", count = 2, user_count = 1,
                            project = { id = "1", slug = "backend-api", name = "Backend API" },
                        },
                    }, nil
                end,
                get_latest_event = function()
                    return { success = true, event = { event_id = "ev-1", environment = "staging", exceptions = {} } }, nil
                end,
            }

            -- Unbound: config.connection_id takes precedence over input.connection_id
            local out, err = triage_issue.triage({
                input = { issue_id = "9200", connection_id = "from-input" },
                config = { connection_id = "from-config", include_release_health = false },
            }, { service = fake_svc })
            test.is_nil(err)
            test.not_nil(out)
            test.eq(seen_cid, "from-config")

            -- Ambient bound ctx connection_id rejects mismatched config or input connection_id with PERMISSION_DENIED
            local orig_ctx = triage_issue._ctx
            triage_issue._ctx = {
                get = function(k: string)
                    if k == "connection_id" then return "bound-conn" end
                    return nil
                end,
            }
            local ok, pcall_err = pcall(function()
                local _, m1 = triage_issue.triage({
                    input = { issue_id = "9200", connection_id = "other-input" },
                    config = { include_release_health = false },
                }, { service = fake_svc })
                test.not_nil(m1)
                test.eq(m1:kind(), errors.PERMISSION_DENIED)

                local _, m2 = triage_issue.triage({
                    input = { issue_id = "9200" },
                    config = { connection_id = "other-config", include_release_health = false },
                }, { service = fake_svc })
                test.not_nil(m2)
                test.eq(m2:kind(), errors.PERMISSION_DENIED)

                -- Matching bound connection_id succeeds
                seen_cid = nil
                local ok_out, ok_err = triage_issue.triage({
                    input = { issue_id = "9200", connection_id = "bound-conn" },
                    config = { include_release_health = false },
                }, { service = fake_svc })
                test.is_nil(ok_err)
                test.not_nil(ok_out)
                test.eq(seen_cid, "bound-conn")
            end)
            triage_issue._ctx = orig_ctx
            if not ok then error(pcall_err) end
        end)
    end)
end

return { run = test.run_cases(define_tests) }

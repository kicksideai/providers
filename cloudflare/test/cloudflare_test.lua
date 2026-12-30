-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive offline mocked tests for Cloudflare API v4 client, envelope &
-- error handling, redirect SSRF denial, token redaction, read_only vs read_write,
-- default account_id, bucket_allowlist, zone_allowlist (ID & domain name),
-- confirm=true destructive guards, strict validation, kickside.data:pullable +
-- reconcile.pull_keys schema conformance, and all 25 contract methods.

local test = require("test")
local json = require("json")
local registry = require("registry")
local api = require("api")
local service = require("service")
local pull_core = require("pull_core")

local ACCT_A = "023e105f4ecef8ad9ca31a8372d0c353"
local ACCT_B = "123e105f4ecef8ad9ca31a8372d0c354"
local ZONE_A = "abcdef0123456789abcdef0123456789"
local ZONE_B = "fedcba9876543210fedcba9876543210"
local REC_1  = "372e67954025e0ba6aaa6d586b9e0b59"
local REC_2  = "472e67954025e0ba6aaa6d586b9e0b60"

local function cf_ok(result: any, result_info: any?, messages: any?): { status_code: number, body: string }
    local body = json.encode({
        success = true,
        errors = {},
        messages = messages or {},
        result = result,
        result_info = result_info,
    })
    return { status_code = 200, body = body }
end

local function cf_err(status_code: number, code: number, message: string): { status_code: number, body: string }
    local body = json.encode({
        success = false,
        errors = { { code = code, message = message } },
        messages = {},
        result = nil,
    })
    return { status_code = status_code, body = body }
end

local function with_mocks(cfg: any, http_fn: (string, string, any) -> (any?, error?), fn: ({ number }) -> ())
    local orig_cmp = service._component
    local orig_http = api._http
    local seen_access: { number } = {}
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        get_runtime_context = function(_id: string, access: number)
            seen_access[#seen_access + 1] = access
            return cfg, nil
        end,
    }
    api._http = { request = http_fn }
    local ok, err = pcall(fn, seen_access)
    service._component = orig_cmp
    api._http = orig_http
    if not ok then error(err) end
end

local VALID_DATA_ERROR_CODES: { [string]: boolean } = {
    auth_expired = true,
    rate_limited = true,
    invalid_config = true,
    invalid_request = true,
    not_found = true,
    conflict = true,
    permission_denied = true,
    provider_unavailable = true,
    provider_error = true,
    cursor_expired = true,
    history_unavailable = true,
    stalled = true,
    unknown = true,
}

local VALID_DATA_ERROR_SCOPES: { [string]: boolean } = {
    item = true,
    flow = true,
    connection = true,
    provider = true,
    capacity = true,
    identity = true,
}

local function assert_pullable_success(page: any, label: string)
    test.eq(type(page), "table", label .. ": page must be a table")
    test.eq(page.success, true, label .. ": success must be true")
    test.is_nil(page.error, label .. ": error must be absent on success")
    test.eq(type(page.items), "table", label .. ": items must be array")
    test.eq(type(page.next_cursor), "table", label .. ": next_cursor must be non-nil object table")
    test.eq(type(page.has_more), "boolean", label .. ": has_more must be boolean")
    -- Verify next_cursor has string keys (object, not array)
    local has_key = false
    for k, _ in pairs(page.next_cursor) do
        test.eq(type(k), "string", label .. ": next_cursor keys must be strings")
        has_key = true
    end
    test.is_true(has_key, label .. ": next_cursor must be a non-empty object table")
    if page.has_more == true and #page.items == 0 then
        test.eq(type(page.retry_after_ms), "number", label .. ": empty page with has_more=true requires retry_after_ms")
        test.is_true(page.retry_after_ms >= 0, label .. ": retry_after_ms >= 0")
    end
    -- Check no undeclared top-level keys
    local allowed_top = { success = true, items = true, next_cursor = true, has_more = true, coverage = true, retry_after_ms = true }
    for k, _ in pairs(page) do
        test.is_true(allowed_top[k] == true, label .. ": undeclared top-level key " .. tostring(k))
    end
    for i, item in ipairs(page.items) do
        test.eq(type(item.item_key), "string", label .. " item " .. tostring(i) .. " item_key")
        test.is_true(#item.item_key >= 1)
        test.eq(type(item.dedup_key), "string", label .. " item " .. tostring(i) .. " dedup_key")
        test.is_true(#item.dedup_key >= 1)
        test.is_true(item.op == "upsert" or item.op == "delete")
        if item.op == "upsert" then
            test.eq(type(item.payload), "table", label .. " item " .. tostring(i) .. " payload")
        end
        local allowed_item = {
            item_key = true, dedup_key = true, op = true, source_version = true,
            occurred_at = true, observed_at = true, ref = true, payload = true,
        }
        for k, _ in pairs(item) do
            test.is_true(allowed_item[k] == true, label .. " item undeclared key " .. tostring(k))
        end
    end
end

local function assert_pullable_failure(page: any, expected_code: string, label: string)
    test.eq(type(page), "table", label .. ": failure page must be table")
    test.eq(page.success, false, label .. ": success must be false")
    test.is_nil(page.items, label .. ": items must be absent on failure")
    test.is_nil(page.keys, label .. ": keys must be absent on failure")
    test.is_nil(page.next_cursor, label .. ": next_cursor must be absent on failure")
    test.is_nil(page.has_more, label .. ": has_more must be absent on failure")
    test.is_nil(page.coverage, label .. ": coverage must be absent on failure")
    test.eq(type(page.error), "table", label .. ": error object required")
    test.eq(page.error.code, expected_code, label .. ": error.code mismatch")
    test.is_true(VALID_DATA_ERROR_CODES[page.error.code] == true, label .. ": invalid DataError code")
    test.eq(type(page.error.message), "string", label .. ": error.message required")
    test.eq(type(page.error.retriable), "boolean", label .. ": error.retriable required")
    test.is_true(VALID_DATA_ERROR_SCOPES[page.error.scope] == true, label .. ": invalid DataError scope")
end

local function assert_pull_keys_success(page: any, label: string)
    test.eq(type(page), "table", label .. ": key page must be table")
    test.eq(page.success, true, label .. ": key page success must be true")
    test.is_nil(page.items, label .. ": key page must not carry items")
    test.is_nil(page.error, label .. ": key page must not carry error")
    test.eq(type(page.keys), "table", label .. ": keys must be table")
    test.eq(type(page.next_cursor), "table", label .. ": next_cursor must be object")
    test.eq(type(page.has_more), "boolean", label .. ": has_more must be boolean")
    for i, k in ipairs(page.keys) do
        test.eq(type(k.item_key), "string", label .. " key " .. tostring(i) .. " item_key")
        test.is_true(#k.item_key >= 1)
        test.eq(type(k.dedup_key), "string", label .. " key " .. tostring(i) .. " dedup_key")
        test.is_true(#k.dedup_key >= 1)
    end
end

local function assert_discover_envelope(res: any, label: string)
    test.eq(type(res), "table", label .. ": discover_resources must return a table")
    test.eq(type(res.success), "boolean", label .. ": success must be boolean")
    local allowed = { success = true, resources = true, next_cursor = true, error = true }
    for k, _ in pairs(res) do
        test.is_true(allowed[k] == true, label .. ": undeclared discover_resources key: " .. tostring(k))
    end
    if res.success == true then
        test.eq(type(res.resources), "table", label .. ": resources must be a table")
        test.is_nil(res.error, label .. ": error must be nil on success")
    else
        test.eq(type(res.error), "string", label .. ": error must be a string on failure")
        test.is_nil(res.resources, label .. ": resources must be nil on failure")
    end
end

local function define_tests()
    local stub_token = "cf_stubOfflineToken_0000111122223333"

    test.describe("cloudflare API v4 service", function()
        test.it("verifies token (with account-token fallback), tests connection, lists/gets accounts, and discovers resources", function()
            local cfg = {
                api_token = stub_token,
                access_mode = "read_only",
                account_id = ACCT_A,
                timeout_seconds = 25,
            }
            local fallback_hit = false
            with_mocks(cfg, function(method, url, opts)
                test.eq(opts.headers.Authorization, "Bearer " .. stub_token)
                test.eq(opts.timeout, "25s")
                if method == "GET" and url == "https://api.cloudflare.com/client/v4/user/tokens/verify" then
                    return cf_err(403, 9109, "Account token must use account verify"), nil
                elseif method == "GET" and url == "https://api.cloudflare.com/client/v4/accounts/" .. ACCT_A .. "/tokens/verify" then
                    fallback_hit = true
                    return cf_ok({ id = "tok-1", status = "active", expires_on = "2027-01-01T00:00:00Z" }), nil
                elseif method == "GET" and url == "https://api.cloudflare.com/client/v4/accounts/" .. ACCT_A then
                    return cf_ok({ id = ACCT_A, name = "KickSide Prod", type = "standard" }), nil
                elseif method == "GET" and url:find("/client/v4/accounts?", 1, true) then
                    return cf_ok({ { id = ACCT_A, name = "KickSide Prod", type = "standard" } }, { page = 1, total_pages = 1 }), nil
                elseif method == "GET" and url:find("/client/v4/zones", 1, true) then
                    return cf_ok({ { id = ZONE_A, name = "example.com", status = "active", account = { id = ACCT_A, name = "KickSide Prod" } } }), nil
                elseif method == "GET" and url:find("/r2/buckets", 1, true) then
                    return cf_ok({ buckets = { { name = "ml-datasets", location = "wnam", storage_class = "Standard" } } }), nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. method .. " " .. url })
            end, function()
                local vt, vt_err = service.verify_token("conn-1", {})
                test.is_nil(vt_err)
                test.is_true(vt.success)
                test.is_true(fallback_hit)
                test.eq(vt.token.status, "active")

                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(type(tc.details), "table")
                test.eq(tc.details.access_mode, "read_only")
                test.is_true(tc.details.accounts_accessible)
                test.eq(tc.details.account_id, ACCT_A)
                test.eq(tc.details.account_name, "KickSide Prod")
                test.eq(tc.details.token.status, "active")
                test.is_true(tostring(json.encode(tc)):find(stub_token, 1, true) == nil)

                local accts, a_err = service.list_accounts("conn-1", { page = 1, per_page = 10 })
                test.is_nil(a_err)
                test.eq(#accts.accounts, 1)
                test.eq(accts.accounts[1].id, ACCT_A)

                local acct, g_err = service.get_account("conn-1", {})
                test.is_nil(g_err)
                test.eq(acct.account.name, "KickSide Prod")

                local disc, d_err = service.discover_resources("conn-1")
                test.is_nil(d_err)
                assert_discover_envelope(disc, "full discovery")
                test.is_true(disc.success)
                test.eq(#disc.resources, 3)
            end)

            -- test_connection rejects missing/empty token.status
            with_mocks(cfg, function(method, url)
                if method == "GET" and url == "https://api.cloudflare.com/client/v4/user/tokens/verify" then
                    return cf_ok({ id = "tok-no-status" }), nil
                end
                return cf_ok({}), nil
            end, function()
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_false(tc.success)
                test.is_true(tostring(tc.error):find("not active", 1, true) ~= nil)
            end)

            -- test_connection fails cleanly when configured account_id returns HTTP 404
            with_mocks(cfg, function(method, url)
                if method == "GET" and url == "https://api.cloudflare.com/client/v4/user/tokens/verify" then
                    return cf_ok({ id = "tok-1", status = "active" }), nil
                elseif method == "GET" and url == "https://api.cloudflare.com/client/v4/accounts/" .. ACCT_A then
                    return cf_err(404, 1003, "Account not found"), nil
                end
                return cf_ok({}), nil
            end, function()
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_false(tc.success)
                test.is_true(tostring(tc.error):find("404", 1, true) ~= nil)
            end)

            -- test_connection treats ONLY HTTP 403 on list_accounts as reduced-capability success with warning
            local cfg_no_acct = { api_token = stub_token, access_mode = "read_only" }
            with_mocks(cfg_no_acct, function(method, url)
                if method == "GET" and url == "https://api.cloudflare.com/client/v4/user/tokens/verify" then
                    return cf_ok({ id = "tok-1", status = "active" }), nil
                elseif method == "GET" and url:find("/client/v4/accounts?", 1, true) then
                    return cf_err(403, 9109, "No account read scope"), nil
                end
                return cf_ok({}), nil
            end, function()
                local tc, tc_err = service.test_connection("conn-1")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.is_false(tc.details.accounts_accessible)
                test.eq(type(tc.warnings), "table")
                test.eq(tc.warnings[1].reason, "missing_account_read_scope")
            end)

            -- test_connection fails closed on non-403 list_accounts failures (429, 500)
            for _, status_code in ipairs({ 429, 500 }) do
                with_mocks(cfg_no_acct, function(method, url)
                    if method == "GET" and url == "https://api.cloudflare.com/client/v4/user/tokens/verify" then
                        return cf_ok({ id = "tok-1", status = "active" }), nil
                    elseif method == "GET" and url:find("/client/v4/accounts?", 1, true) then
                        return cf_err(status_code, 10000, "Upstream error " .. tostring(status_code)), nil
                    end
                    return cf_ok({}), nil
                end, function()
                    local tc, tc_err = service.test_connection("conn-1")
                    test.is_nil(tc_err)
                    test.is_false(tc.success, "test_connection must fail on HTTP " .. tostring(status_code))
                    test.eq(type(tc.error), "string")
                    test.is_true(tostring(tc.error):find(tostring(status_code), 1, true) ~= nil)
                end)
            end

            -- load_connection preserves transient UNAVAILABLE/INTERNAL errors while hiding PERMISSION_DENIED as NOT_FOUND
            local orig_cmp = service._component
            local ok_lc, err_lc = pcall(function()
                for _, case in ipairs({
                    { ret = errors.UNAVAILABLE, expected = errors.UNAVAILABLE },
                    { ret = errors.INTERNAL, expected = errors.INTERNAL },
                    { ret = errors.PERMISSION_DENIED, expected = errors.NOT_FOUND },
                }) do
                    service._component = {
                        ACCESS = orig_cmp.ACCESS,
                        get_runtime_context = function()
                            return nil, errors.new({ kind = case.ret, message = "simulated " .. tostring(case.ret) })
                        end,
                    }
                    local r, e = service.list_zones("conn-1", {})
                    test.is_nil(r)
                    test.not_nil(e)
                    test.eq(e:kind(), case.expected)
                end
            end)
            service._component = orig_cmp
            if not ok_lc then error(err_lc) end
        end)

        test.it("supports single-load multi-account R2 discovery and type/parent_id/q/limit filters", function()
            local cfg = { api_token = stub_token, access_mode = "read_only" }
            with_mocks(cfg, function(_method, url)
                if url:find("/client/v4/accounts?", 1, true) then
                    return cf_ok({
                        { id = ACCT_A, name = "Alpha Account" },
                        { id = ACCT_B, name = "Beta Account" },
                    }), nil
                elseif url:find("/client/v4/zones", 1, true) then
                    if url:find("account.id=" .. ACCT_B, 1, true) then
                        return cf_ok({ { id = ZONE_B, name = "beta.example.com", status = "active", account = { id = ACCT_B } } }), nil
                    end
                    return cf_ok({
                        { id = ZONE_A, name = "alpha.example.com", status = "active", account = { id = ACCT_A } },
                        { id = ZONE_B, name = "beta.example.com", status = "active", account = { id = ACCT_B } },
                    }), nil
                elseif url:find("/accounts/" .. ACCT_A .. "/r2/buckets", 1, true) then
                    return cf_ok({ buckets = { { name = "alpha-models", location = "wnam" } } }), nil
                elseif url:find("/accounts/" .. ACCT_B .. "/r2/buckets", 1, true) then
                    return cf_ok({ buckets = { { name = "beta-datasets", location = "weur" } } }), nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function(seen_access)
                -- Full multi-account discovery loads runtime context ONCE and finds R2 buckets in BOTH accounts
                local disc, derr = service.discover_resources("conn-1", {})
                test.is_nil(derr)
                assert_discover_envelope(disc, "multi-account full")
                test.is_true(disc.success)
                test.eq(#seen_access, 1, "discover_resources must call load_connection exactly once")
                test.eq(#disc.resources, 6) -- 2 accounts + 2 zones + 2 R2 buckets

                -- Filter by type="r2_bucket"
                local only_r2, r2_err = service.discover_resources("conn-1", { type = "r2_bucket" })
                test.is_nil(r2_err)
                assert_discover_envelope(only_r2, "type=r2_bucket")
                test.eq(#only_r2.resources, 2)
                test.eq(only_r2.resources[1].type, "cloudflare_r2_bucket")
                test.eq(only_r2.resources[2].type, "cloudflare_r2_bucket")

                -- Filter by parent_id=ACCT_B + type="r2_bucket"
                local beta_r2, br_err = service.discover_resources("conn-1", { type = "r2_bucket", parent_id = ACCT_B })
                test.is_nil(br_err)
                assert_discover_envelope(beta_r2, "parent_id=ACCT_B r2")
                test.eq(#beta_r2.resources, 1)
                test.eq(beta_r2.resources[1].id, "beta-datasets")
                test.eq(beta_r2.resources[1].parent_id, ACCT_B)

                -- Filter by q (case-insensitive substring) and limit
                local q_res, q_err = service.discover_resources("conn-1", { q = "BETA", limit = 2 })
                test.is_nil(q_err)
                assert_discover_envelope(q_res, "q=BETA limit=2")
                test.eq(#q_res.resources, 2)

                -- Unknown resource type returns empty list cleanly
                local unk, unk_err = service.discover_resources("conn-1", { type = "unknown_kind" })
                test.is_nil(unk_err)
                assert_discover_envelope(unk, "unknown type")
                test.eq(#unk.resources, 0)
            end)
        end)

        test.it("enforces strict discover_resources envelope, fails on 401/5xx/all-403, and allows partial-403", function()
            local cfg = { api_token = stub_token, access_mode = "read_only", account_id = ACCT_A }
            -- 1) 401 invalid token on list_accounts MUST fail cleanly with strict envelope
            with_mocks(cfg, function(_method, url)
                if url:find("/client/v4/accounts?", 1, true) then
                    return cf_err(401, 10000, "Invalid API token"), nil
                end
                return cf_ok({}), nil
            end, function()
                local disc, derr = service.discover_resources("conn-1")
                test.is_nil(derr)
                assert_discover_envelope(disc, "401 accounts")
                test.is_false(disc.success)
                test.is_true(tostring(disc.error):find("401", 1, true) ~= nil)
            end)

            -- 2) 401 invalid token on list_zones MUST fail cleanly with strict envelope
            with_mocks(cfg, function(_method, url)
                if url:find("/client/v4/accounts?", 1, true) then
                    return cf_ok({ { id = ACCT_A, name = "Prod" } }), nil
                elseif url:find("/client/v4/zones", 1, true) then
                    return cf_err(401, 10000, "Invalid API token"), nil
                end
                return cf_ok({}), nil
            end, function()
                local disc, derr = service.discover_resources("conn-1")
                test.is_nil(derr)
                assert_discover_envelope(disc, "401 zones")
                test.is_false(disc.success)
                test.is_true(tostring(disc.error):find("401", 1, true) ~= nil)
            end)

            -- 3) DNS-only token: 403 on accounts & R2 buckets, 200 on zones -> partial success, strict envelope (no extra keys)
            with_mocks(cfg, function(_method, url)
                if url:find("/client/v4/accounts?", 1, true) then
                    return cf_err(403, 9109, "No account read permission"), nil
                elseif url:find("/client/v4/zones", 1, true) then
                    return cf_ok({ { id = ZONE_A, name = "example.com", status = "active" } }), nil
                elseif url:find("/r2/buckets", 1, true) then
                    return cf_err(403, 9109, "No R2 read permission"), nil
                end
                return cf_ok({}), nil
            end, function()
                local disc, derr = service.discover_resources("conn-1")
                test.is_nil(derr)
                assert_discover_envelope(disc, "partial 403 dns-only")
                test.is_true(disc.success)
                test.eq(#disc.resources, 1)
                test.eq(disc.resources[1].type, "cloudflare_zone")
                test.eq(disc.resources[1].id, ZONE_A)
            end)

            -- 4) Zero-permission token: accounts, zones, and R2 ALL return 403 -> MUST fail (never look like empty account)
            with_mocks(cfg, function(_method, url)
                if url:find("/client/v4/accounts?", 1, true) or url:find("/client/v4/zones", 1, true) or url:find("/r2/buckets", 1, true) then
                    return cf_err(403, 9109, "Forbidden"), nil
                end
                return cf_ok({}), nil
            end, function()
                local disc, derr = service.discover_resources("conn-1")
                test.is_nil(derr)
                assert_discover_envelope(disc, "all-403 forbidden")
                test.is_false(disc.success)
                test.is_true(tostring(disc.error):find("403", 1, true) ~= nil)
            end)

            -- 5) API failure (HTTP 500) from R2 buckets fails cleanly with strict envelope
            with_mocks(cfg, function(_method, url)
                if url:find("/client/v4/accounts?", 1, true) then
                    return cf_ok({ { id = ACCT_A, name = "Prod" } }), nil
                elseif url:find("/client/v4/zones", 1, true) then
                    return cf_ok({}), nil
                elseif url:find("/r2/buckets", 1, true) then
                    return cf_err(500, 10001, "R2 backend unavailable"), nil
                end
                return cf_ok({}), nil
            end, function()
                local disc, derr = service.discover_resources("conn-1")
                test.is_nil(derr)
                assert_discover_envelope(disc, "500 r2")
                test.is_false(disc.success)
                test.is_true(tostring(disc.error):find("10001", 1, true) ~= nil)
            end)

            -- 6) Transport error from R2 buckets fails cleanly
            with_mocks(cfg, function(_method, url)
                if url:find("/client/v4/accounts?", 1, true) then
                    return cf_ok({ { id = ACCT_A, name = "Prod" } }), nil
                elseif url:find("/client/v4/zones", 1, true) then
                    return cf_ok({}), nil
                elseif url:find("/r2/buckets", 1, true) then
                    return nil, errors.new({ kind = errors.UNAVAILABLE, message = "r2 connection reset" })
                end
                return cf_ok({}), nil
            end, function()
                local disc, derr = service.discover_resources("conn-1")
                test.is_nil(disc)
                test.not_nil(derr)
                test.eq(derr:kind(), errors.UNAVAILABLE)
            end)
        end)

        test.it("covers all 11 R2 operations, enforces bucket_allowlist, rejects empty CORS/lifecycle rules, and requires confirm=true on deletes", function()
            local cfg = {
                api_token = stub_token,
                access_mode = "read_write",
                account_id = ACCT_A,
                bucket_allowlist = "ml-datasets, ml-staging",
            }
            local seen_jurisdiction: string? = nil
            with_mocks(cfg, function(method, url, opts)
                if opts.headers["cf-r2-jurisdiction"] then
                    seen_jurisdiction = opts.headers["cf-r2-jurisdiction"]
                end
                if method == "GET" and (url:find("/r2/buckets?", 1, true) or url:match("/r2/buckets$")) then
                    return cf_ok({
                        buckets = {
                            { name = "ml-datasets", location = "wnam", storage_class = "Standard" },
                            { name = "secret-finance", location = "enam", storage_class = "Standard" },
                        },
                    }, { cursor = "next-cur" }), nil
                elseif method == "GET" and url:match("/r2/buckets/ml%-datasets$") then
                    return cf_ok({ name = "ml-datasets", location = "wnam", storage_class = "Standard" }), nil
                elseif method == "POST" and url:match("/r2/buckets$") then
                    return cf_ok({ name = "ml-staging", location = "weur", storage_class = "Standard", jurisdiction = "eu" }), nil
                elseif method == "DELETE" and url:match("/r2/buckets/ml%-staging$") then
                    return cf_ok({}), nil
                elseif method == "GET" and url:match("/r2/buckets/ml%-datasets/cors$") then
                    return cf_ok({ rules = { { id = "r1", allowed = { origins = { "https://app.example.com" }, methods = { "GET" } } } } }), nil
                elseif method == "PUT" and url:match("/r2/buckets/ml%-datasets/cors$") then
                    return cf_ok({}), nil
                elseif method == "DELETE" and url:match("/r2/buckets/ml%-datasets/cors$") then
                    return cf_ok({}), nil
                elseif method == "GET" and url:match("/r2/buckets/ml%-datasets/lifecycle$") then
                    return cf_ok({ rules = { { id = "expire-tmp", enabled = true } } }), nil
                elseif method == "PUT" and url:match("/r2/buckets/ml%-datasets/lifecycle$") then
                    return cf_ok({}), nil
                elseif method == "GET" and url:match("/r2/buckets/ml%-datasets/domains/custom$") then
                    return cf_ok({ domains = { { domain = "assets.example.com", enabled = true } } }), nil
                elseif method == "GET" and url:match("/r2/buckets/ml%-datasets/domains/managed$") then
                    return cf_ok({ bucketId = "b-1", domain = "pub-123.r2.dev", enabled = false }), nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. method .. " " .. url })
            end, function(seen_access)
                local list, lerr = service.list_r2_buckets("conn-1", { per_page = 50 })
                test.is_nil(lerr)
                test.eq(#list.buckets, 1)
                test.eq(list.buckets[1].name, "ml-datasets")

                local blocked, berr = service.get_r2_bucket("conn-1", { bucket_name = "secret-finance" })
                test.is_nil(blocked)
                test.eq(berr:kind(), errors.PERMISSION_DENIED)

                local got, gerr = service.get_r2_bucket("conn-1", { bucket_name = "ml-datasets" })
                test.is_nil(gerr)
                test.eq(got.bucket.location, "wnam")

                local created, cerr = service.create_r2_bucket("conn-1", {
                    bucket_name = "ml-staging",
                    location_hint = "weur",
                    storage_class = "Standard",
                    jurisdiction = "eu",
                })
                test.is_nil(cerr)
                test.is_true(created.success)
                test.eq(seen_jurisdiction, "eu")

                local no_conf, nc_err = service.delete_r2_bucket("conn-1", { bucket_name = "ml-staging" })
                test.is_nil(no_conf)
                test.eq(nc_err:kind(), errors.INVALID)

                local del, derr = service.delete_r2_bucket("conn-1", { bucket_name = "ml-staging", confirm = true })
                test.is_nil(derr)
                test.is_true(del.deleted)

                local cors, cors_err = service.get_r2_bucket_cors("conn-1", { bucket_name = "ml-datasets" })
                test.is_nil(cors_err)
                test.eq(#cors.rules, 1)

                -- Empty, non-dense, or malformed CORS rules rejected
                for _, bad_rules in ipairs({
                    {},
                    { extra = { allowed = { origins = { "*" }, methods = { "GET" } } } },
                    { { allowed = { origins = {}, methods = { "GET" } } } },
                    { { allowed = { origins = { "*" }, methods = { 123 } } } },
                }) do
                    local bad_cors, bc_err = service.put_r2_bucket_cors("conn-1", { bucket_name = "ml-datasets", rules = bad_rules })
                    test.is_nil(bad_cors)
                    test.eq(bc_err:kind(), errors.INVALID)
                end
                local _, ec_err = service.put_r2_bucket_cors("conn-1", { bucket_name = "ml-datasets", rules = {} })
                test.is_true(tostring(ec_err):find("delete_r2_bucket_cors", 1, true) ~= nil)

                local put_cors, pc_err = service.put_r2_bucket_cors("conn-1", {
                    bucket_name = "ml-datasets",
                    rules = { { id = "r1", allowed = { origins = { "https://app.example.com" }, methods = { "GET", "PUT" } } } },
                })
                test.is_nil(pc_err)
                test.is_true(put_cors.updated)

                local del_cors_nc, dcnc_err = service.delete_r2_bucket_cors("conn-1", { bucket_name = "ml-datasets" })
                test.is_nil(del_cors_nc)
                test.eq(dcnc_err:kind(), errors.INVALID)

                local del_cors, dc_err = service.delete_r2_bucket_cors("conn-1", { bucket_name = "ml-datasets", confirm = true })
                test.is_nil(dc_err)
                test.is_true(del_cors.deleted)

                local lc, lc_err = service.get_r2_bucket_lifecycle("conn-1", { bucket_name = "ml-datasets" })
                test.is_nil(lc_err)
                test.eq(#lc.rules, 1)

                -- Empty or non-dense lifecycle rules rejected directing to delete_r2_bucket_lifecycle
                local empty_lc, elc_err = service.put_r2_bucket_lifecycle("conn-1", { bucket_name = "ml-datasets", rules = {} })
                test.is_nil(empty_lc)
                test.eq(elc_err:kind(), errors.INVALID)
                test.is_true(tostring(elc_err):find("delete_r2_bucket_lifecycle", 1, true) ~= nil)
                local map_lc, mlc_err = service.put_r2_bucket_lifecycle("conn-1", { bucket_name = "ml-datasets", rules = { rule1 = { id = "r1" } } })
                test.is_nil(map_lc)
                test.eq(mlc_err:kind(), errors.INVALID)

                local put_lc, plc_err = service.put_r2_bucket_lifecycle("conn-1", {
                    bucket_name = "ml-datasets",
                    rules = { { id = "expire-tmp", enabled = true } },
                })
                test.is_nil(plc_err)
                test.is_true(put_lc.updated)

                local del_lc_nc, dlcnc_err = service.delete_r2_bucket_lifecycle("conn-1", { bucket_name = "ml-datasets" })
                test.is_nil(del_lc_nc)
                test.eq(dlcnc_err:kind(), errors.INVALID)

                local del_lc, dlc_err = service.delete_r2_bucket_lifecycle("conn-1", { bucket_name = "ml-datasets", confirm = true })
                test.is_nil(dlc_err)
                test.is_true(del_lc.deleted)

                local doms, dom_err = service.get_r2_bucket_domains("conn-1", { bucket_name = "ml-datasets" })
                test.is_nil(dom_err)
                test.eq(#doms.custom_domains, 1)
                test.eq(doms.managed_domain.domain, "pub-123.r2.dev")

                local saw_read, saw_write = false, false
                for _, m in ipairs(seen_access) do
                    if m == service._component.ACCESS.READ then saw_read = true end
                    if m == service._component.ACCESS.WRITE then saw_write = true end
                end
                test.is_true(saw_read)
                test.is_true(saw_write)
            end)

            -- get_r2_bucket_domains: 404 on managed_domain -> managed_domain = nil; 403/500 -> surfaced
            with_mocks(cfg, function(_method, url)
                if url:match("/domains/custom$") then
                    return cf_ok({ domains = {} }), nil
                elseif url:match("/domains/managed$") then
                    return cf_err(404, 10006, "Managed domain not enabled"), nil
                end
                return cf_ok({}), nil
            end, function()
                local doms, err = service.get_r2_bucket_domains("conn-1", { bucket_name = "ml-datasets" })
                test.is_nil(err)
                test.is_true(doms.success)
                test.is_nil(doms.managed_domain)
            end)
            for _, status_code in ipairs({ 403, 500 }) do
                with_mocks(cfg, function(_method, url)
                    if url:match("/domains/custom$") then
                        return cf_ok({ domains = {} }), nil
                    elseif url:match("/domains/managed$") then
                        return cf_err(status_code, 10099, "Managed domain error"), nil
                    end
                    return cf_ok({}), nil
                end, function()
                    local doms, err = service.get_r2_bucket_domains("conn-1", { bucket_name = "ml-datasets" })
                    test.is_nil(err)
                    test.is_false(doms.success)
                    test.eq(doms.status_code, status_code)
                end)
            end
        end)

        test.it("covers all 8 Zone/DNS/Cache operations, zone_allowlist, '@' apex, mutual exclusion on purge_cache, and confirm=true", function()
            local cfg = {
                api_token = stub_token,
                access_mode = "read_write",
                zone_allowlist = "example.com",
            }
            local last_method: string? = nil
            with_mocks(cfg, function(method, url)
                last_method = method
                if method == "GET" and (url:match("/client/v4/zones$") or url:find("/client/v4/zones?", 1, true)) then
                    return cf_ok({
                        { id = ZONE_A, name = "example.com", status = "active" },
                        { id = ZONE_B, name = "forbidden.org", status = "active" },
                    }), nil
                elseif method == "GET" and url == "https://api.cloudflare.com/client/v4/zones/" .. ZONE_A then
                    return cf_ok({ id = ZONE_A, name = "example.com", status = "active" }), nil
                elseif method == "GET" and url == "https://api.cloudflare.com/client/v4/zones/" .. ZONE_B then
                    return cf_ok({ id = ZONE_B, name = "forbidden.org", status = "active" }), nil
                elseif method == "GET" and url:find("/zones/" .. ZONE_A .. "/dns_records", 1, true) then
                    if url:find(REC_1, 1, true) then
                        return cf_ok({ id = REC_1, zone_id = ZONE_A, type = "A", name = "api.example.com", content = "203.0.113.10", ttl = 1, proxied = true }), nil
                    end
                    return cf_ok({ { id = REC_1, zone_id = ZONE_A, type = "A", name = "api.example.com", content = "203.0.113.10", ttl = 1, proxied = true } }, { page = 1, total_pages = 1 }), nil
                elseif method == "POST" and url == "https://api.cloudflare.com/client/v4/zones/" .. ZONE_A .. "/dns_records" then
                    return cf_ok({ id = REC_1, zone_id = ZONE_A, type = "A", name = "@", content = "203.0.113.10", ttl = 300, proxied = true }), nil
                elseif (method == "PATCH" or method == "PUT") and url == "https://api.cloudflare.com/client/v4/zones/" .. ZONE_A .. "/dns_records/" .. REC_1 then
                    return cf_ok({ id = REC_1, zone_id = ZONE_A, type = "A", name = "api.example.com", content = "203.0.113.20", ttl = 300, proxied = false }), nil
                elseif method == "DELETE" and url == "https://api.cloudflare.com/client/v4/zones/" .. ZONE_A .. "/dns_records/" .. REC_1 then
                    return cf_ok({ id = REC_1 }), nil
                elseif method == "POST" and url == "https://api.cloudflare.com/client/v4/zones/" .. ZONE_A .. "/purge_cache" then
                    return cf_ok({ id = ZONE_A }), nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. method .. " " .. url })
            end, function()
                local zs, zerr = service.list_zones("conn-1", {})
                test.is_nil(zerr)
                test.eq(#zs.zones, 1)
                test.eq(zs.zones[1].name, "example.com")

                local bad_z, bz_err = service.get_zone("conn-1", { zone_id = ZONE_B })
                test.is_nil(bad_z)
                test.eq(bz_err:kind(), errors.PERMISSION_DENIED)

                local bad_p, bp_err = service.purge_cache("conn-1", { zone_id = ZONE_B, purge_everything = true, confirm = true })
                test.is_nil(bad_p)
                test.eq(bp_err:kind(), errors.PERMISSION_DENIED)

                local ok_z, oz_err = service.get_zone("conn-1", { zone_id = ZONE_A })
                test.is_nil(oz_err)
                test.eq(ok_z.zone.id, ZONE_A)

                local recs, r_err = service.list_dns_records("conn-1", { zone_id = ZONE_A, type = "A" })
                test.is_nil(r_err)
                test.eq(#recs.records, 1)

                local rec, g_err = service.get_dns_record("conn-1", { zone_id = ZONE_A, record_id = REC_1 })
                test.is_nil(g_err)
                test.eq(rec.record.content, "203.0.113.10")

                -- '@' zone apex shorthand accepted
                local created, c_err = service.create_dns_record("conn-1", {
                    zone_id = ZONE_A,
                    type = "A",
                    name = "@",
                    content = "203.0.113.10",
                    ttl = 300,
                    proxied = true,
                })
                test.is_nil(c_err)
                test.eq(created.record.id, REC_1)
                test.eq(created.record.name, "@")

                local patched, p_err = service.update_dns_record("conn-1", {
                    zone_id = ZONE_A,
                    record_id = REC_1,
                    content = "203.0.113.20",
                    proxied = false,
                })
                test.is_nil(p_err)
                test.eq(last_method, "PATCH")
                test.eq(patched.record.content, "203.0.113.20")

                local replaced, rep_err = service.update_dns_record("conn-1", {
                    zone_id = ZONE_A,
                    record_id = REC_1,
                    type = "A",
                    name = "api.example.com",
                    content = "203.0.113.20",
                    replace = true,
                })
                test.is_nil(rep_err)
                test.eq(last_method, "PUT")
                test.eq(replaced.record.id, REC_1)

                local no_del, nd_err = service.delete_dns_record("conn-1", { zone_id = ZONE_A, record_id = REC_1 })
                test.is_nil(no_del)
                test.eq(nd_err:kind(), errors.INVALID)

                local del, d_err = service.delete_dns_record("conn-1", { zone_id = ZONE_A, record_id = REC_1, confirm = true })
                test.is_nil(d_err)
                test.is_true(del.deleted)

                -- Mutually exclusive purge_everything=true + files/tags/hosts/prefixes rejected
                for _, combo in ipairs({
                    { zone_id = ZONE_A, purge_everything = true, files = { "https://example.com/a.js" }, confirm = true },
                    { zone_id = ZONE_A, purge_everything = true, tags = { "v1" }, confirm = true },
                    { zone_id = ZONE_A, purge_everything = true, hosts = { "example.com" }, confirm = true },
                    { zone_id = ZONE_A, purge_everything = true, prefixes = { "example.com/static/" }, confirm = true },
                }) do
                    local mx, mx_err = service.purge_cache("conn-1", combo)
                    test.is_nil(mx)
                    test.not_nil(mx_err)
                    test.eq(mx_err:kind(), errors.INVALID)
                end

                local no_conf, nc_err = service.purge_cache("conn-1", { zone_id = ZONE_A, files = { "https://example.com/a.js" } })
                test.is_nil(no_conf)
                test.eq(nc_err:kind(), errors.INVALID)

                local no_tgt, nt_err = service.purge_cache("conn-1", { zone_id = ZONE_A, confirm = true })
                test.is_nil(no_tgt)
                test.eq(nt_err:kind(), errors.INVALID)

                -- Sparse arrays and map tables in purge lists must fail with INVALID (never silently drop entries)
                for _, bad_purge in ipairs({
                    { zone_id = ZONE_A, files = { "https://example.com/a.js", [5] = "https://example.com/b.js" }, confirm = true },
                    { zone_id = ZONE_A, files = { file = "https://example.com/a.js" }, confirm = true },
                    { zone_id = ZONE_A, tags = { [2] = "v1" }, confirm = true },
                }) do
                    local bp, bpe = service.purge_cache("conn-1", bad_purge)
                    test.is_nil(bp)
                    test.not_nil(bpe)
                    test.eq(bpe:kind(), errors.INVALID)
                end

                local purged, pg_err = service.purge_cache("conn-1", {
                    zone_id = ZONE_A,
                    files = { "https://example.com/a.js" },
                    confirm = true,
                })
                test.is_nil(pg_err)
                test.is_true(purged.purged)
                test.is_false(purged.purge_everything)
            end)
        end)

        test.it("rejects invalid pagination, per-endpoint per_page caps, and non-integer/boolean DNS ttl & priority", function()
            local cfg = { api_token = stub_token, access_mode = "read_write", account_id = ACCT_A }
            local http_called = false
            with_mocks(cfg, function()
                http_called = true
                return cf_ok({}), nil
            end, function()
                local bad_pages = { 0, -1, "abc", 1.5, true }
                for _, bp in ipairs(bad_pages) do
                    local r1, e1 = service.list_zones("conn-1", { page = bp })
                    test.is_nil(r1)
                    test.eq(e1:kind(), errors.INVALID)

                    local r2, e2 = service.list_accounts("conn-1", { per_page = bp })
                    test.is_nil(r2)
                    test.eq(e2:kind(), errors.INVALID)

                    local r3, e3 = service.list_r2_buckets("conn-1", { per_page = bp })
                    test.is_nil(r3)
                    test.eq(e3:kind(), errors.INVALID)
                end

                -- Real Cloudflare API v4 per_page caps per endpoint
                local z51, ze51 = service.list_zones("conn-1", { per_page = 51 })
                test.is_nil(z51)
                test.eq(ze51:kind(), errors.INVALID)

                local a51, ae51 = service.list_accounts("conn-1", { per_page = 51 })
                test.is_nil(a51)
                test.eq(ae51:kind(), errors.INVALID)

                local d5001, de5001 = service.list_dns_records("conn-1", { zone_id = ZONE_A, per_page = 5001 })
                test.is_nil(d5001)
                test.eq(de5001:kind(), errors.INVALID)

                local t101, te101 = service.list_tunnels("conn-1", { per_page = 101 })
                test.is_nil(t101)
                test.eq(te101:kind(), errors.INVALID)

                local r1001, re1001 = service.list_r2_buckets("conn-1", { per_page = 1001 })
                test.is_nil(r1001)
                test.eq(re1001:kind(), errors.INVALID)

                local k1001, ke1001 = service.list_kv_namespaces("conn-1", { per_page = 1001 })
                test.is_nil(k1001)
                test.eq(ke1001:kind(), errors.INVALID)

                -- Strict integer validation on DNS ttl and priority (reject floats & booleans)
                for _, bad_ttl in ipairs({ true, false, 1.9, 60.9, 0, 59, 86401, "auto" }) do
                    local r, e = service.create_dns_record("conn-1", {
                        zone_id = ZONE_A, type = "A", name = "api.example.com", content = "203.0.113.10", ttl = bad_ttl,
                    })
                    test.is_nil(r)
                    test.eq(e:kind(), errors.INVALID)
                end
                for _, bad_prio in ipairs({ true, false, 10.5, 65535.9, -1, 65536, "high" }) do
                    local r, e = service.update_dns_record("conn-1", {
                        zone_id = ZONE_A, record_id = REC_1, priority = bad_prio,
                    })
                    test.is_nil(r)
                    test.eq(e:kind(), errors.INVALID)
                end

                -- Reject invalidly typed fields on create_dns_record (never silently drop)
                for _, bad_rec in ipairs({
                    { zone_id = ZONE_A, type = "A", name = "api.example.com", content = "203.0.113.10", proxied = "true" },
                    { zone_id = ZONE_A, type = "A", name = "api.example.com", content = "203.0.113.10", comment = 123 },
                    { zone_id = ZONE_A, type = "A", name = "api.example.com", content = 123 },
                    { zone_id = ZONE_A, type = "SRV", name = "_sip._tcp.example.com", data = "not-an-object" },
                }) do
                    local rc, ec = service.create_dns_record("conn-1", bad_rec)
                    test.is_nil(rc)
                    test.eq(ec:kind(), errors.INVALID)
                end

                -- Reject non-string elements or non-array tables in DNS tags
                for _, bad_tags in ipairs({ "not-array", { 123 }, { "ok", true }, { "ok", { nested = true } }, { a = "b" } }) do
                    local rc, ec = service.create_dns_record("conn-1", {
                        zone_id = ZONE_A, type = "A", name = "api.example.com", content = "203.0.113.10", tags = bad_tags,
                    })
                    test.is_nil(rc)
                    test.eq(ec:kind(), errors.INVALID)

                    local ru, eu = service.update_dns_record("conn-1", {
                        zone_id = ZONE_A, record_id = REC_1, tags = bad_tags,
                    })
                    test.is_nil(ru)
                    test.eq(eu:kind(), errors.INVALID)
                end

                test.is_false(http_called)
            end)
        end)

        test.it("lists Workers, KV namespaces, and Tunnels and passes full kickside.data:pullable + reconcile.pull_keys conformance", function()
            -- Ensure kickside.data:pullable contract definition is registered
            test.not_nil(registry.get("kickside.data:pullable"))

            local cfg = {
                api_token = stub_token,
                access_mode = "read_only",
                account_id = ACCT_A,
                bucket_allowlist = "ml-datasets, ml-models",
            }
            local seen_dns_url = ""
            with_mocks(cfg, function(method, url)
                test.eq(method, "GET")
                if url == "https://api.cloudflare.com/client/v4/accounts/" .. ACCT_A .. "/workers/scripts" then
                    return cf_ok({ { id = "edge-router", compatibility_date = "2026-10-01", usage_model = "standard" } }), nil
                elseif url:find("/storage/kv/namespaces", 1, true) then
                    return cf_ok({ { id = "kv-01", title = "feature-flags", supports_url_encoding = true } }), nil
                elseif url:find("/cfd_tunnel", 1, true) then
                    return cf_ok({ { id = "tun-01", name = "gpu-cluster", status = "healthy", connections = { {}, {} } } }), nil
                elseif url:find("/r2/buckets", 1, true) then
                    if url:find("cursor=c2", 1, true) then
                        return cf_ok({ buckets = { { name = "ml-models", location = "weur", storage_class = "InfrequentAccess", jurisdiction = "eu", creation_date = "2026-02-01T00:00:00Z" } } }, {}), nil
                    elseif url:find("name_contains=filtered", 1, true) then
                        -- Page with only non-allowlisted bucket + next cursor -> empty filtered page with has_more=true
                        return cf_ok({ buckets = { { name = "unlisted-bucket", location = "wnam" } } }, { cursor = "c2" }), nil
                    elseif url:find("name_contains=mutated", 1, true) then
                        return cf_ok({ buckets = { { name = "ml-datasets", location = "enam", storage_class = "InfrequentAccess", creation_date = "2026-01-01T00:00:00Z" } } }, { cursor = "stale-cur", is_truncated = false }), nil
                    end
                    return cf_ok({ buckets = { { name = "ml-datasets", location = "wnam", storage_class = "Standard", creation_date = "2026-01-01T00:00:00Z" } } }, { cursor = "c2" }), nil
                elseif url:find("/zones/" .. ZONE_A .. "/dns_records", 1, true) then
                    seen_dns_url = url
                    if url:find("name=nomod-v1", 1, true) then
                        return cf_ok({ {
                            id = REC_1, type = "SRV", name = "_sip._tcp.example.com", ttl = 300,
                            data = { priority = 10, weight = 5, port = 5060, target = "sip1.example.com" },
                            tags = { "prod", "voice" },
                        } }, { page = 1, total_pages = 1 }), nil
                    elseif url:find("name=nomod-v2", 1, true) then
                        return cf_ok({ {
                            id = REC_1, type = "SRV", name = "_sip._tcp.example.com", ttl = 300,
                            data = { priority = 10, weight = 5, port = 5061, target = "sip1.example.com" },
                            tags = { "prod", "voice" },
                        } }, { page = 1, total_pages = 1 }), nil
                    elseif url:find("name=nomod-tags-comma", 1, true) then
                        return cf_ok({ {
                            id = REC_1, type = "SRV", name = "_sip._tcp.example.com", ttl = 300,
                            data = { priority = 10, weight = 5, port = 5060, target = "sip1.example.com" },
                            tags = { "prod,voice" },
                        } }, { page = 1, total_pages = 1 }), nil
                    elseif url:find("name=nomod-tags", 1, true) then
                        return cf_ok({ {
                            id = REC_1, type = "SRV", name = "_sip._tcp.example.com", ttl = 300,
                            data = { priority = 10, weight = 5, port = 5060, target = "sip1.example.com" },
                            tags = { "prod", "voice", "canary" },
                        } }, { page = 1, total_pages = 1 }), nil
                    elseif url:find("page=2", 1, true) then
                        return cf_ok({ { id = REC_2, type = "TXT", name = "@", content = "v=spf1 ~all", ttl = 300, modified_on = "2026-02-02T00:00:00Z" } }, { page = 2, total_pages = 2 }), nil
                    end
                    return cf_ok({ { id = REC_1, type = "A", name = "api.example.com", content = "203.0.113.10", ttl = 1, proxied = true, modified_on = "2026-02-01T00:00:00Z" } }, { page = 1, total_pages = 2 }), nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local w, werr = service.list_workers("conn-1", {})
                test.is_nil(werr)
                test.eq(w.workers[1].id, "edge-router")

                local kv, kverr = service.list_kv_namespaces("conn-1", {})
                test.is_nil(kverr)
                test.eq(kv.namespaces[1].title, "feature-flags")

                local t, terr = service.list_tunnels("conn-1", { status = "healthy" })
                test.is_nil(terr)
                test.eq(t.tunnels[1].connection_count, 2)

                -- Multi-page R2 pullable conformance (reads config from req.config)
                local r2_p1, r2_e1 = pull_core.r2_buckets({ cursor = nil, config = { connection_id = "conn-1" }, limit = 10 })
                test.is_nil(r2_e1)
                assert_pullable_success(r2_p1, "r2 page 1")
                test.is_true(r2_p1.has_more)
                test.eq(r2_p1.next_cursor.cursor, "c2")
                test.eq(r2_p1.items[1].item_key, "cloudflare:r2_bucket:" .. ACCT_A .. ":ml-datasets")
                test.eq(r2_p1.items[1].payload.provider, "cloudflare")

                -- Metadata change on same bucket produces a distinct dedup_key; non-monotonic source_version is omitted; is_truncated=false stops cursor
                test.is_nil(r2_p1.items[1].source_version)
                local r2_mut, r2_me = pull_core.r2_buckets({
                    cursor = nil,
                    config = { connection_id = "conn-1", name_contains = "mutated" },
                    limit = 10,
                })
                test.is_nil(r2_me)
                assert_pullable_success(r2_mut, "r2 mutated metadata")
                test.is_false(r2_mut.has_more)
                test.eq(r2_mut.items[1].item_key, r2_p1.items[1].item_key)
                test.is_nil(r2_mut.items[1].source_version)
                test.is_true(r2_mut.items[1].dedup_key ~= r2_p1.items[1].dedup_key)

                local r2_p2, r2_e2 = pull_core.r2_buckets({ cursor = r2_p1.next_cursor, config = { connection_id = "conn-1" }, limit = 10 })
                test.is_nil(r2_e2)
                assert_pullable_success(r2_p2, "r2 page 2")
                test.is_false(r2_p2.has_more)
                test.eq(r2_p2.items[1].payload.name, "ml-models")

                -- Filtered empty page with has_more=true MUST include retry_after_ms
                local r2_empty, r2_ee = pull_core.r2_buckets({
                    cursor = nil,
                    config = { connection_id = "conn-1", name_contains = "filtered" },
                    limit = 10,
                })
                test.is_nil(r2_ee)
                assert_pullable_success(r2_empty, "r2 filtered empty page")
                test.eq(#r2_empty.items, 0)
                test.is_true(r2_empty.has_more)
                test.eq(r2_empty.retry_after_ms, 1000)

                -- R2 reconcile.pull_keys conformance
                local r2_keys, r2_ke = pull_core.r2_buckets_keys({ cursor = nil, config = { connection_id = "conn-1" }, limit = 10 })
                test.is_nil(r2_ke)
                assert_pull_keys_success(r2_keys, "r2 pull_keys")
                test.eq(r2_keys.keys[1].item_key, "cloudflare:r2_bucket:" .. ACCT_A .. ":ml-datasets")

                -- Multi-page DNS pullable conformance (clamps limit > 100 to Cloudflare cap 100)
                local dns_p1, dns_e1 = pull_core.dns_records({ cursor = nil, config = { connection_id = "conn-1", zone_id = ZONE_A }, limit = 500 })
                test.is_nil(dns_e1)
                assert_pullable_success(dns_p1, "dns page 1")
                test.is_true(seen_dns_url:find("per_page=100", 1, true) ~= nil)
                test.is_true(dns_p1.has_more)
                test.eq(dns_p1.next_cursor.page, 2)
                test.eq(dns_p1.items[1].item_key, "cloudflare:dns_record:" .. ZONE_A .. ":" .. REC_1)
                test.eq(dns_p1.items[1].source_version, "2026-02-01T00:00:00Z")

                local dns_p2, dns_e2 = pull_core.dns_records({ cursor = dns_p1.next_cursor, config = { connection_id = "conn-1", zone_id = ZONE_A }, limit = 1 })
                test.is_nil(dns_e2)
                assert_pullable_success(dns_p2, "dns page 2")
                test.is_false(dns_p2.has_more)
                test.eq(dns_p2.items[1].payload.id, REC_2)

                -- DNS record edited without modified_on (mutating structured data or tags) produces distinct dedup_key and omits non-monotonic source_version
                local nomod_1, nm_e1 = pull_core.dns_records({ cursor = nil, config = { connection_id = "conn-1", zone_id = ZONE_A, name = "nomod-v1" }, limit = 10 })
                test.is_nil(nm_e1)
                assert_pullable_success(nomod_1, "dns nomod v1")
                local nomod_2, nm_e2 = pull_core.dns_records({ cursor = nil, config = { connection_id = "conn-1", zone_id = ZONE_A, name = "nomod-v2" }, limit = 10 })
                test.is_nil(nm_e2)
                assert_pullable_success(nomod_2, "dns nomod v2")
                local nomod_tags, nm_et = pull_core.dns_records({ cursor = nil, config = { connection_id = "conn-1", zone_id = ZONE_A, name = "nomod-tags" }, limit = 10 })
                test.is_nil(nm_et)
                assert_pullable_success(nomod_tags, "dns nomod tags")
                test.eq(nomod_1.items[1].item_key, nomod_2.items[1].item_key)
                test.is_nil(nomod_1.items[1].source_version)
                test.is_nil(nomod_2.items[1].source_version)
                test.is_nil(nomod_tags.items[1].source_version)
                test.is_true(nomod_1.items[1].dedup_key ~= nomod_2.items[1].dedup_key)
                test.is_true(nomod_1.items[1].dedup_key ~= nomod_tags.items[1].dedup_key)

                local nomod_comma, nm_ec = pull_core.dns_records({ cursor = nil, config = { connection_id = "conn-1", zone_id = ZONE_A, name = "nomod-tags-comma" }, limit = 10 })
                test.is_nil(nm_ec)
                assert_pullable_success(nomod_comma, "dns nomod tags comma")
                test.is_nil(nomod_comma.items[1].source_version)
                test.is_true(nomod_1.items[1].dedup_key ~= nomod_comma.items[1].dedup_key)

                -- DNS reconcile.pull_keys conformance
                local dns_keys, dns_ke = pull_core.dns_records_keys({ cursor = nil, config = { connection_id = "conn-1", zone_id = ZONE_A }, limit = 1 })
                test.is_nil(dns_ke)
                assert_pull_keys_success(dns_keys, "dns pull_keys")
                test.eq(dns_keys.keys[1].item_key, "cloudflare:dns_record:" .. ZONE_A .. ":" .. REC_1)

                -- Invalid config failures return DataError envelope (NOT raw nil, err)
                local fail_r2, fail_r2_err = pull_core.r2_buckets({ cursor = nil, config = {} })
                test.is_nil(fail_r2_err)
                assert_pullable_failure(fail_r2, "invalid_config", "r2 missing connection_id")

                local fail_dns, fail_dns_err = pull_core.dns_records({ cursor = nil, config = { connection_id = "conn-1" } })
                test.is_nil(fail_dns_err)
                assert_pullable_failure(fail_dns, "invalid_config", "dns missing zone_id")

                -- Top-level zone_id (not inside config) must NOT be accepted
                local fail_top, fail_top_err = pull_core.dns_records({ cursor = nil, config = { connection_id = "conn-1" }, zone_id = ZONE_A })
                test.is_nil(fail_top_err)
                assert_pullable_failure(fail_top, "invalid_config", "dns ignores top-level zone_id")

                local fail_keys, fail_keys_err = pull_core.dns_records_keys({ cursor = nil, config = { connection_id = "conn-1" } })
                test.is_nil(fail_keys_err)
                assert_pullable_failure(fail_keys, "invalid_config", "dns pull_keys failure")
            end)

            -- HTTP 401 -> auth_expired DataError; HTTP 429 -> rate_limited DataError
            with_mocks(cfg, function() return cf_err(401, 10000, "Invalid token"), nil end, function()
                local f401, e401 = pull_core.r2_buckets({ cursor = nil, config = { connection_id = "conn-1" } })
                test.is_nil(e401)
                assert_pullable_failure(f401, "auth_expired", "401 DataError")
                test.is_true(f401.error.auth_expired)
                test.is_false(f401.error.retriable)
            end)
            with_mocks(cfg, function() return cf_err(429, 10000, "Rate limit exceeded"), nil end, function()
                local f429, e429 = pull_core.dns_records({ cursor = nil, config = { connection_id = "conn-1", zone_id = ZONE_A } })
                test.is_nil(e429)
                assert_pullable_failure(f429, "rate_limited", "429 DataError")
                test.is_true(f429.error.retriable)
            end)
        end)

        test.it("refuses all 10 mutations with PERMISSION_DENIED when access_mode is read_only or unset without making HTTP calls", function()
            for _, mode in ipairs({ "read_only", nil }) do
                local cfg = { api_token = stub_token, access_mode = mode, account_id = ACCT_A }
                local http_called = false
                with_mocks(cfg, function()
                    http_called = true
                    return cf_ok({}), nil
                end, function()
                    local checks = {
                        function() return service.create_r2_bucket("conn-1", { bucket_name = "b-1" }) end,
                        function() return service.delete_r2_bucket("conn-1", { bucket_name = "b-1", confirm = true }) end,
                        function() return service.put_r2_bucket_cors("conn-1", { bucket_name = "b-1", rules = { { allowed = { origins = { "*" }, methods = { "GET" } } } } }) end,
                        function() return service.delete_r2_bucket_cors("conn-1", { bucket_name = "b-1", confirm = true }) end,
                        function() return service.put_r2_bucket_lifecycle("conn-1", { bucket_name = "b-1", rules = { { id = "r1" } } }) end,
                        function() return service.delete_r2_bucket_lifecycle("conn-1", { bucket_name = "b-1", confirm = true }) end,
                        function() return service.create_dns_record("conn-1", { zone_id = ZONE_A, type = "A", name = "a.example.com", content = "1.2.3.4" }) end,
                        function() return service.update_dns_record("conn-1", { zone_id = ZONE_A, record_id = REC_1, content = "1.2.3.5" }) end,
                        function() return service.delete_dns_record("conn-1", { zone_id = ZONE_A, record_id = REC_1, confirm = true }) end,
                        function() return service.purge_cache("conn-1", { zone_id = ZONE_A, purge_everything = true, confirm = true }) end,
                    }
                    for _, fn in ipairs(checks) do
                        local r, e = fn()
                        test.is_nil(r)
                        test.not_nil(e)
                        test.eq(e:kind(), errors.PERMISSION_DENIED)
                    end
                    test.is_false(http_called)
                end)
            end
        end)

        test.it("handles Cloudflare envelope errors, malformed 2xx JSON, null result envelopes, token redaction, and redirects", function()
            local cfg = { api_token = stub_token, access_mode = "read_only", account_id = ACCT_B }
            -- 2xx malformed/HTML body MUST fail closed (NEVER return success=true)
            for _, bad_body in ipairs({ "<html><body>502 Bad Gateway</body></html>", '{"success":true,"result":' }) do
                with_mocks(cfg, function()
                    return { status_code = 200, body = bad_body }, nil
                end, function()
                    local mres, merr = api.list_zones(cfg, nil, nil)
                    test.is_nil(merr)
                    test.is_false(mres.success)
                    test.eq(mres.status_code, 200)
                    test.eq(mres.error, "Cloudflare returned malformed JSON response")
                    test.eq(mres.errors[1].code, 0)
                end)
            end

            -- 2xx empty body, non-object JSON, or object missing success=true MUST fail closed
            for _, non_env in ipairs({ "", "null", "true", "123", '"ok"', "{}", '{"status":"ok"}' }) do
                with_mocks(cfg, function()
                    return { status_code = 200, body = non_env }, nil
                end, function()
                    local nres, nerr = api.list_zones(cfg, nil, nil)
                    test.is_nil(nerr)
                    test.is_false(nres.success, "must fail closed for body: " .. non_env)
                    test.eq(nres.status_code, 200)
                    test.eq(nres.error, "Cloudflare returned an invalid or non-envelope JSON response")
                    test.eq(nres.errors[1].code, 0)
                end)
            end

            -- 2xx Cloudflare envelope with result: null must return result = nil (not outer envelope)
            with_mocks(cfg, function()
                return { status_code = 200, body = '{"success":true,"errors":[],"messages":[],"result":null}' }, nil
            end, function()
                local raw_res, raw_err = api.list_zones(cfg, nil, nil)
                test.is_nil(raw_err)
                test.is_true(raw_res.success)
                test.is_nil(raw_res.result)
            end)

            with_mocks(cfg, function()
                return cf_err(200, 10000, "Authentication error for Bearer " .. stub_token), nil
            end, function()
                local res, err = service.list_zones("conn-1", {})
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.errors[1].code, 10000)
                test.is_true(tostring(res.error):find("[10000]", 1, true) ~= nil)
                test.is_true(tostring(res.error):find(stub_token, 1, true) == nil)
                test.is_true(tostring(res.details):find(stub_token, 1, true) == nil)
                test.is_true(tostring(res.error):find("[REDACTED]", 1, true) ~= nil)
            end)

            with_mocks(cfg, function()
                return { status_code = 302, body = "" }, nil
            end, function()
                local res, err = service.list_zones("conn-1", {})
                test.is_nil(res)
                test.not_nil(err)
                test.eq(err:kind(), errors.PERMISSION_DENIED)
            end)

            with_mocks(cfg, function()
                return { status_code = 200, url = "https://evil.example.com/client/v4/zones", body = "{}" }, nil
            end, function()
                local res, err = service.list_zones("conn-1", {})
                test.is_nil(res)
                test.not_nil(err)
                test.eq(err:kind(), errors.PERMISSION_DENIED)
            end)
        end)

        test.it("clears lifecycle rules with a PUT of an empty rules list", function()
            local cfg = { api_token = stub_token, access_mode = "read_write", account_id = ACCT_A }
            local sent = {}
            with_mocks(cfg, function(method, url, opts)
                sent[#sent + 1] = { method = method, url = url, body = opts.body }
                return cf_ok({}), nil
            end, function()
                local res, err = service.delete_r2_bucket_lifecycle("conn-1", { bucket_name = "ml-datasets", confirm = true })
                test.is_nil(err)
                test.is_true(res.deleted)
                test.eq(#sent, 1)
                test.eq(sent[1].method, "PUT")
                test.not_nil(sent[1].url:match("/r2/buckets/ml%-datasets/lifecycle$"))
                test.eq(sent[1].body, '{"rules":[]}')
            end)
        end)

        test.it("discovers accounts, zones and buckets from every result page", function()
            local cfg = { api_token = stub_token, access_mode = "read_only" }
            with_mocks(cfg, function(_method, url)
                local second = url:find("[?&]page=2") ~= nil
                if url:find("/client/v4/accounts?", 1, true) then
                    return cf_ok(
                        { { id = second and ACCT_B or ACCT_A, name = second and "Beta" or "Alpha" } },
                        { page = second and 2 or 1, per_page = 50, count = 1, total_count = 51 }
                    ), nil
                elseif url:find("/client/v4/zones", 1, true) then
                    return cf_ok(
                        { { id = second and ZONE_B or ZONE_A, name = second and "beta.example.com" or "alpha.example.com" } },
                        { page = second and 2 or 1, per_page = 50, count = 1, total_count = 51, total_pages = 2 }
                    ), nil
                elseif url:find("/accounts/" .. ACCT_A .. "/r2/buckets", 1, true) then
                    if url:find("cursor=next-page", 1, true) then
                        return cf_ok({ buckets = { { name = "alpha-second" } } }, { per_page = 1000 }), nil
                    end
                    return cf_ok({ buckets = { { name = "alpha-first" } } }, { per_page = 1000, cursor = "next-page" }), nil
                elseif url:find("/accounts/" .. ACCT_B .. "/r2/buckets", 1, true) then
                    return cf_ok({ buckets = { { name = "beta-first" } } }, { per_page = 1000 }), nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected URL: " .. url })
            end, function()
                local disc, err = service.discover_resources("conn-1", {})
                test.is_nil(err)
                test.is_true(disc.success)
                local ids = {}
                for _, r in ipairs(disc.resources) do ids[r.id] = true end
                for _, want in ipairs({ ACCT_A, ACCT_B, ZONE_A, ZONE_B, "alpha-first", "alpha-second", "beta-first" }) do
                    test.is_true(ids[want] == true, "missing " .. want)
                end
                test.eq(#disc.resources, 7)
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

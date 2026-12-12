-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local api = require("api")
local assignment = require("assignment")
local comments = require("comments")
local mutations = require("mutations")
local site = require("site")
local terms = require("terms")
local component = require("component")
local content = require("content")
local delivery = require("delivery")
local funcs = require("funcs")
local json = require("json")
local security = require("security")
local shapes = require("shapes")
local test = require("test")
local uuid = require("uuid")
local version = require("version")
local manage = require("manage")

local SECRET = uuid.v4() .. uuid.v4()
local ACTOR = "6d0f9b52-4f0e-4c41-9a43-3f1b8a2c7e15"
type RequestOptions = {body: string?}
type Options = {body: string?, url: string}
type Reply = {status_code: integer, body: string, headers: {[string]: string}?}
type Handler = (string, string, Options) -> Reply

local function fixture(handler: Handler, run: () -> ())
    local http, capacity = api._http, api._capacity
    api._capacity = {invoke = function(_, operation) return operation() end}
    api._http = {request = function(method: string, url: string, options: RequestOptions): Reply
        local path = assert(url:match("/wp%-json/wp/v2([^?]+)"), "Expected a WordPress REST path")
        if path == "/types/post" then
            return {status_code = 200, body = json.encode({slug = "post", rest_base = "posts",
                capabilities = {create_posts = SECRET}, types = {"post"}})}
        end
        return handler(method, path, {body = options.body, url = url})
    end}
    local ok, err = pcall(run)
    api._http, api._capacity = http, capacity
    if not ok then error(err) end
end

local function request()
    local service = assert(component.get_service())
    local id = uuid.v4()
    local record = service:register({component_id = id, impl_id = "kickside.wordpress.connection:wordpress_connection",
        meta = {provider = "wordpress", class = "connection"}, private_context = {
            site_url = "https://www.example.com", username = "administrator", application_password = SECRET,
        }})
    test.is_true(record.success)
    return {origin = "fixture", sink_op = "upsert", identity_key = uuid.v4(), idempotency_key = uuid.v4(),
        config = {connection_id = id}, input = {title = "Review draft", content = "<script>Text</script>"}}
end

local function define_tests()
    test.describe("WordPress delivery boundary", function()
        test.it("uses the destination supplied by Sync across delivery keys and rejects a foreign reference", function()
            local req, calls = request(), 0
            fixture(function(method: string, path: string, options: Options): Reply
                calls = calls + 1
                test.eq(method, "POST")
                test.eq(path, "/posts")
                local encoded = assert(options.body, "Expected a draft request body")
                local body, err = json.decode(encoded)
                test.is_nil(err)
                test.eq(body.content, "&lt;script&gt;Text&lt;/script&gt;")
                return {status_code = 201, body = '{"id":77,"status":"draft"}'}
            end, function()
                local first = content.draft(req)
                test.is_true(first.success, tostring(first.error and first.error.message))
                req.dest_ref, req.dest_version, req.idempotency_key = first.dest_ref, first.dest_version, uuid.v4()
                test.eq(content.draft(req).result, "noop")
                req.dest_ref.site = "https://other.example.com"
                test.eq(content.draft(req).error.code, "conflict")
                test.eq(calls, 1)
            end)
        end)

        test.it("updates the supplied destination and refuses a stale version", function()
            local req, writes = request(), 0
            local current = {id = 77, status = "draft", title = {raw = "Original"}}
            req.dest_ref = {id = 77, post_type = "post", site = "https://www.example.com", origin = req.origin,
                component_id = req.config.connection_id}
            req.dest_version = version.of(current, manage.FIELDS)
            fixture(function(method: string, path: string, _options: Options): Reply
                test.eq(path, "/posts/77")
                if method == "POST" then
                    writes = writes + 1
                    current.title.raw = "Updated"
                end
                return {status_code = 200, body = json.encode(current)}
            end, function()
                local value = content.write(req)
                test.eq(value.result, "updated")
                test.eq(value.dest_ref.id, 77)
                test.eq(content.write(req).error.code, "conflict")
                test.eq(writes, 1)
            end)
        end)

        test.it("preserves native capacity, permission and uncertain send failures", function()
            local req = request()
            for _, row in ipairs({
                {status = 429, code = "rate_limited", retriable = true, wait = 7000},
                {status = 403, code = "permission_denied", retriable = false},
                {status = 503, code = "provider_unavailable", retriable = true},
                {status = 201, code = "provider_unavailable", retriable = true},
            }) do
                fixture(function(_method: string, _path: string, _options: Options): Reply
                    return {status_code = row.status, body = '{"message":"' .. SECRET .. '"}', headers = {["Retry-After"] = "7"}}
                end, function()
                    local value = content.draft(req)
                    local failure = assert(value.error, "Expected a delivery error")
                    test.eq(failure.code, row.code)
                    test.eq(failure.retriable, row.retriable)
                    test.eq(value.retry_after_ms, row.wait)
                    test.is_true(failure.message:find(SECRET, 1, true) == nil)
                end)
            end
        end)

        test.it("dispatches each direct call once without consulting remote capability metadata", function()
            local req, writes = request(), 0
            fixture(function(method: string, path: string, _options: Options): Reply
                test.eq(method, "POST")
                test.eq(path, "/posts")
                writes = writes + 1
                return {status_code = 201, body = json.encode({id = writes, status = "draft"})}
            end, function()
                local args = {connection_id = req.config.connection_id, action = "create_draft", payload = req.input}
                test.eq(delivery.draft(args).data.id, 1)
                test.eq(delivery.draft(args).data.id, 2)
            end)
        end)

        test.it("routes Moderator trash through non-forced DELETE and never falls back when Trash is disabled", function()
            local req, deletes = request(), 0
            local comment = {id = 77, post = 1, status = "approved", content = {raw = "Keep me"}}
            local fields = "id,post,parent,author,author_name,date_gmt,content,link,status,type"
            fixture(function(method: string, path: string, options: Options): Reply
                test.eq(path, "/comments/77")
                if method == "GET" then return {status_code = 200, body = json.encode(comment)} end
                deletes = deletes + 1
                test.eq(method, "DELETE")
                test.contains(options.url, "force=false")
                test.is_nil(options.body)
                return {status_code = 501, body = '{"code":"rest_trash_not_supported"}'}
            end, function()
                local value, err = comments.moderate({id = 77, action = "trash", version = version.of(comment, fields),
                    connection_id = req.config.connection_id})
                test.is_nil(value)
                test.is_true(errors.is(err, errors.INVALID))
                test.contains(err:message(), "Trash is disabled")
                test.eq(deletes, 1)
            end)
        end)

        test.it("rejects navigation slugs and aliases in all generic writers", function()
            local req = request()
            fixture(function(method: string, path: string, _options: Options): Reply
                test.eq(method, "GET")
                test.eq(path, "/types/catalog_alias")
                return {status_code = 200, body = '{"slug":"catalog_alias","rest_base":"navigation"}'}
            end, function()
                local id = req.config.connection_id
                local _, term_err = terms.create({connection_id = id, taxonomy = "nav_menu", name = "Blocked"})
                test.is_true(errors.is(term_err, errors.PERMISSION_DENIED))
                local _, alias_err = mutations.publish({connection_id = id, post_type = "catalog_alias", id = 77,
                    action = "update", payload = {title = "Blocked"}, version = "fixture"})
                test.is_true(errors.is(alias_err, errors.PERMISSION_DENIED))
                req.input.post_type = "wp_navigation"
                test.eq(content.write(req).error.code, "permission_denied")
            end)
        end)

        test.it("includes the selected term field in the version for custom assignments", function()
            local req = request()
            local row = {id = 77, status = "draft", topics = {2}}
            local id = req.config.connection_id
            fixture(function(method: string, path: string, _options: Options): Reply
                test.eq(method, "GET")
                if path == "/users/me" then return {status_code = 200, body = '{"id":1}'} end
                if path == "/taxonomies/topic" then
                    return {status_code = 200, body = '{"slug":"topic","rest_base":"topics","types":["post"]}'}
                end
                test.eq(path, "/posts/77")
                return {status_code = 200, body = json.encode(row)}
            end, function()
                local read = manage.read({id = 77, action = "get", edit_context = true, taxonomy = "topic", connection_id = id})
                row.topics = {3}
                local value, err = assignment.assign({id = 77, taxonomy = "topic", version = read.data.version,
                    terms = {1}, connection_id = id})
                test.is_nil(value)
                test.is_true(errors.is(err, errors.CONFLICT), tostring(err))
            end)
        end)

        test.it("uses the menu fields it can overwrite in the stale-read check", function()
            local req = request()
            local row = {id = 77, name = "Menu", auto_add = false}
            local id = req.config.connection_id
            fixture(function(method: string, path: string, _options: Options): Reply
                test.eq(method, "GET")
                if path == "/users/me" then return {status_code = 200, body = '{"id":1}'} end
                test.eq(path, "/menus/77")
                return {status_code = 200, body = json.encode(row)}
            end, function()
                local read = site.read({id = 77, action = "menus", edit_context = true, connection_id = id})
                row.auto_add = true
                local value, err = site.navigation({id = 77, collection = "menus", action = "update",
                    connection_id = id, version = read.data.version, payload = {auto_add = false}})
                test.is_nil(value)
                test.is_true(errors.is(err, errors.CONFLICT), tostring(err))
            end)
        end)

        test.it("ignores a workflow component context when the tool has its own connection", function()
            local req = request()
            local caller = assert(funcs.new():with_context({component_id = uuid.v4()}))
            local value, err = caller:call("app.suites:call_delivery_tool", {
                connection_id = req.config.connection_id, action = "create_draft", payload = req.input,
            })
            test.is_nil(err)
            test.eq(value.data.id, 79)
        end)

        test.it("enforces the declared tool grant for each member scope with the same administrator connection", function()
            local req = request()
            local actor = assert(security.new_actor(ACTOR, {}))
            local member = assert(security.policy("kickside.wordpress.security:module_access"))
            local cases = {
                reader = {allowed = "read_tool", denied = {"write_tool", "publish_tool", "settings_update", "user_read", "site_admin_read"}},
                editor = {allowed = "write_tool", denied = {"publish_tool", "content_lifecycle", "content_delete", "navigation_manage", "user_create"}},
                publisher = {allowed = "publish_tool", denied = {"content_delete", "navigation_manage", "plugin_manage"}},
                moderator = {allowed = "comment_moderate", denied = {"comment_delete", "write_tool", "content_lifecycle", "settings_update"}},
                administrator = {allowed = "settings_update", denied = {"write_tool", "publish_tool", "comment_moderate"}},
            }
            for trait, case in pairs(cases) do
                local policy = assert(security.policy("kickside.wordpress.security:" .. trait .. "_tools"))
                local scope = assert(security.new_scope({member, policy, assert(security.policy("app:member_component_runtime"))}))
                local caller = funcs.new():with_actor(actor):with_scope(scope)
                for _, tool in ipairs(case.denied) do
                    local value, err = caller:call("app:member_call", {target = "kickside.wordpress.traits:" .. tool, args = req.config})
                    test.is_nil(value, trait .. " called " .. tool)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED), tostring(err))
                end
                test.eq(scope:evaluate(actor, "funcs.call", "kickside.wordpress.traits:" .. case.allowed), "allow")
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {
    run = function(options) return run_cases(options) end,
    call_tool = function(args: shapes.ContentMutation)
        local value, err
        fixture(function(method: string, path: string, _options: Options): Reply
            test.eq(method, "POST")
            test.eq(path, "/posts")
            return {status_code = 201, body = '{"id":79,"status":"draft"}'}
        end, function()
            value, err = delivery.draft(args)
        end)
        return value, err
    end,
}

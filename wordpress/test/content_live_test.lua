-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local contract = require("contract")
local env = require("env")
local funcs = require("funcs")
local json = require("json")
local test = require("test")
local uuid = require("uuid")

local BINDING = "kickside.wordpress.connection:wordpress_connection"
local SITE = "http://127.0.0.1:18497"

local function scrub(value: any, password: string)
    local encoded = json.encode(value)
    test.is_false(type(encoded) == "string" and encoded:find(password, 1, true) ~= nil)
end

local function new_connection(username: string, password: string): string
    test.is_true(type(password) == "string" and password ~= "", "Live fixture credential unavailable")
    local service = assert(component.get_service())
    local id = uuid.v4()
    local registered = service:register({component_id = id, impl_id = BINDING, meta = {class = "connection", provider = "wordpress"},
        private_context = {site_url = SITE, username = username, application_password = password}})
    scrub(registered, password)
    test.is_true(registered.success)
    return id
end

local function tool(id: string, password: string, name: string, args: any): any
    local caller = assert(funcs.new():with_context({connection_id = id}))
    local value, err = caller:call("kickside.wordpress.traits:" .. name, args)
    test.is_nil(err, tostring(err))
    scrub(value, password)
    return value
end

local function accepted(value: any): any
    test.is_true(value and value.success == true, tostring(value and value.error))
    return value.data or value
end

local function roles(): {any}
    return {
        {name = "ks-admin", role = "administrator", password = env.get("app:content_live_admin_password"), privileged = true},
        {name = "ks-author", role = "author", password = env.get("app:content_live_author_password"), privileged = false},
    }
end

local function define_tests()
    test.describe("stock WordPress provider contracts", function()
        for _, fixture in ipairs(roles()) do
            test.it(fixture.role .. " connects and discovers its actual capabilities", function()
                test.eq(env.get("app:content_live_url"), SITE)
                local id = new_connection(fixture.name, fixture.password)
                local connection = assert(component.open(id, component.ACCESS.READ, "kickside.connection:connection"))
                local checked = accepted(connection:test_connection({}))
                test.eq(checked.account.roles[1], fixture.role)
                test.is_true(checked.account.capabilities.publish_posts)
                test.eq(checked.account.capabilities.manage_options == true, fixture.privileged)
                local root = accepted(connection:discover_resources({}))
                scrub(root, fixture.password)
                test.eq(root.resources[1].metadata.account.roles[1], fixture.role)
                local drill = accepted(connection:discover_resources({parent_id = root.resources[1].id}))
                test.is_true(#drill.resources > 2)
            end)

            test.it(fixture.role .. " exercises content, media, comments, terms, users and site reads", function()
                local id = new_connection(fixture.name, fixture.password)
                local function call(name: string, args: any): any
                    return tool(id, fixture.password, name, args)
                end
                local posts = accepted(call("content_read", {action = "list", search = "KickSide Seed Public"}))
                test.is_true(#posts >= 1)
                local post_id = posts[1].id
                local item = accepted(call("content_read", {action = "get", id = post_id}))
                test.contains(item.content.rendered, "KickSide source body")
                accepted(call("read_tool", {action = "get_post", id = post_id}))
                accepted(call("content_read", {action = "list", post_type = "page"}))
                accepted(call("term_read", {action = "list", taxonomy = "category"}))
                accepted(call("media_read", {action = "list"}))
                accepted(call("comment_read", {action = "list"}))
                local me = accepted(call("user_read", {action = "me"}))
                test.eq(me.roles[1], fixture.role)
                test.is_nil(me.email)
                accepted(call("user_read", {action = "list"}))
                for _, action in ipairs({"info", "types", "statuses", "taxonomies", "menus", "menu_items", "navigation", "themes", "search"}) do
                    accepted(call("site_read", {action = action, search = "KickSide"}))
                end
                for _, action in ipairs({"settings", "plugins", "health"}) do
                    local result = call("site_read", {action = action})
                    test.eq(result.success, fixture.privileged)
                end
            end)

            test.it(fixture.role .. " creates one draft and one published item, refuses changed input, and enforces capabilities", function()
                local id = new_connection(fixture.name, fixture.password)
                local function call(name: string, args: any): any
                    return tool(id, fixture.password, name, args)
                end
                local key = uuid.v4()
                local proposal = {action = "create_draft", proposal_id = key, idempotency_key = key,
                    payload = {title = "KickSide draft " .. key, content = "<strong>escaped</strong>"}}
                local draft = accepted(call("write_tool", proposal))
                test.eq(draft.status, "draft")
                test.contains(draft.edit_link, "/wp-admin/post.php?post=")
                local replay = call("write_tool", proposal)
                test.is_true(replay.replayed)
                test.eq(accepted(replay).id, draft.id)
                proposal.payload.content = "Changed input"
                test.is_false(call("write_tool", proposal).success)
                test.is_false(call("write_tool", {action = "update_draft", id = draft.id, payload = {title = "Unsafe"}}).success)
                local published = accepted(call("publish_tool", {action = "publish", proposal_id = key, idempotency_key = key,
                    payload = {title = "KickSide published " .. key, content = "Reviewed article"}}))
                test.eq(published.status, "publish")
                test.is_true(type(published.url) == "string")
                local page = call("write_tool", {action = "create_draft", proposal_id = uuid.v4(), idempotency_key = uuid.v4(),
                    payload = {post_type = "page", title = "KickSide capability page " .. key, content = "Draft page"}})
                test.eq(page.success, fixture.privileged)
                if not fixture.privileged then test.contains(page.error, "edit_pages") end
                local term = call("term_create", {name = "KickSide term " .. key, idempotency_key = key})
                test.eq(term.success, fixture.privileged)
                if not fixture.privileged then test.contains(term.error, "manage_categories") end
                local new_user = call("user_create", {username = "wp-" .. key, email = key .. "@example.test", idempotency_key = key})
                test.eq(new_user.success, fixture.privileged)
                if fixture.privileged then
                    test.is_nil(new_user.data.email)
                    local user = accepted(call("user_read", {action = "get", id = new_user.data.id}))
                    accepted(call("user_delete", {id = new_user.data.id, reassign_user_id = 1, idempotency_key = key, version = user.version}))
                else
                    test.contains(new_user.error, "create_users")
                end
            end)

            test.it(fixture.role .. " uses real pull, attachment fetch and verify, reconcile and draft sink contracts", function()
                local id = new_connection(fixture.name, fixture.password)
                local pullable = assert(contract.get("kickside.data:pullable"))
                local posts = assert(pullable:with_context({component_id = id}):open("kickside.wordpress.source:posts_source"))
                local cursor, match, more
                for _ = 1, 50 do
                    local page = accepted(posts:pull({config = {connection_id = id}, limit = 2, cursor = cursor}))
                    more, cursor = page.has_more, page.next_cursor
                    for _, item in ipairs(page.items) do
                        if item.payload and item.payload.title == "KickSide Seed Public" then match = item end
                    end
                    if match and not more then break end
                end
                test.not_nil(match)
                test.is_false(more)
                local ref = match.payload.attachment
                local attachment = assert(funcs.call("kickside.wordpress.source:fetch_content", {component_id = id, ref = ref.ref}))
                test.contains(attachment.bytes, "KickSide source body")
                local verified = assert(funcs.call("kickside.wordpress.source:verify_content", {component_id = id, ref = ref.ref}))
                test.is_true(verified.current)
                local writable = assert(contract.get("kickside.data:writable"))
                local writer = assert(writable:with_context({component_id = id}):open("kickside.wordpress.sink:draft_sink"))
                local key = uuid.v4()
                local write = {origin = "fixture", sink_op = "upsert", identity_key = key, idempotency_key = key,
                    input = {title = "KickSide sink " .. key, content = "Approved draft"}}
                local draft = accepted(writer:write(write))
                test.eq(draft.dest_ref.status, "draft")
                local replay = accepted(writer:write(write))
                test.eq(replay.result, "noop")
                test.eq(replay.dest_ref.id, draft.dest_ref.id)
            end)
            test.it(fixture.role .. " upserts existing content, assigns terms and refuses a stale version", function()
                local id = new_connection(fixture.name, fixture.password)
                local writable = assert(contract.get("kickside.data:writable")):with_context({component_id = id})
                local content = assert(writable:open("kickside.wordpress.sink:content_sink"))
                local assign = assert(writable:open("kickside.wordpress.sink:assign_terms_sink"))
                local key = uuid.v4()
                local req = {origin = "fixture-upsert", sink_op = "upsert", identity_key = key, idempotency_key = key,
                    input = {title = "KickSide versioned " .. key, content = "First version"}}
                local created = accepted(content:write(req))
                test.eq(created.result, "created")
                req.idempotency_key = uuid.v4()
                local same = accepted(content:write(req))
                test.eq(same.result, "noop")
                test.eq(same.dest_ref.id, created.dest_ref.id)
                req.idempotency_key, req.dest_ref, req.dest_version = uuid.v4(), created.dest_ref, created.dest_version
                req.input = {content = "Updated version", status = "pending"}
                local updated = accepted(content:write(req))
                test.eq(updated.result, "updated")
                test.eq(updated.dest_ref.id, created.dest_ref.id)
                test.eq(updated.dest_ref.status, "pending")
                req.idempotency_key, req.input = uuid.v4(), {content = "This stale write must not apply"}
                local refused = content:write(req)
                test.is_false(refused.success)
                test.eq(refused.error.code, "conflict")
                local assigned = accepted(assign:write({origin = "fixture-terms", sink_op = "upsert", identity_key = key,
                    idempotency_key = key, input = {id = updated.dest_ref.id, taxonomy = "category", terms = {1},
                        version = updated.dest_version}}))
                test.eq(assigned.result, "updated")
                local checked = accepted(tool(id, fixture.password, "content_read",
                    {action = "get", id = updated.dest_ref.id, edit_context = true}))
                test.eq(checked.categories[1], 1)
                test.eq(checked.content.raw, "Updated version")
                local scheduled = accepted(tool(id, fixture.password, "content_lifecycle", {
                    id = checked.id, version = checked.version, idempotency_key = uuid.v4(),
                    action = "status", status = "future", date_gmt = "2032-12-11T15:00:00Z",
                }))
                test.eq(scheduled.status, "future")
                local published = accepted(tool(id, fixture.password, "content_lifecycle", {
                    id = checked.id, version = scheduled.version, idempotency_key = uuid.v4(),
                    action = "status", status = "publish",
                }))
                test.eq(published.status, "publish")
            end)
        end

        test.it("refuses a revoked application password", function()
            local password = env.get("app:content_live_revoked_password")
            local id = new_connection("ks-author", password)
            local handle = assert(component.open(id, component.ACCESS.READ, "kickside.connection:connection"))
            local value, denied = handle:test_connection({})
            test.is_true(denied ~= nil or value.success == false)
            scrub(value, password)
            test.is_false(tostring(denied):find(password, 1, true) ~= nil)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {run = function(options) return run_cases(options) end}

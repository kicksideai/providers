-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local env = require("env")
local funcs = require("funcs")
local uuid = require("uuid")
local component = require("component")

-- Live verification against a disposable local WordPress. It registers a real
-- connection component, then drives the connection contract and both agent
-- tools through funcs, exactly as an agent would.
local function define_tests()
    test.describe("WordPress live connection and tools", function()
        test.it("reads posts and saves drafts through a real WordPress, and cannot publish", function()
            local site_url = env.get("KICKSIDE_WORDPRESS_DEMO_URL")
            local username = env.get("KICKSIDE_WORDPRESS_DEMO_USERNAME")
            local password = env.get("KICKSIDE_WORDPRESS_DEMO_APP_PASSWORD")
            local post_id_raw = env.get("KICKSIDE_WORDPRESS_DEMO_POST_ID")
            local post_id = tonumber(post_id_raw)
            test.is_true(type(password) == "string" and password ~= "", "Set the demo application password")
            test.is_true(type(site_url) == "string" and (site_url:match("^http://127%.0%.0%.1:%d+$") or site_url:match("^http://localhost:%d+$")) ~= nil,
                "Live tests target an isolated loopback WordPress only")

            local service, service_err = component.get_service()
            test.is_nil(service_err)
            if not service then error("component service is unavailable") end
            local id = uuid.v4()
            local registered, register_err = service:register({ component_id = id, impl_id = "kickside.wordpress.connection:wordpress_connection",
                meta = { class = "connection", provider = "wordpress", title = "Disposable WordPress verification" },
                private_context = { site_url = site_url, username = username, application_password = password } })
            test.is_nil(register_err, tostring(register_err)); test.is_true(registered.success, registered.error)

            local with_component = funcs.new():with_context({ component_id = id })
            local tested, test_err = with_component:call("kickside.wordpress.connection:test_connection", {})
            test.is_nil(test_err, tostring(test_err)); test.is_true(tested.success, tested.error)
            local discovered = with_component:call("kickside.wordpress.connection:discover_resources", {})
            test.is_true(discovered.success, discovered.error)
            local types_seen = {}
            for _, row in ipairs(discovered.resources) do types_seen[row.id] = true end
            test.is_true(types_seen.post and types_seen.page, "post and page types are discovered")

            local exec = funcs.new():with_context({ connection_id = id })
            local function call(tool: string, args: any): any
                local value, err = exec:call("kickside.wordpress.traits:" .. tool, args)
                test.is_nil(err, tostring(err))
                return value
            end

            local me = call("read_tool", { action = "viewer" })
            test.is_true(me.success, me.error); test.eq(me.data.slug, username); test.eq(me.data.roles[1], "contributor")
            local listed = call("read_tool", { action = "list_posts", search = "Ingestion" })
            test.is_true(listed.success, listed.error); test.eq(listed.data[1].id, post_id)
            local post = call("read_tool", { action = "get_post", id = post_id })
            test.is_true(post.success, post.error)
            test.contains(post.data.content, "Back offices read thousands of documents.")
            test.is_true(post.data.word_count > 5)
            local by_slug = call("read_tool", { action = "get_post", slug = "document-ingestion" })
            test.eq(by_slug.data.id, post_id)
            test.is_true(#call("read_tool", { action = "list_categories" }).data >= 1)

            local suffix = uuid.v4()
            local draft = call("write_tool", { action = "create_draft", payload = { title = "Live draft " .. suffix, content = "<p>Draft body.</p>", refreshes_post_id = post_id } })
            test.is_true(draft.success, draft.error); test.eq(draft.data.status, "draft")
            test.contains(draft.data.edit_link, "/wp-admin/post.php?post=")
            local updated = call("write_tool", { action = "update_draft", id = draft.data.id, payload = { content = "<p>Second version.</p>" } })
            test.is_true(updated.success, updated.error); test.eq(updated.data.status, "draft")
            local read_back = call("read_tool", { action = "get_post", id = draft.data.id })
            test.is_true(read_back.success, read_back.error); test.contains(read_back.data.content, "Second version.")
            local drafts = call("read_tool", { action = "list_posts", status = "draft", search = suffix })
            test.is_true(drafts.success, drafts.error)

            local refused = call("write_tool", { action = "update_draft", id = post_id, payload = { title = "Hijack" } })
            -- A Contributor is stopped by WordPress itself (403 on the edit read);
            -- an Editor is stopped by the tool because the post is not a draft.
            test.is_false(refused.success)
            local smuggled = call("write_tool", { action = "create_draft", payload = { title = "x", content = "y", status = "publish" } })
            test.is_false(smuggled.success)
            local still = call("read_tool", { action = "get_post", id = post_id })
            test.eq(still.data.title, "Document Ingestion for Back-Office Teams")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

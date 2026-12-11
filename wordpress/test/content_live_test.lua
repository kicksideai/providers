-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local component = require("component")
local env = require("env")
local funcs = require("funcs")
local json = require("json")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local ACTOR = "6d0f9b52-4f0e-4c41-9a43-3f1b8a2c7e15"
local BINDING = "kickside.wordpress.connection:wordpress_connection"
local PREFIX = "kickside.wordpress."
local RUNTIME_REQUIRED = "http_client.request_no_redirect"

local TOOLS = {
    reader = {
        read_tool = {action = "get_post", id = 1}, content_read = {action = "list"},
        term_read = {action = "list"}, media_read = {action = "list"},
        comment_read = {action = "list"}, site_read = {action = "info"},
    },
    editor = {
        write_tool = {action = "create_draft", payload = {title = "Final matrix", content = "Draft"}},
        content_edit = {action = "update", id = 1, version = "fixture", payload = {title = "Final matrix"}},
        term_create = {name = "Final matrix"}, term_update = {id = 1, version = "fixture", name = "Final matrix"},
        term_assign = {id = 1, version = "fixture", taxonomy = "category", terms = {1}},
        media_upload = {url = "https://example.com/image.png"},
        media_update = {id = 1, version = "fixture", alt_text = "Final matrix"},
    },
    publisher = {
        publish_tool = {action = "publish", payload = {title = "Final matrix", content = "Publish"}},
        content_lifecycle = {action = "status", id = 1, version = "fixture", status = "publish"},
    },
    moderator = {
        comment_reply = {post_id = 1, comment_id = 1, content = "Final matrix"},
        comment_moderate = {id = 1, version = "fixture", action = "trash"},
    },
    administrator = {
        user_read = {action = "list"}, site_admin_read = {action = "settings"},
        user_create = {username = "ks-final-matrix", email = "ks-final-matrix@example.test"},
        user_delete = {id = 2, reassign_user_id = 1, version = "fixture"},
        user_update = {id = 2, version = "fixture", name = "Final matrix"},
        settings_update = {version = "fixture", settings = {description = "Final matrix"}},
        plugin_manage = {action = "install", plugin = "hello-dolly"},
        navigation_manage = {action = "create", collection = "menus", payload = {name = "Final matrix"}},
        content_delete = {id = 1, version = "fixture"}, term_delete = {id = 1, version = "fixture"},
        media_delete = {id = 1, version = "fixture"}, comment_delete = {id = 1, version = "fixture"},
    },
}

local function new_connection(username: string, password: string): string
    test.is_true(type(password) == "string" and password ~= "", "Live fixture credential unavailable")
    local service = assert(component.get_service())
    local id = uuid.v4()
    local registered = service:register({component_id = id, impl_id = BINDING, meta = {class = "connection", provider = "wordpress"},
        private_context = {site_url = env.get("app:content_live_url"), username = username, application_password = password}})
    test.is_true(registered.success)
    test.is_nil(json.encode(registered):find(password, 1, true))
    return id
end

local function member(id: string, trait: string)
    local policies = {assert(security.policy(PREFIX .. "security:module_access")),
        assert(security.policy(PREFIX .. "security:" .. trait .. "_tools")),
        assert(security.policy("kickside.component.security:module_access")),
        assert(security.policy("kickside.component.security:module_runtime")),
        assert(security.policy("app:member_component_runtime")),
        assert(security.policy("app:member_component_query"))}
    local caller = funcs.new():with_actor(security.new_actor(ACTOR, {})):with_scope(security.new_scope(policies))
        :with_context({connection_id = id, component_id = id})
    return function(target: string, args: unknown)
        return caller:call("app:member_call", {target = target, args = args})
    end
end

local function closed(value: unknown, err: error?, label: string, password: string)
    local message = tostring(err)
    if type(value) == "table" and type(value.error) == "table" then message = value.error.message end
    test.contains(message, RUNTIME_REQUIRED, label .. " — " .. message)
    test.is_nil(message:find(password, 1, true))
end

local function define_tests()
    test.describe("WordPress on the released Wippy runtime", function()
        for _, fixture in ipairs({{user = "ks-admin", role = "Administrator"}, {user = "ks-author", role = "Author"}}) do
            local password = env.get("app:content_live_" .. fixture.user:sub(4) .. "_password")
            test.it(fixture.role .. " connection, 29 tools, six pulls, six key scans, attachment and four writes fail closed", function()
                local id = new_connection(fixture.user, password)
                local base = member(id, "reader")
                for _, name in ipairs({"test_connection", "discover_resources"}) do
                    local value, err = base(PREFIX .. "connection:" .. name, {})
                    closed(value, err, name, password)
                end
                for trait, tools in pairs(TOOLS) do
                    local caller = member(id, trait)
                    for tool, args in pairs(tools) do
                        local value, err = caller(PREFIX .. "traits:" .. tool, args)
                        closed(value, err, tool, password)
                    end
                end
                local req = {component_id = id, config = {connection_id = id, taxonomy = "category", post_type = "fixture"}, limit = 2}
                for _, source in ipairs({"posts", "pages", "media", "comments", "terms", "custom_posts"}) do
                    for _, name in ipairs({"pull_" .. source, source .. "_keys"}) do
                        local value, err = base(PREFIX .. "source:" .. name, req)
                        closed(value, err, name, password)
                    end
                end
                for _, name in ipairs({"fetch_content", "verify_content"}) do
                    local value, err = base(PREFIX .. "source:" .. name, {component_id = id,
                        ref = {id = 1, kind = "post", site = env.get("app:content_live_url"), version = "fixture"}})
                    closed(value, err, name, password)
                end
                for sink, input in pairs({
                    draft = {title = "Final matrix", content = "Draft"}, content = {title = "Final matrix", content = "Content"},
                    media = {url = "https://example.com/image.png"}, assign_terms = {id = 1, taxonomy = "category", terms = {1}, version = "fixture"},
                }) do
                    local value, err = member(id, "editor")(PREFIX .. "sink:" .. sink .. "_write", {
                        config = {connection_id = id}, origin = "released-runtime", sink_op = "upsert", input = input,
                    })
                    closed(value, err, sink, password)
                end
            end)
        end
        test.it("rejects Editor and Publisher navigation targets and keeps permanent comment deletion outside Moderator scope", function()
            local password = env.get("app:content_live_admin_password")
            local id = new_connection("ks-admin", password)
            local edit = member(id, "editor")
            local publish = member(id, "publisher")
            local moderate = member(id, "moderator")
            for _, attack in ipairs({
                {edit, "term_create", {taxonomy = "nav_menu", name = "Final matrix"}},
                {edit, "term_update", {taxonomy = "nav_menu", id = 1, version = "fixture", name = "Final matrix"}},
                {edit, "content_edit", {post_type = "nav_menu_item", id = 1, version = "fixture", action = "update"}},
                {publish, "content_lifecycle", {post_type = "wp_navigation", id = 1, version = "fixture", action = "trash"}},
                {moderate, "comment_delete", {id = 1, version = "fixture"}},
            }) do
                local value, err = attack[1](PREFIX .. "traits:" .. attack[2], attack[3])
                test.is_nil(value)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED), tostring(err))
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return {run = function(options) return run_cases(options) end}

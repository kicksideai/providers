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

local function new_connection(username: string, password: string): string
    test.is_true(type(password) == "string" and password ~= "", "Live fixture credential unavailable")
    local service = assert(component.get_service())
    local id = uuid.v4()
    local registered = service:register({component_id = id, impl_id = BINDING, meta = {class = "connection", provider = "wordpress"},
        private_context = {site_url = env.get("app:content_live_url"), username = username, application_password = password}})
    test.is_true(registered.success)
    test.is_true(json.encode(registered):find(password, 1, true) == nil)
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

local function define_tests()
    test.describe("WordPress live tool boundaries", function()
        test.it("rejects Editor and Publisher navigation targets and keeps permanent comment deletion outside Moderator scope", function()
            local password = assert(env.get("app:content_live_admin_password"), "Live fixture credential unavailable")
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

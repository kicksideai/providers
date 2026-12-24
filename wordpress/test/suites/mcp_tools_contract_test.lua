-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")
local json = require("json")
local registry = require("registry")
local security = require("security")
local test = require("test")
local uuid = require("uuid")

local NS = "kickside.wordpress.traits:"
local UNTESTED_TOOLS = {
    { name = "term_read", write = false, args = { action = "list" } },
    { name = "media_read", write = false, args = { action = "list" } },
    { name = "comment_read", write = false, args = { action = "list" } },
    { name = "site_read", write = false, args = { action = "info" } },
    { name = "media_upload", write = true, args = { url = "https://example.com/a.png" } },
    { name = "term_assign", write = true, args = { id = 1, version = "v1", taxonomy = "category", terms = { 1 } } },
    { name = "media_update", write = true, args = { id = 1, version = "v1", alt_text = "alt" } },
    { name = "comment_reply", write = true, args = { post_id = 1, comment_id = 2, content = "reply" } },
    { name = "user_delete", write = true, args = { id = 2, reassign_user_id = 1, version = "v1" } },
    { name = "term_delete", write = true, args = { id = 1, version = "v1", taxonomy = "category" } },
    { name = "media_delete", write = true, args = { id = 1, version = "v1" } },
    { name = "user_update", write = true, args = { id = 2, version = "v1", role = "editor" } },
}

local function has_item(list: any, expected: string): boolean
    for _, item in ipairs(list or {}) do
        if item == expected then return true end
    end
    return false
end

local function scope(): any
    return assert(security.new_scope({ assert(security.policy("app:content_live_policy")) }))
end

local function actor(prefix: string): any
    return assert(security.new_actor(prefix .. "-" .. uuid.v7(), {}))
end

local function define_tests()
    test.describe("WordPress MCP tools contract and negative auth", function()
        test.it("publishes closed schemas, scopes, approval flags, and outbound security policies for all 12 tools", function()
            for _, spec in ipairs(UNTESTED_TOOLS) do
                local id = NS .. spec.name
                local entry = assert(registry.get(id), id)
                test.eq(entry.meta.type, "tool", id)
                test.is_true(entry.meta.public, id)

                local input_schema, ierr = json.decode(tostring(entry.meta.input_schema or ""))
                test.is_nil(ierr, id)
                test.eq(input_schema.type, "object", id)
                test.is_false(input_schema.additionalProperties, id)

                local output_schema, oerr = json.decode(tostring(entry.meta.output_schema or ""))
                test.is_nil(oerr, id)
                test.eq(output_schema.type, "object", id)
                test.is_false(output_schema.additionalProperties, id)

                test.is_true(has_item(entry.meta.mcp.required_scopes, "state.read"), id)
                if spec.write then
                    test.is_true(has_item(entry.meta.mcp.required_scopes, "state.write"), id)
                    test.is_true(type(entry.meta.approval) == "table" and entry.meta.approval.required == true, id)
                else
                    test.is_false(has_item(entry.meta.mcp.required_scopes, "state.write"), id)
                end

                local policies = entry.data.security.policies
                test.is_true(has_item(policies, "kickside.wordpress.security:secret_context_dispatch"), id)
                test.is_true(has_item(policies, "kickside.wordpress.security:secret_context_read"), id)
                test.is_true(has_item(policies, "kickside.wordpress.security:deny_private_http"), id)
                test.is_true(has_item(policies, "kickside.wordpress.security:deny_plain_http"), id)
            end
        end)

        test.it("fails closed when any of the 12 tools is called without a connection or actor", function()
            local user = actor("wp-neg")
            local missing_conn = uuid.v4()
            for _, spec in ipairs(UNTESTED_TOOLS) do
                local id = NS .. spec.name
                local anon_out, anon_err = funcs.new():with_context({ connection_id = missing_conn }):call(id, spec.args)
                test.is_true(anon_err ~= nil or (type(anon_out) == "table" and anon_out.success == false), id .. " anon")

                local no_conn_out, no_conn_err = funcs.new():with_actor(user):with_scope(scope()):call(id, spec.args)
                test.is_true(no_conn_err ~= nil or (type(no_conn_out) == "table" and no_conn_out.success == false), id .. " no_conn")

                local bad_out, bad_err = funcs.new():with_actor(user):with_scope(scope())
                    :with_context({ connection_id = missing_conn }):call(id, spec.args)
                test.is_true(bad_err ~= nil or (type(bad_out) == "table" and bad_out.success == false), id .. " missing_conn")
            end
        end)
    end)
end

return { run = test.run_cases(define_tests) }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local contract = require("contract")
local security = require("security")
local registry = require("registry")
local sql = require("sql")
local uuid = require("uuid")

local OWNER = "tool-owner-" .. uuid.v4()
local READ, READ_WRITE = 1, 3
local created: { string } = {}

local function service(): any
    local def = assert(contract.get("kickside.component:component_service"))
    return assert(def:with_actor(security.new_actor(OWNER, {}))
        :with_scope(security.new_scope({assert(security.policy("app:user"))})):open())
end

local function connection(): string
    local result = service():register({impl_id = "kickside.slack.connection:slack_connection",
        meta = {class = "connection", provider = "slack"},
        private_context = {bot_token = "transport-secret-sentinel", app_token = "app-secret-sentinel"}})
    test.is_true(result.success, tostring(result.error))
    created[#created + 1] = result.component_id
    return result.component_id
end

local function share(id: string, member: string, access_mask: integer)
    local result = service():grant_subtree({root_component_id = id, access_mask = access_mask,
        subject = {subject_id = member, subject_type = "user"}})
    test.is_true(result.success, tostring(result.error))
end

local function withdraw(id: string, member: string)
    local result = service():revoke_subtree({root_component_id = id,
        subject = {subject_id = member, subject_type = "user"}})
    test.is_true(result.success, tostring(result.error))
end

-- Opens both tools as the member, under the policies the tool entries declare.
local function tools(member: string, connection_id: string?): any
    local policies = {assert(security.policy("app.suites:tool_access_calls")),
        assert(security.policy("app.suites:secret_transport_storage")),
        assert(security.policy("kickside.component.security:module_runtime")),
        assert(security.policy("kickside.component.security:module_access")),
        assert(security.policy("kickside.slack.security:module_access")),
        assert(security.policy("kickside.slack.security:module_runtime"))}
    local entry = assert(registry.get("kickside.slack.traits:slack_write"))
    for _, id in ipairs(entry.data.security.policies) do
        policies[#policies + 1] = assert(security.policy(id))
    end
    local def = assert(contract.get("app.suites:tool_access_contract"))
    return assert(def:with_actor(security.new_actor(member, {}))
        :with_scope(security.new_scope(policies))
        :open("app.suites:tool_access_binding", {connection_id = connection_id}))
end

local function read(member: string, connection_id: string?): (any, any)
    return tools(member, connection_id):read({action = "get_channel", channel_id = "room"})
end

local function write(member: string, connection_id: string?): (any, any)
    return tools(member, connection_id):write({action = "send_message", channel_id = "room", content = "hello"})
end

local function refused(kind: any, result: any, err: any)
    test.is_nil(result)
    test.is_true(errors.is(err, kind), tostring(err))
end

return {run = test.run_cases(function()
    test.describe("Slack connections follow the sharing rights", function()
        test.after_each(function()
            local db = assert(sql.get("app:db"))
            for _, id in ipairs(created) do
                test.is_nil(select(2, db:execute("DELETE FROM kickside_job WHERE owner_kind='component' AND owner_id=$1", {id})))
                test.is_nil(select(2, db:execute("DELETE FROM kickside_components WHERE component_id=$1", {id})))
            end
            test.is_nil(select(2, db:release()))
            created = {}
        end)

        test.it("serves the owner", function()
            local id = connection()
            local seen, read_err = read(OWNER, id)
            test.is_nil(read_err)
            test.eq(seen.channel.connection, id)
            local sent, write_err = write(OWNER, id)
            test.is_nil(write_err)
            test.eq(sent.message.connection, id)
        end)

        test.it("refuses a member the selected connection is not shared with", function()
            local id = connection()
            local member = "member-" .. uuid.v4()
            refused(errors.PERMISSION_DENIED, read(member, id))
            refused(errors.PERMISSION_DENIED, write(member, id))
        end)

        test.it("serves a member while the connection is shared", function()
            local id = connection()
            local member = "member-" .. uuid.v4()
            share(id, member, READ_WRITE)
            test.eq(read(member, id).channel.connection, id)
            test.eq(write(member, id).message.connection, id)
            withdraw(id, member)
            refused(errors.PERMISSION_DENIED, read(member, id))
            refused(errors.PERMISSION_DENIED, write(member, id))
        end)

        test.it("serves only reading to a member with read access", function()
            local id = connection()
            local member = "member-" .. uuid.v4()
            share(id, member, READ)
            test.eq(read(member, id).channel.connection, id)
            refused(errors.PERMISSION_DENIED, write(member, id))
            test.eq(read(member).channel.connection, id)
            refused(errors.INVALID, write(member))
        end)

        test.it("asks for a selection when the member can use no connection", function()
            connection()
            local member = "member-" .. uuid.v4()
            refused(errors.INVALID, read(member))
            refused(errors.INVALID, write(member))
        end)

        test.it("defaults to the only connection the member can use", function()
            connection()
            local id = connection()
            local member = "member-" .. uuid.v4()
            share(id, member, READ_WRITE)
            test.eq(read(member).channel.connection, id)
            test.eq(write(member).message.connection, id)
        end)

        test.it("asks for a selection between several usable connections", function()
            local member = "member-" .. uuid.v4()
            share(connection(), member, READ_WRITE)
            share(connection(), member, READ_WRITE)
            refused(errors.INVALID, read(member))
            refused(errors.INVALID, write(member))
        end)
    end)
end)}

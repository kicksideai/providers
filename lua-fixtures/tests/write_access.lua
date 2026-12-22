-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local funcs = require("funcs")
local security = require("security")
local contract = require("contract")
local sql = require("sql")
local uuid = require("uuid")
local M = {}

local READ, READ_WRITE = 1, 3

-- Runs one tool or sink over the module's own connection resolver. operations
-- lists { module, function names } pairs answered here instead of the service;
-- used records the connection each of them receives.
function M.probe(operations: any, tools: any, connection_of: any?): any
    return function(request: any): any
        local used: { string } = {}
        for _, group in ipairs(operations) do
            for _, name in ipairs(group[2]) do
                group[1][name] = function(conn: any): any
                    used[#used + 1] = connection_of and connection_of(conn) or conn.component_id
                    return {success = true, status_code = 200, headers = {}, data = {id = "1", key = "K-1"}}
                end
            end
        end
        local result, err = tools[request.tool](request.args)
        return {used = used, refused = err ~= nil or type(result) ~= "table" or result.success == false,
            detail = tostring(err or (type(result) == "table" and result.error))}
    end
end

local function caller(person: string): any
    return funcs.new():with_actor(security.new_actor(person, {}))
        :with_scope(security.new_scope({assert(security.policy("app:user"))}))
end

local function service(owner: string): any
    local def = assert(contract.get("kickside.component:component_service"))
    return assert(def:with_actor(security.new_actor(owner, {}))
        :with_scope(security.new_scope({assert(security.policy("app:user"))})):open())
end

local function run(person: string, id: string?, request: any): any
    local target = caller(person)
    if id then target = target:with_context({connection_id = id}) end
    local args = request.args
    if request.sink then
        args = {identity_key = "item", idempotency_key = "run", input = {}, config = {}}
        for key, value in pairs(request.args) do args[key] = value end
        args.config.connection_id = id
    end
    local result, err = target:call("app.suites:write_access_probe", {tool = request.tool, args = args})
    test.is_nil(err, tostring(err))
    return result
end

local function served(result: any, id: string)
    test.is_false(result.refused, result.detail)
    test.eq(result.used[1], id)
end

local function refused(result: any)
    test.is_true(result.refused)
    test.eq(#result.used, 0)
end

-- spec: title, impl_id, provider and private_context of a connection, or seed
-- (a function that registers one for its caller); reads and writes to run;
-- defaults when the tools pick a connection without a selection.
function M.define(spec: any)
    test.describe(spec.title, function()
        local owner, member = "", ""
        local created: { string } = {}

        local function connection(): string
            local id
            if spec.seed then
                local seeded, err = caller(owner):call(spec.seed.id, spec.seed.args)
                test.is_nil(err, tostring(err))
                id = seeded
            else
                local result = service(owner):register({impl_id = spec.impl_id,
                    meta = {class = "connection", provider = spec.provider}, private_context = spec.private_context})
                test.is_true(result.success, tostring(result.error))
                id = result.component_id
            end
            created[#created + 1] = id
            return id
        end

        local function share(id: string, access_mask: integer)
            local result = service(owner):grant_subtree({root_component_id = id, access_mask = access_mask,
                subject = {subject_id = member, subject_type = "user"}})
            test.is_true(result.success, tostring(result.error))
        end

        test.before_each(function()
            owner, member = "owner-" .. uuid.v4(), "member-" .. uuid.v4()
        end)

        test.after_each(function()
            local db = assert(sql.get("app:db"))
            for _, id in ipairs(created) do
                test.is_nil(select(2, db:execute("DELETE FROM kickside_job WHERE owner_kind='component' AND owner_id=$1", {id})))
                test.is_nil(select(2, db:execute("DELETE FROM kickside_components WHERE component_id=$1", {id})))
            end
            db:release()
            created = {}
        end)

        test.it("serves the owner", function()
            local id = connection()
            for _, request in ipairs(spec.reads) do served(run(owner, id, request), id) end
            for _, request in ipairs(spec.writes) do served(run(owner, id, request), id) end
        end)

        test.it("refuses a member without a share", function()
            local id = connection()
            for _, request in ipairs(spec.reads) do refused(run(member, id, request)) end
            for _, request in ipairs(spec.writes) do refused(run(member, id, request)) end
        end)

        test.it("serves only reading to a member with read access", function()
            local id = connection()
            share(id, READ)
            for _, request in ipairs(spec.reads) do served(run(member, id, request), id) end
            for _, request in ipairs(spec.writes) do refused(run(member, id, request)) end
        end)

        test.it("serves reading and writing to a member with write access until the share is withdrawn", function()
            local id = connection()
            share(id, READ_WRITE)
            for _, request in ipairs(spec.reads) do served(run(member, id, request), id) end
            for _, request in ipairs(spec.writes) do served(run(member, id, request), id) end
            local result = service(owner):revoke_subtree({root_component_id = id,
                subject = {subject_id = member, subject_type = "user"}})
            test.is_true(result.success, tostring(result.error))
            for _, request in ipairs(spec.reads) do refused(run(member, id, request)) end
            for _, request in ipairs(spec.writes) do refused(run(member, id, request)) end
        end)

        if spec.defaults then
            test.it("writes through the only connection the member can write to", function()
                share(connection(), READ)
                for _, request in ipairs(spec.writes) do
                    if not request.sink then refused(run(member, nil, request)) end
                end
                local id = connection()
                share(id, READ_WRITE)
                for _, request in ipairs(spec.writes) do
                    if not request.sink then served(run(member, nil, request), id) end
                end
            end)
        end
    end)
end

return M

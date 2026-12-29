-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Calls the store and the browser as one user with the rights of a member of an app, and no more.
local funcs = require("funcs")
local security = require("security")
local sql = require("sql")
local time = require("time")
local store = require("store")
local http_client = require("http_client")
local json = require("json")
local registry = require("registry")
local contract = require("contract")
local component = require("component")

local M = {}

local function member(): any return assert(security.named_scope("app:member")) end

local function call(actor: string, policies: { string }, fn: string, input: any): (any?, error?)
    local scope = member()
    for _, id in ipairs(policies) do scope = scope:with(security.policy(id)) end
    return funcs.new():with_actor(security.new_actor(actor, {})):with_scope(scope):call(fn, input)
end

function M.store(actor: string, method: string, input: any): (any?, error?)
    return call(actor, { "app:allow_funcs" }, "kickside.browser_sessions.store:" .. method, input)
end

function M.history(actor: string, method: string, input: any): (any?, error?)
    return call(actor, { "app:allow_funcs" }, "kickside.browser_sessions.history:" .. method, input)
end

-- page_over tells the history that a page ended by itself, as the pool of the browser module does.
function M.page_over(page_id: string, actor: string, reason: string): any
    local history = assert(assert(contract.get("wippy.browser:run_history")):open("kickside.browser_sessions.history:binding"))
    return assert((history :: any):ended({ page_id = page_id, actor = actor, reason = reason }))
end

-- forget_page takes a page from the memory of the module, as a stop of the app does.
function M.forget_page(page_id: string)
    local kept = assert(store.get("kickside.browser_sessions.service:pages"))
    assert(kept:delete("page:" .. page_id))
    kept:release()
end

-- request_over tells the notice that a request ended without its person, as the pool of the browser module does.
function M.request_over(page_id: string, handoff_id: string, actor: string, outcome: string): (any?, error?)
    local notice = assert(assert(contract.get("wippy.browser:handoff_notice")):open("kickside.browser_sessions.notice:binding"))
    return (notice :: any):over({ page_id = page_id, handoff_id = handoff_id, actor = actor, outcome = outcome })
end

function M.browsers(actor: string, method: string, input: any): (any?, error?)
    return call(actor, { "app:allow_funcs" }, "kickside.browser_sessions.browsers:" .. (method == "delete" and "remove" or method), input)
end

-- by_member calls a function of the module from code that has the rights of the person and no more.
function M.by_member(actor: string, fn: string, input: any): (any?, error?)
    return call(actor, {}, "app:member_call", { fn = fn, input = input })
end

function M.forget(actor: string): any return funcs.call("kickside.browser_sessions.upkeep:forget_person", { principal_id = actor }) end

function M.retention(): any return assert(funcs.call("kickside.browser_sessions.upkeep:retention", {})) end

function M.wait() time.sleep("50ms") end

-- share gives a person access to a browser as the Share window does. 0 takes it back.
function M.share(owner: string, id: string, to: string, mask: integer)
    local _, err = call(owner, { "app:user" }, "app:share", { id = id, to = to, mask = mask })
    if err ~= nil then error("share: " .. tostring(err)) end
end

function M.grant(input: any): (any?, error?)
    local service, err = component.get_service()
    if err ~= nil or service == nil then return nil, err end
    local subject = { subject_id = input.to, subject_type = "user" }
    local done, grant_err: any, any
    if input.mask == 0 then
        done, grant_err = service:revoke_subtree({ root_component_id = input.id, subject = subject })
    else
        done, grant_err = service:grant_subtree({ root_component_id = input.id, subject = subject, access_mask = input.mask })
    end
    if grant_err ~= nil or done.success ~= true then return nil, grant_err or errors.new(tostring(done.error)) end
    return true, nil
end

-- events reads the thread of a browser as its owner sees it, the oldest first.
function M.events(id: string): { any }
    local owner = M.query("SELECT owner_id FROM kickside_browsers WHERE component_id = $1", { id })[1].owner_id
    local got, err = call(owner, { "app:user" }, "app:read_events", { id = id })
    if err ~= nil then error("events: " .. tostring(err)) end
    return got
end

function M.read_events(input: any): (any?, error?)
    local threads, err = assert(contract.get("kickside.core:threads")):with_actor(security.actor()):with_scope(security.scope()):open()
    if err ~= nil or threads == nil then return nil, err end
    local got, read_err = threads:list_events({ thread_id = input.id, limit = 100, ascending = true })
    if read_err ~= nil then return nil, read_err end
    local list: { any } = {}
    for _, event in ipairs(got.events or got.items or {}) do
        if tostring(event.type):match("^kickside%.") then
            list[#list + 1] = { type = event.type, body = type(event.body) == "string" and json.decode(event.body) or event.body }
        end
    end
    return list, nil
end

function M.tool(actor: string, method: string, input: any): (any?, error?)
    return call(actor, { "app:allow_funcs" }, "kickside.browser_sessions.traits:sessions_" .. method, input)
end

function M.browser(actor: string, fn: string, input: any): (any?, error?)
    return call(actor, { "wippy.browser.security:use" }, "wippy.browser.api:" .. fn, input)
end

function M.save(actor: string, name: string, state: string, version: string?): (any?, error?)
    return M.store(actor, "save", { name = name, state = state, cookies = 1, origins = 1, expected_version = version })
end

function M.details(err: any): any
    return err ~= nil and err:details() or {}
end

-- inbox returns the cards of an actor in the stand-in inbox, as a list. fail makes the next calls of this actor fail.
function M.inbox(actor: string, fail: boolean?): { any }
    local log = assert(store.get("app:inbox_log"))
    local state = log:get(actor) or { cards = {}, fail = false }
    if fail ~= nil then
        state.fail = fail
        log:set(actor, state, 3600)
    end
    log:release()
    local list: { any } = {}
    for _, card in pairs(state.cards) do list[#list + 1] = card end
    return list
end

-- live returns the live messages of a person, and forgets them.
function M.live(actor: string): { any }
    local log = assert(store.get("app:inbox_log"))
    local list = log:get("live:" .. actor) or {}
    log:delete("live:" .. actor)
    log:release()
    return list
end

-- block runs a step as a flow does: a function with the access of the person of the flow. Without a right, the person has no more than a member.
function M.block(actor: string, name: string, input: any, right: boolean?): (any?, error?)
    return call(actor, right == false and {} or { "wippy.browser.security:use" }, "kickside.browser_sessions.blocks:" .. name, input)
end

-- chat opens a page as an agent in a chat does. The session of the chat is in the context of its tools.
function M.chat(actor: string, input: any): (any?, error?)
    return funcs.new():with_actor(security.new_actor(actor, {})):with_scope(member():with(security.policy("wippy.browser.security:use"))):with_context({ session_id = "chat-1" })
        :call("wippy.browser.api:open", input)
end

-- person calls what the screen of a person calls.
function M.person(actor: string, method: string, input: any): (any?, error?)
    return call(actor, { "wippy.browser.security:use", "wippy.browser.security:handoff" }, "wippy.browser.api:handoff_" .. method, input)
end

-- limited calls the history as a key of the person that is for one browser.
function M.limited(actor: string, browser_id: string, method: string, input: any): (any?, error?)
    local prefixes = assert(component.resolve_path_prefixes({ browser_id }))
    return funcs.new():with_actor(security.new_actor(actor, { access_filter = { prefixes = prefixes } })):with_scope(member():with(security.policy("app:allow_funcs")))
        :call("kickside.browser_sessions." .. method, input)
end

-- resumed returns what the flows of a person got, the oldest first.
function M.resumed(): { any } return assert(call("reader", { "app:allow_funcs" }, "kickside.blocks:resumed", {})) end

function M.notice(actor: string, method: string, input: any): (any?, error?)
    return call(actor, { "app:allow_funcs" }, "kickside.browser_sessions.notice:" .. method, input)
end

local tokens: { [string]: string } = {}

-- gateway is the port of this run.
local function gateway(): string return assert(registry.get("app:gateway")).data.addr:match(":%d+$") end

-- http calls the server of the app as a signed-in user who has no right of their own.
-- guard calls the guard of the steps, as the browser module does for a person.
function M.guard(actor: string, method: string, input: any): (any?, error?)
    return call(actor, {}, "kickside.browser_sessions.guard:" .. method, input)
end

function M.http(actor: string?, method: string, path: string, body: any?): (integer, any)
    local headers: { [string]: string } = { ["Content-Type"] = "application/json" }
    if actor ~= nil then
        if tokens[actor] == nil then
            local kept = assert(security.token_store("app:tokens"))
            local scope = member()
            tokens[actor] = assert(kept:create(security.new_actor(actor, {}), scope, {}))
            kept:close()
        end
        headers.Authorization = "Bearer " .. tokens[actor]
    end
    local text: string? = nil
    if body ~= nil then text = json.encode(body) end
    local options: any = { headers = headers, body = text, timeout = 120 }
    local res, err = http_client.request(method, "http://localhost" .. gateway() .. "/api" .. path, options)
    if err ~= nil or res == nil then error("http: " .. tostring(err)) end
    return math.tointeger(res.status_code) or 0, json.decode(res.body or "{}")
end

-- execute runs a statement. It waits for the table, which a migration makes after the start of the app.
function M.execute(statement: string, args: any?): any
    local last: any = nil
    for _ = 1, 200 do
        local db = assert(sql.get("app:db"))
        local result, err = db:execute(statement, args or {})
        db:release()
        if err == nil then return result end
        last = err
        time.sleep("100ms")
    end
    error("statement failed: " .. tostring(last))
end

function M.query(statement: string, args: any?): any
    local db = assert(sql.get("app:db"))
    local rows, err = db:query(statement, args or {})
    db:release()
    if err ~= nil then error(tostring(err)) end
    return rows
end

return M

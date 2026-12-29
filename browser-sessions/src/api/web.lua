-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- What the functions of the screen share: the person, the fields of a request, the answers, and the way to the browser.
local http = require("http")
local json = require("json")
local contract = require("contract")
local security = require("security")

local M = {}

local STATUS = { invalid_input = 400, not_found = 404, denied = 403, busy = 409, not_ready = 503, not_configured = 503, page_failed = 502, time_limit = 504,
    host_not_allowed = 403, bad_certificate = 502, load_failed = 502, not_supported = 400, turned_off = 503,
    element_not_found = 422, tool_failed = 502 }

local function reply(status: integer, body: any)
    local res = http.response()
    if res == nil then return end
    res:set_header("Cache-Control", "no-store")
    res:set_content_type(http.CONTENT.JSON)
    res:set_status(status)
    res:write_json(body)
end

function M.problem(err: any)
    local details = err ~= nil and err:details() or {}
    local code = type(details.code) == "string" and details.code or "internal"
    local message = STATUS[code] ~= nil and err:message() or "The browser did not answer."
    reply(STATUS[code] or 500, { success = false, error = message, code = code, reason = details.reason, limit = details.limit })
end

function M.refuse(message: string) reply(400, { success = false, error = message, code = "invalid_input" }) end

function M.ok(body: any)
    body.success = true
    reply(200, body)
end

function M.created(body: any)
    body.success = true
    reply(201, body)
end

-- param and query read a part of the address.
function M.param(name: string): string
    local req = http.request()
    return req ~= nil and req:param(name) or ""
end

function M.query(name: string): string?
    local req = http.request()
    local value = req ~= nil and req:query(name) or nil
    return value ~= "" and value or nil
end

-- call opens a contract of the browser and calls one function of it.
function M.call(name: string, method: string, input: any): (any?, error?)
    local def, err = contract.get("wippy.browser:" .. name)
    if err ~= nil or def == nil then return nil, err end
    local target, open_err = def:open()
    if open_err ~= nil or target == nil then return nil, open_err end
    return (target :: any)[method](target, input)
end

function M.person(): string?
    local actor = security.actor()
    local id = actor ~= nil and actor:id() or nil
    if id == nil or id == "" then
        reply(401, { success = false, error = "Sign in to the app.", code = "denied" })
        return nil
    end
    return id
end

-- body reads the fields of a request that the function knows.
function M.body(fields: { string }): any?
    local req = http.request()
    local raw = req ~= nil and req:body() or ""
    local data, err = json.decode(raw ~= "" and raw or "{}")
    if err ~= nil or type(data) ~= "table" then
        M.refuse("The request is not an object.")
        return nil
    end
    local taken: { [string]: any } = {}
    for _, name in ipairs(fields) do taken[name] = data[name] end
    return taken
end

return M

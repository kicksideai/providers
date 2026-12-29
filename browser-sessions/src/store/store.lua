-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The session store of wippy/browser in the database of the app (contract wippy.browser:session_store). A session is the sign-in of a
-- browser component, and the access of that component decides who gets it. No message holds a part of a session.
local time = require("time")
local uuid = require("uuid")
local rows = require("rows")
local seal = require("seal")
local limits = require("limits")
local opening = require("opening")
local browsers = require("browsers")
local feed = require("feed")
local live = require("live")
local problems = require("problems")
local types = require("types")

local M = {}

local MOST_BYTES = 1048576

local actor_id, database_problem, iso = problems.person, problems.database, problems.iso

local function meta(row: types.Session, name: string): { [string]: any }
    return { name = name, version = row.version, bytes = row.bytes, cookies = row.cookies, origins = row.origins,
        saved_at = iso(row.saved_at), expires_at = iso(row.expires_at),
        last_used_at = row.last_used_at ~= nil and iso(row.last_used_at) or nil }
end

-- keeps returns whether the sign-in of a browser is saved again when it changes: the choice of the browser, or the one of the app.
local function keeps(id: string?): (boolean?, error?)
    if id ~= nil then
        local config, err = browsers.config(id)
        if config == nil then return nil, err end
        if config.keep_sign_in ~= nil then return config.keep_sign_in, nil end
    end
    local set, err = limits.read()
    if set == nil then return nil, err end
    return set.keep_sign_ins, nil
end

-- page_of returns how the pages of a browser open, also before its first sign-in.
local function page_of(id: string?): (any?, error?)
    if id == nil then return nil, nil end
    local config, err = browsers.config(id)
    if config == nil then return nil, err end
    return opening.page(config.opening), nil
end

function M.load(input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    local at, at_err = browsers.resolve(actor, input.name, browsers.ACCESS.WRITE)
    if at == nil then return nil, at_err end
    local page, page_err = page_of(at.id)
    if page_err ~= nil then return nil, page_err end
    local keep, keep_err = keeps(at.id)
    if keep_err ~= nil then return nil, keep_err end
    local row, err = rows.get(at.owner, at.name, time.now():unix())
    if err ~= nil then return nil, database_problem() end
    if row == false then return { found = false, page = page, keep = keep, lock = at.id }, nil end
    local key, key_err = seal.load_key()
    if key == nil then return nil, key_err end
    local text, open_err = seal.open(row.sealed, key, at.owner, row.name, row.version)
    if open_err ~= nil or text == nil then
        return nil, problems.new(errors.INTERNAL, "internal", "The session cannot be decrypted.", "damaged_session")
    end
    if rows.used(at.owner, row.name, time.now():unix()) ~= nil then return nil, database_problem() end
    return { found = true, version = row.version, state = text, page = page, keep = keep, lock = at.id }, nil
end

-- check asks for the access again, for a page that is open.
function M.check(input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    local at, at_err = browsers.resolve(actor, input.name, browsers.ACCESS.WRITE)
    if at == nil then return nil, at_err end
    local page, page_err = page_of(at.id)
    if page_err ~= nil then return nil, page_err end
    local keep, keep_err = keeps(at.id)
    if keep_err ~= nil then return nil, keep_err end
    local row, err = rows.find(at.owner, at.name, time.now():unix())
    if err ~= nil then return nil, database_problem() end
    if row == false then return { found = false, page = page, keep = keep, lock = at.id }, nil end
    return { found = true, version = row.version, page = page, keep = keep, lock = at.id }, nil
end

function M.save(input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    if #input.state > MOST_BYTES then
        return nil, problems.full("The session is too large.", "session_bytes")
    end
    local key, key_err = seal.load_key()
    if key == nil then return nil, key_err end
    local at, at_err = browsers.resolve(actor, input.name, browsers.ACCESS.WRITE)
    if at == nil then return nil, at_err end
    if at.id == nil then
        at, at_err = browsers.ensure(actor, input.name)
        if at == nil or at.id == nil then return nil, at_err end
    end
    local version = uuid.v4()
    local sealed, seal_err = seal.seal(input.state, key, at.owner, at.name, version)
    if seal_err ~= nil or sealed == nil then
        return nil, problems.new(errors.INTERNAL, "internal", "The session cannot be encrypted.", "encryption")
    end
    local config, config_err = browsers.config(at.id)
    if config == nil then return nil, config_err end
    local days = config.sign_in_days
    if days == nil then
        local set, set_err = limits.read()
        if set == nil then return nil, set_err end
        days = set.sign_in_days
    end
    local now = time.now():unix()
    local row = { name = at.name, version = version, sealed = sealed, bytes = #input.state, cookies = input.cookies, origins = input.origins,
        saved_at = now, expires_at = now + days * limits.DAY }
    local outcome, err = rows.put(at.owner, row, input.expected_version)
    if err ~= nil then return nil, database_problem() end
    if outcome == "stale" then return nil, problems.new(errors.UNAVAILABLE, "busy", "A newer session has this name.", "stale_session") end
    local saved = meta(row, input.name)
    -- Nobody asked for a save of the module, so it starts no automation.
    if input.automatic == true then return saved, nil end
    feed.note(at.id, "sign_in.saved", version, { expires_at = saved.expires_at, person = actor })
    live.changed(actor, at.owner)
    return saved, nil
end

-- list gives the sign-ins of the actor, and the ones of the browsers that others share with them for use.
function M.list(_input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    local found, err = rows.list(actor, time.now():unix())
    if err ~= nil or found == nil then return nil, database_problem() end
    local usable, usable_err = browsers.sign_ins(actor)
    if usable == nil then return nil, usable_err end
    local list: { any } = {}
    local known: { [string]: boolean } = {}
    for _, one in ipairs(usable) do
        local shown = meta(one.session, one.name)
        shown.title = one.title
        known[one.name] = true
        list[#list + 1] = shown
    end
    -- A sign-in from before there were browsers has none until its next save.
    if problems.confined() then return { sessions = list }, nil end
    for _, row in ipairs(found) do
        if not known[row.name] then list[#list + 1] = meta(row, row.name) end
    end
    return { sessions = list }, nil
end

function M.delete(input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    local at, at_err = browsers.resolve(actor, input.name, browsers.ACCESS.ADMIN)
    if at == nil then return nil, at_err end
    local deleted, err = rows.delete(at.owner, at.name, time.now():unix())
    if err ~= nil then return nil, database_problem() end
    if deleted == true then live.changed(actor, at.owner) end
    return { deleted = deleted == true }, nil
end

return M

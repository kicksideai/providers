-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- A browser is a component of KickSide: a name, a start page, a sign-in and a history. The access of the component decides who sees it
-- (READ), who browses with it (WRITE), who changes it (ADMIN) and who deletes it (DELETE). Its owner calls it by its name, and others by its component id.
local uuid = require("uuid")
local component = require("component")
local browser_rows = require("browser_rows")
local session_rows = require("session_rows")
local run_rows = require("run_rows")
local feed = require("feed")
local registry = require("registry")
local steps = require("steps")
local opening = require("opening")
local limits = require("limits")
local names = require("names")
local seal = require("seal")
local run_text = require("run_text")
local live = require("live")
local open_pages = require("open_pages")
local problems = require("problems")
local types = require("types")
local time = require("time")
local logger = require("logger")
local contract = require("contract")

type Address = types.Address
type Config = types.Config
type Browser = types.Browser

local M = {}

local OWN_STORE = "kickside.browser_sessions.store:binding"

M.KIND = "kickside.browser_sessions:browser"
M.ACCESS = component.ACCESS

local CLASS = "web_browser"
local ICON = "tabler:browser"
local PAGE = 100
-- The value of a number of days that leaves it to the settings of the app.
local AS_APP = -1
local UUID = "^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$"

local invalid, database_problem, iso = problems.invalid, problems.database, problems.iso

local function denied(): error return problems.new(errors.PERMISSION_DENIED, "denied", "You have no access to this browser.", "browser") end

-- service_problem gives an error of the component service the codes of this module.
local function service_problem(err: any): error
    if errors.is(err, errors.PERMISSION_DENIED) or errors.is(err, errors.NOT_FOUND) then return denied() end
    if errors.is(err, errors.INVALID) then return invalid("browser", err:message()) end
    return problems.new(errors.UNAVAILABLE, "not_ready", "The component service did not answer.", "components", err:retryable() == true)
end

local function trim(value: any): string return type(value) == "string" and value:match("^%s*(.-)%s*$") or "" end

function M.is_id(address: string): boolean return address:match(UUID) ~= nil end

-- access_to returns the access of the caller to a browser that has at least the given one. From its delete on, KickSide cleans a browser up
-- in a job of its own: until then only another try of the delete finds it.
local function access_to(id: string, access: integer): (integer?, error?)
    local found, err = component.get_context_snapshot(id, access, false)
    if err ~= nil or found == nil then return nil, service_problem(err) end
    if found.deleting_at ~= nil and access ~= M.ACCESS.DELETE then return nil, denied() end
    return found.access_level or 0, nil
end

-- resolve finds the browser that an address means, when the actor has the access. A plain name is always one of the actor. A name without
-- a browser has no id: its sign-in is there, or can come.
function M.resolve(actor: string, address: string, access: integer): (Address?, error?)
    if not M.is_id(address) then
        -- The browser module takes no other names, so nothing can have one.
        if #address > 64 or address:match("^[%w_.%-]+$") == nil then return { owner = actor, name = address }, nil end
        local row, err = browser_rows.by_name(actor, address)
        if err ~= nil then return nil, database_problem() end
        if not row then return { owner = actor, name = address }, nil end
        -- A key of the person can be for some browsers only.
        local _, own_err = access_to(row.component_id, access)
        if own_err ~= nil then return nil, own_err end
        return { id = row.component_id, owner = actor, name = address }, nil
    end
    local _, access_err = access_to(address, access)
    if access_err ~= nil then return nil, access_err end
    local row, err = browser_rows.by_id(address)
    if err ~= nil then return nil, database_problem() end
    if not row then return nil, denied() end
    return { id = row.component_id, owner = row.owner_id, name = row.name }, nil
end

-- A browser without a choice of its own follows the settings of the app.
local KEEP: { [string]: boolean } = { on = true, off = false }

local function own_days(value: any): integer?
    local days = math.tointeger(tonumber(value))
    return days ~= nil and days >= 0 and days or nil
end

function M.config(id: string): (Config?, error?)
    local context, err = component.get_context(id, M.ACCESS.READ)
    if err ~= nil or context == nil then return nil, service_problem(err) end
    local kept: any = context
    return { start_url = trim(kept.start_url), history_days = own_days(kept.history_days), sign_in_days = own_days(kept.sign_in_days),
        keep_sign_in = KEEP[kept.keep_sign_in], ask_in_inbox = kept.ask_in_inbox ~= false, steps = steps.of(kept.steps), opening = opening.of(kept) }, nil
end

-- address returns the full address of a website that a person typed. An app can allow addresses without encryption, for tests.
function M.address(value: any): (string?, error?)
    local url = trim(value)
    if url:match("^%a[%w+.-]*://") == nil then url = "https://" .. url end
    if #url > 2000 or url:match("[%s%c]") or url:match("^https?://[%w%[]") == nil then return nil, invalid("start_url", "Give the address of a website.") end
    if url:match("^https?://([^/?#]*)"):find("@", 1, true) ~= nil then return nil, invalid("start_url", "The address of a website has no name and password in it.") end
    local port = url:match("^https?://[^/?#]*[^/?#%]:]:([^/?#]*)") or url:match("^https?://%[[^%]]*%]:([^/?#]*)")
    local number = port ~= nil and port:match("^%d+$") and math.tointeger(tonumber(port)) or nil
    if port ~= nil and (number == nil or number < 1 or number > 65535) then return nil, invalid("start_url", "The port of the website is a number from 1 to 65535.") end
    local config = registry.get("kickside.browser_sessions:config")
    if url:match("^http://") and not (config ~= nil and config.data ~= nil and config.data.allow_http == true) then
        return nil, invalid("start_url", "The address must start with https://.")
    end
    return url, nil
end

-- checked takes the fields of a request that a browser has.
local function checked(input: any): (any?, error?)
    local out, opening_err = opening.read(input)
    if out == nil then return nil, opening_err end
    if input.start_url ~= nil then
        local url = trim(input.start_url)
        if url ~= "" then
            local address, address_err = M.address(url)
            if address == nil then return nil, address_err end
            url = address
        end
        out.start_url = url
    end
    for field, range in pairs({ history_days = { AS_APP, 90 }, sign_in_days = { AS_APP, 365 } }) do
        if input[field] ~= nil then
            local days = math.tointeger(tonumber(input[field]))
            if days == nil or days < range[1] or days > range[2] or (field == "sign_in_days" and days == 0) then
                return nil, invalid(field, field .. " must be a number of days up to " .. tostring(range[2]) .. ", or -1 for the setting of the app.")
            end
            out[field] = days
        end
    end
    if input.keep_sign_in ~= nil then
        if input.keep_sign_in ~= "" and KEEP[input.keep_sign_in] == nil then return nil, invalid("keep_sign_in", "keep_sign_in must be on, off or empty for the setting of the app.") end
        out.keep_sign_in = input.keep_sign_in
    end
    if input.ask_in_inbox ~= nil then
        if type(input.ask_in_inbox) ~= "boolean" then return nil, invalid("ask_in_inbox", "ask_in_inbox must be true or false.") end
        out.ask_in_inbox = input.ask_in_inbox
    end
    if input.steps ~= nil then
        local list, err = steps.read(input.steps)
        if list == nil then return nil, err end
        out.steps = { list = list }
    end
    return out, nil
end

local function title_of(value: any): (string?, error?)
    local title = trim(value)
    if title == "" or names.letters(title) > 200 then return nil, invalid("title", "Give the browser a name of at most 200 characters.") end
    return title, nil
end

local function site_of(url: string): string return url:match("^https?://([^/?#]+)") or "" end

-- register makes the component of a name that is already taken for it.
local function register(row: any, title: string, config: any): error?
    local service, service_err = component.get_service()
    if service_err ~= nil or service == nil then return service_problem(service_err) end
    local done, err = service:register({
        component_id = row.component_id, impl_id = M.KIND, private_context = config,
        meta = { title = title, class = CLASS, icon = ICON, status = "ready", site = site_of(config.start_url or "") },
    })
    if err ~= nil then return service_problem(err) end
    if done == nil or done.success ~= true then
        logger:error("the component service made no browser", { reason = tostring(done ~= nil and done.error or "no answer"):sub(1, 300) })
        return problems.new(errors.UNAVAILABLE, "not_ready", "The browser was not made.", "components")
    end
    local thread_err = feed.start(row.component_id)
    if thread_err ~= nil then
        logger:error("the browser got no thread", { reason = tostring(thread_err):sub(1, 300) })
        local _, delete_err = service:delete({ component_id = row.component_id })
        if delete_err ~= nil then return service_problem(delete_err) end
        return problems.new(errors.UNAVAILABLE, "not_ready", "The browser was not made.", "threads", true)
    end
    return nil
end

-- taken makes a browser with exactly this name, or returns false when the name is in use.
local function taken(actor: string, name: string, title: string, config: any): (any, error?)
    local row = { component_id = uuid.v4(), owner_id = actor, name = name }
    local added, err = browser_rows.add(row)
    if err ~= nil then return nil, database_problem() end
    if not added then return false, nil end
    local register_err = register(row, title, config)
    if register_err ~= nil then
        if browser_rows.delete(row.component_id) ~= nil then return nil, database_problem() end
        return nil, register_err
    end
    return row, nil
end

-- room returns the most browsers that a person can have, or an error when the actor has them.
local function room(actor: string): (integer?, error?)
    local count, err = browser_rows.count(actor)
    if err ~= nil or count == nil then return nil, database_problem() end
    local set, set_err = limits.read()
    if set == nil then return nil, set_err end
    if count < set.browsers_per_person then return set.browsers_per_person, nil end
    return nil, problems.full("You have the most browsers.", "sessions_per_user")
end

-- ensure returns the browser of a name of the actor, and makes it when it is not there. A name that is a host is its start page, too.
function M.ensure(actor: string, name: string): (Address?, error?)
    local most, full = room(actor)
    if most == nil then return nil, full end
    local made, err = taken(actor, name, names.of_name(name), { start_url = name:match("^[%l%d-]+%.[%l%d.-]*%l$") and "https://" .. name or nil })
    if err ~= nil then return nil, err end
    if made then return { id = made.component_id, owner = actor, name = name }, nil end
    return M.resolve(actor, name, M.ACCESS.WRITE)
end

local function icon_name(id: string): string return "icon:" .. id end

-- set_icon keeps the icon of the website of a browser. An icon of another site that it passes does not count.
function M.set_icon(id: string, owner: string, url: any, icon: string): error?
    local config, config_err = M.config(id)
    if config == nil then return config_err end
    if config.start_url ~= "" and (type(url) ~= "string" or names.of_site(url) ~= names.of_site(config.start_url)) then return nil end
    local key, key_err = seal.load_key()
    if key == nil then return key_err end
    local sealed, seal_err = seal.seal(icon, key, owner, icon_name(id), "1")
    if sealed == nil then return seal_err end
    if browser_rows.set_icon(id, sealed) ~= nil then return database_problem() end
    return nil
end

-- dress adds the icon of a browser, and what its last page looked like.
local function dress(out: Browser, state: types.BrowserState, key: string): Browser
    if state.icon ~= nil then out.icon = seal.open(state.icon, key, state.row.owner_id, icon_name(state.row.component_id), "1") end
    local last = state.shown
    if last ~= nil then
        local text = run_text.step(last.sealed, key, last.actor, last.page_id, last.step)
        if text.kind ~= nil then out.preview = { run_id = last.page_id, step = last.step, url = text.url or "", title = text.title or "" } end
    end
    return out
end

type Known = { [string]: types.Session }

-- elsewhere returns the sign-ins of the actor in another store that the app has named, by their name. It is nil when they are in the table.
local function elsewhere(): (Known?, error?)
    local entry = registry.get("wippy.browser.store:config")
    local binding = entry ~= nil and entry.data ~= nil and entry.data.binding or nil
    if binding == nil or binding == OWN_STORE then return nil, nil end
    local def, err = contract.get("wippy.browser:session_store")
    if err ~= nil or def == nil then return nil, problems.store(err) end
    local store, open_err = def:open(binding)
    if open_err ~= nil or store == nil then return nil, problems.store(open_err) end
    local found, list_err = (store :: any):list({})
    if list_err ~= nil or type(found) ~= "table" then return nil, problems.store(list_err) end
    local out: Known = {}
    for _, one in ipairs(found.sessions) do
        local function unix(text: any): integer?
            local at = type(text) == "string" and time.parse(time.RFC3339, text) or nil
            return at ~= nil and at:unix() or nil
        end
        out[one.name] = { name = one.name, version = one.version, bytes = one.bytes, cookies = one.cookies, origins = one.origins,
            saved_at = unix(one.saved_at) or 0, expires_at = unix(one.expires_at) or 0, last_used_at = unix(one.last_used_at) }
    end
    return out, nil
end

-- signed gives a browser its sign-in from the other store, when there is one.
local function signed(actor: string, state: types.BrowserState, known: Known?)
    if known ~= nil then state.session = known[state.row.owner_id == actor and state.row.name or state.row.component_id] end
end

local function view(actor: string, state: types.BrowserState, meta: any, access: integer): Browser
    local row, session = state.row, state.session
    local last = state.last_run_at
    if session ~= nil and session.last_used_at ~= nil then last = math.max(last or 0, session.last_used_at) end
    local owner = row.owner_id == actor
    local function has(bit: integer): boolean return (access & bit) == bit end
    return { browser_id = row.component_id, name = row.name, session = owner and row.name or row.component_id, title = meta.title or row.name, site = meta.site or "",
        owner = owner, owner_id = not owner and row.owner_id or nil, can_use = has(M.ACCESS.WRITE), can_manage = has(M.ACCESS.ADMIN), can_delete = has(M.ACCESS.DELETE), signed_in = session ~= nil,
        saved_at = session ~= nil and iso(session.saved_at) or nil, expires_at = session ~= nil and iso(session.expires_at) or nil,
        last_used_at = last ~= nil and iso(last) or nil }
end

-- meta_of reads what the directory of components says about a browser.
local function meta_of(id: string): (any, error?)
    local service, service_err = component.get_service()
    if service_err ~= nil or service == nil then return nil, service_problem(service_err) end
    local found, err = service:get({ component_id = id })
    if err ~= nil or found == nil or found.success ~= true then return nil, service_problem(err or errors.new("the component service refused the browser")) end
    return found.meta or {}, nil
end

-- title returns the title of a browser, for a person who may see it.
function M.title(id: string): (string?, error?)
    local meta, err = meta_of(id)
    if meta == nil then return nil, err end
    return trim(meta.title), nil
end

function M.get(actor: string, id: string): (any?, error?)
    if type(id) ~= "string" or not M.is_id(id) then return nil, invalid("browser_id", "Give the browser_id, from the list.") end
    local level, access_err = access_to(id, M.ACCESS.READ)
    if level == nil then return nil, access_err end
    local meta, meta_err = meta_of(id)
    if meta == nil then return nil, meta_err end
    local states, states_err = browser_rows.states({ id }, time.now():unix())
    if states == nil or states_err ~= nil then return nil, database_problem() end
    if states[id] == nil then return nil, denied() end
    local config, config_err = M.config(id)
    if config == nil then return nil, config_err end
    local known, known_err = elsewhere()
    if known_err ~= nil then return nil, known_err end
    signed(actor, states[id], known)
    local out = view(actor, states[id], meta, level)
    out.start_url, out.ask_in_inbox = config.start_url, config.ask_in_inbox
    local checks, checks_err = steps.checks()
    if checks == nil then return nil, checks_err end
    out.steps, out.checks = config.steps, checks
    for field, value in pairs(config.opening) do out[field] = value end
    out.history_days, out.sign_in_days = config.history_days or AS_APP, config.sign_in_days or AS_APP
    out.keep_sign_in = config.keep_sign_in == nil and "" or config.keep_sign_in and "on" or "off"
    return out, nil
end

-- pages_of calls the work with each part of the browsers that the caller may see, without those on their way out.
local function pages_of(work: ({ any }) -> error?): error?
    local service, service_err = component.get_service()
    if service_err ~= nil or service == nil then return service_problem(service_err) end
    local offset = 0
    while true do
        local page, err = service:list({ filters = { impl_ids = { M.KIND } }, pagination = { limit = PAGE, offset = offset } })
        if err ~= nil or page == nil or page.success ~= true then return service_problem(err or errors.new("the component service refused the list")) end
        local there: { any } = {}
        for _, item in ipairs(page.components) do
            if item.deleting_at == nil then there[#there + 1] = item end
        end
        local work_err = work(there)
        if work_err ~= nil then return work_err end
        if not page.has_more then return nil end
        offset = offset + PAGE
    end
end

-- seen returns which of the browsers the caller may see.
function M.seen(ids: { string }): ({ [string]: boolean }?, error?)
    local out: { [string]: boolean } = {}
    if #ids == 0 then return out, nil end
    local err = pages_of(function(components: { any }): error?
        for _, item in ipairs(components) do out[item.component_id] = true end
        return nil
    end)
    if err ~= nil then return nil, err end
    return out, nil
end

-- each calls the work with each browser that the actor may see, and with its access.
local function each(actor: string, work: (types.BrowserState, any, integer) -> (), kept: types.Kept?): error?
    local known, known_err = elsewhere()
    if known_err ~= nil then return known_err end
    local now = time.now():unix()
    return pages_of(function(components: { any }): error?
        local ids: { string } = {}
        for i, item in ipairs(components) do ids[i] = item.component_id end
        local states, states_err = browser_rows.states(ids, now)
        if states == nil or states_err ~= nil then return database_problem() end
        if kept ~= nil and browser_rows.shown(states, kept) ~= nil then return database_problem() end
        for _, item in ipairs(components) do
            local state = states[item.component_id]
            if state ~= nil then
                signed(actor, state, known)
                work(state, item.meta or {}, item.access_level or 0)
            end
        end
        return nil
    end)
end

-- list returns each browser that the actor may see, by its title.
-- list returns the browsers that a person may see. For the page, each has its icon and its last page, too.
function M.list(actor: string, dressed: boolean?): ({ Browser }?, error?)
    local out: { Browser } = {}
    local key: string? = nil
    local kept: types.Kept? = nil
    if dressed == true then
        local set, set_err = limits.read()
        if set == nil then return nil, set_err end
        local now = time.now():unix()
        kept = { since = limits.since(set, now), now = now }
        local loaded, key_err = seal.load_key()
        if loaded == nil then return nil, key_err end
        key = loaded
    end
    local err = each(actor, function(state: types.BrowserState, meta: any, access: integer)
        local one = view(actor, state, meta, access)
        out[#out + 1] = key ~= nil and dress(one, state, key) or one
    end, kept)
    if err ~= nil then return nil, err end
    table.sort(out, function(a: Browser, b: Browser): boolean
        if a.title:lower() ~= b.title:lower() then return a.title:lower() < b.title:lower() end
        return a.browser_id < b.browser_id
    end)
    return out, nil
end

type SignIn = { session: types.Session, name: string, title: string }

-- sign_ins returns the sign-ins that the actor may browse with, under the name that they give for it.
function M.sign_ins(actor: string): ({ SignIn }?, error?)
    local out: { SignIn } = {}
    local err = each(actor, function(state: types.BrowserState, meta: any, access: integer)
        if state.session == nil or (access & M.ACCESS.WRITE) == 0 then return end
        local owner = state.row.owner_id == actor
        out[#out + 1] = { session = state.session, name = owner and state.row.name or state.row.component_id, title = meta.title or state.row.name }
    end)
    if err ~= nil then return nil, err end
    table.sort(out, function(a: SignIn, b: SignIn): boolean return a.name < b.name end)
    return out, nil
end

-- defaults returns what the form for a new browser starts with: the usual steps, the checks of the app, and its days.
function M.defaults(): (any?, error?)
    local checks, err = steps.checks()
    if checks == nil then return nil, err end
    local set, set_err = limits.read()
    if set == nil then return nil, set_err end
    return { steps = steps.DEFAULTS, checks = checks, history_days = set.history_days, sign_in_days = set.sign_in_days, keep_sign_ins = set.keep_sign_ins }, nil
end

-- create makes a browser. Without a title, it has the name of its website.
function M.create(actor: string, input: any): (any?, error?)
    local config, config_err = checked(input)
    if config == nil then return nil, config_err end
    local fits_err = opening.fits(config.start_url or "", opening.of(config).sites)
    if fits_err ~= nil then return nil, fits_err end
    local own = input.title ~= nil or config.start_url == nil or config.start_url == ""
    local title, title_err = title_of(own and input.title or names.of_site(config.start_url or ""))
    if title == nil then return nil, title_err end
    local most, full = room(actor)
    if most == nil then return nil, full end
    local base = title:gsub("[^%w._-]+", "-"):gsub("^%-+", ""):gsub("%-+$", ""):sub(1, 58)
    -- A name that looks like an id would be read as one.
    if base == "" or M.is_id(base) then base = "browser" end
    for number = 1, most + 1 do
        local shown = (own or number == 1) and title or title .. " " .. tostring(number)
        local row, err = taken(actor, number == 1 and base or base .. "-" .. tostring(number), shown, config)
        if err ~= nil then return nil, err end
        if row then
            live.changed(actor)
            return M.get(actor, row.component_id)
        end
    end
    return nil, invalid("title", "Give the browser another name.")
end

-- update changes the given fields; the others stay.
function M.update(actor: string, input: any): (any?, error?)
    if type(input.browser_id) ~= "string" then return nil, invalid("browser_id", "Give the browser_id, from the list.") end
    local at, denied_err = M.resolve(actor, input.browser_id, M.ACCESS.ADMIN)
    if at == nil or at.id == nil then return nil, denied_err or denied() end
    local config, config_err = checked(input)
    if config == nil then return nil, config_err end
    local moved = false
    if config.start_url ~= nil or config.sites ~= nil then
        local now, now_err = M.config(at.id)
        if now == nil then return nil, now_err end
        local fits_err = opening.fits(config.start_url or now.start_url, config.sites ~= nil and config.sites.list or now.opening.sites)
        if fits_err ~= nil then return nil, fits_err end
        moved = config.start_url ~= nil and names.host_of(config.start_url) ~= names.host_of(now.start_url)
    end
    local meta: { [string]: any } = {}
    if input.title ~= nil then
        local title, title_err = title_of(input.title)
        if title == nil then return nil, title_err end
        meta.title = title
    end
    if config.start_url ~= nil then meta.site = site_of(config.start_url) end
    if next(config) ~= nil then
        local _, err = component.update(at.id, { { type = "PATCH_CONTEXT", payload = { patch = config } } })
        if err ~= nil then return nil, service_problem(err) end
    end
    if next(meta) ~= nil then
        local _, err = component.set_meta(at.id, meta)
        if err ~= nil then return nil, service_problem(err) end
    end
    if moved and browser_rows.set_icon(at.id, nil) ~= nil then return nil, database_problem() end
    if config.sign_in_days ~= nil then
        local days = own_days(config.sign_in_days)
        if days == nil then
            local set, set_err = limits.read()
            if set == nil then return nil, set_err end
            days = set.sign_in_days
        end
        if session_rows.keep(at.owner, at.name, days) ~= nil then return nil, database_problem() end
    end
    if config.history_days ~= nil and run_rows.keep(at.id, own_days(config.history_days)) ~= nil then return nil, database_problem() end
    live.changed(actor, at.owner)
    return M.get(actor, at.id)
end

-- remove deletes the component, for who has the access to delete it. Its sign-in and its history go with it.
function M.remove(actor: string, id: any): (any?, error?)
    if type(id) ~= "string" then return nil, invalid("browser_id", "Give the browser_id, from the list.") end
    local at, denied_err = M.resolve(actor, id, M.ACCESS.DELETE)
    if at == nil or at.id == nil then return nil, denied_err or denied() end
    local service, service_err = component.get_service()
    if service_err ~= nil or service == nil then return nil, service_problem(service_err) end
    open_pages.close(actor, at.id)
    local done, err = service:delete({ component_id = at.id })
    if err ~= nil or done == nil or done.success ~= true then return nil, service_problem(err or errors.new("the component service refused the delete")) end
    live.changed(actor, at.owner)
    return { deleted = true }, nil
end

-- erase deletes all that belongs to a browser, when its component goes.
function M.erase(id: string): error?
    -- The row can be gone before, with the account of its owner.
    if run_rows.forget_browser(id) ~= nil then return database_problem() end
    local row, err = browser_rows.by_id(id)
    if err ~= nil then return database_problem() end
    if not row then return nil end
    local _, session_err = session_rows.delete(row.owner_id, row.name, 0)
    if session_err ~= nil or browser_rows.delete(id) ~= nil then return database_problem() end
    live.changed(row.owner_id)
    return nil
end

return M

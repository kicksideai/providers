-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The history of browser runs in the database of the app. record is the contract wippy.browser:run_history, and the others are for the page and
-- the tools. The texts are rows and the pictures are files. Both are encrypted, because a page can show an address, an order or a message. A run in a browser belongs
-- to that browser: who may view the browser sees it, and who may manage the browser deletes it. A run without a browser is for its person.
local time = require("time")
local ctx = require("ctx")
local json = require("json")
local logger = require("logger")
local seal = require("seal")
local limits = require("limits")
local run_rows = require("run_rows")
local run_text = require("run_text")
local picture_files = require("picture_files")
local picture_rows = require("picture_rows")
local browsers = require("browsers")
local feed = require("feed")
local pages = require("pages")
local notice = require("notice")
local live = require("live")
local problems = require("problems")
local types = require("types")

local M = {}

local MOST_LISTED = 200
-- A run that goes on makes room again after this many steps.
local ROOM_STEPS = 50
local MEGABYTE = 1024 * 1024
-- The largest number of a step that the database takes.
local ANY = 2147483647

local actor_id, database_problem, iso = problems.person, problems.database, problems.iso

-- allowed asks for the access of a person to a browser. A refusal is no error.
local function allowed(actor: string, browser_id: string, access: integer): (boolean, error?)
    local at, err = browsers.resolve(actor, browser_id, access)
    if at ~= nil then return true, nil end
    if err ~= nil and err:details().code == "denied" then return false, nil end
    return false, err
end

type Found = { actor: string, can_delete: boolean }

-- find returns the run of a page that a person may see, and whether they may delete it, or nil.
local function find(actor: string, page_id: any): (Found?, error?)
    if type(page_id) ~= "string" or #page_id > 200 or page_id:match("^[%w_.%-]+$") == nil then return nil, nil end
    local all, err = run_rows.of_page(page_id)
    if all == nil or err ~= nil then return nil, database_problem() end
    for _, one in ipairs(all) do
        if one.browser_id == nil then
            if one.actor == actor and not problems.confined() then return { actor = actor, can_delete = true }, nil end
        else
            local seen, seen_err = allowed(actor, one.browser_id, browsers.ACCESS.READ)
            if seen_err ~= nil then return nil, seen_err end
            if seen then
                local managed, managed_err = allowed(actor, one.browser_id, browsers.ACCESS.ADMIN)
                if managed_err ~= nil then return nil, managed_err end
                return { actor = one.actor, can_delete = managed }, nil
            end
        end
    end
    return nil, nil
end

-- begin learns the browser of a new page, and tells its thread.
local function begin(actor: string, input: any): (types.Page?, error?)
    local page: types.Page = { actor = actor, name = input.session }
    if input.session ~= nil then
        local at, err = browsers.resolve(actor, input.session, browsers.ACCESS.WRITE)
        if at == nil then return nil, err end
        page.browser_id = at.id
        if at.id ~= nil then page.owner = at.owner end
    end
    if page.browser_id ~= nil then
        local config, err = browsers.config(page.browser_id)
        if config == nil then return nil, err end
        local site = type(input.url) == "string" and input.url:match("^https?://[^/?#]+") or nil
        feed.note(page.browser_id, "run.started", input.page_id, { run_id = input.page_id, person = actor, site = site })
    end
    pages.change(actor, input.page_id, true, function(known: types.Page) known.name, known.browser_id, known.owner = page.name, page.browser_id, page.owner end)
    return page, nil
end

-- days_of returns the days of the history of a page: the ones of its browser, which can change while the page is open, or nil for the ones of
-- the app. The browser of a new name is there after the first sign-in.
local function days_of(actor: string, page_id: string, page: types.Page): (integer?, error?)
    local new = false
    if page.browser_id == nil and page.name ~= nil then
        local at, err = browsers.resolve(actor, page.name, browsers.ACCESS.WRITE)
        if at == nil then return nil, err end
        if at.id == nil then return nil, nil end
        page.browser_id, page.owner, new = at.id, at.owner, true
    end
    if page.browser_id == nil then return nil, nil end
    local config, err = browsers.config(page.browser_id)
    if config == nil then return nil, err end
    local days = config.history_days
    if new and run_rows.attach(actor, page_id, page.browser_id, days ~= nil and time.now():unix() + days * limits.DAY or nil) ~= nil then return nil, database_problem() end
    -- The page keeps its browser only after the run has it, so a step after a failure tries again.
    if new then pages.change(actor, page_id, true, function(known: types.Page) known.name, known.browser_id, known.owner = page.name, page.browser_id, page.owner end) end
    return days, nil
end

-- finish tells that a page is closed. A request to a person ends with it.
local function finish(actor: string, page: types.Page, page_id: string)
    if page.handoff_id ~= nil then notice.ended({ page_id = page_id, handoff_id = page.handoff_id, outcome = "page_ended" }) end
    if page.browser_id ~= nil then feed.note(page.browser_id, "run.ended", page_id, { run_id = page_id, person = actor }) end
    pages.forget(page_id)
end

-- picture_of writes the picture of a step as a file, unless the page still looks as in the step before: then both have one file. A storage
-- that does not answer costs the picture, and not the step.
local function picture_of(actor: string, page_id: string, bytes: string, key: string, last: any): any
    local tag, tag_err = run_text.tag(bytes, key, actor, page_id)
    if tag ~= nil and last.file ~= nil and last.tag == tag then return { file = last.file, tag = tag } end
    local id, address, err = picture_files.place()
    err = err or tag_err
    local sealed: string? = nil
    if id ~= nil and address ~= nil then
        sealed, err = run_text.seal_picture(bytes, key, actor, page_id, id)
        if sealed ~= nil then err = picture_rows.promise(address) or picture_files.write(address, sealed) end
    end
    if err ~= nil or sealed == nil then
        logger:error("the picture of a step was not stored", { reason = tostring(err):sub(1, 300) })
        return nil
    end
    return { file = address, tag = tag, bytes = #sealed }
end

-- source_of tells what opened the page. A chat has a session, and the blocks for workflows say so themselves.
local function source_of(): string?
    if ctx.get("browser_run_source") == "workflow" then return "workflow" end
    return type(ctx.get("session_id")) == "string" and "chat" or nil
end

-- result_of tells what a step says about its run: worked or failed, or the end of a request to the person.
local function result_of(input: any): string
    if input.kind == "close" then return "none" end
    -- A step that needs a yes fails for the agent, and the question to the person follows it. So the question is no problem of the run.
    if input.kind ~= "handoff_ended" then return input.ok == false and "failed" or "worked" end
    if input.name == "cancelled" then return input.detail == "refused" and "refused" or "cancelled" end
    if input.name == "expired" then return "expired" end
    return input.name == "done" and "answered" or "none"
end

-- The encrypted text is bound to its run and its step, so a row that someone moved does not open.
local function record(actor: string, input: any): (any?, error?, string?)
    local known = pages.recall(actor, input.page_id)
    local page: types.Page = known or { actor = actor }
    if input.kind == "open" then
        local opened, open_err = begin(actor, input)
        if opened == nil then return nil, open_err end
        page = opened
    end
    -- The app forgot a page that it did not close, and its run still knows the browser and the time of the last step.
    local left: integer? = nil
    if input.kind == "close" and known == nil then
        local run, run_err = run_rows.last(actor, input.page_id)
        if run == nil or run_err ~= nil then return nil, database_problem() end
        if run.steps == 0 or run.ended then return { recorded = false }, nil end
        page.browser_id, left = run.browser_id, run.at
    end
    local days, days_err = days_of(actor, input.page_id, page)
    if input.kind == "close" then finish(actor, page, input.page_id) end
    if days_err ~= nil then
        -- The access of the person can be gone before their page. The run is over in any case.
        if input.kind ~= "close" then return nil, days_err end
        if run_rows.finish(actor, input.page_id) ~= nil then return nil, database_problem() end
        return { recorded = false }, nil
    end
    if page.deleted then return { recorded = false }, nil end
    if input.icon ~= nil and page.browser_id ~= nil then
        local icon_err = browsers.set_icon(page.browser_id, page.owner or actor, input.url, input.icon)
        if icon_err ~= nil then logger:warn("the icon of a browser was not stored", { reason = tostring(icon_err):sub(1, 300) }) end
    end
    local set, set_err = limits.read()
    if set == nil then return nil, set_err end
    local now = left or time.now():unix()
    if days == nil then
        if limits.since(set, time.now():unix()) >= now then return { recorded = false }, nil end
    elseif days == 0 then
        return { recorded = false }, nil
    end
    local key, key_err = seal.load_key()
    if key == nil then return nil, key_err end
    local ends = input.kind == "close"
    local text = tostring(json.encode({ kind = input.kind, name = input.name, detail = input.detail, ok = input.ok, error = input.error, url = input.url, title = input.title, mime = input.mime }))
    -- The end is a step, too, and each run gets it.
    local most = ends and ANY or set.history_steps
    local last, last_err = run_rows.last(actor, input.page_id)
    if last == nil or last_err ~= nil then return nil, database_problem() end
    -- A page that is closed can be closed again, and its run can be deleted by then.
    if ends and (last.steps == 0 or last.ended) then return { recorded = false }, nil end
    if last.steps >= most then return { recorded = false }, nil end
    -- A run that fills the space of its person alone goes on without pictures.
    local space = set.history_megabytes * MEGABYTE
    local picture = input.picture ~= nil and last.bytes < space and picture_of(actor, input.page_id, input.picture, key, last) or nil
    local step, write_err = run_rows.write(actor, input.page_id, { now = now, result = result_of(input), ended = ends, most = most, first = last.steps == 0, browser_id = page.browser_id, picture = picture, source = source_of(),
        keep_until = days ~= nil and now + days * limits.DAY or nil }, function(number: integer): string?
        return (run_text.seal(text, key, actor, input.page_id, "text:" .. tostring(number)))
    end)
    if step == nil or write_err ~= nil then return nil, database_problem() end
    if step == 0 then return { recorded = false }, nil end
    if input.icon ~= nil then
        local icon = run_text.seal(input.icon, key, actor, input.page_id, "icon")
        if icon == nil or run_rows.set_icon(actor, input.page_id, icon) ~= nil then return nil, database_problem() end
    end
    if (ends or step % ROOM_STEPS == 1) and run_rows.make_room(actor, input.page_id, space, set.history_pages) ~= nil then return nil, database_problem() end
    return { recorded = true }, nil, page.owner
end

function M.record(input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    local result, err, owner = record(actor, input)
    if result ~= nil and result.recorded then live.changed(actor, owner, input.page_id) end
    return result, err
end

function M.runs(input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    local limit = input.limit == nil and 50 or math.tointeger(input.limit)
    if limit == nil or limit < 1 or limit > MOST_LISTED then
        return nil, problems.invalid("limit", "Give a limit of 1 to " .. tostring(MOST_LISTED) .. ".")
    end
    local before: any = nil
    if input.before ~= nil then
        local at, id = tostring(input.before):match("^(%d+):(.+)$")
        if at == nil then return nil, problems.invalid("before", "Give next of the list before.") end
        before = { started_at = math.tointeger(tonumber(at)), page_id = id }
    end
    local key, key_err = seal.load_key()
    if key == nil then return nil, key_err end
    local set, set_err = limits.read()
    if set == nil then return nil, set_err end
    local now = time.now():unix()
    local time_of = { since = limits.since(set, now), now = now }
    local whose: any = { actor = actor, in_browsers = problems.confined() }
    if input.session ~= nil then
        local at, at_err = browsers.resolve(actor, input.session, browsers.ACCESS.READ)
        if at == nil then return nil, at_err end
        if at.id == nil then return { runs = {} }, nil end
        whose = { browser_id = at.id }
    end
    -- A person who may no longer view a browser does not see what they did in it. A key for one browser shows no run of another one.
    local hidden: { string } = {}
    if whose.actor ~= nil then
        local used, used_err = run_rows.used(actor)
        if used == nil or used_err ~= nil then return nil, database_problem() end
        local seen, seen_err = browsers.seen(used)
        if seen == nil then return nil, seen_err end
        for _, id in ipairs(used) do
            if not seen[id] then hidden[#hidden + 1] = id end
        end
    end
    local list, err = run_rows.list(whose, time_of, limit, hidden, before)
    if list == nil or err ~= nil then return nil, database_problem() end
    local out: { any } = {}
    -- A site has its icon once, and many runs.
    local icons: { [string]: string } = {}
    for _, run in ipairs(list) do
        local first = run_text.step(run.first, key, run.actor, run.page_id, 1)
        local site = type(first.url) == "string" and first.url:match("^https?://([^/?#]+)") or nil
        if input.icons == true and site ~= nil and run.icon ~= nil and icons[site] == nil then icons[site] = run_text.open(run.icon, key, run.actor, run.page_id, "icon") end
        out[#out + 1] = { page_id = run.page_id, started_at = iso(run.started_at), last_at = iso(run.last_at), steps = run.steps, ended = run.ended, result = run.result, source = run.source, picture = run.picture,
            url = first.url or first.detail or "", title = first.title or "",
            session = run.browser_name ~= nil and (run.browser_owner == actor and run.browser_name or run.browser_id) or nil,
            actor = run.actor ~= actor and run.actor or nil }
    end
    local last = #list == limit and list[#list] or nil
    return { runs = out, icons = input.icons == true and icons or nil, next = last ~= nil and tostring(last.started_at) .. ":" .. last.page_id or nil }, nil
end

function M.steps(input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    local key, key_err = seal.load_key()
    if key == nil then return nil, key_err end
    local set, set_err = limits.read()
    if set == nil then return nil, set_err end
    local now = time.now():unix()
    local time_of = { since = limits.since(set, now), now = now }
    local found, find_err = find(actor, input.page_id)
    if find_err ~= nil then return nil, find_err end
    if found == nil then return { steps = {}, can_delete = false }, nil end
    local who = found.actor
    local list, err = run_rows.steps(who, input.page_id, time_of)
    if list == nil or err ~= nil then return nil, database_problem() end
    local out: { any } = {}
    for _, row in ipairs(list) do
        local one = run_text.step(row.sealed, key, who, input.page_id, row.step)
        if one.kind == nil then return nil, problems.new(errors.INTERNAL, "internal", "A step of this run does not open.", "damaged_run") end
        one.mime = nil
        one.step, one.at, one.has_picture = row.step, iso(row.at), row.has_picture
        out[#out + 1] = one
    end
    return { steps = out, can_delete = found.can_delete, actor = who ~= actor and who or nil }, nil
end

function M.picture(input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    local key, key_err = seal.load_key()
    if key == nil then return nil, key_err end
    local set, set_err = limits.read()
    if set == nil then return nil, set_err end
    local now = time.now():unix()
    local time_of = { since = limits.since(set, now), now = now }
    local found, find_err = find(actor, input.page_id)
    if find_err ~= nil then return nil, find_err end
    if found == nil then return nil, problems.new(errors.NOT_FOUND, "not_found", "This step has no picture.", "picture") end
    local who = found.actor
    local file, err = run_rows.picture_file(who, input.page_id, input.step, time_of)
    if err ~= nil then return nil, database_problem() end
    if not file then return nil, problems.new(errors.NOT_FOUND, "not_found", "This step has no picture.", "picture") end
    local sealed, read_err = picture_files.read(file)
    if read_err ~= nil then
        logger:error("a picture was not read", { reason = tostring(read_err):sub(1, 300) })
        return nil, problems.new(errors.UNAVAILABLE, "not_ready", "The storage of the pictures did not answer.", "pictures", true)
    end
    if sealed == nil then return nil, problems.new(errors.NOT_FOUND, "not_found", "The file of this picture is gone.", "picture_file") end
    local bytes = run_text.open_picture(sealed, key, who, input.page_id, picture_files.id_of(file))
    if bytes == nil then return nil, problems.new(errors.INTERNAL, "internal", "This picture does not open.", "damaged_run") end
    return { picture = bytes, mime = "image/jpeg" }, nil
end

function M.delete(input: any): (any?, error?)
    local actor, denied = actor_id()
    if actor == nil then return nil, denied end
    local found, find_err = find(actor, input.page_id)
    if find_err ~= nil then return nil, find_err end
    if found == nil then return { deleted = false }, nil end
    if not found.can_delete then return nil, problems.new(errors.PERMISSION_DENIED, "denied", "Only a person who may manage this browser deletes its history.", "browser") end
    -- The page can be open. Its next steps do not bring the run back.
    pages.change(found.actor, input.page_id, false, function(page: types.Page) page.deleted = true end)
    local gone, err = run_rows.delete(found.actor, input.page_id)
    if err ~= nil then return nil, database_problem() end
    if gone == true then live.changed(actor, found.actor, input.page_id) end
    return { deleted = gone == true }, nil
end

return M

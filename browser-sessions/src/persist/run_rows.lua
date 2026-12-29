-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The tables of the runs. Each function works on the rows of one actor, except purge.
local sql = require("sql")
local database = require("db")
local picture_rows = require("picture_rows")
local types = require("types")

type Run = types.Run
type Step = types.RunStep

local M = {}

-- A run stays for the time of its browser, or for the time that the app sets.
M.KEPT = "((r.keep_until IS NULL AND r.started_at > $1) OR r.keep_until > $2)"

type Kept = types.Kept

local function whole(value: any): integer return math.tointeger(tonumber(value)) or 0 end

-- drop deletes runs with their steps. which selects the rows of kickside_browser_runs. The runs are locked first, so no step comes to a run
-- that goes away, and two sweeps do not meet.
local function drop(db: any, which: string, args: { any }): (integer?, any)
    local kind, kind_err = db:type()
    if kind_err then return nil, kind_err end
    local tx, err = db:begin()
    if err then return nil, err end
    local found, find_err = tx:query("SELECT actor_id, page_id FROM kickside_browser_runs WHERE " .. which .. (kind == sql.type.POSTGRES and " FOR UPDATE" or ""), args)
    if find_err then
        tx:rollback()
        return nil, find_err
    end
    for _, run in ipairs(found) do
        local loose_err = picture_rows.loosen(tx, run.actor_id, run.page_id)
        if loose_err then
            tx:rollback()
            return nil, loose_err
        end
        for _, name in ipairs({ "kickside_browser_run_steps", "kickside_browser_runs" }) do
            local _, drop_err = tx:execute("DELETE FROM " .. name .. " WHERE actor_id = $1 AND page_id = $2", { run.actor_id, run.page_id })
            if drop_err then
                tx:rollback()
                return nil, drop_err
            end
        end
    end
    local _, commit_err = tx:commit()
    if commit_err then return nil, commit_err end
    return #found, nil
end

-- drop_all deletes runs, and then their files. A file that stays is on the list of the sweep.
local function drop_all(which: string, args: { any }): (integer?, error?)
    local count, err = database.with_db(function(db: any): (any, any) return drop(db, which, args) end)
    if count == nil or err ~= nil then return nil, err end
    local deleted = whole(count)
    if deleted > 0 then
        local _, _, clear_err = picture_rows.clear()
        if clear_err ~= nil then return nil, clear_err end
    end
    return deleted, nil
end

-- NewPicture is the file of a step. tag tells whether two pictures are the same. bytes is nil for the file that the last picture has already.
type NewPicture = { file: string, tag: string, bytes: integer? }
type OpenRun = { actor: string, page_id: string, at: integer }
-- The last run of the page before, in the order of the list.
type Mark = { started_at: integer, page_id: string }
-- first says that the page had no step before. result is what the step says about the run, see result_of in history:runs.
type NewStep = { now: integer, result: string, ended: boolean, most: integer, first: boolean, browser_id: string?, keep_until: integer?, source: string?, picture: NewPicture? }

type Last = { steps: integer, bytes: integer, ended: boolean, at: integer, browser_id: string?, file: string?, tag: string? }

-- last returns the number of steps of a run, its last use, its browser and its last picture. A new run has none.
function M.last(actor: string, page_id: string): (Last?, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT steps, bytes, ended, last_at, browser_id, picture_file, picture_tag FROM kickside_browser_runs WHERE actor_id = $1 AND page_id = $2", { actor, page_id })
        if err then return nil, err end
        if got[1] == nil then return { steps = 0, bytes = 0, ended = false, at = 0 }, nil end
        return { steps = whole(got[1].steps), bytes = whole(got[1].bytes), ended = whole(got[1].ended) == 1, at = whole(got[1].last_at), browser_id = got[1].browser_id, file = got[1].picture_file, tag = got[1].picture_tag }, nil
    end)
end

-- picture_of gives a step its file. The file of the last picture can be gone with the run, and then the step has no picture.
local function picture_of(tx: any, actor: string, page_id: string, new: NewPicture): (string?, any)
    if new.bytes == nil then
        local got, err = tx:query("SELECT 1 AS same FROM kickside_browser_runs WHERE actor_id = $1 AND page_id = $2 AND picture_file = $3", { actor, page_id, new.file })
        if err then return nil, err end
        return got[1] ~= nil and new.file or nil, nil
    end
    local taken, take_err = picture_rows.take(tx, new.file)
    if take_err then return nil, take_err end
    if not taken then return nil, "the file of the picture is not there any more" end
    local _, err = tx:execute("UPDATE kickside_browser_runs SET picture_file = $1, picture_tag = $2, bytes = bytes + $3 WHERE actor_id = $4 AND page_id = $5",
        { new.file, new.tag, new.bytes, actor, page_id })
    if err then return nil, err end
    return new.file, nil
end

-- open returns the runs without an end that had their last step before a time, in the order of that step, after a run of the list before.
function M.open(before: integer, after: OpenRun?, most: integer): ({ OpenRun }?, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query([[SELECT actor_id, page_id, last_at FROM kickside_browser_runs
            WHERE ended = 0 AND last_at <= $1 AND (last_at > $2 OR (last_at = $2 AND page_id > $3)) ORDER BY last_at, page_id LIMIT $4]],
            { before, after ~= nil and after.at or -1, after ~= nil and after.page_id or "", most })
        if err then return nil, err end
        local list: { OpenRun } = {}
        for i, raw in ipairs(got) do list[i] = { actor = raw.actor_id, page_id = raw.page_id, at = whole(raw.last_at) } end
        return list, nil
    end)
end

-- has_open tells whether a run has no end.
function M.has_open(): (boolean?, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT 1 AS here FROM kickside_browser_runs WHERE ended = 0 LIMIT 1")
        if err then return nil, err end
        return got[1] ~= nil, nil
    end)
end

-- finish ends a run without a step.
function M.finish(actor: string, page_id: string): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute("UPDATE kickside_browser_runs SET ended = 1 WHERE actor_id = $1 AND page_id = $2", { actor, page_id })
    end)
    return err
end

-- A step that works ends a failure. An answer of the person stays until they answer again, also when the agent fails because of it.
local RESULT = [[CASE $3 WHEN 'none' THEN result WHEN 'worked' THEN CASE WHEN result = 'failed' THEN NULL ELSE result END
    WHEN 'answered' THEN NULL WHEN 'failed' THEN COALESCE(result, 'failed') ELSE $3 END]]

-- write stores the next step of a page, and makes its run when it is new. seal gives the encrypted text for the number of the step. The run, its count and the step are stored together or not at all. write returns the number, or 0 when the run has the most steps.
function M.write(actor: string, page_id: string, new: NewStep, seal: (integer) -> string?): (integer?, error?)
    return database.with_db(function(db: any): (any, any)
        local tx, err = db:begin()
        if err then return nil, err end
        local function work(): (integer?, any)
            -- A run that had steps before and is not there was deleted in the meantime, and stays deleted.
            local run_err: any = nil
            if new.first then
                local _
                _, run_err = tx:execute([[INSERT INTO kickside_browser_runs (actor_id, page_id, started_at, last_at, steps, bytes, ended, browser_id, keep_until, source)
                VALUES ($1, $2, $3, $4, 0, 0, 0, $5, $6, $7) ON CONFLICT (actor_id, page_id) DO NOTHING]],
                { actor, page_id, new.now, new.now, new.browser_id or sql.as.null(), new.keep_until or sql.as.null(), new.source or sql.as.null() })
            end
            if run_err then return nil, run_err end
            local got, take_err = tx:query([[UPDATE kickside_browser_runs SET steps = steps + 1, last_at = $1, ended = CASE WHEN ended = 1 THEN 1 ELSE $2 END, result = ]] .. RESULT .. [[
                WHERE actor_id = $4 AND page_id = $5 AND steps < $6 AND (ended = 0 OR $2 = 0) RETURNING steps]], { new.now, new.ended and 1 or 0, new.result, actor, page_id, new.most })
            if take_err then return nil, take_err end
            if got[1] == nil then return 0, nil end
            local step = whole(got[1].steps)
            local text = seal(step)
            if text == nil then return nil, "the step was not encrypted" end
            local file: string? = nil
            if new.picture ~= nil then
                local file_err: any = nil
                file, file_err = picture_of(tx, actor, page_id, new.picture)
                if file_err then return nil, file_err end
            end
            local _, size_err = tx:execute("UPDATE kickside_browser_runs SET bytes = bytes + $1 WHERE actor_id = $2 AND page_id = $3", { #text, actor, page_id })
            if size_err then return nil, size_err end
            local _, add_err = tx:execute("INSERT INTO kickside_browser_run_steps (actor_id, page_id, step, at, sealed, picture_file) VALUES ($1, $2, $3, $4, $5, $6)",
                { actor, page_id, step, new.now, text, file or sql.as.null() })
            if add_err then return nil, add_err end
            return step, nil
        end
        local step, work_err = work()
        if step == nil then
            tx:rollback()
            return nil, work_err
        end
        local _, commit_err = tx:commit()
        if commit_err then return nil, commit_err end
        return step, nil
    end)
end

-- set_icon keeps the icon of the first site of a run.
function M.set_icon(actor: string, page_id: string, sealed: string): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute("UPDATE kickside_browser_runs SET icon = $1 WHERE actor_id = $2 AND page_id = $3 AND icon IS NULL", { sealed, actor, page_id })
    end)
    return err
end

-- make_room deletes the oldest runs of an actor until the others have at most this many bytes and this number. The run that is written
-- now stays, and so does each one whose page is still open: its next step would begin it again without its start.
function M.make_room(actor: string, writes: string, most_bytes: integer, most_runs: integer): error?
    local over: { string } = {}
    local _, err = database.with_db(function(db: any): (any, any)
        local list, list_err = db:query("SELECT page_id, bytes, ended FROM kickside_browser_runs WHERE actor_id = $1 ORDER BY started_at DESC, page_id", { actor })
        if list_err then return nil, list_err end
        local bytes, runs = 0, 1
        for _, run in ipairs(list) do
            if run.page_id == writes then bytes = whole(run.bytes) end
        end
        for _, run in ipairs(list) do
            if run.page_id ~= writes then
                bytes, runs = bytes + whole(run.bytes), runs + 1
                if (runs > most_runs or bytes > most_bytes) and whole(run.ended) == 1 then over[#over + 1] = run.page_id end
            end
        end
        return true, nil
    end)
    if err ~= nil then return err end
    for _, page_id in ipairs(over) do
        local _, drop_err = drop_all("actor_id = $1 AND page_id = $2", { actor, page_id })
        if drop_err ~= nil then return drop_err end
    end
    return nil
end

-- list has the text of the first and of the last step of each run. whose is an actor, or the browser of all its runs.
-- list returns the runs of a person or of a browser, without the ones in the browsers of hidden. before is the last one of the part before.
function M.list(whose: { actor: string?, browser_id: string?, in_browsers: boolean? }, kept: Kept, limit: integer, hidden: { string }, before: Mark?): ({ Run }?, error?)
    return database.with_db(function(db: any): (any, any)
        local args: { any } = { kept.since, kept.now, whose.browser_id or whose.actor }
        local without: { string } = {}
        for _, id in ipairs(hidden) do
            args[#args + 1] = id
            without[#without + 1] = "$" .. tostring(#args)
        end
        local shown = #without > 0 and " AND (r.browser_id IS NULL OR r.browser_id NOT IN (" .. table.concat(without, ", ") .. "))" or ""
        if whose.in_browsers then shown = shown .. " AND r.browser_id IS NOT NULL" end
        local older = ""
        if before ~= nil then
            local at, id = "$" .. tostring(#args + 1), "$" .. tostring(#args + 2)
            args[#args + 1], args[#args + 2] = before.started_at, before.page_id
            older = " AND (r.started_at < " .. at .. " OR r.started_at = " .. at .. " AND r.page_id > " .. id .. ")"
        end
        args[#args + 1] = limit
        local got, err = db:query([[SELECT r.page_id, r.actor_id, r.started_at, r.last_at, r.steps, r.ended, r.result, r.source, r.icon, a.sealed AS first_step,
                (SELECT MAX(p.step) FROM kickside_browser_run_steps p WHERE p.actor_id = r.actor_id AND p.page_id = r.page_id AND p.picture_file IS NOT NULL) AS last_picture,
                r.browser_id, b.owner_id AS browser_owner, b.name AS browser_name
            FROM kickside_browser_runs r
            LEFT JOIN kickside_browsers b ON b.component_id = r.browser_id
            LEFT JOIN kickside_browser_run_steps a ON a.actor_id = r.actor_id AND a.page_id = r.page_id AND a.step = 1
            WHERE ]] .. M.KEPT .. " AND r.steps > 0 AND " .. (whose.browser_id ~= nil and "r.browser_id" or "r.actor_id") .. " = $3" .. shown .. older .. " ORDER BY r.started_at DESC, r.page_id LIMIT $" .. tostring(#args), args)
        if err then return nil, err end
        local list: { Run } = {}
        for _, raw in ipairs(got) do
            list[#list + 1] = { page_id = raw.page_id, actor = raw.actor_id, browser_id = raw.browser_id, browser_owner = raw.browser_owner, browser_name = raw.browser_name,
                started_at = whole(raw.started_at), last_at = whole(raw.last_at), steps = whole(raw.steps),
                ended = whole(raw.ended) == 1, result = raw.result, source = raw.source, first = raw.first_step, icon = raw.icon, picture = math.tointeger(tonumber(raw.last_picture)) }
        end
        return list, nil
    end)
end

-- attach gives the run of a page to the browser that its first sign-in made.
function M.attach(actor: string, page_id: string, browser_id: string, keep_until: integer?): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute("UPDATE kickside_browser_runs SET browser_id = $1, keep_until = $2 WHERE actor_id = $3 AND page_id = $4 AND browser_id IS NULL",
            { browser_id, keep_until or sql.as.null(), actor, page_id })
    end)
    return err
end

-- used returns the browsers that a person has a run in.
function M.used(actor: string): ({ string }?, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query([[SELECT DISTINCT r.browser_id FROM kickside_browser_runs r JOIN kickside_browsers b ON b.component_id = r.browser_id WHERE r.actor_id = $1]], { actor })
        if err then return nil, err end
        local list: { string } = {}
        for i, raw in ipairs(got) do list[i] = raw.browser_id end
        return list, nil
    end)
end

-- of_page returns who ran a page, and its browser: { actor, browser_id }.
function M.of_page(page_id: string): ({ any }?, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT actor_id, browser_id FROM kickside_browser_runs WHERE page_id = $1", { page_id })
        if err then return nil, err end
        local list: { any } = {}
        for _, raw in ipairs(got) do list[#list + 1] = { actor = raw.actor_id, browser_id = raw.browser_id } end
        return list, nil
    end)
end

function M.steps(actor: string, page_id: string, kept: Kept): ({ Step }?, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query([[SELECT s.step, s.at, s.sealed, CASE WHEN s.picture_file IS NULL THEN 0 ELSE 1 END AS has_picture
            FROM kickside_browser_run_steps s JOIN kickside_browser_runs r ON r.actor_id = s.actor_id AND r.page_id = s.page_id
            WHERE ]] .. M.KEPT .. " AND s.actor_id = $3 AND s.page_id = $4 ORDER BY s.step", { kept.since, kept.now, actor, page_id })
        if err then return nil, err end
        local list: { Step } = {}
        for _, raw in ipairs(got) do list[#list + 1] = { step = whole(raw.step), at = whole(raw.at), sealed = raw.sealed, has_picture = whole(raw.has_picture) == 1 } end
        return list, nil
    end)
end

-- picture_file returns the address of the picture of a step. It is false when the step has none.
function M.picture_file(actor: string, page_id: string, step: integer, kept: Kept): (any, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query([[SELECT s.picture_file FROM kickside_browser_run_steps s JOIN kickside_browser_runs r ON r.actor_id = s.actor_id AND r.page_id = s.page_id
            WHERE ]] .. M.KEPT .. " AND s.actor_id = $3 AND s.page_id = $4 AND s.step = $5", { kept.since, kept.now, actor, page_id, step })
        if err then return nil, err end
        local row = got[1]
        return row ~= nil and row.picture_file or false, nil
    end)
end

function M.delete(actor: string, page_id: string): (boolean?, error?)
    local gone, err = drop_all("actor_id = $1 AND page_id = $2", { actor, page_id })
    if gone == nil then return nil, err end
    return gone > 0, nil
end

-- forget deletes all runs of an actor.
function M.forget(actor: string): (integer?, error?)
    return drop_all("actor_id = $1", { actor })
end

-- forget_browser deletes all runs of a browser.
function M.forget_browser(browser_id: string): error?
    local _, err = drop_all("browser_id = $1", { browser_id })
    return err
end

-- keep gives the runs of a browser a number of days, or the time that the app sets.
function M.keep(browser_id: string, days: integer?): error?
    local _, err = database.with_db(function(db: any): (any, any)
        if days == nil then return db:execute("UPDATE kickside_browser_runs SET keep_until = NULL WHERE browser_id = $1", { browser_id }) end
        return db:execute("UPDATE kickside_browser_runs SET keep_until = started_at + $1 WHERE browser_id = $2", { days * 86400, browser_id })
    end)
    return err
end

-- purge deletes at most this many of the runs that started before a time and have no time of their own, the oldest first, and returns
-- their number.
function M.purge(since: integer, most: integer): (integer?, error?)
    return drop_all("keep_until IS NULL AND started_at <= $1 ORDER BY started_at LIMIT $2", { since, most })
end

-- purge_over does the same for the runs whose own time is over.
function M.purge_over(now: integer, most: integer): (integer?, error?)
    return drop_all("keep_until <= $1 ORDER BY keep_until LIMIT $2", { now, most })
end

-- next_over returns the earliest end of a run with a time of its own, or false.
function M.next_over(): (any, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT MIN(keep_until) AS at FROM kickside_browser_runs")
        if err then return nil, err end
        return got[1] ~= nil and math.tointeger(tonumber(got[1].at)) or false, nil
    end)
end

-- first_start returns the start of the oldest run that stays for the time of the app, or false.
function M.first_start(): (any, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT MIN(started_at) AS at FROM kickside_browser_runs WHERE keep_until IS NULL")
        if err then return nil, err end
        return got[1] ~= nil and math.tointeger(tonumber(got[1].at)) or false, nil
    end)
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The table of the browsers: which component has which sign-in.
local sql = require("sql")
local database = require("db")
local types = require("types")
local session_rows = require("session_rows")
local run_rows = require("run_rows")

type Row = types.BrowserRow

local M = {}

local function whole(value: any): integer return math.tointeger(tonumber(value)) or 0 end

-- add takes a name for a component. It returns false when the owner has this name already.
function M.add(row: Row): (boolean?, error?)
    return database.with_db(function(db: any): (any, any)
        local done, err = db:execute("INSERT INTO kickside_browsers (component_id, owner_id, name) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING",
            { row.component_id, row.owner_id, row.name })
        if err then return nil, err end
        return whole(done.rows_affected) > 0, nil
    end)
end

-- by_id and by_name return a row, or false.
function M.by_id(component_id: string): (any, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT component_id, owner_id, name FROM kickside_browsers WHERE component_id = $1", { component_id })
        if err then return nil, err end
        return got[1] or false, nil
    end)
end

-- set_icon without an icon takes it away.
function M.set_icon(component_id: string, sealed: string?): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute("UPDATE kickside_browsers SET icon = $1 WHERE component_id = $2", { sealed or sql.as.null(), component_id })
    end)
    return err
end

-- shown adds to each browser the last step with a picture of its last run that is still kept.
function M.shown(out: { [string]: types.BrowserState }, kept: types.Kept): error?
    local args: { any } = { kept.since, kept.now }
    local places: { string } = {}
    for id in pairs(out) do
        args[#args + 1] = id
        places[#places + 1] = "$" .. tostring(#args)
    end
    if #places == 0 then return nil end
    local got, err = database.with_db(function(db: any): (any, any) return db:query([[SELECT r.browser_id, s.actor_id, s.page_id, s.step, s.sealed
        FROM kickside_browsers b
        JOIN kickside_browser_runs r ON r.browser_id = b.component_id AND (r.actor_id, r.page_id) = (SELECT l.actor_id, l.page_id FROM kickside_browser_runs l
            WHERE l.browser_id = b.component_id AND l.steps > 0 ORDER BY l.started_at DESC, l.page_id, l.actor_id LIMIT 1) AND ]] .. run_rows.KEPT .. [[

        JOIN kickside_browser_run_steps s ON s.actor_id = r.actor_id AND s.page_id = r.page_id AND s.step = (SELECT MAX(p.step) FROM kickside_browser_run_steps p
            WHERE p.actor_id = r.actor_id AND p.page_id = r.page_id AND p.picture_file IS NOT NULL)
        WHERE b.component_id IN (]] .. table.concat(places, ", ") .. ")", args) end)
    if err ~= nil or got == nil then return err end
    for _, raw in ipairs(got) do
        local state = out[raw.browser_id]
        if state ~= nil then state.shown = { actor = raw.actor_id, page_id = raw.page_id, step = whole(raw.step), sealed = raw.sealed } end
    end
    return nil
end

-- states returns the browsers of these components by their id, each with its sign-in, its last run and its icon. A component without a row is on its way out.
function M.states(component_ids: { string }, now: integer): ({ [string]: types.BrowserState }?, error?)
    local out: { [string]: types.BrowserState } = {}
    if #component_ids == 0 then return out, nil end
    return database.with_db(function(db: any): (any, any)
        local args: { any } = { now }
        local places: { string } = {}
        for i, id in ipairs(component_ids) do
            args[i + 1] = id
            places[i] = "$" .. tostring(i + 1)
        end
        local got, err = db:query([[SELECT b.component_id, b.owner_id, b.name AS browser_name, b.icon,
                s.name, s.version, s.bytes, s.cookies, s.origins, s.saved_at, s.expires_at, s.last_used_at,
                (SELECT MAX(r.last_at) FROM kickside_browser_runs r WHERE r.browser_id = b.component_id) AS last_run_at
            FROM kickside_browsers b
            LEFT JOIN kickside_browser_sessions s ON s.actor_id = b.owner_id AND s.name = b.name AND s.expires_at > $1
            WHERE b.component_id IN (]] .. table.concat(places, ", ") .. ")", args)
        if err then return nil, err end
        for _, raw in ipairs(got) do
            out[raw.component_id] = { row = { component_id = raw.component_id, owner_id = raw.owner_id, name = raw.browser_name },
                session = raw.version ~= nil and session_rows.row_of(raw) or nil, last_run_at = math.tointeger(tonumber(raw.last_run_at)), icon = raw.icon }
        end
        return out, nil
    end)
end

function M.by_name(owner: string, name: string): (any, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT component_id, owner_id, name FROM kickside_browsers WHERE owner_id = $1 AND name = $2", { owner, name })
        if err then return nil, err end
        return got[1] or false, nil
    end)
end

function M.count(owner: string): (integer?, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT COUNT(*) AS n FROM kickside_browsers WHERE owner_id = $1", { owner })
        if err then return nil, err end
        return whole(got[1].n), nil
    end)
end

function M.delete(component_id: string): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute("DELETE FROM kickside_browsers WHERE component_id = $1", { component_id })
    end)
    return err
end

-- forget deletes the names of an account. The components go with the account.
function M.forget(owner: string): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute("DELETE FROM kickside_browsers WHERE owner_id = $1", { owner })
    end)
    return err
end

return M

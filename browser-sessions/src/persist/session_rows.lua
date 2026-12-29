-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The table of the sessions. Each function works on the rows of one actor, except purge.
local database = require("db")
local types = require("types")

type Row = types.Session

local M = {}

local META = "name, version, bytes, cookies, origins, saved_at, expires_at, last_used_at"

local with_db = database.with_db

local function whole(value: any): integer return math.tointeger(tonumber(value)) or 0 end

-- row_of reads a row of the table into the shape of a session.
function M.row_of(raw: any): Row
    return { name = raw.name, version = raw.version, sealed = raw.sealed, bytes = whole(raw.bytes), cookies = whole(raw.cookies),
        origins = whole(raw.origins), saved_at = whole(raw.saved_at), expires_at = whole(raw.expires_at),
        last_used_at = math.tointeger(tonumber(raw.last_used_at)) }
end

-- get returns the session of a name with its encrypted state, or false.
function M.get(actor: string, name: string, now: integer): (any, error?)
    return with_db(function(db: any): (any, any)
        local rows, err = db:query("SELECT " .. META .. ", sealed FROM kickside_browser_sessions WHERE actor_id = $1 AND name = $2 AND expires_at > $3", { actor, name, now })
        if err then return nil, err end
        return rows[1] ~= nil and M.row_of(rows[1]) or false, nil
    end)
end

-- find returns the session of a name without its state, or false.
function M.find(actor: string, name: string, now: integer): (any, error?)
    return with_db(function(db: any): (any, any)
        local rows, err = db:query("SELECT " .. META .. " FROM kickside_browser_sessions WHERE actor_id = $1 AND name = $2 AND expires_at > $3", { actor, name, now })
        if err then return nil, err end
        return rows[1] ~= nil and M.row_of(rows[1]) or false, nil
    end)
end

-- keep gives a session another number of days, from its last save.
function M.keep(actor: string, name: string, days: integer): error?
    local _, err = with_db(function(db: any): (any, any)
        return db:execute("UPDATE kickside_browser_sessions SET expires_at = saved_at + $1 WHERE actor_id = $2 AND name = $3", { days * 86400, actor, name })
    end)
    return err
end

function M.list(actor: string, now: integer): ({ Row }?, error?)
    return with_db(function(db: any): (any, any)
        local rows, err = db:query("SELECT " .. META .. " FROM kickside_browser_sessions WHERE actor_id = $1 AND expires_at > $2 ORDER BY name", { actor, now })
        if err then return nil, err end
        local list: { Row } = {}
        for _, raw in ipairs(rows) do list[#list + 1] = M.row_of(raw) end
        return list, nil
    end)
end

-- used notes that a page starts with a session now.
function M.used(actor: string, name: string, now: integer): error?
    local _, err = with_db(function(db: any): (any, any)
        return db:execute("UPDATE kickside_browser_sessions SET last_used_at = $1 WHERE actor_id = $2 AND name = $3", { now, actor, name })
    end)
    return err
end

-- put writes a session and returns "saved" or "stale". A session that is there is replaced only at the expected version.
function M.put(actor: string, row: Row, expected: string?): (string?, error?)
    return with_db(function(db: any): (any, any)
        if expected ~= nil then
            local done, err = db:execute([[UPDATE kickside_browser_sessions
                SET version = $1, sealed = $2, bytes = $3, cookies = $4, origins = $5, saved_at = $6, expires_at = $7
                WHERE actor_id = $8 AND name = $9 AND version = $10 AND expires_at > $11]],
                { row.version, row.sealed, row.bytes, row.cookies, row.origins, row.saved_at, row.expires_at, actor, row.name, expected, row.saved_at })
            if err then return nil, err end
            return whole(done.rows_affected) > 0 and "saved" or "stale", nil
        end
        local _, clean_err = db:execute("DELETE FROM kickside_browser_sessions WHERE actor_id = $1 AND expires_at <= $2", { actor, row.saved_at })
        if clean_err then return nil, clean_err end
        local done, err = db:execute([[INSERT INTO kickside_browser_sessions
            (actor_id, name, version, sealed, bytes, cookies, origins, saved_at, expires_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) ON CONFLICT (actor_id, name) DO NOTHING]],
            { actor, row.name, row.version, row.sealed, row.bytes, row.cookies, row.origins, row.saved_at, row.expires_at })
        if err then return nil, err end
        return whole(done.rows_affected) > 0 and "saved" or "stale", nil
    end)
end

function M.delete(actor: string, name: string, now: integer): (boolean?, error?)
    return with_db(function(db: any): (any, any)
        local done, err = db:execute("DELETE FROM kickside_browser_sessions WHERE actor_id = $1 AND name = $2 AND expires_at > $3", { actor, name, now })
        if err then return nil, err end
        return whole(done.rows_affected) > 0, nil
    end)
end

-- forget deletes all sessions of an actor.
function M.forget(actor: string): (integer?, error?)
    return with_db(function(db: any): (any, any)
        local done, err = db:execute("DELETE FROM kickside_browser_sessions WHERE actor_id = $1", { actor })
        if err then return nil, err end
        return whole(done.rows_affected), nil
    end)
end

-- next_end returns the time of the next end of a session, or false.
function M.next_end(): (any, error?)
    return with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT MIN(expires_at) AS at FROM kickside_browser_sessions")
        if err then return nil, err end
        return got[1] ~= nil and math.tointeger(tonumber(got[1].at)) or false, nil
    end)
end

-- purge deletes all sessions that are over and returns their number.
function M.purge(now: integer): (integer?, error?)
    return with_db(function(db: any): (any, any)
        local done, err = db:execute("DELETE FROM kickside_browser_sessions WHERE expires_at <= $1", { now })
        if err then return nil, err end
        return whole(done.rows_affected), nil
    end)
end

return M

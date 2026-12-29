-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The table of the open requests to a person.
local database = require("db")
local types = require("types")

local M = {}

local FIELDS = "actor_id, handoff_id, page_id, browser_id, flow_id, signal_id, ends"

local function request(raw: any): types.Request
    return { actor = raw.actor_id, handoff_id = raw.handoff_id, page_id = raw.page_id, browser_id = raw.browser_id, dataflow_id = raw.flow_id, signal_id = raw.signal_id,
        ends = math.tointeger(tonumber(raw.ends)) or 0 }
end

-- write keeps a request, and what is new about one that is there.
function M.write(one: types.Request): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute([[INSERT INTO kickside_browser_requests (actor_id, handoff_id, page_id, browser_id, flow_id, signal_id, ends) VALUES ($1, $2, $3, $4, $5, $6, $7)
            ON CONFLICT (actor_id, handoff_id) DO UPDATE SET browser_id = COALESCE(excluded.browser_id, kickside_browser_requests.browser_id),
            flow_id = COALESCE(excluded.flow_id, kickside_browser_requests.flow_id), signal_id = COALESCE(excluded.signal_id, kickside_browser_requests.signal_id), ends = excluded.ends]],
            { one.actor, one.handoff_id, one.page_id, one.browser_id, one.dataflow_id, one.signal_id, one.ends })
    end)
    return err
end

-- read returns a request, or false when it is not there.
function M.read(actor: string, handoff_id: string): (any, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT " .. FIELDS .. " FROM kickside_browser_requests WHERE actor_id = $1 AND handoff_id = $2", { actor, handoff_id })
        if err then return nil, err end
        return got[1] ~= nil and request(got[1]) or false, nil
    end)
end

function M.delete(actor: string, handoff_id: string): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute("DELETE FROM kickside_browser_requests WHERE actor_id = $1 AND handoff_id = $2", { actor, handoff_id })
    end)
    return err
end

-- list returns the requests after one of them.
function M.list(after: types.Request?, most: integer): ({ types.Request }?, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT " .. FIELDS .. [[ FROM kickside_browser_requests WHERE actor_id > $1 OR (actor_id = $1 AND handoff_id > $2)
            ORDER BY actor_id, handoff_id LIMIT $3]], { after ~= nil and after.actor or "", after ~= nil and after.handoff_id or "", most })
        if err then return nil, err end
        local list: { types.Request } = {}
        for i, raw in ipairs(got) do list[i] = request(raw) end
        return list, nil
    end)
end

function M.forget(actor: string): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute("DELETE FROM kickside_browser_requests WHERE actor_id = $1", { actor })
    end)
    return err
end

return M

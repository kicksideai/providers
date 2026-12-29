-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The connection to the database that the app chose with the requirement target_db.
local sql = require("sql")
local registry = require("registry")

local M = {}

local CONFIG = "kickside.browser_sessions.persist:db_config"

-- with_db gives the work a connection. The error of a statement stays here: it can have a value of a row in it.
function M.with_db(work: (any) -> (any, any)): (any, error?)
    local entry = registry.get(CONFIG)
    local id = entry ~= nil and entry.meta ~= nil and entry.meta.db_id or nil
    if type(id) ~= "string" then return nil, errors.new({ kind = errors.INVALID, retryable = false, message = "no database is set for target_db" }) end
    local db, err = sql.get(id)
    if err or db == nil then return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "the database is not available" }) end
    local result, work_err = work(db)
    db:release()
    if work_err ~= nil then return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "the database refused a statement" }) end
    return result, nil
end

return M

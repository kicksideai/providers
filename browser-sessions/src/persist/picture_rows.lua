-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The list of files that no step has: files that are written now, and files of deleted steps. A file is on the list before it is written, and
-- comes back to it in the transaction that deletes its step, so no crash leaves a file that nobody knows.
local time = require("time")
local logger = require("logger")
local database = require("db")
local picture_files = require("picture_files")

local M = {}

-- A step takes its file off the list long before this time.
local WRITE_SECONDS = 600
local AGAIN_SECONDS = 3600
local AT_ONCE = 500

-- promise puts a file on the list before it is written.
function M.promise(address: string): error?
    local _, err = database.with_db(function(db: any): (any, any)
        return db:execute("INSERT INTO kickside_browser_loose_pictures (file, due) VALUES ($1, $2)", { address, time.now():unix() + WRITE_SECONDS })
    end)
    return err
end

-- take gives a file to a step, in the transaction of the step. It is false when the file is not on the list any more.
function M.take(tx: any, address: string): (boolean?, any)
    local done, err = tx:execute("DELETE FROM kickside_browser_loose_pictures WHERE file = $1", { address })
    if err then return nil, err end
    return (math.tointeger(tonumber(done.rows_affected)) or 0) == 1, nil
end

-- loosen puts the files of a run on the list, in the transaction that deletes the run.
function M.loosen(tx: any, actor: string, page_id: string): any
    local _, err = tx:execute([[INSERT INTO kickside_browser_loose_pictures (file, due)
        SELECT DISTINCT picture_file, CAST($1 AS BIGINT) FROM kickside_browser_run_steps WHERE actor_id = $2 AND page_id = $3 AND picture_file IS NOT NULL]],
        { time.now():unix(), actor, page_id })
    return err
end

-- clear deletes the files whose time has come. A file that the storage does not delete stays on the list for the next hour. It returns the
-- number of files, and whether more wait.
function M.clear(): (integer?, boolean, error?)
    local now = time.now():unix()
    local got, err = database.with_db(function(db: any): (any, any)
        return db:query("SELECT file FROM kickside_browser_loose_pictures WHERE due <= $1 ORDER BY due LIMIT $2", { now, AT_ONCE })
    end)
    if err ~= nil or got == nil then return nil, false, err end
    if #got == 0 then return 0, false, nil end
    local all: { string } = {}
    for i, row in ipairs(got) do all[i] = row.file end
    local left, failure = picture_files.remove(all)
    if failure ~= nil then logger:error("pictures of deleted runs were not deleted", { count = #left, reason = tostring(failure):sub(1, 300) }) end
    local stays: { [string]: boolean } = {}
    for _, address in ipairs(left) do stays[address] = true end
    local _, write_err = database.with_db(function(db: any): (any, any)
        for _, address in ipairs(all) do
            local row_err: any = nil
            if stays[address] then
                _, row_err = db:execute("UPDATE kickside_browser_loose_pictures SET due = $1 WHERE file = $2", { now + AGAIN_SECONDS, address })
            else
                _, row_err = db:execute("DELETE FROM kickside_browser_loose_pictures WHERE file = $1", { address })
            end
            if row_err then return nil, row_err end
        end
        return true, nil
    end)
    if write_err ~= nil then return nil, false, write_err end
    return #all - #left, #all == AT_ONCE, nil
end

-- next_due returns the time of the next file, or false.
function M.next_due(): (any, error?)
    return database.with_db(function(db: any): (any, any)
        local got, err = db:query("SELECT MIN(due) AS at FROM kickside_browser_loose_pictures")
        if err then return nil, err end
        return got[1] ~= nil and math.tointeger(tonumber(got[1].at)) or false, nil
    end)
end

return M

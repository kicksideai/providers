-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Durable per-connection Telegram polling offset store backed by the host
-- target_db linked to kickside.telegram.polling:polling.service.
--
-- Keeps polling cursor state completely separate from component public metadata
-- so background workers require no user actor and offset advances never emit
-- component lifecycle events or wake the polling hub.

local sql = require("sql")
local registry = require("registry")
local time = require("time")

local M = {}

local SERVICE_ID = "kickside.telegram.polling:polling.service"
local BOOTLOADER_ID = "wippy.bootloader:bootloader.service"

local ensured_dbs: { [string]: boolean } = {}

local function polling_db_id(): (string?, error?)
    local entry, err = registry.get(SERVICE_ID)
    if err or type(entry) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "telegram polling service metadata unavailable: " .. tostring(err),
        })
    end
    local data = (entry :: any).data
    local lifecycle = type(data) == "table" and (data :: any).lifecycle or nil
    local deps = type(lifecycle) == "table" and (lifecycle :: any).depends_on or nil
    if type(deps) == "table" then
        for _, dep in ipairs(deps :: { any }) do
            if type(dep) == "string" and dep ~= "" and dep ~= BOOTLOADER_ID then
                return dep, nil
            end
        end
    end
    return nil, errors.new({
        kind = errors.UNAVAILABLE,
        retryable = true,
        message = "kickside.telegram.polling:target_db is not linked to polling.service",
    })
end

local function with_db(fn: (any) -> (any?, error?)): (any?, error?)
    local db_id, id_err = polling_db_id()
    if id_err or not db_id then return nil, id_err end
    local db, open_err = sql.get(db_id :: string)
    if open_err or not db then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "telegram polling database unavailable: " .. tostring(open_err),
        })
    end
    if not ensured_dbs[db_id :: string] then
        local _, ddl_err = db:execute([[
            CREATE TABLE IF NOT EXISTS kickside_telegram_polling_offsets (
                component_id TEXT PRIMARY KEY,
                polling_offset BIGINT NOT NULL,
                updated_at TEXT NOT NULL
            )
        ]])
        if ddl_err then
            db:release()
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                retryable = true,
                message = "telegram polling offset schema init failed: " .. tostring(ddl_err),
            })
        end
        ensured_dbs[db_id :: string] = true
    end
    local res, fn_err = fn(db)
    db:release()
    return res, fn_err
end

function M.load(component_id: string): (number?, error?)
    if type(component_id) ~= "string" or component_id == "" then return nil, nil end
    local val, err = with_db(function(db: any): (any?, error?)
        local rows, qerr = db:query(
            "SELECT polling_offset FROM kickside_telegram_polling_offsets WHERE component_id = $1",
            { component_id }
        )
        if qerr then return nil, qerr end
        if type(rows) ~= "table" or type(rows[1]) ~= "table" then return nil, nil end
        local raw = tonumber((rows[1] :: any).polling_offset)
        if raw and raw == raw and raw >= 0 and raw < math.huge and raw == math.floor(raw) then
            return raw, nil
        end
        return nil, nil
    end)
    if err then return nil, err end
    return type(val) == "number" and (val :: number) or nil, nil
end

function M.save(component_id: string, offset: number): (boolean, error?)
    if type(component_id) ~= "string" or component_id == "" then
        return false, errors.new({ kind = errors.INVALID, message = "component_id is required" })
    end
    if type(offset) ~= "number" or offset ~= offset or offset < 0 or offset == math.huge or offset ~= math.floor(offset) then
        return false, errors.new({ kind = errors.INVALID, message = "polling offset must be a nonnegative integer" })
    end
    local now = time.now():utc():format(time.RFC3339)
    local _, err = with_db(function(db: any): (any?, error?)
        local _, exec_err = db:execute([[
            INSERT INTO kickside_telegram_polling_offsets (component_id, polling_offset, updated_at)
            VALUES ($1, $2, $3)
            ON CONFLICT (component_id) DO UPDATE
                SET polling_offset = CASE
                    WHEN EXCLUDED.polling_offset > kickside_telegram_polling_offsets.polling_offset
                    THEN EXCLUDED.polling_offset
                    ELSE kickside_telegram_polling_offsets.polling_offset
                END,
                updated_at = EXCLUDED.updated_at
        ]], { component_id, offset, now })
        if exec_err then return nil, exec_err end
        return true, nil
    end)
    if err then return false, err end
    return true, nil
end

function M.delete(component_id: string): (boolean, error?)
    if type(component_id) ~= "string" or component_id == "" then return true, nil end
    local _, err = with_db(function(db: any): (any?, error?)
        local _, exec_err = db:execute(
            "DELETE FROM kickside_telegram_polling_offsets WHERE component_id = $1",
            { component_id }
        )
        if exec_err then return nil, exec_err end
        return true, nil
    end)
    if err then return false, err end
    return true, nil
end

function M._reset_cache()
    ensured_dbs = {}
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Durable per-connection Telegram polling offset store backed by the host
-- target_db configured on kickside.telegram.polling:db_config (schema owned by
-- kickside.telegram.migrations:01_polling_offsets).
--
-- Keeps polling cursor state completely separate from component public metadata
-- so background workers require no user actor and offset advances never emit
-- component lifecycle events or wake the polling hub.

local sql = require("sql")
local registry = require("registry")
local time = require("time")

local M = {}

local DB_CONFIG_ID = "kickside.telegram.polling:db_config"

local function polling_db_id(): (string?, error?)
    local entry, err = registry.get(DB_CONFIG_ID)
    if err or type(entry) ~= "table" then
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            retryable = true,
            message = "telegram polling db_config unavailable: " .. tostring(err),
        })
    end
    local meta = (entry :: any).meta
    local db_id = type(meta) == "table" and (meta :: any).db_id or nil
    if type(db_id) == "string" and db_id ~= "" then
        return db_id, nil
    end
    return nil, errors.new({
        kind = errors.UNAVAILABLE,
        retryable = true,
        message = "kickside.telegram.polling:target_db is not configured on db_config",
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
    local ok, res, fn_err = pcall(fn, db)
    db:release()
    if not ok then
        return nil, errors.new({
            kind = errors.INTERNAL,
            retryable = false,
            message = "telegram polling offset store failed: " .. tostring(res),
        })
    end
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
                SET polling_offset = EXCLUDED.polling_offset,
                    updated_at = EXCLUDED.updated_at
                WHERE EXCLUDED.polling_offset > kickside_telegram_polling_offsets.polling_offset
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

return M

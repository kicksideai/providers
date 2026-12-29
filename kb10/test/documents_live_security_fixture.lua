-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local json = require("json")
local uuid = require("uuid")

local NODE_ID = uuid.v7()

local M = {
    CONTENT = { JSON = "application/json" },
    STATUS = { OK = 200, BAD_REQUEST = 400, UNAUTHORIZED = 401, FORBIDDEN = 403, NOT_FOUND = 404, CONFLICT = 409, INTERNAL_ERROR = 500 },
    ACCESS = { READ = 1, WRITE = 2, DELETE = 4, ADMIN = 8 },
    NODE_ID = NODE_ID,
}

function M.reset(opts: any)
    opts = opts or {}
    M.access_mask = opts.access_mask or 3 -- READ | WRITE (not ADMIN)
    M.actor_id = opts.actor_id or "user-1"
    M.actor_meta = opts.actor_meta or { name = "Authenticated Alice" }
    M.body_raw = type(opts.body) == "table" and json.encode(opts.body) or (opts.body or "{}")
    M.status = nil
    M.reply_body = nil
    M.room_calls = {}
    M.sync_calls = 0
end

function M.actor()
    return {
        id = function() return M.actor_id end,
        meta = function() return M.actor_meta end,
    }
end

function M.request()
    return {
        param = function(_, key: string)
            if key == "id" then return "kb-1" end
            if key == "node_id" then return NODE_ID end
            return ""
        end,
        body = function() return M.body_raw, nil end,
    }
end

function M.open(access: integer)
    if M.access_mask % (access * 2) < access then
        M.status = 403
        M.reply_body = { success = false, error = "access denied" }
        return nil, nil, nil
    end
    return {}, "kb-1", nil
end

function M.validate_access(_kb_id: string, access: integer)
    if M.access_mask % (access * 2) >= access then
        return true, nil, nil
    end
    return nil, "access denied", 403
end

function M.reply(_res: any, status: number, payload: any)
    M.status = status
    M.reply_body = payload
end

function M.safe_error(_status: number, err: any) return tostring(err) end
function M.get_store(_kb_id: string) return { id = "store-1" }, nil end

function M.call(_store_id: string, _node_id: string, op: string, payload: any)
    M.room_calls[#M.room_calls + 1] = { op = op, payload = payload }
    return { ok = true, seeded = true, content = "# Live Doc\n[[Other]]", head_seq = 1 }, nil
end

function M.sync_document(_store_id: string, _node_id: string, _content: any)
    M.sync_calls = M.sync_calls + 1
end

return M

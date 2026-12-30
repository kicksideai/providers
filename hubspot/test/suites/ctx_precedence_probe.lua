-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Executes pull_core.pull and object_sink.write under a bound ctx component_id
-- to verify caller-supplied req.component_id / config.connection_id cannot override it (HS-5).
local pull_core = require("pull_core")
local sink = require("sink")
local associations = require("associations")

local function run(args: any): any
    local seen_cids: { string } = {}
    local fake: any = {
        connect = function(cid: string?): (any, any)
            seen_cids[#seen_cids + 1] = tostring(cid or "")
            return { component_id = cid, api_key = "pat" }, nil
        end,
        search_objects = function(): any
            return { success = true, data = { results = {} } }
        end,
        list_objects = function(): any
            return { success = true, data = { results = {} } }
        end,
        create_object = function(): any
            return { success = true, data = { id = "101", properties = {}, updatedAt = "2026-06-01T10:00:00Z" } }
        end,
    }
    if args.mode == "associations" then
        associations.pull({
            component_id = args.req_component_id,
            config = { connection_id = args.cfg_connection_id, from_object_type = "contacts", to_object_type = "companies" },
            limit = 10,
        }, nil, { transport = fake })
        return { seen = seen_cids }
    end
    if args.mode == "pull" then
        local page, err = pull_core.pull({
            component_id = args.req_component_id,
            config = { connection_id = args.cfg_connection_id, object_type = "contacts" },
            limit = 10,
        }, { object_type = "contacts" }, { transport = fake })
        return { seen = seen_cids, page = page, err = err and tostring(err) or nil }
    end
    local res, err = sink.write({
        config = { connection_id = args.cfg_connection_id, object_type = "contacts" },
        sink_op = "upsert",
        input = { properties = { firstname = "Ada" } },
        identity_key = "k1",
        idempotency_key = "idem1",
    }, { object_type = "contacts" }, { transport = fake })
    return { seen = seen_cids, res = res, err = err and tostring(err) or nil }
end

return { run = run }

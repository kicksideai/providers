-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Helper function executed under caller-supplied ctx to verify bound-context
-- precedence for tools (ST-2) and pull_core (ST-1).
local ctx = require("ctx")
local pull_core = require("pull_core")
local transport = require("transport")
local api = require("api")

local function run(args: any)
    local mode = type(args) == "table" and args.mode or ""
    if mode == "pull_bound" then
        local seen_cid = nil
        local prev_connect = transport.connect
        local prev_http = api._http
        transport.connect = function(cid: string?, _write: boolean?)
            seen_cid = cid
            return {
                component_id = cid,
                api_key = "rk_" .. "test_probe_key_12345",
                mode = "test",
                api_base = "https://api.stripe.com",
            }, nil
        end
        api._http = {
            request = function()
                return {
                    status_code = 200,
                    body = '{"data":[{"id":"cus_bound","created":1700000000}],"has_more":false}',
                }, nil
            end,
        }
        local page, err = pull_core.pull("customers", args.pull_args)
        transport.connect = prev_connect
        api._http = prev_http
        return {
            seen_cid = seen_cid,
            ctx_component_id = ctx.get("component_id"),
            page = page,
            err = err and tostring(err) or nil,
        }
    end
    return { ctx_connection_id = ctx.get("connection_id") }
end

return { run = run }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Boot-started test service with NO security.actor (security.actor() == nil)
-- and ONLY least-privilege module_access + module_runtime (+ test reply send),
-- exercising kickside/core/component/src/persist/teardown.lua's canonical
-- "opened without an actor" trusted system teardown path against the live runtime.

local channel = require("channel")
local contract = require("contract")
local security = require("security")

local SERVICE_NAME = "app.s3.test.nil_actor_teardown"

local function main(): integer
    local ok_reg, reg_err = process.registry.register(SERVICE_NAME, nil, process.registry.LOCAL)
    if not ok_reg then
        error("failed to register nil_actor_teardown worker: " .. tostring(reg_err))
    end

    local req_ch = process.listen("delete")
    local ev_ch = process.events()

    while true do
        local r = channel.select({
            ev_ch:case_receive(),
            req_ch:case_receive(),
        })
        if not r then
            break
        end
        if r.channel == ev_ch then
            local ev = r.value
            if type(ev) == "table" and ev.kind == process.event.CANCEL then
                break
            end
        elseif r.channel == req_ch then
            local req = r.value
            if type(req) == "table" and type(req.reply_pid) == "string" and type(req.reply_topic) == "string" then
                local ok_run, reply_or_err = pcall(function(): any
                    local actor = security.actor()
                    local actor_id = ""
                    if actor ~= nil then
                        local ok_id, aid = pcall(function() return (actor :: any):id() end)
                        if ok_id and type(aid) == "string" then
                            actor_id = aid
                        end
                    end
                    if actor_id ~= "" then
                        return {
                            ok = false,
                            err_kind = errors.INTERNAL,
                            err = "expected empty/nil actor ID, got " .. tostring(actor_id),
                        }
                    end
                    local p_access, p1_err = security.policy("kickside.s3.security:module_access")
                    local p_runtime, p2_err = security.policy("kickside.s3.security:module_runtime")
                    local worker_scope, s_err = nil, p1_err or p2_err
                    if not s_err and p_access and p_runtime then
                        worker_scope, s_err = security.new_scope({ p_access, p_runtime })
                    end
                    local del_def, def_err = contract.get("kickside.contract:deletable")
                    if s_err or not worker_scope or def_err or not del_def then
                        return {
                            ok = false,
                            err_kind = errors.INTERNAL,
                            err = tostring(s_err or def_err),
                        }
                    end
                    local del_inst, open_err = del_def:with_scope(worker_scope):open("kickside.s3.connection:connection", {
                        component_id = req.component_id,
                    })
                    if open_err or not del_inst then
                        return {
                            ok = false,
                            err_kind = errors.INTERNAL,
                            err = tostring(open_err),
                        }
                    end
                    local res, del_err = del_inst:delete({})
                    if del_err then
                        local ok_k, k = pcall(function() return (del_err :: any):kind() end)
                        return {
                            ok = false,
                            err_kind = (ok_k and k) or errors.INTERNAL,
                            err = tostring(del_err),
                        }
                    end
                    return { ok = true, res = res }
                end)
                if ok_run then
                    process.send(req.reply_pid, req.reply_topic, reply_or_err)
                else
                    process.send(req.reply_pid, req.reply_topic, {
                        ok = false,
                        err_kind = errors.INTERNAL,
                        err = tostring(reply_or_err),
                    })
                end
            end
        end
    end

    process.unlisten(req_ch)
    pcall(process.registry.unregister, SERVICE_NAME)
    return 0
end

return { main = main }

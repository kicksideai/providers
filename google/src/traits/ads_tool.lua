-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared Google Ads read/write tool implementation following kickside.google.traits
-- conventions (separate read_handler / write_handler entrypoints enforcing the
-- read/write boundary at runtime; connection selected from trait context or auto-discovered).

local ctx = require("ctx")
local ads = require("ads")
local tool_result = require("tool_result")

local M = {}

local READS: { [string]: boolean } = {
    list_accessible_customers = true,
    get_customer = true,
    list_campaigns = true,
    list_ad_groups = true,
    list_keywords = true,
    get_campaign_metrics = true,
    run_gaql_query = true,
}

local WRITES: { [string]: boolean } = {
    update_campaign_status = true,
    update_campaign_budget = true,
    create_campaign_budget = true,
    update_ad_group_status = true,
}

local function connection_id(): string?
    local configured = ctx.get("connection_id")
    if type(configured) == "string" and configured ~= "" then return configured end
    return nil
end

local function deadline_str(): string?
    local d = ctx.get("deadline")
    if type(d) == "string" and d ~= "" then return d end
    return nil
end

local function wrap_result(result: any?, err: error?): (unknown, error?)
    if not result then
        if err and errors.is(err, errors.INVALID) then
            return tool_result.domain_error(tostring(err))
        end
        return nil, err
    end
    if result.success == false then
        return tool_result.domain_error(
            result.error or ("Google Ads API error (HTTP " .. tostring(result.status_code or "error") .. ")"),
            result
        )
    end
    return tool_result.ok(result)
end

local function dispatch(args: any, mode: string): (unknown, error?)
    local input: { [string]: any } = type(args) == "table" and (args :: { [string]: any }) or {}
    local action = input.action

    if mode == "read" then
        if type(action) == "string" and WRITES[action] then
            return tool_result.fail(
                errors.PERMISSION_DENIED,
                "write action '" .. action .. "' is not permitted on read-only tool",
                { code = "invalid_action", action = action }
            )
        end
        if type(action) ~= "string" or not READS[action] then
            return tool_result.domain_error(
                "unknown read action '" .. tostring(action) .. "'",
                { code = "invalid_action" }
            )
        end
    else
        if type(action) == "string" and READS[action] then
            return tool_result.fail(
                errors.PERMISSION_DENIED,
                "read action '" .. action .. "' is not permitted on write tool",
                { code = "invalid_action", action = action }
            )
        end
        if type(action) ~= "string" or not WRITES[action] then
            return tool_result.domain_error(
                "unknown write action '" .. tostring(action) .. "'",
                { code = "invalid_action" }
            )
        end
        if input.confirm ~= true then
            return tool_result.domain_error("Explicit confirmation (confirm: true) is required for Google Ads write actions")
        end
    end

    local cid = connection_id()
    local dl = deadline_str()

    if action == "list_accessible_customers" then
        local res, err = ads.list_accessible_customers(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "get_customer" then
        local res, err = ads.get_customer(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "list_campaigns" then
        local res, err = ads.list_campaigns(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "list_ad_groups" then
        local res, err = ads.list_ad_groups(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "list_keywords" then
        local res, err = ads.list_keywords(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "get_campaign_metrics" then
        local res, err = ads.get_campaign_metrics(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "run_gaql_query" then
        local res, err = ads.run_gaql_query(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "update_campaign_status" then
        local res, err = ads.update_campaign_status(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "update_campaign_budget" then
        local res, err = ads.update_campaign_budget(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "create_campaign_budget" then
        local res, err = ads.create_campaign_budget(cid, input, dl)
        return wrap_result(res, err)
    elseif action == "update_ad_group_status" then
        local res, err = ads.update_ad_group_status(cid, input, dl)
        return wrap_result(res, err)
    end

    return tool_result.domain_error("unknown action '" .. tostring(action) .. "'")
end

function M.read_handler(args: any): (unknown, error?)
    return dispatch(args, "read")
end

function M.write_handler(args: any): (unknown, error?)
    return dispatch(args, "write")
end

return M

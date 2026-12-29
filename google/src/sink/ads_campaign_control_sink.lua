-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Idempotent at_most_once Google Ads campaign control sink (kickside.data:writable)
-- consolidated onto kickside.google.client:ads.

local ctx = require("ctx")
local hash = require("hash")
local ads = require("ads")
local ads_gaql = require("ads_gaql")
local writable = require("writable")

local M = {}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function error_details(err: any): { [string]: any }?
    if type(err) ~= "userdata" then return nil end
    local ok, det = pcall(function() return (err :: any):details() end)
    if ok and type(det) == "table" then return det :: { [string]: any } end
    return nil
end

local function is_capacity_error(err: any): boolean
    if type(err) ~= "userdata" or not errors.is(err, errors.RATE_LIMITED) then return false end
    local det = error_details(err)
    return det ~= nil and det.scope == "capacity"
end

local function failure(
    code: string,
    message: string,
    retriable: boolean,
    scope: string,
    retry_after_ms: number?,
    provider_code: string?,
    details: { [string]: any }?
): { [string]: any }
    local err_obj: { [string]: any } = {
        code = code,
        message = tostring(message),
        retriable = retriable,
        scope = scope,
    }
    if code == "auth_expired" then err_obj.auth_expired = true end
    if type(provider_code) == "string" and provider_code ~= "" then err_obj.provider_code = provider_code end
    if type(details) == "table" then err_obj.details = details end
    local out: { [string]: any } = { success = false, error = err_obj }
    if type(retry_after_ms) == "number" and retry_after_ms >= 0 then
        local ms = math.floor(retry_after_ms)
        err_obj.retry_after_ms = ms
        out.retry_after_ms = ms
    end
    return out
end

local function from_api_failure(res: any, action: string): { [string]: any }
    local rt = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(rt.status_code) or 0
    local msg = action .. ": " .. tostring(rt.error or "Google Ads request failed")
    local retry_ms = tonumber(rt.retry_after_ms)
    local pcode = type(rt.provider_code) == "string" and rt.provider_code or nil
    if rt.error_kind == "needs_reauth" or status == 401 then
        return failure("auth_expired", msg, false, "connection", nil, pcode)
    end
    -- Ambiguous 2xx mutation missing resourceName maps to provider_unavailable
    -- (retriable = true, scope = "provider") so at_most_once marks UNCERTAIN.
    if rt.error_kind == "ambiguous_mutation" or rt.error_kind == "invalid_response" then
        return failure("provider_unavailable", msg, true, "provider", retry_ms, pcode)
    end
    if rt.error_kind == "rate_limited" or status == 429 then
        return failure("rate_limited", msg, true, "provider", retry_ms or 1000, pcode)
    end
    if status == 403 then return failure("permission_denied", msg, false, "connection", nil, pcode) end
    if status == 404 then return failure("not_found", msg, false, "item", nil, pcode) end
    if status == 409 then return failure("conflict", msg, true, "item", nil, pcode) end
    if status == 400 or status == 422 then return failure("invalid_request", msg, false, "item", nil, pcode) end
    if status >= 500 or status == 0 then return failure("provider_unavailable", msg, true, "provider", retry_ms, pcode) end
    return failure("provider_error", msg, false, "item", nil, pcode)
end

-- Maps service errors cleanly; NEVER leaks raw PERMISSION_DENIED RPC errors
-- so at_most_once pre-send failures never strand in UNCERTAIN.
local function map_service_error(err: error, is_connection_stage: boolean): (any?, error?)
    if is_capacity_error(err) then return nil, err end
    local det = error_details(err)
    if det and det.reason == "customer_id_not_allowed" then
        return failure("invalid_request", tostring(err), false, "item", nil, nil, {
            reason = "customer_id_not_allowed",
            customer_id = det.customer_id,
        }), nil
    end
    if det and det.reason == "budget_cap_exceeded" then
        return failure("invalid_request", tostring(err), false, "item", nil, nil, {
            reason = "budget_cap_exceeded",
            amount_micros = det.amount_micros,
            max_daily_budget_micros = det.max_daily_budget_micros,
        }), nil
    end
    if errors.is(err, errors.PERMISSION_DENIED) then
        if det and (det.code == "needs_reauth" or det.code == "google_ads_scope_required") then
            return failure("auth_expired", tostring(err), false, "connection"), nil
        end
        return failure("permission_denied", tostring(err), false, "connection"), nil
    end
    if errors.is(err, errors.NOT_FOUND) then
        return failure("not_found", tostring(err), false, "connection"), nil
    end
    if errors.is(err, errors.INVALID) then
        if is_connection_stage then return failure("invalid_config", tostring(err), false, "connection"), nil end
        return failure("invalid_request", tostring(err), false, "item"), nil
    end
    if errors.is(err, errors.RATE_LIMITED) then
        local delay = det and tonumber(det.retry_after_ms) or 1000
        return failure("rate_limited", tostring(err), true, "provider", delay), nil
    end
    return failure("provider_unavailable", tostring(err), true, "provider"), nil
end

local function extract_dest_ref(req: { [string]: any }): (any?, boolean)
    if req.dest_ref ~= nil then return req.dest_ref, true end
    if type(req.dest_refs) == "table" then
        local slot = trim(req.map_slot)
        if slot == "" then slot = "default" end
        local receipt = (req.dest_refs :: { [string]: any })[slot]
        if type(receipt) == "table" and (receipt :: { [string]: any }).dest_ref ~= nil then
            return (receipt :: { [string]: any }).dest_ref, true
        end
    end
    return nil, false
end

local function validate_dest_ref(raw: any): ({ customer_id: string, campaign_id: string, resource_name: string }?, { [string]: any }?)
    if type(raw) ~= "table" then
        return nil, failure("invalid_request", "dest_ref must be an object with customer_id, campaign_id, and resource_name", false, "item")
    end
    local dr = raw :: { [string]: any }
    local cid, cid_err = ads_gaql.validate_customer_id(dr.customer_id, "dest_ref.customer_id")
    if not cid then return nil, failure("invalid_request", tostring(cid_err), false, "item") end
    local camp_id, camp_err = ads_gaql.validate_entity_id(dr.campaign_id, "dest_ref.campaign_id")
    if not camp_id then return nil, failure("invalid_request", tostring(camp_err), false, "item") end
    local rn, parsed_id, rn_err = ads_gaql.validate_resource_name(dr.resource_name, cid :: string, "campaigns", "dest_ref.resource_name")
    if not rn or parsed_id ~= camp_id then
        return nil, failure("invalid_request", tostring(rn_err or "dest_ref.resource_name does not match customer_id/campaign_id"), false, "item")
    end
    return { customer_id = cid :: string, campaign_id = camp_id :: string, resource_name = rn :: string }, nil
end

local function resolve_deadline(req: { [string]: any }): string?
    local d = trim(ctx.get("deadline"))
    if d == "" then d = trim(req.deadline) end
    return d ~= "" and d or nil
end

local function state_version(status: string?, daily_budget_micros: string?): string
    local digest, err = hash.sha256(tostring(status or "") .. "|" .. tostring(daily_budget_micros or ""))
    if err or type(digest) ~= "string" then
        return tostring(status or "") .. "|" .. tostring(daily_budget_micros or "")
    end
    return digest
end

function M.write(value: unknown, deps: any?): (any?, error?)
    local req: { [string]: any } = type(value) == "table" and (value :: { [string]: any }) or {}
    local d: { [string]: any } = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local svc = d.ads or ads

    local _, orig_fail = writable.origin(req)
    if orig_fail then return orig_fail, nil end

    if trim(req.idempotency_key) == "" then
        return failure("invalid_request", "idempotency_key is required", false, "item"), nil
    end
    if req.identity_key ~= nil and (type(req.identity_key) ~= "string" or trim(req.identity_key) == "") then
        return failure("invalid_request", "identity_key must be a non-empty string when provided", false, "item"), nil
    end
    if type(req.input) ~= "table" then
        return failure("invalid_request", "write input must be a campaign control record object", false, "item"), nil
    end

    local op = trim(req.sink_op)
    if op == "" then return failure("invalid_request", "sink_op is required (upsert)", false, "item"), nil end
    if op ~= "upsert" then
        return failure("invalid_request", "google_ads_campaign_control sink supports upsert only: " .. op, false, "item"), nil
    end

    local config: { [string]: any } = type(req.config) == "table" and (req.config :: { [string]: any }) or {}
    local input: { [string]: any } = req.input :: { [string]: any }

    local deps_cid = trim(d.component_id)
    local ctx_cid = trim(ctx.get("component_id"))
    local ambient_cid = deps_cid ~= "" and deps_cid or ctx_cid
    local req_cid = trim(req.component_id)
    local cfg_cid = trim(config.connection_id)

    if ambient_cid ~= "" then
        if (deps_cid ~= "" and ctx_cid ~= "" and deps_cid ~= ctx_cid)
            or (req_cid ~= "" and req_cid ~= ambient_cid)
            or (cfg_cid ~= "" and cfg_cid ~= ambient_cid) then
            return failure("permission_denied", "connection_id does not match the bound component_id", false, "flow"), nil
        end
    end

    local connection_id = ambient_cid
    if connection_id == "" then connection_id = req_cid end
    if connection_id == "" then connection_id = cfg_cid end
    if connection_id == "" then connection_id = trim(ctx.get("connection_id")) end
    if connection_id == "" then
        return failure("invalid_config", "config.connection_id is required for Google Ads campaign control sink", false, "flow"), nil
    end

    -- Pre-send connection & ACCESS.WRITE & read_write validation.
    local ads_ctx, conn_err = svc.open_context(connection_id, true)
    if not ads_ctx then return map_service_error(conn_err :: error, true) end

    local src_rec: { [string]: any } = type(input.record) == "table" and (input.record :: { [string]: any }) or input

    local raw_cid = src_rec.customer_id
    if raw_cid == nil or (type(raw_cid) == "string" and trim(raw_cid) == "") then raw_cid = config.customer_id end
    if raw_cid == nil or (type(raw_cid) == "string" and trim(raw_cid) == "") then raw_cid = (ads_ctx :: { [string]: any }).default_customer_id end
    local customer_id, cid_err = ads_gaql.validate_customer_id(raw_cid, "customer_id")
    if not customer_id then return failure("invalid_request", tostring(cid_err), false, "item"), nil end

    local allowed_map = (ads_ctx :: { [string]: any }).allowed_customer_ids_map
    if type(allowed_map) == "table" and not (allowed_map :: { [string]: boolean })[customer_id :: string] then
        return failure(
            "invalid_request",
            "Google Ads customer_id " .. (customer_id :: string) .. " is not permitted by ads_allowed_customer_ids",
            false, "item", nil, nil,
            { reason = "customer_id_not_allowed", customer_id = customer_id }
        ), nil
    end

    local campaign_id, camp_err = ads_gaql.validate_entity_id(src_rec.campaign_id, "campaign_id")
    if not campaign_id then return failure("invalid_request", tostring(camp_err), false, "item"), nil end

    local target_status: string? = nil
    if src_rec.status ~= nil then
        if type(src_rec.status) ~= "string" then
            return failure("invalid_request", "status must be 'ENABLED' or 'PAUSED'", false, "item"), nil
        end
        local st = string.upper(trim(src_rec.status))
        if st ~= "ENABLED" and st ~= "PAUSED" then
            return failure("invalid_request", "campaign control sink status must be 'ENABLED' or 'PAUSED'", false, "item"), nil
        end
        target_status = st
    end

    local target_budget_micros: string? = nil
    local raw_budget = src_rec.daily_budget_micros ~= nil and src_rec.daily_budget_micros or src_rec.amount_micros
    if raw_budget ~= nil then
        local bm, bm_err = ads_gaql.validate_positive_micros(raw_budget, "daily_budget_micros")
        if not bm then return failure("invalid_request", tostring(bm_err), false, "item"), nil end
        local max_cap = (ads_ctx :: { [string]: any }).max_daily_budget_micros
        if type(max_cap) == "string" and max_cap ~= "" then
            if ads_gaql.compare_uint_strings(bm :: string, max_cap) > 0 then
                return failure(
                    "invalid_request",
                    "Requested daily_budget_micros " .. (bm :: string) .. " exceeds ads_max_daily_budget_micros cap " .. max_cap,
                    false, "item", nil, nil,
                    { reason = "budget_cap_exceeded", amount_micros = bm, max_daily_budget_micros = max_cap }
                ), nil
            end
        end
        target_budget_micros = bm
    end

    if target_status == nil and target_budget_micros == nil then
        return failure("invalid_request", "At least one of status or daily_budget_micros is required", false, "item"), nil
    end

    local expected_rn = "customers/" .. (customer_id :: string) .. "/campaigns/" .. (campaign_id :: string)
    local raw_ref, has_ref = extract_dest_ref(req)
    if has_ref then
        local valid_ref, ref_fail = validate_dest_ref(raw_ref)
        if not valid_ref then return ref_fail, nil end
        if valid_ref.customer_id ~= customer_id or valid_ref.campaign_id ~= campaign_id or valid_ref.resource_name ~= expected_rn then
            return failure("invalid_request", "dest_ref does not match target customer_id/campaign_id/resource_name", false, "item"), nil
        end
    end

    local dl = resolve_deadline(req)
    -- Reuse the pre-validated write context across lookup & mutations when real ads.lua
    -- returned a validated handle (avoiding redundant open_context/settings/OAuth calls).
    local call_target: any = (type(ads_ctx) == "table" and (ads_ctx :: { [string]: any })._validated == true) and ads_ctx or connection_id

    local l_res, l_err = svc.list_campaigns(call_target, {
        customer_id = customer_id,
        campaign_id = campaign_id,
        include_removed = true,
        limit = 1,
    }, dl)
    if l_err then return map_service_error(l_err, false) end
    if type(l_res) ~= "table" or (l_res :: { [string]: any }).success ~= true then
        return from_api_failure(l_res, "lookup Google Ads campaign"), nil
    end
    local camps = (l_res :: { [string]: any }).campaigns
    local existing = (type(camps) == "table" and type((camps :: { any })[1]) == "table") and ((camps :: { any })[1] :: { [string]: any }) or nil
    if not existing then
        return failure("not_found", "Google Ads campaign " .. (campaign_id :: string) .. " not found in customer " .. (customer_id :: string), false, "item"), nil
    end

    local cur_status = type(existing.status) == "string" and existing.status or nil
    local cur_budget = type(existing.daily_budget_micros) == "string" and existing.daily_budget_micros or nil
    local cur_rn = type(existing.resource_name) == "string" and existing.resource_name or expected_rn
    local budget_id = type(existing.campaign_budget_id) == "string" and existing.campaign_budget_id or nil

    local need_status_update = target_status ~= nil and target_status ~= cur_status
    local need_budget_update = target_budget_micros ~= nil and target_budget_micros ~= cur_budget

    if not need_status_update and not need_budget_update then
        return {
            success = true,
            result = "noop",
            dest_ref = { customer_id = customer_id, campaign_id = campaign_id, resource_name = cur_rn },
            dest_version = state_version(cur_status, cur_budget),
        }, nil
    end

    if need_budget_update and (not budget_id or budget_id == "") then
        return failure("not_found", "Google Ads campaign " .. (campaign_id :: string) .. " has no linked campaign_budget_id", false, "item"), nil
    end

    local final_budget = cur_budget
    local final_status = cur_status
    local final_rn = cur_rn
    local committed_step: { [string]: any }? = nil

    local function decorate_partial_failure(fail_obj: any, fail_err: error?, failed_step: string): (any?, error?)
        if not committed_step then return fail_obj, fail_err end
        local applied = committed_step :: { [string]: any }
        local prefix = "Partial mutation: " .. tostring(applied.summary) .. " already succeeded before " .. failed_step .. " failed: "
        if type(fail_obj) == "table" and type((fail_obj :: { [string]: any }).error) == "table" then
            local e = (fail_obj :: { [string]: any }).error :: { [string]: any }
            e.message = prefix .. tostring(e.message or "")
            local det: { [string]: any } = type(e.details) == "table" and (e.details :: { [string]: any }) or {}
            det.partial_mutation = true
            det.applied_step = applied.step
            det.applied_resource_name = applied.resource_name
            det.failed_step = failed_step
            if applied.amount_micros ~= nil then det.applied_budget_micros = applied.amount_micros end
            if applied.status ~= nil then det.applied_status = applied.status end
            e.details = det
            return fail_obj, nil
        end
        if fail_err then
            return failure("provider_unavailable", prefix .. tostring(fail_err), true, "provider", nil, nil, {
                partial_mutation = true,
                applied_step = applied.step,
                applied_resource_name = applied.resource_name,
                failed_step = failed_step,
                applied_budget_micros = applied.amount_micros,
                applied_status = applied.status,
            }), nil
        end
        return fail_obj, fail_err
    end

    local function apply_budget(): (any?, error?)
        local b_res, b_err = svc.update_campaign_budget(call_target, {
            customer_id = customer_id,
            campaign_budget_id = budget_id,
            amount_micros = target_budget_micros,
            confirm = true,
        }, dl)
        if b_err then
            local f_obj, f_err = map_service_error(b_err, false)
            return decorate_partial_failure(f_obj, f_err, "update_campaign_budget")
        end
        if type(b_res) ~= "table" or (b_res :: { [string]: any }).success ~= true then
            return decorate_partial_failure(from_api_failure(b_res, "update Google Ads campaign budget"), nil, "update_campaign_budget")
        end
        local brt = b_res :: { [string]: any }
        final_budget = target_budget_micros
        committed_step = {
            step = "update_campaign_budget",
            resource_name = type(brt.resource_name) == "string" and brt.resource_name or ("customers/" .. (customer_id :: string) .. "/campaignBudgets/" .. tostring(budget_id)),
            amount_micros = target_budget_micros,
            summary = "campaign budget update to " .. tostring(target_budget_micros) .. " micros",
        }
        return nil, nil
    end

    local function apply_status(): (any?, error?)
        local s_res, s_err = svc.update_campaign_status(call_target, {
            customer_id = customer_id,
            campaign_id = campaign_id,
            status = target_status,
            confirm = true,
        }, dl)
        if s_err then
            local f_obj, f_err = map_service_error(s_err, false)
            return decorate_partial_failure(f_obj, f_err, "update_campaign_status")
        end
        if type(s_res) ~= "table" or (s_res :: { [string]: any }).success ~= true then
            return decorate_partial_failure(from_api_failure(s_res, "update Google Ads campaign status"), nil, "update_campaign_status")
        end
        local srt = s_res :: { [string]: any }
        final_status = target_status
        if type(srt.resource_name) == "string" and srt.resource_name ~= "" then final_rn = srt.resource_name end
        committed_step = {
            step = "update_campaign_status",
            resource_name = final_rn,
            status = target_status,
            summary = "campaign status update to " .. tostring(target_status),
        }
        return nil, nil
    end

    -- Pause-first when pausing; budget-first when enabling.
    if need_status_update and need_budget_update and target_status == "PAUSED" then
        local f1, e1 = apply_status()
        if f1 or e1 then return f1, e1 end
        local f2, e2 = apply_budget()
        if f2 or e2 then return f2, e2 end
    else
        if need_budget_update then
            local f1, e1 = apply_budget()
            if f1 or e1 then return f1, e1 end
        end
        if need_status_update then
            local f2, e2 = apply_status()
            if f2 or e2 then return f2, e2 end
        end
    end

    return {
        success = true,
        result = "updated",
        dest_ref = { customer_id = customer_id, campaign_id = campaign_id, resource_name = final_rn },
        dest_version = state_version(final_status, final_budget),
    }, nil
end

return M

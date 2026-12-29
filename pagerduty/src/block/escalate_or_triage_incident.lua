-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Composable kickside.block/v1 incident escalation and triage pipeline:
--   1. Fetches incident metadata, notes, and log entries (service.get_incident)
--   2. Optionally fetches active on-call responders for the incident's escalation policy
--   3. Routes deterministically to high_urgency, low_urgency, or resolved
--   4. Renders concise Markdown triage brief for Slack, Work, or Inbox Reviews.

local ctx = require("ctx")
local service = require("service")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_MAX_NOTES = 10

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function pick_non_empty(primary: any, fallback: any): string
    local p = trim(primary)
    if p ~= "" then return p end
    return trim(fallback)
end

local function error_from_api(res: any, fallback_msg: string): error
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = tostring(r.error or fallback_msg)
    if r.error_kind == "invalid_response" or r.error_kind == "rate_limited" or status == 429 or status >= 500 or status == 0 then
        return errors.new({ kind = errors.UNAVAILABLE, message = msg, retryable = true })
    end
    if status == 404 then
        return errors.new({ kind = errors.NOT_FOUND, message = msg, retryable = false, details = { status_code = 404, code = "not_found" } })
    end
    if status == 401 then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = msg, retryable = false, details = { status_code = 401, code = "unauthenticated" } })
    end
    if status == 403 then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = msg, retryable = false, details = { status_code = 403, code = "permission_denied" } })
    end
    if status == 400 or status == 422 then
        return errors.new({ kind = errors.INVALID, message = msg, retryable = false, details = { status_code = status, code = "invalid_request" } })
    end
    return errors.new({ kind = errors.INVALID, message = msg, retryable = false, details = { status_code = status } })
end

local function classify_route(incident: { [string]: any }): (string, string)
    local status = string.lower(tostring(incident.status or "triggered"))
    local urgency = string.lower(tostring(incident.urgency or "high"))
    if status == "resolved" then
        return "resolved", "close_or_postmortem"
    end
    if urgency == "high" then
        return "high_urgency", "page_and_coordinate"
    end
    return "low_urgency", "triage_in_queue"
end

local function summarize_oncalls(oncalls: { any }): { any }
    local out: { any } = {}
    local seen: { [string]: boolean } = {}
    for _, row in ipairs(oncalls) do
        if type(row) == "table" then
            local oc = row :: { [string]: any }
            local u = type(oc.user) == "table" and (oc.user :: { [string]: any }) or {}
            local sc = type(oc.schedule) == "table" and (oc.schedule :: { [string]: any }) or nil
            local level = math.floor(tonumber(oc.escalation_level) or 1)
            local uid = tostring(u.id or "")
            local dedup = tostring(level) .. ":" .. uid .. ":" .. tostring(sc and sc.id or "")
            if uid ~= "" and not seen[dedup] then
                seen[dedup] = true
                out[#out + 1] = {
                    escalation_level = level,
                    user_id = uid,
                    user_name = tostring(u.summary or uid),
                    schedule_id = sc and sc.id or nil,
                    schedule_name = sc and sc.summary or nil,
                    start_time = oc.start_time,
                    end_time = oc.end_time,
                }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.escalation_level ~= b.escalation_level then
            return a.escalation_level < b.escalation_level
        end
        return tostring(a.user_id) < tostring(b.user_id)
    end)
    return out
end

local function render_markdown(
    route: string,
    incident: { [string]: any },
    responders: { any },
    notes: { any }
): string
    local svc = type(incident.service) == "table" and (incident.service :: { [string]: any }) or {}
    local ep = type(incident.escalation_policy) == "table" and (incident.escalation_policy :: { [string]: any }) or nil
    local num = incident.incident_number ~= nil and ("#" .. tostring(incident.incident_number) .. " ") or ""
    local lines: { string } = {
        "## [" .. string.upper(route) .. "] " .. num .. tostring(incident.title or "PagerDuty Incident"),
        "",
        "- **Incident ID:** `" .. tostring(incident.id or "") .. "`",
        "- **Status / Urgency:** " .. tostring(incident.status or "triggered") .. " / " .. tostring(incident.urgency or "high"),
        "- **Service:** " .. tostring(svc.summary ~= "" and svc.summary or svc.id or "unknown"),
    }
    if ep and type(ep.summary) == "string" and ep.summary ~= "" then
        lines[#lines + 1] = "- **Escalation Policy:** " .. ep.summary .. " (`" .. tostring(ep.id or "") .. "`)"
    end
    if type(incident.html_url) == "string" and incident.html_url ~= "" then
        lines[#lines + 1] = "- **PagerDuty URL:** " .. incident.html_url
    end

    if #responders > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "**Active on-call responders:**"
        for _, r in ipairs(responders) do
            local rt = r :: { [string]: any }
            local sched_suffix = type(rt.schedule_name) == "string" and rt.schedule_name ~= ""
                and (" (" .. rt.schedule_name .. ")")
                or ""
            lines[#lines + 1] = "- Level " .. tostring(rt.escalation_level) .. ": " .. tostring(rt.user_name) .. sched_suffix
        end
    end

    if #notes > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "**Recent incident notes:**"
        for _, n in ipairs(notes) do
            local nt = n :: { [string]: any }
            local author = type(nt.user) == "table" and tostring((nt.user :: { [string]: any }).summary or "unknown") or "unknown"
            lines[#lines + 1] = "- " .. author .. ": " .. tostring(nt.content or "")
        end
    end

    return table.concat(lines, "\n")
end

function M.execute(args: any, deps: any?): (any?, error?)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "escalate_or_triage_incident arguments must be a table" })
    end
    local a = args :: { [string]: any }
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local input = type(a.input) == "table" and (a.input :: { [string]: any }) or a
    local config = type(a.config) == "table" and (a.config :: { [string]: any }) or a

    local incident_id = trim(input.incident_id)
    if incident_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "input.incident_id is required" })
    end

    -- Enforce ambient bound connection_id first (rejecting any mismatched config/input override),
    -- otherwise prefer config.connection_id over input.connection_id.
    local bound_cid = trim(M._ctx.get("connection_id"))
    local cfg_cid = trim(config.connection_id)
    local inp_cid = trim(input.connection_id)
    local conn_id = ""
    if bound_cid ~= "" then
        if (cfg_cid ~= "" and cfg_cid ~= bound_cid) or (inp_cid ~= "" and inp_cid ~= bound_cid) then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "connection_id does not match the bound connection",
            })
        end
        conn_id = bound_cid
    else
        conn_id = pick_non_empty(cfg_cid, inp_cid)
    end
    if conn_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "connection_id is required in input or config" })
    end

    local svc = d.service or M._service
    local deadline = type(M._ctx.get("deadline")) == "string" and (M._ctx.get("deadline") :: string) or nil

    local inc_res, i_err = svc.get_incident(conn_id, { incident_id = incident_id }, deadline)
    if i_err then return nil, i_err end
    if type(inc_res) ~= "table" or inc_res.success ~= true then
        return nil, error_from_api(inc_res, "Failed to fetch PagerDuty incident")
    end
    local incident = inc_res.incident :: { [string]: any }
    local enrichment_warnings: { string } = {}
    if type(inc_res.warnings) == "table" then
        for _, w in ipairs(inc_res.warnings :: { any }) do
            if type(w) == "string" and w ~= "" then
                enrichment_warnings[#enrichment_warnings + 1] = w
            end
        end
    end

    local max_notes = math.max(1, math.min(50, math.floor(tonumber(config.max_notes) or DEFAULT_MAX_NOTES)))
    local raw_notes = type(inc_res.notes) == "table" and (inc_res.notes :: { any }) or {}
    local bounded_notes: { any } = {}
    local start_idx = math.max(1, #raw_notes - max_notes + 1)
    for i = start_idx, #raw_notes do
        bounded_notes[#bounded_notes + 1] = raw_notes[i]
    end

    local responders: { any } = {}
    local include_oncalls = config.include_oncalls ~= false
    local ep = type(incident.escalation_policy) == "table" and (incident.escalation_policy :: { [string]: any }) or nil
    local ep_id = ep and trim(ep.id) or ""

    if include_oncalls and ep_id ~= "" then
        local oc_res, oc_err = svc.list_oncalls(conn_id, {
            escalation_policy_ids = { ep_id },
            earliest = true,
            limit = 25,
        }, deadline)
        if oc_err then
            if errors.is(oc_err, errors.PERMISSION_DENIED) or errors.is(oc_err, errors.NOT_FOUND) then
                enrichment_warnings[#enrichment_warnings + 1] = "oncalls_skipped: " .. tostring(oc_err)
            else
                return nil, oc_err
            end
        elseif type(oc_res) == "table" and oc_res.success == true then
            responders = summarize_oncalls(type(oc_res.oncalls) == "table" and (oc_res.oncalls :: { any }) or {})
        elseif type(oc_res) == "table" and (tonumber(oc_res.status_code) == 403 or tonumber(oc_res.status_code) == 404) then
            enrichment_warnings[#enrichment_warnings + 1] = "oncalls_unavailable (HTTP "
                .. tostring(oc_res.status_code) .. "): " .. tostring(oc_res.error or "inaccessible")
        else
            return nil, error_from_api(oc_res, "Failed to fetch PagerDuty on-call responders")
        end
    end

    local route, recommended_action = classify_route(incident)
    local md = render_markdown(route, incident, responders, bounded_notes)

    return {
        route = route,
        recommended_action = recommended_action,
        incident = incident,
        oncall_responders = responders,
        notes = bounded_notes,
        enrichment_warnings = enrichment_warnings,
        triage_markdown = md,
    }, nil
end

function M.run(args: any): (any?, error?)
    return M.execute(args)
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Composite kickside.block/v1 triage pipeline for Datadog monitors:
--   1. Fetches monitor state and metadata (service.get_monitor)
--   2. Optionally fetches recent related events over a bounded lookback window
--   3. Maps overall_state deterministically to alert / warn / no_data / ok
--   4. Maps upstream API errors accurately (non-retryable 4xx vs retryable 429/5xx)
--   5. Renders concise Markdown triage brief for Slack, PagerDuty, Work, or Inbox.

local ctx = require("ctx")
local time = require("time")
local service = require("service")

local M = {}
M._service = service
M._ctx = ctx
M._now_unix = function(): number
    return math.floor(time.now():unix())
end

local DEFAULT_LOOKBACK_MINUTES = 60
local MAX_RECENT_EVENTS = 10

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function pick_non_empty(primary: any, fallback: any): string
    local p = trim(primary)
    if p ~= "" then return p end
    return trim(fallback)
end

-- Accurate error mapping: non-retryable 4xx statuses map to exact non-retryable
-- Wippy error kinds rather than being misclassified as retryable UNAVAILABLE.
local function map_api_failure(res: any, fallback_msg: string): error
    local r = type(res) == "table" and (res :: { [string]: any }) or {}
    local status = tonumber(r.status_code) or 0
    local msg = tostring(r.error or fallback_msg)
    if r.error_kind == "invalid_response" then
        return errors.new({ kind = errors.UNAVAILABLE, message = msg, retryable = true })
    end
    if status == 400 or status == 422 then
        return errors.new({ kind = errors.INVALID, message = msg, retryable = false })
    end
    if status == 401 or status == 403 then
        return errors.new({ kind = errors.PERMISSION_DENIED, message = msg, retryable = false })
    end
    if status == 404 then
        return errors.new({ kind = errors.NOT_FOUND, message = msg, retryable = false })
    end
    if status == 429 or r.error_kind == "rate_limited" then
        return errors.new({ kind = errors.RATE_LIMITED, message = msg, retryable = true })
    end
    if status >= 400 and status < 500 then
        return errors.new({ kind = errors.INVALID, message = msg, retryable = false })
    end
    return errors.new({ kind = errors.UNAVAILABLE, message = msg, retryable = true })
end

local function classify_state(overall_state: any): (string, string)
    local s = string.lower(trim(overall_state))
    if s == "alert" then
        return "alert", "page_and_investigate"
    end
    if s == "warn" then
        return "warn", "investigate"
    end
    if s == "no data" or s == "no_data" then
        return "no_data", "check_telemetry"
    end
    if s == "ok" then
        return "ok", "no_action"
    end
    return "no_data", "inspect_monitor"
end

local function is_related_event(ev: { [string]: any }, monitor_id: string, monitor_name: string): boolean
    if type(ev.monitor_id) == "string" and ev.monitor_id == monitor_id then
        return true
    end
    local name_low = string.lower(trim(monitor_name))
    if name_low ~= "" then
        local title_low = string.lower(tostring(ev.title or ""))
        if title_low:find(name_low, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function render_markdown(
    state: string,
    recommended_action: string,
    monitor: { [string]: any },
    recent_events: { any }
): string
    local tags = type(monitor.tags) == "table" and (monitor.tags :: { string }) or {}
    local tags_str = #tags > 0 and table.concat(tags, ", ") or "none"
    local lines: { string } = {
        "## [" .. string.upper(state) .. "] Monitor " .. tostring(monitor.id) .. ": " .. tostring(monitor.name or "Datadog Monitor"),
        "",
        "- **Overall State:** " .. tostring(monitor.overall_state or "Unknown"),
        "- **Recommended Action:** `" .. recommended_action .. "`",
        "- **Type:** " .. tostring(monitor.type or "unknown"),
        "- **Tags:** " .. tags_str,
        "- **Query:** `" .. tostring(monitor.query or "") .. "`",
    }
    if type(monitor.overall_state_modified) == "string" and monitor.overall_state_modified ~= "" then
        lines[#lines + 1] = "- **State Modified:** " .. monitor.overall_state_modified
    end
    if #recent_events > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "**Recent related events (" .. tostring(#recent_events) .. "):**"
        for i = 1, math.min(#recent_events, 5) do
            local ev = recent_events[i] :: { [string]: any }
            lines[#lines + 1] = "- [" .. tostring(ev.alert_type or "info") .. "] " .. tostring(ev.title or ("Event " .. tostring(ev.id)))
        end
    end
    return table.concat(lines, "\n")
end

function M.triage(args: any, deps: any?): (any?, error?)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "triage_monitor arguments must be a table", retryable = false })
    end
    local a = args :: { [string]: any }
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    local input = type(a.input) == "table" and (a.input :: { [string]: any }) or a
    local config = type(a.config) == "table" and (a.config :: { [string]: any }) or a

    local raw_monitor_id = input.monitor_id
    if raw_monitor_id == nil or (type(raw_monitor_id) == "string" and trim(raw_monitor_id) == "") then
        return nil, errors.new({ kind = errors.INVALID, message = "input.monitor_id is required", retryable = false })
    end

    -- Enforce ambient bound connection_id first (rejecting any mismatched override).
    local bound_cid = trim(M._ctx.get("connection_id"))
    local cfg_cid = trim(config.connection_id)
    local inp_cid = trim(input.connection_id)
    local conn_id = ""
    if bound_cid ~= "" then
        if (cfg_cid ~= "" and cfg_cid ~= bound_cid) or (inp_cid ~= "" and inp_cid ~= bound_cid) then
            return nil, errors.new({
                kind = errors.PERMISSION_DENIED,
                message = "connection_id does not match the bound connection",
                retryable = false,
            })
        end
        conn_id = bound_cid
    else
        conn_id = pick_non_empty(cfg_cid, inp_cid)
    end
    if conn_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "connection_id is required in input or config", retryable = false })
    end

    local svc = d.service or M._service
    local deadline = type(M._ctx.get("deadline")) == "string" and (M._ctx.get("deadline") :: string) or nil

    local mon_res, m_err = svc.get_monitor(conn_id, { monitor_id = raw_monitor_id }, deadline)
    if m_err then return nil, m_err end
    if type(mon_res) ~= "table" or mon_res.success ~= true then
        return nil, map_api_failure(mon_res, "Failed to fetch Datadog monitor")
    end
    local monitor = mon_res.monitor :: { [string]: any }

    local enrichment_warnings: { string } = {}
    local recent_events: { any } = {}
    local include_events = config.include_recent_events ~= false

    if include_events then
        local raw_lb = input.lookback_minutes ~= nil and input.lookback_minutes or config.lookback_minutes
        local lb_min = math.max(5, math.min(1440, math.floor(tonumber(raw_lb) or DEFAULT_LOOKBACK_MINUTES)))
        local now_unix = math.floor(M._now_unix())
        local start_unix = math.max(0, now_unix - lb_min * 60)

        local tags_list = type(monitor.tags) == "table" and (monitor.tags :: { string }) or {}
        local first_tag = #tags_list > 0 and tags_list[1] or nil

        local ev_res, e_err = svc.list_events(conn_id, {
            start = start_unix,
            ["end"] = now_unix,
            tags = first_tag,
        }, deadline)
        if e_err then
            return nil, e_err
        elseif type(ev_res) == "table" and ev_res.success == true then
            local rows = type(ev_res.events) == "table" and (ev_res.events :: { any }) or {}
            local mon_id_str = tostring(monitor.id or "")
            local mon_name = tostring(monitor.name or "")
            for _, row in ipairs(rows) do
                if type(row) == "table" and is_related_event(row :: { [string]: any }, mon_id_str, mon_name) then
                    recent_events[#recent_events + 1] = row
                    if #recent_events >= MAX_RECENT_EVENTS then break end
                end
            end
        elseif type(ev_res) == "table" and (tonumber(ev_res.status_code) == 403 or tonumber(ev_res.status_code) == 404) then
            enrichment_warnings[#enrichment_warnings + 1] = "recent_events_unavailable (HTTP "
                .. tostring(ev_res.status_code) .. "): " .. tostring(ev_res.error or "inaccessible")
        else
            return nil, map_api_failure(ev_res, "Failed to fetch recent Datadog events")
        end
    end

    local state, recommended_action = classify_state(monitor.overall_state)
    local md = render_markdown(state, recommended_action, monitor, recent_events)

    return {
        state = state,
        recommended_action = recommended_action,
        monitor = monitor,
        recent_events = recent_events,
        enrichment_warnings = enrichment_warnings,
        triage_markdown = md,
    }, nil
end

function M.run(args: any): (any?, error?)
    return M.triage(args)
end

return M

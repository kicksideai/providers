-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Composite kickside.block/v1 triage pipeline for Sentry issues:
--   1. Fetches issue metadata (service.get_issue)
--   2. Fetches latest event with exception & stack frames (service.get_latest_event)
--   3. Optionally fetches release health when a release tag is present
--   4. Deterministically classifies severity into critical / standard / noise
--   5. Renders concise Markdown triage brief for Inbox Reviews, Work, Linear, or Slack.

local ctx = require("ctx")
local service = require("service")

local M = {}
M._service = service
M._ctx = ctx

local DEFAULT_CRITICAL_USERS = 25
local DEFAULT_CRITICAL_EVENTS = 100
local DEFAULT_PROD_ENVS: { string } = { "production", "prod" }

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function pick_non_empty(primary: any, fallback: any): string
    local p = trim(primary)
    if p ~= "" then return p end
    return trim(fallback)
end

local function is_production_env(env: any, prod_envs: { string }): boolean
    local e = string.lower(trim(env))
    if e == "" then return false end
    for _, candidate in ipairs(prod_envs) do
        if string.lower(trim(candidate)) == e then return true end
    end
    return false
end

local function summarize_event(ev: any): { [string]: any }
    local e = type(ev) == "table" and (ev :: { [string]: any }) or {}
    local exceptions = type(e.exceptions) == "table" and (e.exceptions :: { any }) or {}
    local primary_exc = type(exceptions[1]) == "table" and (exceptions[1] :: { [string]: any }) or {}
    local frames = type(primary_exc.frames) == "table" and (primary_exc.frames :: { any }) or {}

    local in_app: { any } = {}
    for _, f in ipairs(frames) do
        if type(f) == "table" and (f :: { [string]: any }).in_app == true then
            in_app[#in_app + 1] = f
        end
    end
    local top_frame = #in_app > 0 and in_app[#in_app] or (#frames > 0 and frames[#frames] or nil)
    -- Keep at most 8 most-recent in-app frames for concise downstream payloads.
    local bounded_frames: { any } = {}
    local start_idx = math.max(1, #in_app - 7)
    for i = start_idx, #in_app do
        bounded_frames[#bounded_frames + 1] = in_app[i]
    end

    return {
        event_id = tostring(e.event_id or ""),
        release = e.release,
        environment = e.environment,
        platform = e.platform,
        date_created = e.date_created,
        culprit = e.culprit,
        exception_type = primary_exc.type,
        exception_value = primary_exc.value,
        in_app_frames = bounded_frames,
        top_frame = top_frame,
    }
end

local function classify(
    issue: { [string]: any },
    event_summary: { [string]: any },
    release_health: { [string]: any }?,
    user_threshold: number,
    event_threshold: number,
    prod_envs: { string }
): (string, { string }, string)
    local reasons: { string } = {}
    local level = string.lower(tostring(issue.level or "error"))
    local status = string.lower(tostring(issue.status or "unresolved"))
    local count = tonumber(issue.count) or 0
    local users = tonumber(issue.user_count) or 0
    local in_prod = is_production_env(event_summary.environment, prod_envs)

    if status == "resolved" or status == "ignored" then
        reasons[#reasons + 1] = "issue status is already " .. status
        return "noise", reasons, "ignore_or_batch"
    end

    local is_critical = false
    if level == "fatal" then
        is_critical = true
        reasons[#reasons + 1] = "issue level is fatal"
    end
    if users >= user_threshold then
        is_critical = true
        reasons[#reasons + 1] = string.format("affected users (%d) >= critical threshold (%d)", users, user_threshold)
    end
    if count >= event_threshold then
        is_critical = true
        reasons[#reasons + 1] = string.format("event count (%d) >= critical threshold (%d)", count, event_threshold)
    end
    if issue.is_unhandled == true and in_prod and (users >= 5 or count >= 20) then
        is_critical = true
        reasons[#reasons + 1] = "unhandled exception impacting production environment"
    end
    if release_health and type(release_health.crash_free_session_rate) == "number" and (release_health.crash_free_session_rate :: number) < 0.99 then
        is_critical = true
        reasons[#reasons + 1] = string.format("release crash-free session rate (%.2f%%) below 99%%", (release_health.crash_free_session_rate :: number) * 100)
    end
    if is_critical then
        return "critical", reasons, "page_and_review"
    end

    if level == "debug" or level == "info" then
        reasons[#reasons + 1] = "low-severity level (" .. level .. ")"
        return "noise", reasons, "ignore_or_batch"
    end
    if level == "warning" and not in_prod and users <= 1 and count <= 5 then
        reasons[#reasons + 1] = "low-volume non-production warning"
        return "noise", reasons, "ignore_or_batch"
    end

    reasons[#reasons + 1] = "unresolved " .. level .. " requiring standard engineering triage"
    return "standard", reasons, "create_ticket"
end

local function render_markdown(
    severity: string,
    reasons: { string },
    issue: { [string]: any },
    event_summary: { [string]: any },
    release_health: { [string]: any }?
): string
    local proj = type(issue.project) == "table" and (issue.project :: { [string]: any }) or {}
    local title_prefix = tostring(issue.short_id ~= "" and issue.short_id or issue.id)
    local lines: { string } = {
        "## [" .. string.upper(severity) .. "] " .. title_prefix .. ": " .. tostring(issue.title or "Sentry Issue"),
        "",
        "- **Project:** `" .. tostring(proj.slug or "unknown") .. "`",
        "- **Environment:** `" .. tostring(event_summary.environment or "unknown") .. "`",
        "- **Release:** `" .. tostring(event_summary.release or "unreleased") .. "`",
        "- **Level / Status:** " .. tostring(issue.level or "error") .. " / " .. tostring(issue.status or "unresolved"),
        "- **Impact:** " .. tostring(issue.count or 0) .. " events across " .. tostring(issue.user_count or 0) .. " users",
    }
    if type(issue.culprit) == "string" and issue.culprit ~= "" then
        lines[#lines + 1] = "- **Culprit:** `" .. issue.culprit .. "`"
    end
    if type(issue.permalink) == "string" and issue.permalink ~= "" then
        lines[#lines + 1] = "- **Sentry URL:** " .. issue.permalink
    end
    if release_health and type(release_health.crash_free_session_rate) == "number" then
        lines[#lines + 1] = string.format(
            "- **Release Health:** %.2f%% crash-free sessions (%s total sessions)",
            (release_health.crash_free_session_rate :: number) * 100,
            tostring(release_health.total_sessions or "n/a")
        )
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "**Classification reasons:** " .. table.concat(reasons, "; ")

    if type(event_summary.exception_type) == "string" or type(event_summary.exception_value) == "string" then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "**Exception:** `" .. tostring(event_summary.exception_type or "Error") .. "`: " .. tostring(event_summary.exception_value or "")
    end

    local frames = type(event_summary.in_app_frames) == "table" and (event_summary.in_app_frames :: { any }) or {}
    if #frames > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "**Top in-app stack frames:**"
        for i = #frames, math.max(1, #frames - 4), -1 do
            local f = frames[i] :: { [string]: any }
            local loc = tostring(f.filename or f.abs_path or "<unknown>") .. ":" .. tostring(f.lineno or "?")
            local fn_name = tostring(f["function"] or "<anonymous>")
            lines[#lines + 1] = "- `" .. loc .. "` in `" .. fn_name .. "`"
        end
    end

    return table.concat(lines, "\n")
end

function M.triage(args: any, deps: any?): (any?, error?)
    if type(args) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "triage_issue arguments must be a table" })
    end
    local a = args :: { [string]: any }
    local d = type(deps) == "table" and (deps :: { [string]: any }) or {}
    -- Support both KickSide Block envelope { input = ..., config = ... } and flat arguments.
    local input = type(a.input) == "table" and (a.input :: { [string]: any }) or a
    local config = type(a.config) == "table" and (a.config :: { [string]: any }) or a

    local issue_id = trim(input.issue_id)
    if issue_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "input.issue_id is required" })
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

    local issue_res, i_err = svc.get_issue(conn_id, { issue_id = issue_id }, deadline)
    if i_err then return nil, i_err end
    if type(issue_res) ~= "table" or issue_res.success ~= true then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = tostring(type(issue_res) == "table" and issue_res.error or "Failed to fetch Sentry issue") })
    end
    local issue = issue_res.issue :: { [string]: any }

    local enrichment_warnings: { string } = {}

    local ev_res, e_err = svc.get_latest_event(conn_id, { issue_id = issue_id }, deadline)
    if e_err then return nil, e_err end
    local event_summary: { [string]: any } = {}
    if type(ev_res) == "table" and ev_res.success == true then
        event_summary = summarize_event(ev_res.event)
    elseif type(ev_res) == "table" and tonumber(ev_res.status_code) == 404 then
        enrichment_warnings[#enrichment_warnings + 1] = "latest_event_not_found: issue has no recorded events yet"
    else
        return nil, errors.new({
            kind = errors.UNAVAILABLE,
            message = tostring(type(ev_res) == "table" and ev_res.error or "Failed to fetch latest Sentry event"),
            retryable = true,
        })
    end

    local include_rh = config.include_release_health ~= false
    local release_health: { [string]: any }? = nil
    if include_rh and type(event_summary.release) == "string" and event_summary.release ~= "" then
        local proj_tbl = type(issue.project) == "table" and (issue.project :: { [string]: any }) or {}
        local proj_slug = trim(proj_tbl.slug)
        local raw_proj_id = proj_tbl.id ~= nil and trim(tostring(proj_tbl.id)) or ""
        local proj_id = raw_proj_id:match("^%d+$") and raw_proj_id or nil
        local rh_res, rh_err = svc.get_release_health(conn_id, {
            release = event_summary.release,
            project = proj_slug ~= "" and proj_slug or nil,
            project_id = proj_id,
            environment = type(event_summary.environment) == "string" and event_summary.environment or nil,
            stats_period = "24h",
        }, deadline, { verified_project_id = proj_id ~= nil and proj_slug ~= "" })
        if rh_err then
            if errors.is(rh_err, errors.PERMISSION_DENIED) or errors.is(rh_err, errors.NOT_FOUND) then
                enrichment_warnings[#enrichment_warnings + 1] = "release_health_skipped: " .. tostring(rh_err)
            else
                return nil, rh_err
            end
        elseif type(rh_res) == "table" and rh_res.success == true then
            release_health = {
                release = rh_res.release,
                stats_period = rh_res.stats_period,
                total_sessions = rh_res.total_sessions,
                crash_free_session_rate = rh_res.crash_free_session_rate,
                crash_free_user_rate = rh_res.crash_free_user_rate,
            }
        elseif type(rh_res) == "table" and (tonumber(rh_res.status_code) == 403 or tonumber(rh_res.status_code) == 404) then
            enrichment_warnings[#enrichment_warnings + 1] = "release_health_unavailable (HTTP "
                .. tostring(rh_res.status_code) .. "): " .. tostring(rh_res.error or "inaccessible")
        else
            return nil, errors.new({
                kind = errors.UNAVAILABLE,
                message = tostring(type(rh_res) == "table" and rh_res.error or "Failed to fetch Sentry release health"),
                retryable = true,
            })
        end
    end

    local user_thr = math.max(1, math.floor(tonumber(config.critical_user_threshold) or DEFAULT_CRITICAL_USERS))
    local event_thr = math.max(1, math.floor(tonumber(config.critical_event_threshold) or DEFAULT_CRITICAL_EVENTS))
    local prod_envs = type(config.production_environments) == "table" and #(config.production_environments :: { any }) > 0
        and (config.production_environments :: { string })
        or DEFAULT_PROD_ENVS

    local severity, reasons, recommended_action = classify(issue, event_summary, release_health, user_thr, event_thr, prod_envs)
    local md = render_markdown(severity, reasons, issue, event_summary, release_health)

    local out: { [string]: any } = {
        severity = severity,
        severity_reasons = reasons,
        recommended_action = recommended_action,
        issue = issue,
        latest_event = event_summary,
        enrichment_warnings = enrichment_warnings,
        triage_markdown = md,
    }
    if release_health ~= nil then
        out.release_health = release_health
    end
    return out, nil
end

function M.run(args: any): (any?, error?)
    return M.triage(args)
end

return M

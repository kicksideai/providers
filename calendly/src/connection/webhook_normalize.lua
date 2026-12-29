-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure metadata-only Calendly webhook payload normalizer.
-- ZERO security policies, ZERO service import, ZERO outbound HTTP, ZERO secret access.
-- Redacts sensitive strings cleanly and emits structured scheduling metadata.

local json = require("json")
local url_guard = require("url_guard")

local M = {}

local SUPPORTED_EVENTS: { [string]: boolean } = {
    ["invitee.created"] = true,
    ["invitee.canceled"] = true,
    ["invitee_no_show.created"] = true,
    ["invitee_no_show.deleted"] = true,
    ["routing_form_submission.created"] = true,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

local function extract_uuid_tail(uri: any): string?
    if type(uri) ~= "string" then return nil end
    return uri:match("/([A-Za-z0-9_%-]+)$")
end

local function safe_text(v: any, max_len: number): string?
    if type(v) ~= "string" then return nil end
    local redacted = url_guard.redact(v)
    if #redacted > max_len then
        return redacted:sub(1, max_len)
    end
    return redacted
end

local function safe_tracking(raw: any): { [string]: string }?
    if type(raw) ~= "table" then return nil end
    local t = raw :: { [string]: any }
    local out: { [string]: string } = {}
    local any_set = false
    for _, key in ipairs({ "utm_campaign", "utm_source", "utm_medium", "utm_content", "utm_term" }) do
        if type(t[key]) == "string" and trim(t[key]) ~= "" then
            out[key] = safe_text(t[key], 256) :: string
            any_set = true
        end
    end
    return any_set and out or nil
end

function M.normalize_webhook_payload(args: any): (any?, error?)
    local raw_input = args
    if type(args) == "table" and (args :: { [string]: any }).payload ~= nil
        and (args :: { [string]: any }).event == nil then
        raw_input = (args :: { [string]: any }).payload
    end

    local envelope: { [string]: any }
    if type(raw_input) == "string" then
        local decoded, err = json.decode(raw_input)
        if err or type(decoded) ~= "table" then
            return nil, invalid("Calendly webhook payload must be a valid JSON object")
        end
        envelope = decoded :: { [string]: any }
    elseif type(raw_input) == "table" then
        envelope = raw_input :: { [string]: any }
    else
        return nil, invalid("Calendly webhook payload must be a JSON string or object")
    end

    local event_type = trim(envelope.event)
    if event_type == "" then
        return nil, invalid("Calendly webhook payload is missing required 'event' field")
    end
    if not SUPPORTED_EVENTS[event_type] then
        return nil, invalid("Unsupported Calendly webhook event: " .. safe_text(event_type, 80))
    end

    local body = type(envelope.payload) == "table" and (envelope.payload :: { [string]: any }) or nil
    if not body then
        return nil, invalid("Calendly webhook payload is missing required 'payload' object")
    end

    local cancel = type(body.cancellation) == "table" and (body.cancellation :: { [string]: any }) or nil
    local sched = type(body.scheduled_event) == "table" and (body.scheduled_event :: { [string]: any }) or nil
    local email_str = type(body.email) == "string" and trim(body.email) or nil
    local email_domain = email_str and url_guard.extract_email_domain(email_str) or nil
    local qa_count = type(body.questions_and_answers) == "table" and #(body.questions_and_answers :: { any }) or 0

    local normalized: { [string]: any } = {
        provider = "calendly",
        event = event_type,
        created_at = type(envelope.created_at) == "string" and envelope.created_at or nil,
        created_by = safe_text(envelope.created_by, 256),
        questions_count = qa_count,
        tracking = safe_tracking(body.tracking),
    }

    if event_type == "routing_form_submission.created" then
        local sub_uri = type(body.uri) == "string" and body.uri or nil
        local form_uri = type(body.routing_form) == "string" and body.routing_form or nil
        local submitter_uri = type(body.submitter) == "string" and body.submitter or nil
        local res_obj = type(body.result) == "table" and (body.result :: { [string]: any }) or nil
        normalized.submission_uri = safe_text(sub_uri, 256)
        normalized.submission_uuid = extract_uuid_tail(sub_uri)
        normalized.routing_form_uri = safe_text(form_uri, 256)
        normalized.routing_form_uuid = extract_uuid_tail(form_uri)
        normalized.submitter_uri = safe_text(submitter_uri, 256)
        normalized.result_type = res_obj and safe_text(res_obj.type, 64) or nil
    else
        local event_uri = type(body.event) == "string" and body.event
            or (sched and type(sched.uri) == "string" and sched.uri or nil)
        local invitee_uri = type(body.invitee) == "string" and body.invitee
            or (type(body.uri) == "string" and body.uri or nil)
        normalized.invitee_uri = safe_text(invitee_uri, 256)
        normalized.invitee_uuid = extract_uuid_tail(invitee_uri)
        normalized.event_uri = safe_text(event_uri, 256)
        normalized.event_uuid = extract_uuid_tail(event_uri)
        normalized.event_type_uri = sched and safe_text(sched.event_type, 256) or nil
        normalized.event_name = sched and safe_text(sched.name, 256) or nil
        normalized.event_start_time = sched and type(sched.start_time) == "string" and sched.start_time or nil
        normalized.event_end_time = sched and type(sched.end_time) == "string" and sched.end_time or nil
        normalized.status = type(body.status) == "string" and body.status or nil
        normalized.timezone = type(body.timezone) == "string" and body.timezone or nil
        normalized.rescheduled = body.rescheduled == true
        normalized.email_domain = email_domain
        normalized.canceled_by = cancel and safe_text(cancel.canceled_by, 128) or nil
        normalized.canceler_type = cancel and safe_text(cancel.canceler_type, 64) or nil
        normalized.cancel_reason = cancel and safe_text(cancel.reason, 512) or nil
    end

    return {
        success = true,
        webhook = normalized,
    }, nil
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure metadata-only Grafana Alerting webhook payload normalizer.
-- Zero service import, zero secret access, zero outbound HTTP policies.

local json = require("json")

local M = {}

local function str_or_nil(v: any): string?
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

local function table_or_empty(v: any): { [string]: any }
    return type(v) == "table" and (v :: { [string]: any }) or {}
end

function M.normalize_webhook_event(args: any): (any?, error?)
    local raw_payload: any = args
    if type(args) == "table" and (args :: { [string]: any }).payload ~= nil then
        raw_payload = (args :: { [string]: any }).payload
    end

    local obj: { [string]: any }
    if type(raw_payload) == "string" then
        if raw_payload == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "Webhook payload string must not be empty" })
        end
        local decoded, d_err = json.decode(raw_payload)
        if d_err or type(decoded) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "Webhook payload is not a valid JSON object" })
        end
        obj = decoded :: { [string]: any }
    elseif type(raw_payload) == "table" then
        obj = raw_payload :: { [string]: any }
    else
        return nil, errors.new({ kind = errors.INVALID, message = "Webhook payload must be a JSON string or table" })
    end

    local status = str_or_nil(obj.status)
    if status ~= "firing" and status ~= "resolved" then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Grafana Alerting webhook payload must declare status 'firing' or 'resolved'",
        })
    end
    if type(obj.alerts) ~= "table" then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Grafana Alerting webhook payload must include an alerts array",
        })
    end

    local alerts_out: { any } = {}
    local firing_count = 0
    local resolved_count = 0

    for _, raw_alert in ipairs(obj.alerts :: { any }) do
        if type(raw_alert) == "table" then
            local at = raw_alert :: { [string]: any }
            local a_status = str_or_nil(at.status) or status
            if a_status == "firing" then
                firing_count = firing_count + 1
            elseif a_status == "resolved" then
                resolved_count = resolved_count + 1
            end
            alerts_out[#alerts_out + 1] = {
                status = a_status,
                fingerprint = str_or_nil(at.fingerprint) or "",
                labels = table_or_empty(at.labels),
                annotations = table_or_empty(at.annotations),
                starts_at = str_or_nil(at.startsAt),
                ends_at = str_or_nil(at.endsAt),
                generator_url = str_or_nil(at.generatorURL),
                dashboard_url = str_or_nil(at.dashboardURL),
                panel_url = str_or_nil(at.panelURL),
                silence_url = str_or_nil(at.silenceURL),
                value_string = str_or_nil(at.valueString),
                values = type(at.values) == "table" and at.values or nil,
            }
        end
    end

    return {
        success = true,
        event = {
            provider = "grafana",
            status = status,
            receiver = str_or_nil(obj.receiver),
            org_id = tonumber(obj.orgId),
            version = str_or_nil(obj.version),
            group_key = str_or_nil(obj.groupKey),
            external_url = str_or_nil(obj.externalURL),
            title = str_or_nil(obj.title),
            state = str_or_nil(obj.state),
            message = str_or_nil(obj.message),
            group_labels = table_or_empty(obj.groupLabels),
            common_labels = table_or_empty(obj.commonLabels),
            common_annotations = table_or_empty(obj.commonAnnotations),
            truncated_alerts = tonumber(obj.truncatedAlerts) or 0,
            firing_count = firing_count,
            resolved_count = resolved_count,
            alerts = alerts_out,
        },
    }, nil
end

return M

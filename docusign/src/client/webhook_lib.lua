-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- DocuSign Connect HMAC-SHA256 base64 signature verification (supporting
-- multi-key header rotation X-DocuSign-Signature-1..N with constant-time
-- comparison) and pure metadata-only DocuSign Connect JSON v2.1 payload
-- normalization.

local hash = require("hash")
local base64 = require("base64")
local crypto = require("crypto")
local json = require("json")
local url_guard = require("url_guard")

local M = {}

local MAX_SIGNATURE_HEADERS = 20

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function invalid(msg: string): error
    return errors.new({ kind = errors.INVALID, message = msg })
end

-- Collects all candidate signature values from explicit `signature` string
-- and/or `headers` table containing X-DocuSign-Signature-1..N (case-insensitive).
local function collect_signatures(args: { [string]: any }): ({ { header: string, value: string } }, error?)
    local out: { { header: string, value: string } } = {}
    if args.signature ~= nil then
        if type(args.signature) ~= "string" then
            return {}, invalid("signature must be a string")
        end
        local s = trim(args.signature)
        if s == "" then
            return {}, invalid("signature must not be empty")
        end
        out[#out + 1] = { header = "X-DocuSign-Signature-1", value = s }
    end

    if args.headers ~= nil then
        if type(args.headers) ~= "table" then
            return {}, invalid("headers must be an object")
        end
        local indexed: { { idx: number, header: string, value: string } } = {}
        for k, v in pairs(args.headers :: { [string]: any }) do
            if type(k) == "string" then
                local num_str = k:lower():match("^x%-docusign%-signature%-(%d+)$")
                if num_str then
                    local idx = tonumber(num_str)
                    if idx and idx >= 1 and idx <= MAX_SIGNATURE_HEADERS then
                        local raw_val: any = v
                        if type(raw_val) == "table" then
                            raw_val = (raw_val :: { any })[1]
                        end
                        if type(raw_val) == "string" and trim(raw_val) ~= "" then
                            indexed[#indexed + 1] = {
                                idx = idx,
                                header = "X-DocuSign-Signature-" .. tostring(idx),
                                value = trim(raw_val),
                            }
                        end
                    end
                end
            end
        end
        table.sort(indexed, function(a, b) return a.idx < b.idx end)
        for _, item in ipairs(indexed) do
            out[#out + 1] = { header = item.header, value = item.value }
        end
    end

    if #out == 0 then
        return {}, invalid("signature or X-DocuSign-Signature-1..N header is required")
    end
    return out, nil
end

-- Verifies DocuSign Connect HMAC-SHA256 base64 signature(s) using
-- crypto.constant_time_compare. Supports multi-key rotation across
-- X-DocuSign-Signature-1..N.
function M.verify_signature(hmac_key: string, args: any): ({ valid: boolean, matched_header: string?, checked_count: number }?, error?)
    if type(hmac_key) ~= "string" or hmac_key == "" then
        return nil, invalid("DocuSign connect_hmac_key is not configured")
    end
    if type(args) ~= "table" then
        return nil, invalid("Webhook verification arguments must be an object")
    end
    local a = args :: { [string]: any }
    if type(a.payload) ~= "string" then
        return nil, invalid("payload must be a raw string")
    end
    local candidates, c_err = collect_signatures(a)
    if c_err then return nil, c_err end

    local raw_mac, mac_err = hash.hmac_sha256(a.payload, hmac_key, true)
    if mac_err or type(raw_mac) ~= "string" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Failed to compute DocuSign HMAC-SHA256 signature" })
    end
    local expected_b64 = base64.encode(raw_mac :: string)

    local matched_header: string? = nil
    for _, cand in ipairs(candidates) do
        -- Always evaluate constant_time_compare on candidate strings without
        -- leaking key material or expected signature.
        if #cand.value == #expected_b64 and cand.value:match("^[A-Za-z0-9+/=]+$") then
            if crypto.constant_time_compare(expected_b64, cand.value) then
                matched_header = cand.header
            end
        end
    end

    return {
        valid = matched_header ~= nil,
        matched_header = matched_header,
        checked_count = #candidates,
    }, nil
end

local function opt_str(v: any): string?
    if type(v) ~= "string" then return nil end
    local s = trim(v)
    return s ~= "" and s or nil
end

-- Pure metadata-only normalization of a DocuSign Connect JSON v2.1 webhook
-- payload. Never accesses secrets or performs HTTP calls.
function M.normalize_payload(args: any): ({ [string]: any }?, error?)
    local raw_payload: any = args
    if type(args) == "table" and (args :: { [string]: any }).payload ~= nil then
        raw_payload = (args :: { [string]: any }).payload
    end

    local body: { [string]: any }
    if type(raw_payload) == "string" then
        local cleaned = trim(raw_payload)
        if cleaned == "" then
            return nil, invalid("Webhook payload must not be empty")
        end
        local decoded, d_err = json.decode(cleaned)
        if d_err or type(decoded) ~= "table" then
            return nil, invalid("Webhook payload must be valid JSON")
        end
        body = decoded :: { [string]: any }
    elseif type(raw_payload) == "table" then
        body = raw_payload :: { [string]: any }
    else
        return nil, invalid("Webhook payload must be a JSON string or object")
    end

    local event = opt_str(body.event)
    if not event then
        return nil, invalid("Webhook payload is missing event")
    end

    local data = type(body.data) == "table" and (body.data :: { [string]: any }) or {}
    local summary = type(data.envelopeSummary) == "table" and (data.envelopeSummary :: { [string]: any }) or {}

    local account_id = opt_str(data.accountId) or opt_str(body.accountId)
    local envelope_id = opt_str(data.envelopeId) or opt_str(summary.envelopeId) or opt_str(body.envelopeId)

    local recipients_summary: { any } = {}
    local rec = type(summary.recipients) == "table" and (summary.recipients :: { [string]: any }) or nil
    if rec and type(rec.signers) == "table" then
        for _, signer in ipairs(rec.signers :: { any }) do
            if type(signer) == "table" then
                local s = signer :: { [string]: any }
                recipients_summary[#recipients_summary + 1] = {
                    recipient_id = opt_str(s.recipientId),
                    name = opt_str(s.name),
                    email = opt_str(s.email),
                    status = opt_str(s.status),
                    routing_order = opt_str(s.routingOrder) or (s.routingOrder ~= nil and tostring(s.routingOrder) or nil),
                    signed_date_time = opt_str(s.signedDateTime),
                    delivered_date_time = opt_str(s.deliveredDateTime),
                }
            end
        end
    end

    local subject_raw = opt_str(summary.emailSubject)
    local safe_subject = subject_raw and url_guard.redact(subject_raw, nil) or nil
    local voided_raw = opt_str(summary.voidedReason)
    local safe_voided_reason = voided_raw and url_guard.redact(voided_raw, nil) or nil

    return {
        success = true,
        provider = "docusign",
        event = event,
        api_version = opt_str(body.apiVersion) or "v2.1",
        configuration_id = body.configurationId ~= nil and tostring(body.configurationId) or nil,
        retry_count = tonumber(body.retryCount) or 0,
        generated_at = opt_str(body.generatedDateTime),
        account_id = account_id,
        user_id = opt_str(data.userId),
        envelope_id = envelope_id,
        status = opt_str(summary.status),
        email_subject = safe_subject,
        sent_at = opt_str(summary.sentDateTime),
        completed_at = opt_str(summary.completedDateTime),
        voided_at = opt_str(summary.voidedDateTime),
        voided_reason = safe_voided_reason,
        status_changed_at = opt_str(summary.statusChangedDateTime),
        last_modified_at = opt_str(summary.lastModifiedDateTime),
        signers = recipients_summary,
    }, nil
end

return M

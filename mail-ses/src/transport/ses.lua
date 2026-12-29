-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local types = require("types")
local mail = require("mail_types")
local delivery = require("delivery")
local settings = require("settings")
local validate = require("validate")
local sigv4 = require("sigv4")
local registry = require("registry")
local json = require("json")
local time = require("time")
local base64 = require("base64")

local M = {}
local SETTINGS_NS = "kickside.mail.ses"
local ENDPOINTS = "kickside.mail.ses:endpoints"
local SEND_PATH = "/v2/email/outbound-emails"
local TITLE = "Amazon SES"

local function endpoint_invalid(): error
    return delivery.failure(errors.INVALID, "provider_endpoint_invalid", "Mail driver HTTPS endpoint is invalid", false)
end

-- The region SigV4 signs for. An email.<region>.amazonaws.com host names it;
-- signing_region supplies it for a host that does not and must agree otherwise.
local function signing_region(url: string): (string?, error?)
    local entry, err = registry.get(ENDPOINTS)
    if err then return nil, err end
    local host = (url:match("^https://([^/:]+)") or ""):lower()
    local named = host:match("^email%.([a-z0-9%-]+)%.amazonaws%.com$")
        or host:match("^email%-fips%.([a-z0-9%-]+)%.amazonaws%.com$")
    local override = entry.data.signing_region
    if type(override) == "string" and override ~= "" then
        if not override:match("^[a-z][a-z0-9%-]*$") or (named and named ~= override) then
            return nil, endpoint_invalid()
        end
        return override, nil
    end
    if not named then return nil, endpoint_invalid() end
    return named, nil
end

local function configuration(): (types.Config?, error?)
    local values, err = settings.settings(SETTINGS_NS)
    if err then return nil, err end
    local v = values :: types.Settings
    if not v.access_key_id or v.access_key_id == "" then
        return nil, settings.missing("Add an AWS access key ID to send mail through Amazon SES.", "access_key_id_required")
    end
    if not validate.is_access_key_id(v.access_key_id) then
        return nil, settings.missing("Enter a valid AWS access key ID.", "access_key_id_invalid")
    end
    if not v.secret_access_key or v.secret_access_key == "" then
        return nil, settings.missing("Add the AWS secret access key to send mail through Amazon SES.", "secret_access_key_required")
    end
    if not validate.is_secret(v.secret_access_key) then
        return nil, settings.missing("Enter the AWS secret access key without spaces or line breaks.", "secret_access_key_invalid")
    end
    local configuration_set = v.configuration_set or ""
    if not validate.is_configuration_set(configuration_set) then
        return nil, settings.missing("Enter a valid SES configuration set name.", "configuration_set_invalid")
    end
    local url, url_err = settings.endpoint(ENDPOINTS, "api", "exact")
    if url_err then return nil, url_err end
    if (url :: string):match("^https://[^/]+(/.*)$") ~= SEND_PATH then return nil, endpoint_invalid() end
    local region, region_err = signing_region(url :: string)
    if region_err then return nil, region_err end
    return {
        access_key_id = v.access_key_id :: string,
        secret_access_key = v.secret_access_key :: string,
        configuration_set = configuration_set ~= "" and configuration_set or nil,
        url = url :: string,
        region = region :: string,
    }, nil
end

function M.status(): (mail.TransportStatus?, error?)
    local _, err = configuration()
    local state, status_err = settings.status_error(err)
    if status_err then return nil, status_err end
    return {title = TITLE, icon = "tabler:brand-aws", description = "Deliver mail through Amazon SES.",
        settings_ns = SETTINGS_NS, max_recipients = 50, max_message_bytes = 40000000, idempotent = false,
        ready = state.ready, code = state.code, reason = state.reason}, nil
end

local function header(response: mail.HttpResponse, name: string): string
    for key, value in pairs(response.headers or {}) do
        if key:lower() == name then
            local first = type(value) == "table" and value[1] or value
            return type(first) == "string" and first or ""
        end
    end
    return ""
end

-- SES names the error in x-amzn-ErrorType ("MessageRejected:http://...") and
-- explains it in the JSON body's message.
local function error_info(response: mail.HttpResponse): (string, string)
    local decoded, err = json.decode(response.body or "")
    local body: types.ErrorResponse = (not err and type(decoded) == "table") and decoded or {}
    local kind = header(response, "x-amzn-errortype")
    if kind == "" and type(body.__type) == "string" then kind = body.__type :: string end
    kind = kind:match("^([^:]+)") or ""
    kind = kind:match("#(.+)$") or kind
    local raw_message = body.message
    if type(raw_message) ~= "string" then raw_message = body.Message end
    local message = type(raw_message) == "string" and raw_message or ""
    return kind, message:lower()
end

local function provider_detail(response: mail.HttpResponse, config: types.Config): string?
    local detail = delivery.response_detail(response, config.secret_access_key)
    if not detail then return nil end
    local escaped = config.access_key_id:gsub("%W", "%%%0")
    local redacted = detail:gsub(escaped, "[redacted]")
    return redacted
end

local BAD_CREDENTIALS = {
    UnrecognizedClientException = true, InvalidSignatureException = true, IncompleteSignature = true,
    IncompleteSignatureException = true, MissingAuthenticationTokenException = true,
    SignatureDoesNotMatch = true, InvalidClientTokenId = true,
}

local THROTTLED = {TooManyRequestsException = true, ThrottlingException = true, Throttling = true}

local MALFORMED = {
    BadRequestException = true, ValidationError = true, ValidationException = true,
    MalformedHttpRequestException = true, SerializationException = true,
}

local function response_error(response: mail.HttpResponse, config: types.Config): error
    local status = response.status_code
    local detail = provider_detail(response, config)
    local hint = delivery.retry_hint(response, "retry-after", "seconds")
    local kind, message = error_info(response)

    if message:find("signature expired", 1, true) or message:find("signature not yet current", 1, true) then
        return delivery.failure(errors.INVALID, "clock_skew", "The host clock is too far from AWS time to sign requests",
            false, status, nil, detail)
    end
    if BAD_CREDENTIALS[kind] then
        return delivery.failure(errors.PERMISSION_DENIED, "credentials_invalid", "The mail service refused authorization",
            false, status, nil, detail)
    end
    if kind == "AccessDeniedException" or kind == "AccountSuspendedException" or kind == "SendingPausedException" then
        return delivery.authorization_refused(status, detail)
    end
    if message:find("quota exceeded", 1, true) then
        return delivery.failure(errors.RATE_LIMITED, "quota_exhausted", "The mail service sending quota is exhausted",
            false, status, nil, detail)
    end
    if status == 429 or THROTTLED[kind] or kind == "LimitExceededException" then
        return delivery.failure(errors.RATE_LIMITED, "rate_limited", "Mail sending rate limit exceeded",
            true, status, hint, detail)
    end
    -- Sandbox accounts and unverified identities: SES names the refused address.
    if kind == "MailFromDomainNotVerifiedException" or (kind == "MessageRejected" and message:find("not verified", 1, true)) then
        return delivery.failure(errors.PERMISSION_DENIED, "sender_or_recipient_not_allowed",
            "The mail service did not allow the sender or recipient", false, status, nil, detail)
    end
    if config.configuration_set and (kind == "NotFoundException" or message:find("configuration set", 1, true)) then
        return delivery.failure(errors.INVALID, "configuration_set_not_found",
            "The Amazon SES configuration set does not exist in this region", false, status, nil, detail)
    end
    if MALFORMED[kind] then
        return delivery.failure(errors.INVALID, "request_rejected", "The mail service refused the request",
            false, status, nil, detail)
    end
    if status == 408 then
        return delivery.failure(errors.UNAVAILABLE, "provider_unavailable", "The mail service is unavailable",
            true, status, hint, detail)
    end
    return delivery.status_error(status, 413, hint, detail)
end

-- SES limits ContentType and ContentId to 78 characters and FileName to 255.
local function attachments(input: mail.TransportRequest): ({types.Attachment}?, error?)
    if not input.attachments or #input.attachments == 0 then return nil, nil end
    local encoded: {types.Attachment} = {}
    local content_ids: {[string]: boolean} = {}
    for i, attachment in ipairs(input.attachments) do
        local disposition = attachment.disposition
        if disposition == nil then disposition = "attachment" end
        if disposition ~= "inline" and disposition ~= "attachment" then
            return nil, delivery.failure(errors.INVALID, "invalid_attachment",
                "Mail attachment disposition must be inline or attachment", false)
        end
        local inline = disposition == "inline"
        local content_id = attachment.content_id
        if inline then
            if type(content_id) ~= "string" or #content_id > 78 or not content_id:match("^[%w._@+%-]+$")
                or content_ids[content_id:lower()] then
                return nil, delivery.failure(errors.INVALID, "invalid_content_id",
                    "Mail requires distinct and valid inline content IDs", false)
            end
            content_ids[content_id:lower()] = true
        end
        if type(attachment.filename) ~= "string" or #attachment.filename == 0 or #attachment.filename > 255 or attachment.filename:find("%c") then
            return nil, delivery.failure(errors.INVALID, "invalid_attachment", "Mail attachment filename is invalid or too long", false)
        end
        if type(attachment.content_type) ~= "string" or #attachment.content_type == 0 or #attachment.content_type > 78 or attachment.content_type:find("%c") then
            return nil, delivery.failure(errors.INVALID, "invalid_attachment", "Mail attachment media type is invalid or too long", false)
        end
        local content, err = delivery.encode_attachment(attachment.content)
        if err then return nil, err end
        encoded[i] = {
            RawContent = content :: string,
            FileName = attachment.filename,
            ContentType = attachment.content_type,
            ContentDisposition = inline and "INLINE" or "ATTACHMENT",
            ContentId = inline and content_id or nil,
            ContentTransferEncoding = "BASE64",
        }
    end
    return encoded, nil
end

-- SES takes a non-ASCII display name only as an RFC 2047 encoded-word.
local function sender(from: mail.Mailbox): (string?, error?)
    if not from.name or not from.name:find("[\128-\255]") then return settings.mailbox(from), nil end
    local encoded, err = base64.encode(from.name)
    if err then return nil, delivery.failure(errors.INVALID, "message_encoding_failed", "Cannot encode the sender name", false) end
    return "=?UTF-8?B?" .. encoded .. "?= <" .. from.address .. ">", nil
end

local function list(values: {string}?): {string}?
    if not values or #values == 0 then return nil end
    return values
end

local function message_body(input: mail.TransportRequest, config: types.Config): (string?, error?)
    local body: {[string]: {Data: string, Charset: string}} = {}
    if input.text and input.text ~= "" then body.Text = {Data = input.text, Charset = "UTF-8"} end
    if input.html and input.html ~= "" then body.Html = {Data = input.html, Charset = "UTF-8"} end
    if not body.Text and not body.Html then body.Text = {Data = "", Charset = "UTF-8"} end
    local files, err = attachments(input)
    if err then return nil, err end
    local from, from_err = sender(input.from)
    if from_err then return nil, from_err end
    return delivery.encode_message({
        FromEmailAddress = from,
        Destination = {ToAddresses = input.to, CcAddresses = list(input.cc), BccAddresses = list(input.bcc)},
        ReplyToAddresses = input.reply_to and {input.reply_to} or nil,
        Content = {Simple = {
            Subject = {Data = input.subject, Charset = "UTF-8"},
            Body = body,
            Attachments = files,
        }},
        ConfigurationSetName = config.configuration_set,
    })
end

local function signed_headers(config: types.Config, body: string): ({[string]: string}?, error?)
    local host = config.url:match("^https://([^/]+)") :: string
    local signed, err = sigv4.sign({
        method = "POST",
        host = host,
        path = SEND_PATH,
        body = body,
        headers = {["content-type"] = "application/json"},
        access_key_id = config.access_key_id,
        secret_access_key = config.secret_access_key,
        region = config.region,
        service = "ses",
        amz_date = time.now():utc():format("20060102T150405Z"),
    })
    if not signed then
        return nil, delivery.failure(errors.INTERNAL, "request_signing_failed",
            "Cannot sign the Amazon SES request: " .. tostring(err), false)
    end
    local headers: {[string]: string} = {["Content-Type"] = "application/json", Accept = "application/json"}
    for name, value in pairs(signed.headers) do headers[name] = value end
    return headers, nil
end

function M.send(input: mail.TransportRequest): (mail.TransportResult?, error?)
    local config, config_err = configuration()
    if config_err then return nil, config_err end
    config = config :: types.Config

    local body, body_err = message_body(input, config)
    if body_err then return nil, body_err end
    local headers, sign_err = signed_headers(config, body :: string)
    if sign_err then return nil, sign_err end

    local sent, err = delivery.post(config.url, body :: string, headers :: {[string]: string}, input.deadline)
    if err then return nil, err end
    local response = sent :: mail.HttpResponse
    if response.status_code < 200 or response.status_code >= 300 then
        return nil, response_error(response, config)
    end
    local decoded, decode_err = json.decode(response.body or "")
    if not decode_err and type(decoded) == "table" then
        local id = (decoded :: types.SendResponse).MessageId
        if type(id) == "string" and id:find("%S") then return {provider_message_id = id}, nil end
    end
    return {}, nil
end

return M

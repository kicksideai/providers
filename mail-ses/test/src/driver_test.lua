-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local uuid = require("uuid")
local fs = require("fs")
local base64 = require("base64")
local json = require("json")
local registry = require("registry")
local contract = require("contract")
local fixture = require("fixture")
local uploads_types = require("uploads_types")
local sigv4 = require("sigv4")

local BINDING = "kickside.mail.ses:transport"
local ADMISSION = "kickside.mail.ses.security:transport_open"
local ENDPOINTS = "kickside.mail.ses:endpoints"
local ACCESS_KEY_ID = "AKIAFIXTUREKEY000001"
local SECRET = "ses_fixture"

local function admin()
    return fixture.member("app:fixture_admins")
end

local function configure(settings)
    return assert(fixture.probe(admin(), "configure", {settings = settings}))
end

local function send(actor, message)
    return fixture.probe(actor, "send", {message = message})
end

local function transport(input)
    input.from = input.from or {address = "sender@example.org"}
    return fixture.probe(admin(), "transport", {message = input})
end

local function ses_status(delivery)
    for _, status in ipairs(delivery.transports) do
        if status.id == BINDING then return status end
    end
    return nil
end

-- SES has no idempotency header, so each message carries its key in the text body.
local function fixture_message(subject)
    local key = uuid.v4()
    return {to = {"recipient@example.org"}, subject = subject, text = "Hello " .. key, idempotency_key = key}
end

local function requests(marker)
    local volume = assert(fs.get("app:ses_requests"))
    local matches = {}
    for file in assert(volume:readdir(".")) do
        local request = assert(json.decode(assert(volume:readfile(file.name))))
        local text = request.payload.Content.Simple.Body.Text
        if text and text.Data:find(marker, 1, true) then matches[#matches + 1] = request end
    end
    return matches
end

local function only_request(marker)
    local matches = requests(marker)
    test.eq(1, #matches)
    return matches[1]
end

local function library_logo()
    local assets = assert(fs.get("kickside.mail.views:asset_files"))
    return assert(base64.encode(assert(assets:readfile("logo.png"))))
end

local function with_endpoints(edit, run)
    local original = assert(registry.get(ENDPOINTS))
    local changed = assert(registry.get(ENDPOINTS))
    edit(changed.data)
    local change = assert(registry.snapshot()):changes()
    assert(change:update(changed))
    local _, change_err = change:apply()
    assert(not change_err, tostring(change_err))
    local ok, failure = pcall(run)
    local restore = assert(registry.snapshot()):changes()
    assert(restore:update(original))
    local _, restore_err = restore:apply()
    assert(not restore_err, tostring(restore_err))
    if not ok then error(failure, 0) end
end

return { run = test.run_cases(function()
    test.describe("Amazon SES transport via real Settings and Uploads", function()
        test.it("lists the SES transport with display data and delivery limits", function()
            local current = assert(fixture.probe(fixture.delivery_admin(), "delivery_status"))
            local status = assert(ses_status(current))
            test.eq("Amazon SES", status.title)
            test.eq("tabler:brand-aws", status.icon)
            test.eq("Deliver mail through Amazon SES.", status.description)
            test.eq("kickside.mail.ses", status.settings_ns)
            test.eq(50, status.max_recipients)
            test.eq(40000000, status.max_message_bytes)
            test.eq(false, status.idempotent)
        end)

        test.it("grants only the overridden delivery URL to the driver", function()
            local caller = fixture.scoped({"kickside.mail.ses.security:http_access"})
            local fixture_url = assert(registry.get(ENDPOINTS)).data.endpoints.api
            test.is_true(assert(fixture.probe(caller, "may_request", {url = fixture_url})))
            test.is_false(fixture.probe(caller, "may_request", {url = fixture_url .. "/other"}))
        end)

        test.it("keeps database and upload internals away from an ordinary member", function()
            local permissions = assert(fixture.probe(fixture.user(nil, false), "member_permissions"))
            test.is_false(permissions.database)
            test.is_false(permissions.storage)
            test.is_false(permissions.component_env)
        end)

        local owner
        test.before_each(function()
            owner = fixture.user()
            local configured = configure({
                ["kickside.mail"] = {driver = BINDING, from_address = "sender@example.org",
                    from_name = 'Support, "North"', reply_to = "default@example.org"},
                ["kickside.mail.ses"] = {access_key_id = ACCESS_KEY_ID, secret_access_key = SECRET, configuration_set = ""},
            })
            test.is_true(configured.success, configured.error)
        end)

        test.it("sends the exact signed request for a notice with regular and inline uploads", function()
            fixture.await_initial_publication()
            local pdf = assert(fixture.probe(owner, "store", {bytes = "pdf\0bytes", filename = "source.pdf", content_type = "application/pdf"}))
            local png = assert(fixture.probe(owner, "store", {bytes = "\137PNG\0\255", filename = "logo.png", content_type = "image/png"}))
            local result = assert(send(owner, {
                to = {"to@example.org", "second@example.org"}, cc = {"cc@example.org"}, bcc = {"bcc@example.org"},
                reply_to = "reply@example.org", template = "notice",
                vars = {subject = "Status & progress", message = "Ready", inline_content_id = "logo"},
                idempotency_key = uuid.v4(),
                attachments = {{upload_id = pdf.uuid, filename = "report.pdf"}, {
                    upload_id = png.uuid, disposition = "inline", content_id = "logo",
                }},
            }))
            test.eq("queued", result.status)
            local delivered = fixture.terminal(admin(), result.message_id)
            local volume = assert(fs.get("app:ses_requests"))
            local captured = assert(json.decode(assert(volume:readfile(delivered.provider_message_id .. ".json"))))
            test.eq("application/json", captured.content_type)

            local url = assert(registry.get(ENDPOINTS)).data.endpoints.api
            local host = url:match("^https://([^/]+)")
            test.eq(host, captured.host)
            local expected_signature = assert(sigv4.sign({
                method = "POST", host = host, path = "/v2/email/outbound-emails", body = captured.body,
                headers = {["content-type"] = "application/json"},
                access_key_id = ACCESS_KEY_ID, secret_access_key = SECRET,
                region = "us-east-1", service = "ses", amz_date = captured.amz_date,
            }))
            test.eq(expected_signature.headers.Authorization, captured.authorization)
            test.not_nil(captured.authorization:find("Credential=" .. ACCESS_KEY_ID .. "/%d+/us%-east%-1/ses/aws4_request"))

            local simple = captured.payload.Content.Simple
            local html = simple.Body.Html.Data
            test.not_nil(html:find("<title>Status &amp; progress</title>", 1, true))
            test.not_nil(html:find("Ready</p>", 1, true))
            test.not_nil(html:find('src="cid:logo"', 1, true))
            test.not_nil(html:find('src="cid:mail-library-logo"', 1, true))
            local expected = {
                FromEmailAddress = [["Support, \"North\"" <sender@example.org>]],
                Destination = {ToAddresses = {"to@example.org", "second@example.org"},
                    CcAddresses = {"cc@example.org"}, BccAddresses = {"bcc@example.org"}},
                ReplyToAddresses = {"reply@example.org"},
                Content = {Simple = {
                    Subject = {Data = "Status & progress", Charset = "UTF-8"},
                    Body = {
                        Text = {Data = "Ready\n\nNotice image\n\nExample Workspace\n", Charset = "UTF-8"},
                        Html = {Data = html, Charset = "UTF-8"},
                    },
                    Attachments = {
                        {RawContent = "cGRmAGJ5dGVz", FileName = "report.pdf", ContentType = "application/pdf",
                            ContentDisposition = "ATTACHMENT", ContentTransferEncoding = "BASE64"},
                        {RawContent = "iVBORwD/", FileName = "logo.png", ContentType = "image/png",
                            ContentDisposition = "INLINE", ContentId = "logo", ContentTransferEncoding = "BASE64"},
                        {RawContent = library_logo(), FileName = "logo.png", ContentType = "image/png",
                            ContentDisposition = "INLINE", ContentId = "mail-library-logo", ContentTransferEncoding = "BASE64"},
                    },
                }},
            }
            test.eq(assert(json.encode(expected)), assert(json.encode(captured.payload)))
        end)

        test.it("names the configuration set when one is set", function()
            test.is_true(configure({["kickside.mail.ses"] = {configuration_set = "fixture-set_1"}}).success)
            local input = fixture_message("Configuration set")
            assert(transport(input))
            test.eq("fixture-set_1", only_request(input.idempotency_key).payload.ConfigurationSetName)
        end)

        test.it("encodes a non-ASCII sender name as an RFC 2047 word", function()
            local input = fixture_message("Encoded sender")
            input.from = {address = "sender@example.org", name = "Zoë Support"}
            assert(transport(input))
            test.eq("=?UTF-8?B?" .. assert(base64.encode("Zoë Support")) .. "?= <sender@example.org>",
                only_request(input.idempotency_key).payload.FromEmailAddress)
        end)

        test.it("omits an over-long content type and keeps the attachment", function()
            local input = fixture_message("Long content type")
            input.attachments = {{filename = "data.bin", content_type = "application/" .. string.rep("x", 80),
                content = "bytes", disposition = "attachment"}}
            assert(transport(input))
            local attachment = only_request(input.idempotency_key).payload.Content.Simple.Attachments[1]
            test.is_nil(attachment.ContentType)
            test.eq("Ynl0ZXM=", attachment.RawContent)
        end)

        test.it("sends an attachment of any other disposition as a plain attachment", function()
            local input = fixture_message("Other disposition")
            input.attachments = {{filename = "a.txt", content_type = "text/plain", content = "a", disposition = "custom"}}
            assert(transport(input))
            local attachment = only_request(input.idempotency_key).payload.Content.Simple.Attachments[1]
            test.eq("a.txt", attachment.FileName)
            test.is_nil(attachment.ContentId)
        end)

        test.it("handles non-string error message fields without crashing", function()
            local r1, err1 = transport(fixture_message("Non-string error message"))
            test.is_nil(r1)
            test.not_nil(err1)
            test.eq(errors.INVALID, err1:kind())
            test.eq("request_rejected", err1:details().code)

            local r2, err2 = transport(fixture_message("Non-string error fallback"))
            test.is_nil(r2)
            test.not_nil(err2)
            test.eq(errors.PERMISSION_DENIED, err2:kind())
            test.eq("sender_or_recipient_not_allowed", err2:details().code)
        end)

        for _, invalid in ipairs({
            {name = "unsafe content ID", code = "invalid_content_id", attachments = {
                {filename = "a.png", content_type = "image/png", content = "a", disposition = "inline", content_id = "a b"}}},
            {name = "duplicate content IDs", code = "invalid_content_id", attachments = {
                {filename = "a.png", content_type = "image/png", content = "a", disposition = "inline", content_id = "Logo"},
                {filename = "b.png", content_type = "image/png", content = "b", disposition = "inline", content_id = "logo"}}},
            {name = "long content ID", code = "invalid_content_id", attachments = {
                {filename = "a.png", content_type = "image/png", content = "a", disposition = "inline", content_id = string.rep("c", 79)}}},
            {name = "long filename", code = "invalid_attachment", attachments = {
                {filename = string.rep("f", 256), content_type = "text/plain", content = "a", disposition = "attachment"}}},
            {name = "CRLF in filename", code = "invalid_attachment", attachments = {
                {filename = "a.txt\r\nX-Injected: 1", content_type = "text/plain", content = "a", disposition = "attachment"}}},
            {name = "control char in content_type", code = "invalid_attachment", attachments = {
                {filename = "a.txt", content_type = "text/plain\r\n", content = "a", disposition = "attachment"}}},
        }) do
            test.it("refuses an attachment before egress (" .. invalid.name .. ")", function()
                local input = fixture_message("Invalid attachment")
                input.attachments = invalid.attachments
                local result, err = transport(input)
                test.is_nil(result)
                test.eq(errors.INVALID, err:kind())
                test.eq(invalid.code, err:details().code)
                test.eq(0, #requests(input.idempotency_key))
            end)
        end

        test.it("reports credential availability and refuses unset credentials before egress", function()
            local delivery_admin = fixture.delivery_admin()
            test.is_true(assert(ses_status(assert(fixture.probe(delivery_admin, "delivery_status")))).ready)
            for _, case in ipairs({
                {settings = {access_key_id = ""}, code = "access_key_id_required"},
                {settings = {secret_access_key = ""}, code = "secret_access_key_required"},
            }) do
                test.is_true(configure({["kickside.mail.ses"] = case.settings}).success)
                local unavailable = assert(ses_status(assert(fixture.probe(delivery_admin, "delivery_status"))))
                test.is_false(unavailable.ready)
                test.eq(case.code, unavailable.code)
                test.is_true(type(unavailable.reason) == "string" and #unavailable.reason > 0)
                local input = fixture_message("Unconfigured driver")
                local result, err = send(owner, input)
                test.is_nil(result)
                test.eq(errors.INVALID, err:kind())
                test.eq("invalid_config", err:details().code)
                test.is_false(err:retryable())
                test.eq(0, #requests(input.idempotency_key))
                test.is_true(configure({["kickside.mail.ses"] = {access_key_id = ACCESS_KEY_ID, secret_access_key = SECRET}}).success)
            end
        end)

        test.it("excludes the installed binding and refuses Mail sends when admission is removed", function()
            local delivery_admin = fixture.delivery_admin()
            local policy = assert(registry.get(ADMISSION))
            local removal = assert(registry.snapshot()):changes()
            removal:delete({ADMISSION})
            local _, remove_err = removal:apply()
            assert(not remove_err, tostring(remove_err))

            local implementations, discover_err = contract.find_implementations("kickside.mail:transport")
            local current, status_err = fixture.probe(delivery_admin, "delivery_status")
            local sent, send_err = send(owner, fixture_message("Revoked transport"))

            local restore = assert(registry.snapshot()):changes()
            restore:create({id = ADMISSION, kind = policy.kind, meta = policy.meta, data = policy.data})
            local _, restore_err = restore:apply()
            assert(not restore_err, tostring(restore_err))

            test.is_nil(discover_err)
            local installed = false
            for _, id in ipairs(implementations) do
                if id == BINDING then
                    installed = true
                    break
                end
            end
            test.is_true(installed)
            test.is_nil(status_err)
            test.is_nil(ses_status(current))
            test.eq("driver_not_admitted", current.code)
            test.is_nil(sent)
            test.eq(errors.INVALID, send_err:kind())
            test.eq("driver_not_admitted", send_err:details().code)
            test.not_nil(ses_status(assert(fixture.probe(delivery_admin, "delivery_status"))))
        end)

        for _, invalid in ipairs({
            {name = "HTTP", apply = function(data) data.endpoints.api = data.endpoints.api:gsub("^https:", "http:") end},
            {name = "invalid port", apply = function(data)
                data.endpoints.api = data.endpoints.api:gsub("^(https://[^:]+):%d+", "%1:65536")
            end},
            {name = "other path", apply = function(data)
                data.endpoints.api = data.endpoints.api:gsub("/outbound%-emails$", "/outbound-bulk-emails")
            end},
            {name = "no region", apply = function(data) data.signing_region = "" end},
            {name = "malformed region", apply = function(data) data.signing_region = "US East 1" end},
            {name = "conflicting region", apply = function(data)
                data.endpoints.api = "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails"
                data.signing_region = "us-east-1"
            end},
        }) do
            test.it("refuses an invalid delivery endpoint before attempting egress (" .. invalid.name .. ")", function()
                local input = fixture_message("Invalid endpoint")
                input.deadline = "2000-01-01T00:00:00Z"
                local result, err, status, status_err
                with_endpoints(invalid.apply, function()
                    result, err = transport(input)
                    status, status_err = fixture.probe(admin(), "status")
                end)
                test.is_nil(result)
                test.eq(errors.INVALID, err:kind())
                test.eq("provider_endpoint_invalid", err:details().code)
                assert(status, tostring(status_err))
                test.is_false(status.ready)
                test.eq("provider_endpoint_invalid", status.code)
            end)
        end

        test.it("takes the region from an SES host when no override is set", function()
            local ready
            with_endpoints(function(data)
                data.endpoints.api = "https://email.eu-central-1.amazonaws.com/v2/email/outbound-emails"
                data.signing_region = ""
            end, function()
                ready = assert(fixture.probe(admin(), "status")).ready
            end)
            test.is_true(ready)
        end)

        test.it("refuses an expired delivery deadline before calling SES", function()
            local input = fixture_message("Expired delivery")
            input.deadline = "2000-01-01T00:00:00Z"
            local result, err = transport(input)
            test.is_nil(result)
            test.eq(errors.UNAVAILABLE, err:kind())
            test.eq("delivery_deadline_exceeded", err:details().code)
            test.is_true(err:retryable())
            test.eq(0, #requests(input.idempotency_key))
        end)

        test.it("rejects malformed saved credentials and configuration sets", function()
            for _, settings in ipairs({
                {access_key_id = " AKIAFIXTUREKEY000001"}, {access_key_id = "akiafixturekey000001"},
                {access_key_id = "AKIA"}, {access_key_id = 42},
                {secret_access_key = "secret with space"}, {secret_access_key = "secret\n"},
                {secret_access_key = "secret" .. string.char(255)},
                {configuration_set = "bad set"}, {configuration_set = string.rep("s", 65)},
            }) do
                test.is_false(configure({["kickside.mail.ses"] = settings}).success)
            end
            test.is_true(assert(fixture.probe(admin(), "status")).ready)
        end)

        test.it("carries the provider retry hint on rate limiting", function()
            local _, err = transport(fixture_message("Retry hint"))
            test.eq(errors.RATE_LIMITED, err:kind())
            test.eq("rate_limited", err:details().code)
            test.is_true(err:retryable())
            local delay = err:details().retry_after_ms
            test.not_nil(delay)
            test.is_true(delay >= 115000 and delay <= 120000)
        end)

        test.it("carries bounded provider text without credentials or controls", function()
            local result, err = transport(fixture_message("Unsafe provider detail"))
            test.is_nil(result)
            test.eq("message_rejected", err:details().code)
            local detail = err:details().provider_detail
            test.not_nil(detail)
            test.not_nil(detail:find("Fixture refusal", 1, true))
            test.is_nil(detail:find(SECRET, 1, true))
            test.is_nil(detail:find(ACCESS_KEY_ID, 1, true))
            test.is_nil(detail:find("%c"))
            test.is_true(#detail <= 512)
        end)

        local cases = {
            {401, errors.PERMISSION_DENIED, "credentials_invalid", false},
            {403, errors.PERMISSION_DENIED, "credentials_invalid", false, "SignatureDoesNotMatch"},
            {403, errors.PERMISSION_DENIED, "credentials_invalid", false, "UnrecognizedClientException"},
            {400, errors.PERMISSION_DENIED, "credentials_invalid", false, "IncompleteSignature"},
            {403, errors.INVALID, "clock_skew", false, "InvalidSignatureException Signature expired: 20150830T123600Z is now earlier than 20150830T124100Z"},
            {403, errors.PERMISSION_DENIED, "authorization_refused", false, "AccessDeniedException"},
            {400, errors.PERMISSION_DENIED, "authorization_refused", false, "AccountSuspendedException"},
            {400, errors.PERMISSION_DENIED, "authorization_refused", false, "SendingPausedException"},
            {400, errors.RATE_LIMITED, "quota_exhausted", false, "LimitExceededException Daily message quota exceeded."},
            {400, errors.RATE_LIMITED, "rate_limited", true, "LimitExceededException Maximum sending rate exceeded."},
            {429, errors.RATE_LIMITED, "rate_limited", true, "TooManyRequestsException"},
            {400, errors.PERMISSION_DENIED, "sender_or_recipient_not_allowed", false,
                "MessageRejected Email address is not verified. The following identities failed the check: a@example.org"},
            {400, errors.PERMISSION_DENIED, "sender_or_recipient_not_allowed", false, "MailFromDomainNotVerifiedException"},
            {400, errors.INVALID, "message_rejected", false, "MessageRejected Illegal address"},
            {400, errors.INVALID, "request_rejected", false, "BadRequestException"},
            {404, errors.INTERNAL, "provider_rejected", false, "NotFoundException"},
            {408, errors.UNAVAILABLE, "provider_unavailable", true},
            {413, errors.INVALID, "message_rejected", false},
            {500, errors.UNAVAILABLE, "provider_unavailable", true, "InternalFailure"},
        }
        for _, case in ipairs(cases) do
            local subject = "HTTP " .. case[1]
            if case[5] then subject = subject .. " " .. case[5] end
            test.it("classifies " .. subject, function()
                local result, err = transport(fixture_message(subject))
                test.is_nil(result)
                test.not_nil(err)
                test.eq(case[1], err:details().status)
                test.eq(case[2], err:kind())
                test.eq(case[3], err:details().code)
                test.eq(case[4], err:retryable())
            end)
        end

        test.it("names a missing configuration set", function()
            test.is_true(configure({["kickside.mail.ses"] = {configuration_set = "missing-set"}}).success)
            local _, err = transport(fixture_message("HTTP 404 NotFoundException Configuration set missing-set does not exist."))
            test.eq(errors.INVALID, err:kind())
            test.eq("configuration_set_not_found", err:details().code)
            test.eq(404, err:details().status)
            test.is_false(err:retryable())
        end)

        test.it("marks an accepted 200 without a provider ID as sent", function()
            local input = fixture_message("Accepted without ID")
            local queued = assert(send(owner, input))
            local delivered = fixture.terminal(admin(), queued.message_id)
            test.eq("sent", delivered.status)
            test.not_nil(delivered.sent_at)
            test.is_nil(delivered.provider_message_id)
            test.eq(1, #requests(input.idempotency_key))
        end)

        test.it("refuses callers without the send capability and makes no request", function()
            local message = fixture_message("Denied sender")
            local result, err = send(fixture.user(nil, false), message)
            test.is_nil(result)
            test.eq(errors.PERMISSION_DENIED, err:kind())
            test.eq(0, #requests(message.idempotency_key))
        end)

        test.it("refuses callers without READ on the upload and makes no request", function()
            local upload = assert(fixture.probe(fixture.user(), "store", {bytes = "secret", filename = "private.txt", content_type = "text/plain"}))
            local message = fixture_message("Denied upload")
            message.attachments = {{upload_id = upload.uuid}}
            local result, err = send(owner, message)
            test.is_nil(result)
            test.eq(errors.PERMISSION_DENIED, err:kind())
            test.eq("access_denied", err:details().code)
            test.eq(0, #requests(message.idempotency_key))
        end)

        test.it("reads a shared upload as the sender and refuses it after the grant is revoked", function()
            local source_id, reader_id = uuid.v4(), uuid.v4()
            local source = fixture.user(source_id)
            local reader = fixture.user(reader_id)
            local upload = assert(fixture.probe(source, "store", {
                bytes = "shared bytes", filename = "notes.txt", content_type = "text/plain",
            }))
            local target = {
                root_component_id = uploads_types.component_id_for_owner(source_id),
                subject = {subject_id = reader_id, subject_type = "user"},
            }
            local granted = assert(fixture.probe(source, "grant_upload", {target = {
                root_component_id = target.root_component_id, subject = target.subject, access_mask = 1,
            }}))
            test.is_true(granted.success, granted.error)
            local input = fixture_message("HTTP 429")
            input.attachments = {{upload_id = upload.uuid}}
            local queued = assert(send(reader, input))
            test.eq("queued", queued.status)
            local retry = fixture.await_message(reader, queued.message_id, function(message) return message.last_error ~= nil end)
            test.eq("rate_limited", retry.last_error.code)
            local captured = requests(input.idempotency_key)
            test.eq(1, #captured)
            local attachments = captured[1].payload.Content.Simple.Attachments
            test.eq(2, #attachments)
            test.eq("mail-library-logo", attachments[2].ContentId)
            test.eq("c2hhcmVkIGJ5dGVz", attachments[1].RawContent)
            local revoked = assert(fixture.probe(source, "revoke_upload", {target = target}))
            test.is_true(revoked.success, revoked.error)
            local failed = fixture.await_message(reader, queued.message_id, function(message) return message.status == "failed" end)
            test.eq(2, failed.attempts)
            test.eq(errors.PERMISSION_DENIED, failed.last_error.kind)
            test.eq("access_denied", failed.last_error.code)
            test.eq(1, #requests(input.idempotency_key))
        end)
    end)
end) }

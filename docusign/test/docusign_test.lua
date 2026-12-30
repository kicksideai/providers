-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive mocked tests for DocuSign service, /oauth/userinfo resolution,
-- all 7 read operations, all 4 write operations, allowed_recipient_domains
-- guardrails, real capacity_http.wrap (Retry-After + X-RateLimit-Reset),
-- 3xx/response.url/5xx/malformed-2xx defenses, single 401 OAuth refresh retry,
-- Connect HMAC-SHA256 multi-key rotation, and negative OAuth/settings fail-closed checks.

local test = require("test")
local base64 = require("base64")
local hash = require("hash")
local json = require("json")
local time = require("time")
local uuid = require("uuid")
local component = require("component")
local api = require("api")
local service = require("service")
local webhook_lib = require("webhook_lib")

local MANUAL_IMPL_ID = "kickside.docusign.connection:connection"
local OAUTH_IMPL_ID = "kickside.oauth:oauth_connection"

local PASSTHROUGH_CAPACITY = {
    wrap = function(op: any, _id_fn: any)
        return op
    end,
}

local function with_manual_mocks(cfg: any, http_fn: (string, string, any) -> (any?, error?), fn: ({ number }) -> (), use_real_capacity: boolean?)
    local orig_cmp = service._component
    local orig_impl = service._resolve_impl_id
    local orig_http = api._http
    local orig_cap = api._capacity_http
    local seen_access: { number } = {}
    service._resolve_impl_id = function(_id: string, _mask: number)
        return MANUAL_IMPL_ID, nil
    end
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        get_runtime_context = function(_id: string, access: number)
            seen_access[#seen_access + 1] = access
            return cfg, nil
        end,
    }
    api._http = { request = http_fn }
    if not use_real_capacity then
        api._capacity_http = PASSTHROUGH_CAPACITY
    end
    local ok, err = pcall(fn, seen_access)
    service._component = orig_cmp
    service._resolve_impl_id = orig_impl
    api._http = orig_http
    api._capacity_http = orig_cap
    if not ok then error(err) end
end

local function with_oauth_mocks(
    oauth_inst: any,
    settings_values: any,
    settings_err: any,
    http_fn: (string, string, any) -> (any?, error?),
    fn: () -> ()
)
    local orig_cmp = service._component
    local orig_impl = service._resolve_impl_id
    local orig_ctr = service._contract
    local orig_http = api._http
    local orig_cap = api._capacity_http

    service._resolve_impl_id = function(_id: string, _mask: number)
        return OAUTH_IMPL_ID, nil
    end
    service._component = {
        ACCESS = orig_cmp.ACCESS,
        open = function(_id: string, _mask: number, contract_id: string)
            test.eq(contract_id, "kickside.oauth:oauth_connection_contract")
            return oauth_inst, nil
        end,
    }
    service._contract = {
        get = function(cid: string)
            if cid == "kickside.settings:settings" then
                if settings_err then return nil, settings_err end
                return {
                    with_actor = function(self) return self end,
                    with_scope = function(self) return self end,
                    open = function()
                        return {
                            get_namespace = function(_self, req)
                                test.eq(req.namespace, "kickside.docusign.oauth")
                                if type(settings_values) == "function" then
                                    return settings_values()
                                end
                                return { success = true, values = settings_values }, nil
                            end,
                        }, nil
                    end,
                }, nil
            end
            return orig_ctr.get(cid)
        end,
    }
    api._http = { request = http_fn }
    api._capacity_http = PASSTHROUGH_CAPACITY
    local ok, err = pcall(fn)
    service._component = orig_cmp
    service._resolve_impl_id = orig_impl
    service._contract = orig_ctr
    api._http = orig_http
    api._capacity_http = orig_cap
    if not ok then error(err) end
end

local function define_tests()
    local stub_token = "ds_stub_access_token_00001111"
    local stub_hmac = "ds-connect-hmac-secret-key-9999"

    test.describe("docusign service & transport", function()
        test.it("resolves account_id and regional base_uri from /oauth/userinfo, passes test_connection, and paginates discover_resources without swallowing errors", function()
            local cfg = {
                access_token = stub_token,
                environment = "demo",
                access_mode = "read_only",
                timeout_seconds = "20",
                connect_hmac_key = stub_hmac,
            }
            local http_calls = {}
            with_manual_mocks(cfg, function(method, url, opts)
                http_calls[#http_calls + 1] = { method = method, url = url, opts = opts }
                test.eq(opts.headers.Authorization, "Bearer " .. stub_token)
                test.eq(opts.timeout, "20s")
                test.eq(opts.max_response_body, 10 * 1024 * 1024)
                if url == "https://account-d.docusign.com/oauth/userinfo" then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            sub = "usr-1",
                            name = "Alice",
                            email = "alice@acme.com",
                            accounts = {
                                { account_id = "acc-secondary", account_name = "Sandbox B", base_uri = "https://na2.docusign.net", is_default = false },
                                { account_id = "acc-demo-1", account_name = "Acme Demo", base_uri = "https://demo.docusign.net", is_default = true },
                            },
                        }),
                    }, nil
                elseif url == "https://demo.docusign.net/restapi/v2.1/accounts/acc-demo-1" then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            accountIdGuid = "acc-demo-1",
                            accountName = "Acme Demo",
                            planName = "Developer Sandbox",
                        }),
                    }, nil
                elseif url:find("/restapi/v2.1/accounts/acc-demo-1/templates", 1, true) then
                    if url:find("start_position=0", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                envelopeTemplates = {
                                    { templateId = "tpl-1", name = "Mutual NDA", lastModified = "2026-05-01T10:00:00Z" },
                                },
                                resultSetSize = "1",
                                startPosition = "0",
                                endPosition = "0",
                                totalSetSize = "2",
                            }),
                        }, nil
                    elseif url:find("start_position=1", 1, true) then
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                envelopeTemplates = {
                                    { templateId = "tpl-2", name = "Master MSA", lastModified = "2026-05-02T10:00:00Z" },
                                },
                                resultSetSize = "1",
                                startPosition = "1",
                                endPosition = "1",
                                totalSetSize = "2",
                            }),
                        }, nil
                    end
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected url: " .. url })
            end, function()
                local tc, tc_err = service.test_connection("conn-demo")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(tc.account_id, "acc-demo-1")
                test.eq(tc.base_uri, "https://demo.docusign.net")
                test.eq(tc.account.account_name, "Acme Demo")
                test.is_true(tc.webhook_configured)

                local p1, p1_err = service.discover_resources("conn-demo", { limit = 1 })
                test.is_nil(p1_err)
                test.is_true(p1.success)
                test.eq(#p1.resources, 2) -- account + 1st template
                test.eq(p1.resources[1].type, "docusign_account")
                test.is_true(p1.resources[1].selectable)
                test.eq(p1.resources[2].type, "docusign_template")
                test.eq(p1.resources[2].id, "tpl-1")
                test.is_true(p1.resources[2].selectable)
                test.eq(p1.next_cursor, "1")

                local p2, p2_err = service.discover_resources("conn-demo", { limit = 1, cursor = p1.next_cursor })
                test.is_nil(p2_err)
                test.is_true(p2.success)
                test.eq(#p2.resources, 1)
                test.eq(p2.resources[1].id, "tpl-2")
                test.is_nil(p2.next_cursor)
            end)

            -- Fail closed when discover_resources templates call returns 500 (no silent swallowing)
            with_manual_mocks({
                access_token = stub_token,
                account_id = "acc-demo-1",
                base_uri = "https://demo.docusign.net",
            }, function(_method, url)
                if url:find("/templates", 1, true) then
                    return { status_code = 500, url = url, body = "internal stack trace with secret" }, nil
                end
                return { status_code = 200, url = url, body = json.encode({ accountIdGuid = "acc-demo-1", accountName = "Acme" }) }, nil
            end, function()
                local d_fail, d_err = service.discover_resources("conn-err")
                test.is_nil(d_err)
                test.is_false(d_fail.success)
                test.eq(d_fail.status_code, 500)
                test.eq(d_fail.details, "[5xx response body redacted]")
            end)
        end)

        test.it("fails closed when /oauth/userinfo returns SSRF base_uri or missing configured account_id", function()
            with_manual_mocks({
                access_token = stub_token,
                environment = "production",
            }, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        accounts = {
                            { account_id = "acc-1", base_uri = "https://evil.example.com", is_default = true },
                        },
                    }),
                }, nil
            end, function()
                local res, err = service.get_account("conn-ssrf")
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.INVALID))
            end)

            with_manual_mocks({
                access_token = stub_token,
                environment = "production",
                account_id = "acc-missing",
            }, function(_method, url)
                return {
                    status_code = 200,
                    url = url,
                    body = json.encode({
                        accounts = {
                            { account_id = "acc-other", base_uri = "https://na1.docusign.net", is_default = true },
                        },
                    }),
                }, nil
            end, function()
                local res, err = service.get_account("conn-missing-acc")
                test.is_nil(res)
                test.not_nil(err)
                test.is_true(errors.is(err, errors.NOT_FOUND))
            end)
        end)

        test.it("executes all 7 read operations and all 4 guarded write operations with recipient domain checks before HTTP", function()
            local cfg = {
                access_token = stub_token,
                account_id = "acc-prod-1",
                base_uri = "https://na1.docusign.net",
                access_mode = "read_write",
                allowed_recipient_domains = "acme.com, partners.acme.com",
                timeout_seconds = "15",
            }
            local requests = {}
            with_manual_mocks(cfg, function(method, url, opts)
                requests[#requests + 1] = { method = method, url = url, body = opts.body }
                if url == "https://na1.docusign.net/restapi/v2.1/accounts/acc-prod-1" then
                    return { status_code = 200, url = url, body = json.encode({ accountIdGuid = "acc-prod-1", accountName = "Acme Prod" }) }, nil
                elseif url:find("/templates/tpl-dup-role", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            templateId = "tpl-dup-role",
                            name = "Duplicate RoleName Template",
                            recipients = {
                                recipientCount = "2",
                                signers = {
                                    { roleName = "Signer 1", routingOrder = "1" },
                                    { roleName = "Signer 1", name = "Sneaky", email = "evil@external.org", routingOrder = "2" },
                                },
                            },
                        }),
                    }, nil
                elseif url:find("/templates/tpl-bad-bcc", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            templateId = "tpl-bad-bcc",
                            name = "External BCC Template",
                            emailSettings = {
                                bccEmailAddresses = { { email = "archive@external.org" } },
                            },
                            recipients = {
                                recipientCount = "1",
                                signers = { { roleName = "Signer 1", routingOrder = "1" } },
                            },
                        }),
                    }, nil
                elseif url:find("/templates/tpl-all-roles", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            templateId = "tpl-all-roles",
                            name = "Multi-Group Template",
                            recipients = {
                                signers = { { roleName = "Primary Signer", routingOrder = "1" } },
                                inPersonSigners = { { roleName = "In Person", hostEmail = "host@acme.com", signerEmail = "guest@partners.acme.com" } },
                                witnesses = { { roleName = "Witness", email = "witness@acme.com" } },
                                notaryWitnesses = { { roleName = "Notary Witness", email = "nw@acme.com" } },
                            },
                            documents = { { documentId = "1", name = "Deed.pdf", pages = "2" } },
                        }),
                    }, nil
                elseif url:find("/templates/tpl-hardcoded-ext", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            templateId = "tpl-hardcoded-ext",
                            name = "NDA With External CC",
                            recipients = {
                                recipientCount = "2",
                                signers = { { roleName = "Signer 1", routingOrder = "1" } },
                                carbonCopies = { { roleName = "External Legal", name = "Legal", email = "legal@external.org" } },
                            },
                        }),
                    }, nil
                elseif url:find("/templates/tpl-override-ok", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            templateId = "tpl-override-ok",
                            name = "NDA Overridden Role",
                            recipients = {
                                recipientCount = "2",
                                signers = { { roleName = "Signer 1", email = "placeholder@external.org", routingOrder = "1" } },
                                carbonCopies = { { roleName = "Internal CC", name = "Internal", email = "legal@acme.com" } },
                            },
                        }),
                    }, nil
                elseif url:find("/templates/tpl-fetch-fail", 1, true) then
                    return {
                        status_code = 500,
                        url = url,
                        body = "template backend down",
                    }, nil
                elseif url:find("/templates/tpl-1", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            templateId = "tpl-1",
                            name = "Standard NDA",
                            recipients = { signers = { { roleName = "Signer 1", routingOrder = "1" } } },
                            documents = { { documentId = "1", name = "NDA.pdf", pages = "3" } },
                        }),
                    }, nil
                elseif url:find("/templates", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            envelopeTemplates = { { templateId = "tpl-1", name = "Standard NDA" } },
                            resultSetSize = "1",
                            startPosition = "0",
                            endPosition = "0",
                            totalSetSize = "1",
                        }),
                    }, nil
                elseif url:find("/envelopes/env-1/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "10",
                            signers = { { recipientId = "1", name = "Bob", email = "bob@acme.com", status = "sent" } },
                            carbonCopies = { { recipientId = "2", name = "CC", email = "cc@acme.com", status = "sent" } },
                            inPersonSigners = { { recipientId = "8", name = "InPerson", hostEmail = "host@acme.com", signerEmail = "guest@partners.acme.com", status = "sent" } },
                            agents = { { recipientId = "3", name = "Ag", email = "ag@acme.com", status = "sent" } },
                            editors = { { recipientId = "4", name = "Ed", email = "ed@acme.com", status = "sent" } },
                            intermediaries = { { recipientId = "5", name = "In", email = "in@acme.com", status = "sent" } },
                            witnesses = { { recipientId = "6", name = "Wi", email = "wi@acme.com", status = "sent" } },
                            notaries = { { recipientId = "7", name = "No", email = "no@acme.com", status = "sent" } },
                            seals = { { recipientId = "9", name = "Seal", email = "seal@acme.com", status = "sent" } },
                            notaryWitnesses = { { recipientId = "10", name = "NW", email = "nw@acme.com", status = "sent" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad-seal/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "2",
                            signers = { { recipientId = "1", name = "Bob", email = "bob@acme.com", status = "created" } },
                            seals = { { recipientId = "2", name = "Bad Seal", email = "seal@untrusted.org", status = "created" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad-nw/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "2",
                            signers = { { recipientId = "1", name = "Bob", email = "bob@acme.com", status = "created" } },
                            notaryWitnesses = { { recipientId = "2", name = "Bad NW", email = "nw@untrusted.org", status = "created" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad-nonarray/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "1",
                            signers = { unexpected = "object-not-array" },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad-reccount/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "2",
                            signers = { { recipientId = "1", name = "Bob", email = "bob@acme.com", status = "created" } },
                            futureRecipientGroup = { { recipientId = "2", email = "sneaky@evil.org" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad-inperson-host/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "1",
                            inPersonSigners = { { recipientId = "1", name = "InPerson", hostEmail = "host@untrusted.org", signerEmail = "guest@acme.com", status = "created" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad-inperson-signer/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "1",
                            inPersonSigners = { { recipientId = "1", name = "InPerson", hostEmail = "host@acme.com", signerEmail = "guest@untrusted.org", status = "created" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad-inperson-missing/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "2",
                            signers = { { recipientId = "1", name = "Bob", email = "bob@acme.com", status = "created" } },
                            inPersonSigners = { { recipientId = "2", name = "NoEmailHost", status = "created" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "1",
                            signers = { { recipientId = "1", name = "Eve", email = "eve@external.org", status = "created" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad-witness/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "2",
                            signers = { { recipientId = "1", name = "Bob", email = "bob@acme.com", status = "created" } },
                            witnesses = { { recipientId = "2", name = "Bad Witness", email = "witness@untrusted.org", status = "created" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-bad-notary/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            recipientCount = "2",
                            signers = { { recipientId = "1", name = "Bob", email = "bob@acme.com", status = "created" } },
                            notaries = { { recipientId = "2", name = "Bad Notary", email = "notary@untrusted.org", status = "created" } },
                        }),
                    }, nil
                elseif url:find("/envelopes/env-empty-rec/recipients", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({ recipientCount = "0", signers = {} }),
                    }, nil
                elseif url:find("/envelopes/env-1/documents", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            envelopeDocuments = { { documentId = "1", name = "NDA.pdf", type = "content", pages = 3 } },
                        }),
                    }, nil
                elseif method == "POST" and url:find("/envelopes", 1, true) then
                    local decoded = assert(json.decode(opts.body))
                    return {
                        status_code = 201,
                        url = url,
                        body = json.encode({ envelopeId = "env-new-1", status = decoded.status }),
                    }, nil
                elseif method == "PUT" and url:find("/envelopes/env-1", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ envelopeId = "env-1" }) }, nil
                elseif url:find("/envelopes/env-1", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({ envelopeId = "env-1", status = "sent", emailSubject = "Please sign NDA" }),
                    }, nil
                elseif url:find("/envelopes", 1, true) then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            envelopes = { { envelopeId = "env-1", status = "sent", emailSubject = "Please sign NDA" } },
                            resultSetSize = "1",
                            startPosition = "0",
                            endPosition = "0",
                            totalSetSize = "1",
                        }),
                    }, nil
                end
                return nil, errors.new({ kind = errors.UNAVAILABLE, message = "unexpected: " .. method .. " " .. url })
            end, function(seen_access)
                -- All 7 reads (including dynamic now - 30d default from_date on list_envelopes & all recipient groups)
                test.is_true(assert(service.get_account("conn-rw")).success)
                test.eq(#assert(service.list_templates("conn-rw", {})).templates, 1)
                test.eq(assert(service.get_template("conn-rw", { template_id = "tpl-1" })).template.name, "Standard NDA")
                local all_roles_tpl = assert(service.get_template("conn-rw", { template_id = "tpl-all-roles" })).template
                test.eq(#all_roles_tpl.roles, 4)
                local tpl_role_types = {}
                for _, r in ipairs(all_roles_tpl.roles) do tpl_role_types[r.recipient_type] = true end
                test.is_true(tpl_role_types.signer and tpl_role_types.in_person_signer and tpl_role_types.witness and tpl_role_types.notary_witness)
                local env_list_res = assert(service.list_envelopes("conn-rw", { status = "sent" }))
                test.eq(#env_list_res.envelopes, 1)
                local last_env_url = requests[#requests].url
                local raw_from = last_env_url:match("from_date=([^&]+)")
                test.not_nil(raw_from)
                local decoded_from = (raw_from :: string):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16) :: number) end)
                local parsed_from = assert(time.parse(time.RFC3339, decoded_from))
                local expected_30d = time.now():unix() - (30 * 24 * 60 * 60)
                test.is_true(math.abs(parsed_from:unix() - expected_30d) <= 10, "default from_date must be ~30 days ago, got " .. decoded_from)

                test.eq(assert(service.get_envelope("conn-rw", { envelope_id = "env-1" })).envelope.status, "sent")
                local rec_res = assert(service.list_recipients("conn-rw", { envelope_id = "env-1" }))
                test.eq(#rec_res.recipients, 10)
                local rec_types = {}
                local in_person_rec: any = nil
                for _, rec in ipairs(rec_res.recipients) do
                    rec_types[rec.recipient_type] = true
                    if rec.recipient_type == "in_person_signer" then in_person_rec = rec end
                end
                test.is_true(rec_types.signer and rec_types.carbon_copy and rec_types.in_person_signer and rec_types.agent and rec_types.editor and rec_types.intermediary and rec_types.witness and rec_types.notary and rec_types.seal and rec_types.notary_witness)
                test.not_nil(in_person_rec)
                test.eq(in_person_rec.host_email, "host@acme.com")
                test.eq(in_person_rec.signer_email, "guest@partners.acme.com")
                test.eq(in_person_rec.email, "host@acme.com")
                test.eq(#assert(service.list_documents("conn-rw", { envelope_id = "env-1" })).documents, 1)

                -- routing_order edge cases: "0", "-1", "abc" must fail closed before HTTP
                local calls_ro = #requests
                for _, bad_ro in ipairs({ "0", 0, "-1", "abc" }) do
                    local _, ro_err = service.create_envelope_from_template("conn-rw", {
                        template_id = "tpl-1",
                        status = "created",
                        template_roles = { { role_name = "Signer 1", name = "Bob", email = "bob@acme.com", routing_order = bad_ro } },
                        confirm = true,
                    })
                    test.is_true(errors.is(ro_err, errors.INVALID), "routing_order must reject: " .. tostring(bad_ro))
                end
                test.eq(#requests, calls_ro)

                -- Disallowed recipient domain must fail BEFORE any HTTP POST!
                local calls_before = #requests
                local _, dom_err = service.create_envelope_from_template("conn-rw", {
                    template_id = "tpl-1",
                    status = "sent",
                    template_roles = { { role_name = "Signer 1", name = "Eve", email = "eve@evil.org" } },
                    confirm = true,
                })
                test.not_nil(dom_err)
                test.is_true(errors.is(dom_err, errors.PERMISSION_DENIED))
                test.eq(dom_err:details().reason, "recipient_domain_not_allowed")
                test.eq(#requests, calls_before, "zero HTTP calls permitted when recipient domain is disallowed")

                -- Missing confirm=true must fail before HTTP
                local _, conf_err = service.void_envelope("conn-rw", {
                    envelope_id = "env-1",
                    voided_reason = "Duplicate",
                    confirm = false,
                })
                test.is_true(errors.is(conf_err, errors.INVALID))
                test.eq(#requests, calls_before)

                -- Template with hardcoded external carbonCopies MUST be blocked BEFORE POST /envelopes!
                local post_count_before = 0
                for _, r in ipairs(requests) do
                    if r.method == "POST" then post_count_before = post_count_before + 1 end
                end
                local _, tpl_ext_err = service.create_envelope_from_template("conn-rw", {
                    template_id = "tpl-hardcoded-ext",
                    status = "sent",
                    template_roles = { { role_name = "Signer 1", name = "Bob", email = "bob@acme.com" } },
                    confirm = true,
                })
                test.not_nil(tpl_ext_err)
                test.is_true(errors.is(tpl_ext_err, errors.PERMISSION_DENIED), "hardcoded external template recipient must fail closed")
                test.eq(tpl_ext_err:details().reason, "recipient_domain_not_allowed")
                test.eq(tpl_ext_err:details().domain, "external.org")

                -- Template with duplicate roleName ("Signer 1" placeholder + "Signer 1" evil@external.org) MUST fail closed BEFORE POST /envelopes!
                local _, tpl_dup_err = service.create_envelope_from_template("conn-rw", {
                    template_id = "tpl-dup-role",
                    status = "sent",
                    template_roles = { { role_name = "Signer 1", name = "Bob", email = "bob@acme.com" } },
                    confirm = true,
                })
                test.not_nil(tpl_dup_err)
                test.is_true(errors.is(tpl_dup_err, errors.PERMISSION_DENIED), "duplicate roleName override must fail closed")

                -- Template with disallowed emailSettings.bccEmailAddresses MUST fail closed BEFORE POST /envelopes!
                local _, tpl_bcc_err = service.create_envelope_from_template("conn-rw", {
                    template_id = "tpl-bad-bcc",
                    status = "sent",
                    template_roles = { { role_name = "Signer 1", name = "Bob", email = "bob@acme.com" } },
                    confirm = true,
                })
                test.not_nil(tpl_bcc_err)
                test.is_true(errors.is(tpl_bcc_err, errors.PERMISSION_DENIED), "disallowed template bccEmailAddresses must fail closed")
                test.eq(tpl_bcc_err:details().reason, "recipient_domain_not_allowed")
                test.eq(tpl_bcc_err:details().domain, "external.org")

                -- Template fetch failure when allowed_recipient_domains is active MUST fail closed BEFORE POST /envelopes!
                local tpl_fail_res, tpl_fail_err = service.create_envelope_from_template("conn-rw", {
                    template_id = "tpl-fetch-fail",
                    status = "sent",
                    template_roles = { { role_name = "Signer 1", name = "Bob", email = "bob@acme.com" } },
                    confirm = true,
                })
                test.is_nil(tpl_fail_err)
                test.is_false(tpl_fail_res.success)
                test.eq(tpl_fail_res.status_code, 500)

                local post_count_after_blocks = 0
                for _, r in ipairs(requests) do
                    if r.method == "POST" then post_count_after_blocks = post_count_after_blocks + 1 end
                end
                test.eq(post_count_after_blocks, post_count_before, "zero POST /envelopes calls allowed when template recipient check fails")

                -- Template whose external placeholder role IS cleanly overridden by validated allowed-domain template_roles succeeds!
                local overridden_ok = assert(service.create_envelope_from_template("conn-rw", {
                    template_id = "tpl-override-ok",
                    status = "sent",
                    template_roles = { { role_name = "Signer 1", name = "Bob", email = "bob@acme.com" } },
                    confirm = true,
                }))
                test.eq(overridden_ok.envelope_id, "env-new-1")
                test.eq(overridden_ok.status, "sent")

                -- Allowed create (draft + sent with routing_order="1"), send_draft, void, resend
                local created = assert(service.create_envelope_from_template("conn-rw", {
                    template_id = "tpl-1",
                    status = "created",
                    email_subject = "Sign Mutual NDA",
                    template_roles = { { role_name = "Signer 1", name = "Bob", email = "bob@acme.com", routing_order = "1" } },
                    confirm = true,
                }))
                test.eq(created.envelope_id, "env-new-1")
                test.eq(created.status, "created")

                local sent = assert(service.send_draft_envelope("conn-rw", { envelope_id = "env-1", confirm = true }))
                test.eq(sent.status, "sent")

                -- send_draft_envelope & resend_envelope enforce allowed_recipient_domains on all 11 groups (including inPersonSigners, seals, notaryWitnesses), non-array groups, recipientCount mismatch, and missing/empty recipients
                for _, bad_eid in ipairs({ "env-bad", "env-bad-witness", "env-bad-notary", "env-bad-seal", "env-bad-nw", "env-bad-inperson-host", "env-bad-inperson-signer" }) do
                    local _, bd_err = service.send_draft_envelope("conn-rw", { envelope_id = bad_eid, confirm = true })
                    test.is_true(errors.is(bd_err, errors.PERMISSION_DENIED), "expected domain refusal for send_draft " .. bad_eid)
                    test.eq(bd_err:details().reason, "recipient_domain_not_allowed")
                    local _, rs_err = service.resend_envelope("conn-rw", { envelope_id = bad_eid, confirm = true })
                    test.is_true(errors.is(rs_err, errors.PERMISSION_DENIED), "expected domain refusal for resend " .. bad_eid)
                    test.eq(rs_err:details().reason, "recipient_domain_not_allowed")
                end
                for _, shape_eid in ipairs({ "env-bad-inperson-missing", "env-bad-nonarray", "env-bad-reccount" }) do
                    local _, sh_err = service.send_draft_envelope("conn-rw", { envelope_id = shape_eid, confirm = true })
                    test.is_true(errors.is(sh_err, errors.PERMISSION_DENIED), "expected fail-closed PERMISSION_DENIED for " .. shape_eid)
                end
                local _, empty_rec_err = service.resend_envelope("conn-rw", { envelope_id = "env-empty-rec", confirm = true })
                test.is_true(errors.is(empty_rec_err, errors.PERMISSION_DENIED))

                local voided = assert(service.void_envelope("conn-rw", {
                    envelope_id = "env-1",
                    voided_reason = "Superseded by v2",
                    confirm = true,
                }))
                test.eq(voided.status, "voided")

                local resent = assert(service.resend_envelope("conn-rw", { envelope_id = "env-1", confirm = true }))
                test.is_true(resent.resent)

                -- Verify WRITE access was requested for write operations
                test.is_true(seen_access[#seen_access] == service._component.ACCESS.WRITE)
            end)
        end)

        test.it("enforces real capacity_http.wrap on 429 (Retry-After and X-RateLimit-Reset), refuses 3xx/response.url mismatch/malformed 2xx", function()
            -- Register a REAL connection component in DB so real capacity_http.wrap
            -- checks and records the persisted capacity floor!
            local unique_conn_a = uuid.v4()
            local comp_svc = assert(component.get_service())
            local reg = comp_svc:register({
                component_id = unique_conn_a,
                impl_id = MANUAL_IMPL_ID,
                meta = { class = "connection", provider = "docusign", title = "Capacity Test DocuSign" },
                private_context = {
                    access_token = stub_token,
                    account_id = "acc-cap-1",
                    base_uri = "https://na1.docusign.net",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local cfg_a = {
                access_token = stub_token,
                account_id = "acc-cap-1",
                base_uri = "https://na1.docusign.net",
            }
            local hits_a = 0
            with_manual_mocks(cfg_a, function(_method, url)
                hits_a = hits_a + 1
                return {
                    status_code = 429,
                    url = url,
                    headers = { ["Retry-After"] = "60" },
                    body = json.encode({ errorCode = "HOURLY_APIINVOCATION_LIMIT_EXCEEDED", message = "Rate limit exceeded" }),
                }, nil
            end, function()
                -- First call receives 429 and records capacity window in real capacity_http
                local r1, e1 = service.get_account(unique_conn_a)
                test.is_nil(e1)
                test.is_false(r1.success)
                test.eq(r1.status_code, 429)
                test.eq(r1.retry_after_ms, 60000)
                test.eq(hits_a, 1)

                -- Immediate second call is short-circuited by real capacity_http with capacity-scoped RATE_LIMITED (0 extra HTTP!)
                local r2, e2 = service.get_account(unique_conn_a)
                test.is_nil(r2)
                test.not_nil(e2)
                test.is_true(errors.is(e2, errors.RATE_LIMITED))
                test.eq(e2:details().scope, "capacity")
                test.eq(hits_a, 1, "capacity_http must block immediate retry without hitting upstream")
            end, true)

            -- X-RateLimit-Reset parsing when Retry-After is absent
            local now_s = time.now():unix()
            local reset_ms = api.parse_retry_after_ms({ ["X-RateLimit-Reset"] = tostring(now_s + 45) }, now_s)
            test.eq(reset_ms, 45000)

            -- 3xx redirect refusal
            with_manual_mocks(cfg_a, function()
                return { status_code = 302, headers = { Location = "https://evil.example.com" }, body = "" }, nil
            end, function()
                local _, err = service.get_account("conn-3xx-" .. uuid.v4())
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- response.url missing/empty/whitespace MUST fail closed (PERMISSION_DENIED)
            for _, tc_url in ipairs({ { "nil", nil }, { "empty", "" }, { "whitespace", "   " } }) do
                local missing_url = tc_url[2]
                with_manual_mocks(cfg_a, function()
                    return {
                        status_code = 200,
                        url = missing_url,
                        body = json.encode({ accountIdGuid = "acc-cap-1" }),
                    }, nil
                end, function()
                    local _, err = service.get_account("conn-missing-url-" .. tc_url[1] .. "-" .. uuid.v4())
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED), "missing/blank reply.url (" .. tc_url[1] .. ") must fail closed")
                end)
            end

            -- response.url path mismatch refusal
            with_manual_mocks(cfg_a, function()
                return {
                    status_code = 200,
                    url = "https://na1.docusign.net/restapi/v2.1/accounts/other-acc",
                    body = json.encode({ accountIdGuid = "other-acc" }),
                }, nil
            end, function()
                local _, err = service.get_account("conn-path-mismatch-" .. uuid.v4())
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
            end)

            -- Fail-closed malformed 2xx JSON
            with_manual_mocks(cfg_a, function(_m, url)
                return { status_code = 200, url = url, body = "{not-valid-json" }, nil
            end, function()
                local res, err = service.get_account("conn-bad-json-" .. uuid.v4())
                test.is_nil(err)
                test.is_false(res.success)
                test.eq(res.error_code, "invalid_response")
                test.is_true(res.retryable)
            end)
        end)

        test.it("performs single 401 OAuth retry via rejected_access_token and fails closed on foreign provider, needs_reauth, or settings error", function()
            local refresh_calls = 0
            local last_rejected: string? = nil
            local oauth_inst = {
                get_info = function()
                    return { provider = "docusign", connection_state = "connected" }, nil
                end,
                get_access_token = function(_self, req)
                    if type(req) == "table" and req.rejected_access_token then
                        refresh_calls = refresh_calls + 1
                        last_rejected = req.rejected_access_token
                        return { success = true, access_token = "fresh-oauth-token-2" }, nil
                    end
                    return { success = true, access_token = "stale-oauth-token-1" }, nil
                end,
            }
            local ws = {
                default_account_id = "acc-oauth-1",
                access_mode = "read_only",
                allowed_recipient_domains = "",
                timeout_seconds = 15,
            }
            local seen_auth = {}
            with_oauth_mocks(oauth_inst, ws, nil, function(_m, url, opts)
                seen_auth[#seen_auth + 1] = opts.headers.Authorization
                if url == "https://account.docusign.com/oauth/userinfo" then
                    if opts.headers.Authorization == "Bearer stale-oauth-token-1" then
                        return { status_code = 401, url = url, body = '{"error":"invalid_token"}' }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            accounts = { { account_id = "acc-oauth-1", base_uri = "https://na1.docusign.net", is_default = true } },
                        }),
                    }, nil
                end
                return { status_code = 200, url = url, body = json.encode({ accountIdGuid = "acc-oauth-1", accountName = "OAuth Org" }) }, nil
            end, function()
                local tc, tc_err = service.test_connection("conn-oauth-retry")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(tc.environment, "production")
                test.eq(tc.account.account_name, "OAuth Org")
                -- OAuth test_connection intentionally omits webhook_configured (never false negative)
                test.is_nil(tc.webhook_configured)
                test.eq(refresh_calls, 1)
                test.eq(last_rejected, "stale-oauth-token-1")
                test.eq(seen_auth[1], "Bearer stale-oauth-token-1")
                test.eq(seen_auth[2], "Bearer fresh-oauth-token-2")
            end)

            -- docusign-demo OAuth provider deterministically uses account-d.docusign.com/oauth/userinfo
            -- and selects demo_default_account_id (ignoring Production default_account_id)
            local demo_oauth = {
                get_info = function()
                    return { provider = "docusign-demo", connection_state = "connected" }, nil
                end,
                get_access_token = function()
                    return { success = true, access_token = "demo-oauth-token-1" }, nil
                end,
            }
            local demo_urls = {}
            local shared_ws = {
                default_account_id = "acc-prod-only",
                demo_default_account_id = "acc-demo-pinned",
                access_mode = "read_only",
                timeout_seconds = 15,
            }
            with_oauth_mocks(demo_oauth, shared_ws, nil, function(_m, url)
                demo_urls[#demo_urls + 1] = url
                if url == "https://account-d.docusign.com/oauth/userinfo" then
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            accounts = {
                                { account_id = "acc-demo-default", base_uri = "https://demo.docusign.net", is_default = true },
                                { account_id = "acc-demo-pinned", base_uri = "https://demo.docusign.net", is_default = false },
                            },
                        }),
                    }, nil
                end
                return { status_code = 200, url = url, body = json.encode({ accountIdGuid = "acc-demo-pinned", accountName = "Demo Org" }) }, nil
            end, function()
                local tc, tc_err = service.test_connection("conn-oauth-demo")
                test.is_nil(tc_err)
                test.is_true(tc.success)
                test.eq(tc.environment, "demo")
                test.eq(tc.account_id, "acc-demo-pinned")
                test.eq(tc.base_uri, "https://demo.docusign.net")
                test.is_nil(tc.webhook_configured)
                test.eq(demo_urls[1], "https://account-d.docusign.com/oauth/userinfo")
                test.eq(demo_urls[2], "https://demo.docusign.net/restapi/v2.1/accounts/acc-demo-pinned")
            end)

            -- Foreign provider in get_info must be rejected as NOT_FOUND
            local foreign_oauth = {
                get_info = function() return { provider = "google", connection_state = "connected" }, nil end,
            }
            with_oauth_mocks(foreign_oauth, ws, nil, function() error("must not call HTTP") end, function()
                local res, err = service.get_account("conn-foreign-oauth")
                test.is_nil(res)
                test.is_true(errors.is(err, errors.NOT_FOUND))
            end)

            -- needs_reauth and disabled states must be rejected
            for _, bad_state in ipairs({ "needs_reauth", "disabled" }) do
                local bad_oauth = {
                    get_info = function() return { provider = "docusign", connection_state = bad_state }, nil end,
                }
                with_oauth_mocks(bad_oauth, ws, nil, function() error("must not call HTTP") end, function()
                    local res, err = service.get_account("conn-bad-state")
                    test.is_nil(res)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                    test.eq(err:details().code, "needs_reauth")
                end)
            end

            -- Transient UNAVAILABLE from get_info must propagate as retryable UNAVAILABLE
            local transient_oauth = {
                get_info = function()
                    return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "db busy" })
                end,
            }
            with_oauth_mocks(transient_oauth, ws, nil, function() error("must not call HTTP") end, function()
                local res, err = service.get_account("conn-transient-info")
                test.is_nil(res)
                test.is_true(errors.is(err, errors.UNAVAILABLE))
                test.is_true(err:retryable() == true)
            end)

            -- Settings read failure must FAIL CLOSED with retryable UNAVAILABLE (never silent fail-open)
            with_oauth_mocks(oauth_inst, nil, errors.new({ kind = errors.INTERNAL, message = "settings offline" }), function()
                error("must not call HTTP when settings fail")
            end, function()
                local res, err = service.get_account("conn-settings-fail")
                test.is_nil(res)
                test.is_true(errors.is(err, errors.UNAVAILABLE))
                test.is_true(err:retryable() == true)
            end)
        end)

        test.it("verifies DocuSign Connect HMAC-SHA256 base64 multi-key signatures and normalizes Connect v2.1 payloads", function()
            local payload = json.encode({
                event = "envelope-completed",
                apiVersion = "v2.1",
                configurationId = 104422,
                retryCount = 0,
                generatedDateTime = "2026-05-05T12:00:00.000Z",
                data = {
                    accountId = "acc-prod-1",
                    userId = "usr-9",
                    envelopeId = "env-signed-1",
                    envelopeSummary = {
                        status = "completed",
                        emailSubject = "Signed MSA",
                        sentDateTime = "2026-05-05T10:00:00Z",
                        completedDateTime = "2026-05-05T11:59:59Z",
                        lastModifiedDateTime = "2026-05-05T11:59:59Z",
                        recipients = {
                            signers = {
                                { recipientId = "1", name = "Alice", email = "alice@acme.com", status = "completed", routingOrder = "1" },
                            },
                        },
                    },
                },
            })
            local raw_mac = assert(hash.hmac_sha256(payload, stub_hmac, true))
            local valid_sig = base64.encode(raw_mac)
            local wrong_mac = assert(hash.hmac_sha256(payload, "other-rotated-key", true))
            local wrong_sig = base64.encode(wrong_mac)

            -- Multi-key rotation: key matches X-DocuSign-Signature-2
            local vres, verr = webhook_lib.verify_signature(stub_hmac, {
                payload = payload,
                headers = {
                    ["x-docusign-signature-1"] = wrong_sig,
                    ["X-DocuSign-Signature-2"] = valid_sig,
                },
            })
            test.is_nil(verr)
            test.is_true(vres.valid)
            test.eq(vres.matched_header, "X-DocuSign-Signature-2")
            test.eq(vres.checked_count, 2)

            -- Tampered payload fails
            local bad_res, bad_err = webhook_lib.verify_signature(stub_hmac, {
                payload = payload .. " ",
                signature = valid_sig,
            })
            test.is_nil(bad_err)
            test.is_false(bad_res.valid)
            test.is_nil(bad_res.matched_header)

            -- Pure metadata-only normalization (including redaction of email_subject and voided_reason)
            local norm, nerr = webhook_lib.normalize_payload({ payload = payload })
            test.is_nil(nerr)
            test.is_true(norm.success)
            test.eq(norm.event, "envelope-completed")
            test.eq(norm.account_id, "acc-prod-1")
            test.eq(norm.envelope_id, "env-signed-1")
            test.eq(norm.status, "completed")
            test.eq(#norm.signers, 1)
            test.eq(norm.signers[1].email, "alice@acme.com")

            local voided_jwt = table.concat({ "eyJ" .. "hbGciOiJSUzI1NiJ9", "eyJ" .. "zdWIiOiJ1c2VyLTkifQ", "sigVoid999" }, ".")
            local voided_norm, vnerr = webhook_lib.normalize_payload({
                payload = {
                    event = "envelope-voided",
                    data = {
                        accountId = "acc-prod-1",
                        envelopeId = "env-void-1",
                        envelopeSummary = {
                            status = "voided",
                            emailSubject = "NDA Bearer tok_subj_secret_1234",
                            voidedReason = "Cancelled after Bearer tok_void_secret_5678 and " .. voided_jwt,
                        },
                    },
                },
            })
            test.is_nil(vnerr)
            test.is_true(voided_norm.email_subject:find("tok_subj_secret_1234", 1, true) == nil)
            test.is_true(voided_norm.voided_reason:find("tok_void_secret_5678", 1, true) == nil)
            test.is_true(voided_norm.voided_reason:find(voided_jwt, 1, true) == nil)
            test.is_true(voided_norm.voided_reason:find("Bearer [REDACTED]", 1, true) ~= nil)
            test.is_true(voided_norm.voided_reason:find("[REDACTED_JWT]", 1, true) ~= nil)
        end)

        local write_cfg = {
            access_token = stub_token,
            account_id = "acc-prod-1",
            base_uri = "https://na1.docusign.net",
            access_mode = "read_write",
            timeout_seconds = "15",
        }
        local function account_reply(url: string): any
            return { status_code = 200, url = url, body = json.encode({ accountIdGuid = "acc-prod-1" }) }
        end

        test.it("sends from_date on envelope search and folder listing", function()
            local urls: { string } = {}
            with_manual_mocks(write_cfg, function(_method, url, _opts)
                if url:find("/envelopes", 1, true) then
                    urls[#urls + 1] = url
                    return { status_code = 200, url = url, body = json.encode({ envelopes = {}, resultSetSize = "0" }) }, nil
                end
                return account_reply(url), nil
            end, function()
                assert(service.list_envelopes("conn-rw", { search_text = "NDA" }))
                assert(service.list_envelopes("conn-rw", { folder_ids = "inbox" }))
            end)
            test.eq(#urls, 2)
            test.is_true(urls[1]:find("from_date=", 1, true) ~= nil)
            test.is_true(urls[2]:find("from_date=", 1, true) ~= nil)
        end)

        test.it("reports an unanswered envelope create as not retryable", function()
            local request = {
                template_id = "tpl-1",
                status = "sent",
                template_roles = { { role_name = "Signer 1", name = "Bob", email = "bob@acme.com" } },
                confirm = true,
            }
            local post_reply: any = nil
            with_manual_mocks(write_cfg, function(method, url, _opts)
                if method == "POST" then
                    if post_reply then return post_reply(url), nil end
                    return nil, errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "connection reset" })
                end
                if url:find("/templates/", 1, true) then
                    return { status_code = 200, url = url, body = json.encode({ templateId = "tpl-1", recipients = { recipientCount = "0" } }) }, nil
                end
                return account_reply(url), nil
            end, function()
                local _, err = service.create_envelope_from_template("conn-rw", request)
                test.not_nil(err)
                test.is_false((err :: any):retryable())
                for _, reply in ipairs({
                    function(url) return { status_code = 502, url = url, body = "bad gateway" } end,
                    function(url) return { status_code = 201, url = url, body = "" } end,
                    function(url) return { status_code = 201, url = url, body = json.encode({ status = "sent" }) } end,
                }) do
                    post_reply = reply
                    local res = assert(service.create_envelope_from_template("conn-rw", request))
                    test.is_false(res.success)
                    test.is_false(res.retryable)
                end
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

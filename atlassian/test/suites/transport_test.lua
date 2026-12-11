local test = require("test")
local base64 = require("base64")
local transport = require("transport")

local function define_tests()
    test.describe("Atlassian transport", function()
        test.it("keeps upstream credentials out of errors", function()
            local message, status, details = transport.extract_error({status_code = 400,
                body = '{"message":"Basic reporter-fixture","errorMessages":["Basic reporter-fixture"]}'})
            test.eq(status, 400)
            test.is_nil(message:find("reporter-fixture", 1, true), "atlassian error contained the credential")
            test.is_nil(details)
        end)

        test.it("maps Jira rejection to not found", function()
            local body = '{"errorMessages":["Issue does not exist"],"errors":{}}'
            local msg, code = transport.extract_error({ status_code = 404, body = body })
            test.eq(msg, "not found")
            test.eq(code, 404)
        end)

        test.it("uses the status for Jira field errors", function()
            local body = '{"errorMessages":[],"errors":{"summary":"is required"}}'
            local msg = transport.extract_error({ status_code = 400, body = body })
            test.eq(msg, "Atlassian request failed (HTTP 400)")
        end)

        test.it("maps Confluence rejection to forbidden", function()
            local msg, code = transport.extract_error({ status_code = 403, body = '{"message":"No access"}' })
            test.eq(msg, "forbidden")
            test.eq(code, 403)
        end)

        test.it("maps malformed error bodies to the status", function()
            local msg, code = transport.extract_error({ status_code = 500, body = "boom" })
            test.eq(msg, "Atlassian request failed (HTTP 500)")
            test.eq(code, 500)
        end)

        test.it("builds a Cloud Basic header (email:api_token)", function()
            local header, deployment, err = transport.credential_header({
                site_url = "https://acme.atlassian.net", email = "e@x.com", api_token = "tok",
            })
            test.is_nil(err)
            test.eq(deployment, "cloud")
            test.eq(header, "Basic " .. base64.encode("e@x.com:tok"))
        end)

        test.it("builds a Server Bearer header (PAT)", function()
            local header, deployment, err = transport.credential_header({
                site_url = "https://jira.acme.com", personal_access_token = "pat-123",
            })
            test.is_nil(err)
            test.eq(deployment, "server")
            test.eq(header, "Bearer pat-123")
        end)

        test.it("honours an explicit deployment override", function()
            local _, deployment = transport.credential_header({
                site_url = "https://jira.acme.com", deployment = "cloud", email = "e@x.com", api_token = "t",
            })
            test.eq(deployment, "cloud")
        end)

        test.it("errors on missing credentials", function()
            local _, _, e1 = transport.credential_header({ site_url = "https://acme.atlassian.net" })
            test.not_nil(e1)
            local _, _, e2 = transport.credential_header({ site_url = "https://jira.acme.com", deployment = "server" })
            test.not_nil(e2)
            local _, _, e3 = transport.credential_header({})
            test.not_nil(e3)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

local test = require("test")
local api = require("api")

local function define_tests()
    test.describe("Discord API client", function()
        test.it("keeps upstream diagnostics and redacts echoed credentials", function()
            local secret = "fixture/key"
            local conn = {bot_token = secret}
            local original = api._http
            api._http = {request = function(): (any, any)
                return {status_code = 403, body = string.format([=[{"message":"Missing Permissions fixture/key","echo":"%s","code":50013}]=], secret),
                    headers = {["X-Request-Id"] = "report-42", ["X-Echo"] = secret}}, nil
            end}
            local result, request_err = api.get(conn, "/users/@me")
            api._http = {request = function(_, url): (any, any)
                return nil, errors.new({kind = errors.TIMEOUT, retryable = true, details = {credential = secret, phase = "dial"},
                    message = "connection timed out at " .. url .. "?key=fixture%2Fkey; credential=" .. secret})
            end}
            local missing, failure = api.get(conn, "/users/@me")
            api._http = original
            test.is_nil(request_err)
            test.is_false(result.success)
            test.eq(result.status_code, 403)
            test.contains(result.error, "Missing Permissions")
            test.is_nil((result.error:find(secret, 1, true)))
            test.eq(result.data.code, 50013)
            test.eq(result.data.echo, "[redacted]")
            test.is_nil(missing)
            test.is_true(errors.is(failure, errors.TIMEOUT))
            test.is_true(failure:retryable())
            test.contains(tostring(failure), "connection timed out at https://")
            test.contains(tostring(failure), "?key=[redacted]")
            test.is_nil((tostring(failure):find(secret, 1, true)))
            test.eq(failure:details().phase, "dial")
            test.eq(failure:details().credential, "[redacted]")
        end)

        test.it("builds bot-token headers", function()
            local headers = api.headers("discord-token")
            test.eq(headers["Authorization"], "Bot discord-token")
            test.eq(headers["Accept"], "application/json")
        end)

        test.it("encodes URL path and query segments", function()
            local url = api.build_url("/guilds/" .. api.encode_segment("guild id") .. "/channels", { around = "a b" } :: { [string]: any })
            test.is_true(url:find("/guilds/guild%20id/channels", 1, true) ~= nil, url)
            test.is_true(url:find("around=a%20b", 1, true) ~= nil, url)
        end)

        test.it("preserves Discord's permission error message", function()
            local message, status = api.extract_error({ status_code = 403, body = '{"message":"Missing Permissions","code":50013}' })
            test.eq(message, "Missing Permissions")
            test.eq(status, 403)
        end)
        test.it("extracts common provider errors", function()
            local msg, code = api.extract_error({ status_code = 429, body = "" })
            test.eq(msg, "rate limited")
            test.eq(code, 429)

            msg, code = api.extract_error({ status_code = 500, body = '{"message":"boom"}' })
            test.eq(msg, "boom")
            test.eq(code, 500)
        end)

        test.it("keeps the field errors of a rejected request", function()
            local msg, code, data = api.extract_error({ status_code = 400,
                body = '{"code":50035,"message":"Invalid Form Body","errors":{"content":{"_errors":[{"code":"BASE_TYPE_MAX_LENGTH","message":"Must be 2000 or fewer in length."}]}}}' })
            test.eq(msg, "Invalid Form Body")
            test.eq(code, 400)
            test.eq(data.errors.content._errors[1].message, "Must be 2000 or fewer in length.")
        end)

        test.it("describes a proxy page by its status", function()
            local msg, code, data = api.extract_error({ status_code = 502, body = "<html>Bad gateway</html>" })
            test.eq(msg, "Discord server error (HTTP 502)")
            test.eq(code, 502)
            test.is_nil(data)
        end)

        test.it("reads the 429 retry window from the body, then the header", function()
            test.eq(api.retry_after_ms({ body = '{"retry_after":1.5,"global":false}' }), 1500)
            test.eq(api.retry_after_ms({ body = "", headers = { ["Retry-After"] = "2" } }), 2000)
        end)

        test.it("clamps a missing or absurd retry window to a sane range", function()
            test.eq(api.retry_after_ms({ body = "" }), 1000)              -- default 1s
            test.eq(api.retry_after_ms({ body = '{"retry_after":9999}' }), 60000) -- capped at 60s
        end)

        test.it("uses Discord's native cursors with clamped page limits", function()
            local get = api.get
            local calls: { any } = {}
            api.get = function(_conn: any, path: string, query: any): any
                calls[#calls + 1] = { path = path, query = query }
                return { success = true }
            end
            local ok, err = pcall(function()
                api.list_current_user_guilds({ bot_token = "token" }, { limit = 500, after = "g0" })
                api.get_channel_messages({ bot_token = "token" }, "channel", 500, "m0")
            end)
            api.get = get
            if not ok then error(err) end
            test.eq(calls[1].path, "/users/@me/guilds")
            test.eq(calls[1].query.limit, "200")
            test.eq(calls[1].query.after, "g0")
            test.eq(calls[2].query.limit, "100")
            test.eq(calls[2].query.before, "m0")
        end)

        test.it("puts no time or size cap on a request", function()
            local seen_opts: any = nil
            local original = api._http
            api._http = {
                request = function(_method: string, _url: string, opts: any): (any, any)
                    seen_opts = opts
                    return { status_code = 200, body = "{}" }, nil
                end,
            }
            local res, err = api.get({ bot_token = "tok" }, "/users/@me")
            api._http = original
            test.is_nil(err)
            test.is_true(res.success)
            test.is_nil(seen_opts.timeout)
            test.is_nil(seen_opts.max_response_body)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

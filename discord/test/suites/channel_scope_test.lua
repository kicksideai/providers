-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local api = require("api")
local types = require("types")
local json = require("json")

local function capture(fn: any): { any }
    local original = api._http
    local requests: { any } = {}
    api._http = { request = function(method: string, url: string, opts: any): (any, any)
        requests[#requests + 1] = { method = method, url = url, opts = opts }
        if url:find("/guilds/", 1, true) then
            return { status_code = 200, body = '[{"id":"111","type":0},{"id":"999","type":0}]' }, nil
        end
        return { status_code = 200, body = '{"id":"1"}' }, nil
    end }
    local ok, err = pcall(fn)
    api._http = original
    if not ok then error(err) end
    return requests
end

local function define_tests()
    test.describe("Discord allowed channels", function()
        local function scoped(): any return { bot_token = "tok", channel_ids = { "111" } } end

        test.it("reads the list from text or an array and treats an empty one as unrestricted", function()
            test.eq(#(types.channel_ids("111, 222\n333") :: any), 3)
            test.eq((types.channel_ids({ "111" }) :: any)[1], "111")
            test.is_nil(types.channel_ids(""))
            test.is_nil(types.channel_ids(nil))
            test.is_nil(types.channel_ids({}))
        end)

        test.it("sends no request for a channel outside the list", function()
            local requests = capture(function()
                for _, call in ipairs({
                    function() return api.send_channel_message(scoped(), "999", { content = "x" }) end,
                    function() return api.get_channel_messages(scoped(), "999", 1) end,
                    function() return api.add_reaction(scoped(), "999", "5", "x") end,
                    function() return api.trigger_typing(scoped(), "999") end,
                    function() return api.delete_channel_message(scoped(), "999", "5") end,
                    function() return api.get_channel(scoped(), "999") end,
                }) do
                    local result, err = call()
                    test.is_nil(result)
                    test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                end
            end)
            test.eq(#requests, 0)
        end)

        test.it("uses a listed channel and any channel without a list", function()
            local requests = capture(function()
                api.send_channel_message(scoped(), "111", { content = "x" })
                api.send_channel_message({ bot_token = "tok" }, "999", { content = "x" })
            end)
            test.eq(#requests, 2)
        end)

        test.it("lists only the named channels of a guild", function()
            capture(function()
                local result = api.list_guild_channels(scoped(), "g1")
                test.eq(#result.data, 1)
                test.eq(result.data[1].id, "111")
                test.eq(#api.list_guild_channels({ bot_token = "tok" }, "g1").data, 2)
            end)
        end)
    end)

    test.describe("Discord file upload request", function()
        test.it("sends the message and its files as one multipart request", function()
            local requests = capture(function()
                api.send_channel_message({ bot_token = "tok" }, "111", { content = "shot",
                    files = { { filename = "a.png", content = "PNG", content_type = "image/png" } } })
            end)
            local opts = requests[1].opts
            test.is_nil(opts.body)
            test.is_nil(opts.headers["Content-Type"])
            test.eq(opts.files[1].name, "files[0]")
            test.eq(opts.files[1].filename, "a.png")
            test.eq(opts.files[1].content, "PNG")
            local payload = json.decode(opts.form.payload_json)
            test.eq(payload.content, "shot")
            test.is_nil(payload.files)
            test.eq(payload.attachments[1].id, 0)
            test.eq(payload.attachments[1].filename, "a.png")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

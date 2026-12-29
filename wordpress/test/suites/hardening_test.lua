-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local api = require("api")
api._capacity = {invoke = function(_, operation) return operation() end}

local media = require("media")
local users = require("users")
local site = require("site")
local transport = require("transport")

local CONN = {
    component_id = "c1",
    mode = "credential",
    site_url = "https://example.com",
    username = "editor",
    application_password = "secret-password",
}

local function with_runtime(fn: () -> ())
    local old_component = transport._component
    local old_http = api._http
    local old_contract = media._contract
    transport._component = {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function()
            return {
                site_url = CONN.site_url,
                username = CONN.username,
                application_password = CONN.application_password,
            }, nil
        end,
    }
    local ok, err = pcall(fn)
    transport._component = old_component
    api._http = old_http
    media._contract = old_contract
    if not ok then error(err) end
end

local function define_tests()
    test.describe("WordPress Wave 3 input & upload hardening", function()
        test.it("accepts mixed-case and whitespace-padded MIME types in media.send", function()
            with_runtime(function()
                local uploaded_mime: string? = nil
                media._contract = {
                    get = function()
                        return {
                            with_context = function(self: any) return self end,
                            open = function()
                                return {
                                    get_content = function()
                                        return {
                                            content = "PNGDATA",
                                            content_type = "  Image/PNG ; charset=binary",
                                            filename = "hero",
                                        }, nil
                                    end,
                                }, nil
                            end,
                        }, nil
                    end,
                }
                api._http = {
                    request = function(_method: string, _url: string, opts: any)
                        uploaded_mime = opts.headers["Content-Type"]
                        return {
                            status_code = 201,
                            headers = {},
                            body = '{"id":55,"status":"inherit","link":"https://example.com/hero","source_url":"https://example.com/hero.png","modified_gmt":"2026-01-01T00:00:00"}',
                        }, nil
                    end,
                }
                local res, err = media.send(CONN, { upload_id = "up-1" })
                test.is_nil(err, tostring(err))
                test.is_true(res.success)
                test.eq(uploaded_mime, "image/png")
            end)
        end)

        test.it("propagates permission and unavailable errors from upload content provider instead of swallowing", function()
            with_runtime(function()
                local denied = errors.new({ kind = errors.PERMISSION_DENIED, message = "upload access denied" })
                media._contract = {
                    get = function()
                        return {
                            with_context = function(self: any) return self end,
                            open = function()
                                return {
                                    get_content = function() return nil, denied end,
                                }, nil
                            end,
                        }, nil
                    end,
                }
                local res, err = media.send(CONN, { upload_id = "up-denied" })
                test.is_nil(res)
                test.is_true(errors.is(err, errors.PERMISSION_DENIED))
                test.contains(tostring(err), "upload access denied")

                local unavailable = errors.new({ kind = errors.UNAVAILABLE, message = "content contract down" })
                media._contract = {
                    get = function() return nil, unavailable end,
                }
                local res2, err2 = media.send(CONN, { upload_id = "up-down" })
                test.is_nil(res2)
                test.is_true(errors.is(err2, errors.UNAVAILABLE))
            end)
        end)

        test.it("validates non-string args.role cleanly in users.update without crashing", function()
            with_runtime(function()
                local res, err = users.update({ connection_id = "c1", id = 7, role = { "administrator" } :: any })
                test.is_nil(err)
                test.is_false(res.success)
                test.contains(tostring(res.error), "Invalid WordPress role")
            end)
        end)

        test.it("validates non-table args.payload cleanly in site.navigation without crashing", function()
            with_runtime(function()
                local res, err = site.navigation({
                    connection_id = "c1",
                    collection = "menus",
                    action = "create",
                    payload = "not-a-table" :: any,
                })
                test.is_nil(err)
                test.is_false(res.success)
                test.contains(tostring(res.error), "payload must be an object")
            end)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

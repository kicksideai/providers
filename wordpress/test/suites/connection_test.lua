-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local connection = require("connection")
local trim = require("text_trim").trim

local function with_deps(fake_transport: any, fn: any)
    local old_base, old_transport = connection._base, connection._transport
    connection._base = {
        trim = trim,
        component_id = function(): (string, any?) return "c1", nil end,
        get_status = function(args: any): any return { success = true, status = "connected", details = args } end,
        delete = function(): any return { success = true } end,
    }
    connection._transport = fake_transport
    local ok, err = pcall(fn)
    connection._base, connection._transport = old_base, old_transport
    if not ok then error(err) end
end

local CONN = { component_id = "c1", mode = "credential", site_url = "https://example.com", username = "editor", application_password = "x" }

local function define_tests()
    test.describe("wordpress connection methods", function()
        test.it("tests the connection against /users/me and surfaces a 401", function()
            local answer: any = { success = true, data = { id = 3 } }
            with_deps({
                connect = function(): any return CONN, nil end,
                current_user = function(): any return answer, nil end,
            }, function()
                test.is_true(connection.test_connection({}).success)
                answer = { success = false, error = "unauthorized (check the WordPress username and application password)", status_code = 401 }
                local failed = connection.test_connection({})
                test.is_false(failed.success)
                test.eq(failed.status_code, 401)
            end)
        end)

        test.it("discovers REST-visible post types, sorted and filtered", function()
            with_deps({
                connect = function(): any return CONN, nil end,
                list_post_types = function(): any
                    return { success = true, data = {
                        post = { name = "Posts", rest_base = "posts" },
                        page = { name = "Pages", rest_base = "pages" },
                        wp_navigation = { name = "Navigation Menus", rest_base = false },
                    } }, nil
                end,
            }, function()
                local result = connection.discover_resources({})
                test.is_true(result.success)
                test.eq(#result.resources, 2)
                test.eq(result.resources[1].id, "page")
                test.eq(result.resources[2].id, "post")
                test.eq(result.resources[2].type, "wordpress_post_type")
                test.eq(#connection.discover_resources({ q = "post" }).resources, 1)
                test.eq(#connection.discover_resources({ type = "other" }).resources, 0)
                test.eq(#connection.discover_resources({ cursor = "2" }).resources, 0)
            end)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The endpoint's critical boundary is HTTP body -> generator args. In
-- particular, a caller-selected model must not be silently replaced before the
-- generator resolves its context window; omission must still leave the default
-- selection to the generator.

local test = require("test")
local json = require("json")
local assist = require("assist")
local recommend_api = require("recommend_api")
local sdk_reference_api = require("sdk_reference_api")
local fixture = require("fixture")

local GENERATE = "kickside.code_execution:generate_code"

local function exercise(body: any, call_err: any?): any
    local encoded, err = json.encode(body)
    test.is_nil(err)
    fixture.reset(encoded, call_err)
    assist.handler()
    return fixture.captured()
end

local function define_tests()
    test.describe("code_execution assist HTTP adapter", function()
        test.it("passes the caller-selected model to the generator", function()
            local captured = exercise({ intent = "Return a Lua table", model = "tower-selected-model" })
            test.eq(captured.status, 200)
            test.eq(captured.response.validated, true)
            test.eq(#captured.calls, 1)
            test.eq(captured.calls[1].id, GENERATE)
            test.eq(captured.calls[1].args.model, "tower-selected-model")
        end)

        test.it("leaves model unset so the generator uses its documented default", function()
            local captured = exercise({ intent = "Return a Lua table" })
            test.eq(captured.status, 200)
            test.eq(#captured.calls, 1)
            test.is_nil(captured.calls[1].args.model)
        end)

        test.it("classifies generator errors and redacts 5xx internals", function()
            local unavailable = exercise(
                { intent = "Return a Lua table" },
                errors.new({ kind = errors.UNAVAILABLE, message = "upstream sql/llm detail" })
            )
            test.eq(unavailable.status, 503)
            test.eq(unavailable.response.error, "Service unavailable.")

            local internal = exercise(
                { intent = "Return a Lua table" },
                errors.new({ kind = errors.INTERNAL, message = "secret stack trace" })
            )
            test.eq(internal.status, 500)
            test.eq(internal.response.error, "Internal server error.")

            local invalid = exercise(
                { intent = "Return a Lua table" },
                errors.new({ kind = errors.INVALID, message = "unsupported tool whitelist" })
            )
            test.eq(invalid.status, 400)
            test.eq(invalid.response.error, "unsupported tool whitelist")
        end)
    end)

    test.describe("code_execution recommend_tools HTTP adapter", function()
        local function exercise_recommend(body: any, call_err: any?): any
            local encoded, err = json.encode(body)
            test.is_nil(err)
            fixture.reset(encoded, call_err)
            recommend_api.handler()
            return fixture.captured()
        end

        test.it("classifies backend errors and redacts 5xx internals", function()
            local unavailable = exercise_recommend(
                { need = "find mail tools" },
                errors.new({ kind = errors.UNAVAILABLE, message = "upstream model error detail" })
            )
            test.eq(unavailable.status, 503)
            test.eq(unavailable.response.error, "Service unavailable.")

            local internal = exercise_recommend(
                { need = "find mail tools" },
                errors.new({ kind = errors.INTERNAL, message = "internal database failure" })
            )
            test.eq(internal.status, 500)
            test.eq(internal.response.error, "Internal server error.")

            local invalid = exercise_recommend(
                { need = "find mail tools" },
                errors.new({ kind = errors.INVALID, message = "unknown tool_id" })
            )
            test.eq(invalid.status, 400)
            test.eq(invalid.response.error, "unknown tool_id")
        end)
    end)

    test.describe("code_execution sdk_reference HTTP adapter", function()
        test.it("rejects non-finite inf and nan cursor and limit parameters", function()
            for _, bad_cursor in ipairs({ "inf", "-inf", "nan", "-1", "1.5" }) do
                fixture.reset("", nil, { cursor = bad_cursor })
                sdk_reference_api.handler()
                local captured = fixture.captured()
                test.eq(captured.status, 400, "cursor=" .. bad_cursor)
            end
            for _, bad_limit in ipairs({ "inf", "-inf", "nan", "0", "101" }) do
                fixture.reset("", nil, { limit = bad_limit })
                sdk_reference_api.handler()
                local captured = fixture.captured()
                test.eq(captured.status, 400, "limit=" .. bad_limit)
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options: any): any return run_cases(options) end }

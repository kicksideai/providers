-- Suite for kickside.code_execution:run_code. Proves the sandbox behavior: a
-- whitelisted tool is reachable through the injected SDK (keyed by its real registry
-- entry id) and runs as the ambient caller; a non-whitelisted tool is absent;
-- host/process modules and non-whitelisted stdlib stay blocked; input-schema validation
-- rejects bad args; and a runtime error returns a typed error rather than crashing. Tool
-- ids resolve against the stub tools the harness registers (app:stub_echo_tool /
-- app:stub_secret_tool).

local test = require("test")
local funcs = require("funcs")
local security = require("security")
local json = require("json")
local registry = require("registry")
local time = require("time")
local sdk = require("sdk")
local sdk_sim = require("sdk_sim")

local RUN_CODE = "kickside.code_execution:run_code"
local ECHO = "app:stub_echo_tool"
local SECRET = "app:stub_secret_tool"
local ACTOR = "cx-tester"

-- suite_scope: the harness scope granting the caller the runtime capabilities a
-- session already holds (funcs.call / registry read). It deliberately omits eval.*;
-- run_code's own security block adds those, proving the grant is scoped to run_code.
local function suite_scope(): any
    local policy, perr = security.policy("app:code_execution_suite_policy")
    if perr or not policy then error("suite policy: " .. tostring(perr)) end
    local scope, serr = security.new_scope({ policy })
    if serr or not scope then error("suite scope: " .. tostring(serr)) end
    return scope
end

-- run_code_as: invoke the canonical Block function under a fixed actor+scope, the way a
-- session would. Tests pass Block config separately from the incoming value.
local function run_code_as(config: any, input: any?): (any, any?)
    local actor, aerr = security.new_actor(ACTOR, {})
    if aerr or not actor then return nil, aerr end
    return funcs.new()
        :with_actor(actor)
        :with_scope(suite_scope())
        :call(RUN_CODE, { input = input or {}, config = config })
end

local function with_malformed_tool(check: () -> ())
    local entry = assert(registry.get(ECHO))
    local malformed = assert(registry.get(ECHO))
    malformed.meta.input_schema = 42
    local snapshot = assert(registry.snapshot())
    local changes = snapshot:changes()
    changes:update(malformed)
    assert(changes:apply())
    local ok, err = pcall(check)
    snapshot = assert(registry.snapshot())
    changes = snapshot:changes()
    changes:update(entry)
    assert(changes:apply())
    if not ok then error(err) end
end

local function define_tests()
    test.describe("code_execution.run_code", function()
        test.it("allow-all maps fields without resolving unused malformed tools", function()
            with_malformed_tool(function()
                for _, config in ipairs({
                    { code = "return { value = __cx_args.value * 2 }" },
                    { code = "return { value = __cx_args.value * 2 }", tool_ids = {} },
                }) do
                    local out, err = run_code_as(config, { value = 21 })
                    test.is_nil(err, tostring(err))
                    test.is_true(out.ok, json.encode(out.error or {}))
                    test.eq(out.result.value, 42)
                end
            end)
        end)

        test.it("allow-all resolves malformed schemas only when the SDK asks for them", function()
            with_malformed_tool(function()
                local out, err = run_code_as({ code = [[
                    local tool = sdk.tools["app:stub_echo_tool"]
                    local value, tool_err = tool({})
                    local schema, schema_err = sdk.schema("app:stub_echo_tool")
                    local batch, batch_errs = sdk.schemas({"app:stub_echo_tool", "app:stub_secret_tool", "app:unknown_tool"})
                    local _, clean_errs = sdk.schemas({"app:stub_secret_tool"})
                    return {
                        callable = type(tool) == "function", value = value, tool_err = tool_err,
                        schema = schema, schema_err = schema_err, batch = batch,
                        batch_errs = batch_errs, clean_errs = clean_errs,
                    }
                ]] })
                test.is_nil(err, tostring(err))
                test.is_true(out.ok, json.encode(out.error or {}))
                local message = "invalid input_schema for " .. ECHO .. ": schema must be an object or boolean"
                test.is_true(out.result.callable)
                test.is_nil(out.result.value)
                test.eq(out.result.tool_err, message)
                test.is_nil(out.result.schema)
                test.eq(out.result.schema_err, message)
                test.is_nil(out.result.batch[ECHO])
                test.not_nil(out.result.batch[SECRET])
                test.is_nil(out.result.batch["app:unknown_tool"])
                test.eq(out.result.batch_errs[ECHO], message)
                test.is_nil(out.result.batch_errs[SECRET])
                test.is_nil(out.result.batch_errs["app:unknown_tool"])
                test.is_nil(out.result.clean_errs)
            end)
        end)

        test.it("allow-all dispatches real ids as the ambient actor and keeps the catalog identical", function()
            local excluded = {
                ["kickside.code_execution.traits:run_code_tool"] = true,
                ["kickside.code_execution.traits:recommend_tools_tool"] = true,
            }
            local entries = assert(registry.find({ [".kind"] = "function.lua" }))
            local expected = {}
            for _, entry in ipairs(entries) do
                if entry.meta and entry.meta.type == "tool" and not excluded[entry.id] then
                    expected[#expected + 1] = entry.id
                end
            end
            table.sort(expected)
            local out, err = run_code_as({ code = [[
                local echo = sdk.tools["app:stub_echo_tool"]
                local result, call_err = echo({ message = "lazy" })
                local rejected, validation_err = echo({})
                local schema = sdk.schema("app:stub_echo_tool")
                local batch = sdk.schemas({"app:stub_echo_tool", "app:stub_secret_tool", "app:unknown_tool"})
                local names = sdk.list()
                table.sort(names)
                return {
                    result = result, call_err = call_err, rejected = rejected, validation_err = validation_err,
                    input_type = schema.input_schema.properties.message.type,
                    batch_type = batch["app:stub_echo_tool"].output_schema.properties.actor_id.type,
                    has_secret = batch["app:stub_secret_tool"] ~= nil,
                    has_unknown = sdk.tools["app:unknown_tool"] ~= nil or sdk.schema("app:unknown_tool") ~= nil or batch["app:unknown_tool"] ~= nil,
                    has_non_tool = sdk.tools["kickside.code_execution:run_code"] ~= nil or sdk.schema("kickside.code_execution:run_code") ~= nil,
                    has_run_code_tool = sdk.tools["kickside.code_execution.traits:run_code_tool"] ~= nil or sdk.schema("kickside.code_execution.traits:run_code_tool") ~= nil,
                    has_recommend_tool = sdk.tools["kickside.code_execution.traits:recommend_tools_tool"] ~= nil or sdk.schema("kickside.code_execution.traits:recommend_tools_tool") ~= nil,
                    names = names,
                }
            ]] })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.eq(out.result.result.echoed.message, "lazy")
            test.eq(out.result.result.actor_id, ACTOR)
            test.is_nil(out.result.call_err)
            test.is_nil(out.result.rejected)
            test.contains(out.result.validation_err, "invalid arguments")
            test.eq(out.result.input_type, "string")
            test.eq(out.result.batch_type, "string")
            test.is_true(out.result.has_secret)
            test.is_false(out.result.has_unknown)
            test.is_false(out.result.has_non_tool)
            test.is_false(out.result.has_run_code_tool)
            test.is_false(out.result.has_recommend_tool)
            test.eq(json.encode(out.result.names), (json.encode(expected)))
            with_malformed_tool(function()
                local listed, list_err = run_code_as({ code = [[
                    local names = sdk.list()
                    table.sort(names)
                    return { names = names, schema = sdk.schema("app:stub_secret_tool") }
                ]] })
                test.is_nil(list_err, tostring(list_err))
                test.is_true(listed.ok, json.encode(listed.error or {}))
                test.eq(json.encode(listed.result.names), (json.encode(expected)))
                test.not_nil(listed.result.schema)
            end)
        end)

        test.it("resolves descriptors and absent ids once per run", function()
            local echo = assert(registry.get(ECHO))
            local promoted = assert(registry.get("app:stub_promoted_tool"))
            local ok, failure = pcall(function()
                local out, err = run_code_as({ code = [[
                    local first = sdk.schema("app:stub_echo_tool")
                    local unknown = sdk.tools["app:stub_created_tool"]
                    local non_tool = sdk.schema("app:stub_promoted_tool")
                    local changed, change_err = sdk.tools["app:stub_catalog_mutation"]({})
                    local names = sdk.list()
                    local again, schema_err = sdk.schema("app:stub_echo_tool")
                    local batch, batch_errs = sdk.schemas({"app:stub_echo_tool", "app:stub_created_tool", "app:stub_promoted_tool"})
                    local echoed, echo_err = sdk.tools["app:stub_echo_tool"]({message="cached"})
                    return {
                        first = first, again = again, schema_err = schema_err,
                        batch = batch, batch_errs = batch_errs, echoed = echoed, echo_err = echo_err,
                        changed = changed, change_err = change_err,
                        unknown_before = unknown ~= nil, non_tool_before = non_tool ~= nil,
                        unknown_after = sdk.tools["app:stub_created_tool"] ~= nil,
                        non_tool_after = sdk.tools["app:stub_promoted_tool"] ~= nil,
                    }
                ]] })
                test.is_nil(err, tostring(err))
                test.is_true(out.ok, json.encode(out.error or {}))
                test.is_true(out.result.changed)
                test.is_nil(out.result.change_err)
                test.eq(json.encode(out.result.first), (json.encode(out.result.again)))
                test.is_nil(out.result.schema_err)
                test.is_nil(out.result.batch_errs)
                test.not_nil(out.result.batch[ECHO])
                test.is_nil(out.result.batch["app:stub_created_tool"])
                test.is_nil(out.result.batch["app:stub_promoted_tool"])
                test.eq(out.result.echoed.echoed.message, "cached")
                test.is_nil(out.result.echo_err)
                test.is_false(out.result.unknown_before)
                test.is_false(out.result.non_tool_before)
                test.is_false(out.result.unknown_after)
                test.is_false(out.result.non_tool_after)
                local fresh, fresh_err = run_code_as({ code = [[
                    local schema, err = sdk.schema("app:stub_echo_tool")
                    return {
                        schema = schema, err = err,
                        created = sdk.tools["app:stub_created_tool"] ~= nil,
                        promoted = sdk.tools["app:stub_promoted_tool"] ~= nil,
                    }
                ]] })
                test.is_nil(fresh_err, tostring(fresh_err))
                test.is_true(fresh.ok, json.encode(fresh.error or {}))
                test.is_nil(fresh.result.schema)
                test.eq(fresh.result.err, "invalid input_schema for " .. ECHO .. ": schema must be an object or boolean")
                test.is_true(fresh.result.created)
                test.is_true(fresh.result.promoted)
            end)
            local changes = assert(registry.snapshot()):changes()
            changes:update(echo)
            changes:update(promoted)
            if registry.get("app:stub_created_tool") then changes:delete("app:stub_created_tool") end
            assert(changes:apply())
            if not ok then error(failure) end
        end)

        test.it("resolves SDK descriptors when ambient scope grants only the run entry", function()
            local actor = assert(security.new_actor(ACTOR, {}))
            local policy = assert(security.policy("app:code_execution_entry_policy"))
            local scope = assert(security.new_scope({ policy }))
            local out, err = funcs.new():with_actor(actor):with_scope(scope):call(RUN_CODE, {
                input = {}, config = { code = [[
                    return {
                        input_type = sdk.schema("app:stub_echo_tool").input_schema.properties.message.type,
                        has_resolver = sdk.tools["kickside.code_execution:resolve_sdk_tools"] ~= nil,
                        surface_ok = pcall(function() return require("surface") end),
                    }
                ]] },
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.eq(out.result.input_type, "string")
            test.is_false(out.result.has_resolver)
            test.is_false(out.result.surface_ok)
        end)

        test.it("returns resolver dispatch failures as SDK error values", function()
            local worker_id = "kickside.code_execution:run_code_worker"
            local original = assert(registry.get(worker_id))
            local worker = assert(registry.get(worker_id))
            local stripped = {}
            for _, p in ipairs(worker.data.security.policies or {}) do
                if p ~= "kickside.code_execution.security:tool_resolver_dispatch" then
                    stripped[#stripped + 1] = p
                end
            end
            worker.data.security.policies = stripped
            local changes = assert(registry.snapshot()):changes()
            changes:update(worker)
            assert(changes:apply())
            local ok, failure = pcall(function()
                local actor = assert(security.new_actor(ACTOR, {}))
                local policy = assert(security.policy("app:code_execution_entry_policy"))
                local scope = assert(security.new_scope({ policy }))
                local out, err = funcs.new():with_actor(actor):with_scope(scope):call(RUN_CODE, {
                    input = {}, config = { code = [[
                        local schema, schema_err = sdk.schema("app:stub_echo_tool")
                        local tool = sdk.tools["app:stub_secret_tool"]
                        local value, tool_err = tool({})
                        local batch, batch_errs = sdk.schemas({"app:stub_echo_tool", "app:stub_secret_tool", "app:stub_filter_tool"})
                        local names, list_err = sdk.list()
                        return {
                            schema = schema, schema_err = schema_err,
                            callable = type(tool) == "function", value = value, tool_err = tool_err,
                            batch = batch, batch_errs = batch_errs, names = names, list_err = list_err,
                        }
                    ]] },
                })
                test.is_nil(err, tostring(err))
                test.is_true(out.ok, json.encode(out.error or {}))
                test.is_nil(out.result.schema)
                test.is_true(out.result.callable)
                test.is_nil(out.result.value)
                test.is_nil(out.result.names)
                test.is_nil(next(out.result.batch))
                for _, message in ipairs({
                    out.result.schema_err, out.result.tool_err, out.result.list_err,
                    out.result.batch_errs[ECHO], out.result.batch_errs[SECRET], out.result.batch_errs["app:stub_filter_tool"],
                }) do
                    test.contains(message, "kickside.code_execution:resolve_sdk_tools")
                end
                test.not_nil(out.result.schema_err)
                test.not_nil(out.result.tool_err)
                test.not_nil(out.result.list_err)
                test.not_nil(out.result.batch_errs[ECHO])
                test.not_nil(out.result.batch_errs[SECRET])
                test.not_nil(out.result.batch_errs["app:stub_filter_tool"])
            end)
            changes = assert(registry.snapshot()):changes()
            changes:update(original)
            assert(changes:apply())
            if not ok then error(failure) end
        end)

        test.it("rejects SDK access when the run context is absent", function()
            local real_ok, real_err = pcall(sdk.list)
            local sim_ok, sim_err = pcall(sdk_sim.list)

            test.is_false(real_ok)
            test.not_nil(real_err)
            test.is_false(sim_ok)
            test.not_nil(sim_err)
        end)

        test.it("returns a large structured result whole", function()
            local out, err = run_code_as({
                code = [[ return { rows = { { name = "Ada", note = string.rep("x", 40000) } } } ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok)
            test.eq(out.result.rows[1].name, "Ada")
            test.eq(#out.result.rows[1].note, 40000)
        end)

        test.it("runs ordinary sandbox code with the supported eval budget", function()
            local out, err = run_code_as({ code = "return {value = 6 * 7, nested = {ok = true}}" })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.eq(out.result.value, 42)
            test.is_true(out.result.nested.ok)
        end)

        test.it("bounds a CPU-only infinite loop with a structured limit error", function()
            local started = time.now():unix_nano()
            local out, err = run_code_as({ code = "while true do end" })
            test.is_true((time.now():unix_nano() - started) < 6000000000, "the 5-second limit returns promptly")
            test.is_nil(err, tostring(err))
            test.is_false(out.ok)
            test.eq(out.error.kind, "timeout")
            test.not_nil(out.error.message)
        end)

        test.it("stops runaway string allocations promptly with a plain error and keeps serving", function()
            local started = time.now():unix_nano()
            local out, err = run_code_as({
                code = [[local rows = {} for i = 1, 1e9 do rows[i] = string.rep("x", 1048576) .. i end return #rows]],
            })
            test.is_true((time.now():unix_nano() - started) < 2000000000, "runaway allocation stops in under 2s")
            test.is_nil(err, tostring(err))
            test.is_false(out.ok)
            test.eq(out.error.kind, "resource_exhausted")
            test.contains(out.error.message, "memory limit")
            for _, leak in ipairs({ "goroutine", "panic:", "runtime error", "stack traceback", ".go:" }) do
                local pos = tostring(out.error.message):find(leak, 1, true)
                test.is_nil(pos)
            end

            local single, serr = run_code_as({ code = [[return string.rep("x", 10485760)]] })
            test.is_nil(serr, tostring(serr))
            test.is_false(single.ok)
            test.eq(single.error.kind, "resource_exhausted")

            local concat_out, cerr = run_code_as({
                code = [[local s = string.rep("a", 65536); local t = {}; for i = 1, 100 do t[i] = s end; return table.concat(t)]],
            })
            test.is_nil(cerr, tostring(cerr))
            test.is_false(concat_out.ok)
            test.eq(concat_out.error.kind, "resource_exhausted")

            local followup, ferr = run_code_as({ code = "return 6 * 7" })
            test.is_nil(ferr, tostring(ferr))
            test.is_true(followup.ok, json.encode(followup.error or {}))
            test.eq(followup.result, 42)
        end)

        test.it("blocks string.format width bombs, require('string'/'table') bypasses, os.date expansion, sentinel spoofing, and recursive wrapper whitelists", function()
            -- string.format width bomb blocked BEFORE native allocation
            local fmt_out, fmt_err = run_code_as({ code = [[return string.format("%999999999s", "a")]] })
            test.is_nil(fmt_err, tostring(fmt_err))
            test.is_false(fmt_out.ok, "string.format width bomb must fail")
            test.eq(fmt_out.error.kind, "resource_exhausted")

            -- string.gsub 4096x4096 (~16 MiB) expansion blocked BEFORE native allocation
            local gsub_out, gsub_err = run_code_as({ code = [[return string.gsub(string.rep("a", 4096), ".", string.rep("b", 4096))]] })
            test.is_nil(gsub_err, tostring(gsub_err))
            test.is_false(gsub_out.ok, "string.gsub 4096x4096 expansion must fail")
            test.eq(gsub_out.error.kind, "resource_exhausted")

            -- require("string") returns the guarded table, not an unguarded escape hatch
            local req_out, req_err = run_code_as({ code = [[return require("string").rep("x", 10485760)]] })
            test.is_nil(req_err, tostring(req_err))
            test.is_false(req_out.ok, "require('string').rep must fail")
            test.eq(req_out.error.kind, "resource_exhausted")

            -- require("table") returns the guarded table, not an unguarded escape hatch
            local req_tbl_out, req_tbl_err = run_code_as({ code = [[local s = string.rep("a", 65536); local t = {}; for i = 1, 100 do t[i] = s end; return require("table").concat(t)]] })
            test.is_nil(req_tbl_err, tostring(req_tbl_err))
            test.is_false(req_tbl_out.ok, "require('table').concat must fail")
            test.eq(req_tbl_out.error.kind, "resource_exhausted")

            -- os.date rejects oversized format strings
            local date_out, date_err = run_code_as({ code = [[return require("os").date(string.rep("%Y", 600))]] })
            test.is_nil(date_err, tostring(date_err))
            test.is_false(date_out.ok, "os.date oversized format must fail")
            test.eq(date_out.error.kind, "resource_exhausted")

            -- User code cannot spoof resource_exhausted using the old static sentinel prefix
            local spoof_out, spoof_err = run_code_as({ code = [[error("__CX_MEMORY_LIMIT__:fake")]] })
            test.is_nil(spoof_err, tostring(spoof_err))
            test.is_false(spoof_out.ok)
            test.neq(spoof_out.error.kind, "resource_exhausted")

            -- Recursive wrapper tools are rejected even when explicitly listed in tool_ids
            for _, forbidden in ipairs({
                "kickside.code_execution.traits:run_code_tool",
                "kickside.code_execution.traits:recommend_tools_tool",
            }) do
                local rec_out, rec_err = run_code_as({ tool_ids = { forbidden }, code = [[return true]] })
                test.is_nil(rec_err, tostring(rec_err))
                test.is_false(rec_out.ok)
                test.eq(rec_out.error.kind, "invalid_tool")
            end
        end)

        test.it("runs a whitelisted tool and returns its result under the ambient actor", function()
            local out, err = run_code_as({
                tool_ids = { ECHO },
                code = [[
                    local res, e = sdk.tools["app:stub_echo_tool"]({ message = "hi" })
                    return { res = res, err = e }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.not_nil(out)
            test.is_true(out.ok, json.encode(out.error or {}))
            test.eq(out.result.res.echoed.message, "hi")
            -- the tool observed the caller's actor: identity flows through unchanged
            test.eq(out.result.res.actor_id, ACTOR)
            test.is_nil(out.result.err)
        end)

        test.it("normalizes empty nested schema objects before SDK argument validation", function()
            local out, err = run_code_as({
                tool_ids = { "app:stub_filter_tool" },
                code = [[local result, err = sdk.tools["app:stub_filter_tool"]({filters={{value="Northwind"}}}); return {result=result,err=err}]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.is_nil(out.result.err, tostring(out.result.err))
            test.eq(out.result.result.echoed.filters[1].value, "Northwind")
        end)

        test.it("exposes only whitelisted tools on sdk.tools, keyed by entry id", function()
            local out, err = run_code_as({
                tool_ids = { ECHO },
                code = [[
                    return {
                        has_echo = sdk.tools["app:stub_echo_tool"] ~= nil,
                        has_secret = sdk.tools["app:stub_secret_tool"] ~= nil,
                        names = sdk.list(),
                    }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.is_true(out.result.has_echo)
            -- app:stub_secret_tool exists in the registry but was not whitelisted
            test.is_false(out.result.has_secret)
            test.eq(#out.result.names, 1)
            -- sdk.list returns the real entry id, not a fabricated namespace:alias key
            test.eq(out.result.names[1], "app:stub_echo_tool")
        end)

        test.it("allow-all: an empty tool_ids exposes every registered tool", function()
            -- Empty (or absent) tool_ids means ALL tools the ambient actor can reach, not
            -- none. Both stub tools are registered, so both are present on sdk.tools; the
            -- gate stays at dispatch (the ambient actor's own grants), not at population.
            local out, err = run_code_as({
                tool_ids = {},
                code = [[
                    return {
                        has_echo = sdk.tools["app:stub_echo_tool"] ~= nil,
                        has_secret = sdk.tools["app:stub_secret_tool"] ~= nil,
                    }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.is_true(out.result.has_echo)
            test.is_true(out.result.has_secret)
        end)

        test.it("cages the SDK's private modules and context", function()
            -- The whole point of the cage: ctx/funcs/time are private to the sdk import,
            -- never sandbox modules. User source that requires them must fail, and the
            -- private SDK context must not appear as a mutable global.
            local out, err = run_code_as({
                tool_ids = { ECHO },
                code = [[
                    local ctx_ok = pcall(function() return require("ctx") end)
                    local funcs_ok = pcall(function() return require("funcs") end)
                    local time_ok = pcall(function() return require("time") end)
                    local private_global_type = type(_G.__kickside_code_execution_context)
                    local res, e = sdk.tools["app:stub_echo_tool"]({ message = "private" })
                    return {
                        ctx_ok = ctx_ok,
                        funcs_ok = funcs_ok,
                        time_ok = time_ok,
                        private_global_type = private_global_type,
                        has_tool = sdk.tools["app:stub_echo_tool"] ~= nil,
                        has_secret = sdk.tools["app:stub_secret_tool"] ~= nil,
                        sleep = sdk.sleep(0),
                        res = res,
                        err = e,
                    }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.is_false(out.result.ctx_ok)
            test.is_false(out.result.funcs_ok)
            test.is_false(out.result.time_ok)
            test.eq(out.result.private_global_type, "nil")
            test.is_true(out.result.has_tool)
            test.is_false(out.result.has_secret)
            test.eq(out.result.sleep, 0)
            test.is_nil(out.result.err)
            test.eq(out.result.res.echoed.message, "private")
        end)

        test.it("keeps run args available only through the public args convenience global", function()
            local out, err = run_code_as({
                tool_ids = {},
                code = [[
                    return {
                        marker = __cx_args.marker,
                        has_sdk_context_global = _G.__kickside_code_execution_context ~= nil,
                    }
                ]],
            }, { marker = "arg-ok" })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.eq(out.result.marker, "arg-ok")
            test.is_false(out.result.has_sdk_context_global)
        end)

        test.it("blocks require of a host/process module", function()
            local out, err = run_code_as({
                tool_ids = {},
                code = [[ local p = require("process"); return p ]],
            })
            test.is_nil(err, tostring(err))
            test.not_nil(out)
            test.is_false(out.ok)
            test.not_nil(out.error)
        end)

        test.it("blocks require of a non-whitelisted stdlib module", function()
            local out, err = run_code_as({
                tool_ids = {},
                code = [[ local s = require("sql"); return s ]],
            })
            test.is_nil(err, tostring(err))
            test.is_false(out.ok)
            test.not_nil(out.error)
        end)

        test.it("validates empty object schemas while rejecting undeclared arguments", function()
            local out, err = run_code_as({
                tool_ids = { "app:stub_empty_object_tool" },
                code = [[
                    local accepted, ae = sdk.tools["app:stub_empty_object_tool"]({})
                    local rejected, re = sdk.tools["app:stub_empty_object_tool"]({ extra = true })
                    return { accepted = accepted, accept_error = ae, rejected = rejected, reject_error = re }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.is_nil(out.result.accept_error)
            test.not_nil(out.result.accepted)
            test.is_nil(out.result.rejected)
            test.contains(out.result.reject_error, "invalid arguments")
        end)

        test.it("rejects a tool call whose args fail the input schema", function()
            local out, err = run_code_as({
                tool_ids = { ECHO },
                code = [[
                    -- echo requires { message: string }; omit it
                    local res, e = sdk.tools["app:stub_echo_tool"]({})
                    return { res = res, err = e }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.is_nil(out.result.res)
            test.not_nil(out.result.err)
            test.contains(out.result.err, "invalid arguments")
        end)

        test.it("sdk.schema returns BOTH the input and output schema of a whitelisted tool", function()
            local out, err = run_code_as({
                tool_ids = { ECHO },
                code = [[
                    local s = sdk.schema("app:stub_echo_tool")
                    return {
                        in_type = s and s.input_schema and s.input_schema.properties.message.type or nil,
                        out_type = s and s.output_schema and s.output_schema.properties.actor_id.type or nil,
                        missing = sdk.schema("app:stub_secret_tool"),
                    }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            -- both schemas come back under the { input_schema, output_schema } shape
            test.eq(out.result.in_type, "string")
            test.eq(out.result.out_type, "string")
            -- a non-whitelisted id has no schema
            test.is_nil(out.result.missing)
        end)

        test.it("sdk.schemas returns the input+output pair for several tools in one call", function()
            local out, err = run_code_as({
                tool_ids = { ECHO, SECRET },
                code = [[
                    local m = sdk.schemas({ "app:stub_echo_tool", "app:stub_secret_tool", "app:nope" })
                    local echo = m["app:stub_echo_tool"]
                    return {
                        echo_in = echo and echo.input_schema and echo.input_schema.properties.message.type or nil,
                        echo_out = echo and echo.output_schema and echo.output_schema.properties.actor_id.type or nil,
                        has_secret = m["app:stub_secret_tool"] ~= nil,
                        has_unknown = m["app:nope"] ~= nil,
                    }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.eq(out.result.echo_in, "string")
            test.eq(out.result.echo_out, "string")
            -- a whitelisted tool with no declared schemas is still present in the batch
            test.is_true(out.result.has_secret)
            -- an id outside the whitelist is skipped, not errored
            test.is_false(out.result.has_unknown)
        end)

        test.it("sdk.sleep clamps its argument and never waits on a bad input", function()
            -- A negative, NaN, or non-number clamps to 0 (instant); a tiny positive value
            -- actually paces the run. The 5s cap itself is asserted on the instant sim sdk to
            -- keep this suite fast.
            local out, err = run_code_as({
                tool_ids = {},
                code = [[
                    return {
                        neg = sdk.sleep(-3),
                        nan = sdk.sleep(0/0),
                        str = sdk.sleep("nope"),
                        small = sdk.sleep(0.02),
                    }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.eq(out.result.neg, 0)
            test.eq(out.result.nan, 0)
            test.eq(out.result.str, 0)
            test.eq(out.result.small, 0.02)
        end)

        test.it("returns a typed error for a runtime error in the sandbox", function()
            local out, err = run_code_as({
                tool_ids = {},
                code = [[ error("boom") ]],
            })
            test.is_nil(err, tostring(err))
            test.not_nil(out)
            test.is_false(out.ok)
            test.not_nil(out.error)
            test.not_nil(out.error.kind)
            test.contains(out.error.message, "boom")
        end)

        test.it("rejects an unknown tool id in the whitelist", function()
            local out, err = run_code_as({
                tool_ids = { "app:does_not_exist" },
                code = [[ return true ]],
            })
            test.is_nil(err, tostring(err))
            test.is_false(out.ok)
            test.eq(out.error.kind, "invalid_tool")
        end)

        test.it("rejects a non-tool registry id in the whitelist", function()
            local out, err = run_code_as({
                tool_ids = { RUN_CODE },
                code = [[ return true ]],
            })
            test.is_nil(err, tostring(err))
            test.is_false(out.ok)
            test.eq(out.error.kind, "invalid_tool")
        end)

        test.it("rejects the retired source alias instead of accepting a dual ABI", function()
            local out, err = run_code_as({ source = [[ return true ]] })
            test.is_nil(err, tostring(err))
            test.is_false(out.ok)
            test.eq(out.error.kind, "invalid")
            test.contains(out.error.message, "unsupported config field: source")
        end)

        test.it("a picker-selected tool id flows end to end: whitelist -> run_code -> dispatch", function()
            -- The config UI hands the picked tool's registry entry id straight into a run's
            -- whitelist, and the SDK exposes it under that exact id -- no fabricated
            -- namespace:alias key in between. Reproduce the pick, then prove the same id
            -- dispatches.
            local entry, gerr = registry.get(ECHO)
            test.is_nil(gerr, tostring(gerr))
            test.not_nil(entry)
            test.eq(entry.id, ECHO)

            local out, err = run_code_as({
                tool_ids = { ECHO },
                code = [[
                    local res, e = sdk.tools["app:stub_echo_tool"]({ message = "cx" })
                    return { res = res, err = e }
                ]],
            })
            test.is_nil(err, tostring(err))
            test.is_true(out.ok, json.encode(out.error or {}))
            test.is_nil(out.result.err)
            test.eq(out.result.res.echoed.message, "cx")
            test.eq(out.result.res.actor_id, ACTOR)
        end)

        -- Under the approval guard: work an agent started, where nobody can be asked.
        test.describe("under the approval guard", function()
            local MARKED = "app:stub_marked_tool"
            local SOURCE = [[
                local send, send_err = sdk.tools["app:stub_marked_tool"]({ action = "send" })
                local read, read_err = sdk.tools["app:stub_marked_tool"]({ action = "read", note = "n" })
                local echo, echo_err = sdk.tools["app:stub_echo_tool"]({ message = "hi" })
                return { sent = send ~= nil, send_err = send_err and tostring(send_err), read = read,
                    read_err = read_err and tostring(read_err), echo = echo, echo_err = echo_err and tostring(echo_err) }
            ]]

            local function run_under(guard: any, tool_ids: any, policy: string?): any
                local scope = assert(security.new_scope({ assert(security.policy(policy or "app:code_execution_suite_policy")) }))
                local executor: any = funcs.new():with_actor(assert(security.new_actor(ACTOR, {}))):with_scope(scope)
                if guard ~= nil then executor = executor:with_context({ tool_approval_guard = guard }) end
                local out, err = executor:call(RUN_CODE, { input = {}, config = { code = SOURCE, tool_ids = tool_ids } })
                test.is_nil(err, tostring(err))
                test.is_true(out.ok, json.encode(out.error or {}))
                return out.result
            end

            test.it("refuses the call that asks for approval and runs the others", function()
                for _, tool_ids in ipairs({ {}, { MARKED, ECHO } }) do
                    local result = run_under({}, tool_ids)
                    test.is_false(result.sent)
                    test.contains(result.send_err,
                        "Send letter needs your approval, and nobody can be asked inside delegated work or a workflow.")
                    test.is_true(result.read and result.read.ran, tostring(result.read_err))
                    test.is_true(result.read.guarded, "the tool hands the guard on to what it starts")
                    test.eq(result.echo.echoed.message, "hi")
                end
            end)

            test.it("counts the guard as set whatever its value", function()
                test.is_false(run_under(false, {}).sent)
            end)

            test.it("decides for a person who may call tools but not read their entries", function()
                local result = run_under({}, {}, "app:code_execution_member_policy")
                test.is_false(result.sent)
                test.contains(result.send_err, "Send letter needs your approval")
                test.eq(result.echo and result.echo.echoed.message, "hi", tostring(result.echo_err))
            end)

            test.it("runs every tool when the guard is not set", function()
                local result = run_under(nil, {})
                test.is_true(result.sent, tostring(result.send_err))
                test.is_false(result.read.guarded)
            end)
        end)
    end)
end

local run_cases = test.run_cases(define_tests)

local function run(options: any): any
    return run_cases(options)
end

return { run = run }

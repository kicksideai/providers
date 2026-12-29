-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Comprehensive tests for kickside.twilio.source (twilio_messages, twilio_calls)
-- and kickside.twilio.sink (twilio_sms_sink) including:
--   - Genuine JSON Schema validation enforcing allOf/if/then/anyOf/not/minLength/maxLength/maxItems
--   - binding_validation WRITABLE_OPS verification (upsert/delete/list_keys only)
--   - Random-order same-second SIDs (SM0a... after SMff...)
--   - Inclusive backfill_since boundary
--   - Delayed status transitions across midnight UTC & date_sent=null queued messages
--   - Distinct occurred_at vs mutation date_updated source_version
--   - Fail-closed empty account_sid & non-string cursor/config/input fields
--   - Missing sender config classified as invalid_config (scope="connection")
--   - Capacity-scoped errors.RATE_LIMITED pass-through preserving error.code
--   - Real contract-bound kickside.data:pullable & kickside.data:writable dispatch

local test = require("test")
local contract = require("contract")
local json = require("json")
local registry = require("registry")
local uuid = require("uuid")
local component = require("component")
local pull_core = require("pull_core")
local sms_sink = require("sms_sink")
local service = require("service")
local api = require("api")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local TEST_ACCT = "AC" .. string.rep("4321", 8)
local OTHER_ACCT = "AC" .. string.rep("9876", 8)
local TEST_SM_HIGH = "SM" .. string.rep("ff00", 8)
local TEST_SM_LOW = "SM" .. string.rep("0a01", 8)
local TEST_SM_QUEUED = "SM" .. string.rep("1122", 8)
local TEST_CA_1 = "CA" .. string.rep("0001", 8)
local TEST_CA_2 = "CA" .. string.rep("0002", 8)

local WRITABLE_OPS: { [string]: boolean } = {
    upsert = true,
    delete = true,
    list_keys = true,
}

local function stub_capacity()
    return capacity_http.new({
        owner = {
            invoke = function(_cid: any, op: any) return op() end,
            record = function() return true, nil end,
        },
    })
end

local function mock_component_with(cfg: { [string]: any })
    return {
        ACCESS = { READ = 1, WRITE = 2 },
        get_runtime_context = function(_id: string, _mask: number)
            return cfg, nil
        end,
    }
end

-- Genuine JSON Schema Draft 2020-12 validator supporting:
-- type, const, enum, minLength, maxLength, minimum, minItems, maxItems,
-- required, properties (including boolean false schemas), additionalProperties,
-- items, $ref (#/$defs/*), allOf, anyOf, not, and if/then/else.
local function json_type_of(v: any): string
    if v == nil then return "null" end
    local t = type(v)
    if t == "number" then
        if math.floor(v) == v then return "integer" end
        return "number"
    end
    if t == "table" then
        local count = 0
        for k, _ in pairs(v :: { [any]: any }) do
            count = count + 1
            if type(k) ~= "number" then return "object" end
        end
        if count == 0 then return "empty_table" end
        return "array"
    end
    return t
end

local function matches_type(schema_type: any, actual: string): boolean
    local function one(st: any): boolean
        if actual == "empty_table" and (st == "object" or st == "array") then return true end
        if actual == "integer" and st == "number" then return true end
        return st == actual
    end
    if type(schema_type) == "string" then return one(schema_type) end
    if type(schema_type) == "table" then
        for _, st in ipairs(schema_type :: { any }) do
            if one(st) then return true end
        end
    end
    return false
end

local function validate_against_schema(root: { [string]: any }, schema: any, value: any, path: string, errs: { string })
    if schema == false then
        errs[#errs + 1] = path .. ": disallowed by false schema"
        return
    end
    if schema == true or type(schema) ~= "table" then
        return
    end
    local s = schema :: { [string]: any }

    if type(s["$ref"]) == "string" then
        local def_name = (s["$ref"] :: string):match("^#/%$defs/(.+)$")
        local defs = type(root["$defs"]) == "table" and (root["$defs"] :: { [string]: any }) or {}
        local target = def_name and defs[def_name] or nil
        if type(target) ~= "table" then
            errs[#errs + 1] = path .. ": unresolved $ref " .. tostring(s["$ref"])
            return
        end
        validate_against_schema(root, target, value, path, errs)
        return
    end

    if s["const"] ~= nil and value ~= s["const"] then
        errs[#errs + 1] = path .. ": expected const " .. tostring(s["const"]) .. ", got " .. tostring(value)
    end

    if s.type ~= nil then
        local actual = json_type_of(value)
        if not matches_type(s.type, actual) then
            errs[#errs + 1] = path .. ": expected type " .. tostring(s.type) .. ", got " .. actual
            return
        end
    end

    if type(s.enum) == "table" then
        local ok = false
        for _, opt in ipairs(s.enum :: { any }) do
            if value == opt then ok = true; break end
        end
        if not ok then
            errs[#errs + 1] = path .. ": invalid enum value " .. tostring(value)
        end
    end

    if type(value) == "string" then
        if type(s.minLength) == "number" and #(value :: string) < s.minLength then
            errs[#errs + 1] = path .. ": length < minLength " .. tostring(s.minLength)
        end
        if type(s.maxLength) == "number" and #(value :: string) > s.maxLength then
            errs[#errs + 1] = path .. ": length > maxLength " .. tostring(s.maxLength)
        end
    end

    if type(value) == "number" then
        if type(s.minimum) == "number" and (value :: number) < s.minimum then
            errs[#errs + 1] = path .. ": value < minimum " .. tostring(s.minimum)
        end
    end

    if type(value) == "table" then
        local actual = json_type_of(value)
        if actual == "array" or actual == "empty_table" then
            local len = #(value :: { any })
            if type(s.minItems) == "number" and len < s.minItems then
                errs[#errs + 1] = path .. ": array len < minItems " .. tostring(s.minItems)
            end
            if type(s.maxItems) == "number" and len > s.maxItems then
                errs[#errs + 1] = path .. ": array len > maxItems " .. tostring(s.maxItems)
            end
            if s.items ~= nil then
                for i, item in ipairs(value :: { any }) do
                    validate_against_schema(root, s.items, item, path .. "[" .. tostring(i) .. "]", errs)
                end
            end
        end

        if actual == "object" or actual == "empty_table" then
            local obj = value :: { [string]: any }
            if type(s.required) == "table" then
                for _, req_key in ipairs(s.required :: { any }) do
                    if obj[req_key] == nil then
                        errs[#errs + 1] = path .. "." .. tostring(req_key) .. ": required"
                    end
                end
            end
            local props = type(s.properties) == "table" and (s.properties :: { [string]: any }) or {}
            if s.additionalProperties == false then
                for k, _ in pairs(obj) do
                    if type(k) == "string" and props[k] == nil then
                        errs[#errs + 1] = path .. "." .. k .. ": undeclared additionalProperty"
                    end
                end
            end
            for k, ps in pairs(props) do
                if obj[k] ~= nil then
                    validate_against_schema(root, ps, obj[k], path .. "." .. tostring(k), errs)
                end
            end
        end
    end

    -- allOf
    if type(s.allOf) == "table" then
        for idx, sub in ipairs(s.allOf :: { any }) do
            validate_against_schema(root, sub, value, path .. "#allOf[" .. tostring(idx) .. "]", errs)
        end
    end

    -- anyOf
    if type(s.anyOf) == "table" then
        local matched = false
        for _, sub in ipairs(s.anyOf :: { any }) do
            local sub_errs: { string } = {}
            validate_against_schema(root, sub, value, path, sub_errs)
            if #sub_errs == 0 then
                matched = true
                break
            end
        end
        if not matched then
            errs[#errs + 1] = path .. ": failed anyOf constraint"
        end
    end

    -- not
    if s["not"] ~= nil then
        local not_errs: { string } = {}
        validate_against_schema(root, s["not"], value, path, not_errs)
        if #not_errs == 0 then
            errs[#errs + 1] = path .. ": matched forbidden 'not' schema"
        end
    end

    -- if / then / else
    if s["if"] ~= nil then
        local if_errs: { string } = {}
        validate_against_schema(root, s["if"], value, path, if_errs)
        if #if_errs == 0 then
            if s["then"] ~= nil then
                validate_against_schema(root, s["then"], value, path, errs)
            end
        elseif s["else"] ~= nil then
            validate_against_schema(root, s["else"], value, path, errs)
        end
    end
end

local function load_contract_output_schema(contract_id: string, method_name: string): { [string]: any }
    local entry = assert(registry.get(contract_id), contract_id)
    local methods = entry.data and entry.data.methods or {}
    for _, m in ipairs(methods) do
        if m.name == method_name then
            return assert(json.decode(m.output_schemas[1].definition))
        end
    end
    error("method " .. method_name .. " not found on " .. contract_id)
end

local function assert_schema_valid(schema: { [string]: any }, value: any, label: string)
    local errs: { string } = {}
    validate_against_schema(schema, schema, value, label, errs)
    test.eq(#errs, 0, label .. " schema errors: " .. table.concat(errs, "; "))
end

local function assert_schema_invalid(schema: { [string]: any }, value: any, label: string)
    local errs: { string } = {}
    validate_against_schema(schema, schema, value, label, errs)
    test.is_true(#errs > 0, label .. " was expected to fail schema validation")
end

local function define_tests()
    test.describe("twilio pullable sources and writable SMS sink", function()
        test.it("declares valid pullable sources, binding_validation-compliant writable ops, and verifies schema validator catches violations", function()
            local msg_port = assert(registry.get("kickside.twilio.source:twilio_messages"))
            test.eq(msg_port.meta.type, "kickside.automation.port")
            test.eq(msg_port.data.binding, "kickside.twilio.source:twilio_messages_source")
            local msg_binding = assert(registry.get("kickside.twilio.source:twilio_messages_source"))
            test.eq(msg_binding.data.contracts[1].context_required[1], "component_id")

            local call_port = assert(registry.get("kickside.twilio.source:twilio_calls"))
            test.eq(call_port.meta.type, "kickside.automation.port")
            test.eq(call_port.data.binding, "kickside.twilio.source:twilio_calls_source")
            local call_binding = assert(registry.get("kickside.twilio.source:twilio_calls_source"))
            test.eq(call_binding.data.contracts[1].context_required[1], "component_id")

            local sink_binding = assert(registry.get("kickside.twilio.sink:twilio_sms_sink"))
            test.eq(sink_binding.meta.delivery, "at_most_once")
            test.eq(sink_binding.meta.input_shape, "record")

            local sink_port = assert(registry.get("kickside.twilio.sink:twilio_sms"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.eq(sink_port.data.binding, "kickside.twilio.sink:twilio_sms_sink")
            -- Enforce binding_validation.lua WRITABLE_OPS = { upsert, delete, list_keys }
            local ops = sink_port.data.operations
            test.not_nil(ops.upsert)
            test.is_nil(ops.create)
            for op_name, _ in pairs(ops) do
                test.is_true(WRITABLE_OPS[op_name] == true, "unknown writable op declared: " .. tostring(op_name))
            end

            -- Negative self-tests proving validate_against_schema enforces allOf/if/then/false subschemas
            local pull_schema = load_contract_output_schema("kickside.data:pullable", "pull")
            local write_schema = load_contract_output_schema("kickside.data:writable", "write")
            assert_schema_invalid(pull_schema, {
                success = true,
                items = {},
                next_cursor = {},
                has_more = true, -- missing required retry_after_ms when items=[]!
            }, "pull_empty_page_missing_retry_after")
            assert_schema_invalid(pull_schema, {
                success = false,
                items = {}, -- forbidden on success=false!
                error = { code = "provider_error", message = "x", retriable = true, scope = "provider" },
            }, "pull_error_with_items")
            assert_schema_invalid(write_schema, {
                success = false,
                dest_ref = { message_sid = TEST_SM_HIGH }, -- forbidden on success=false!
                error = { code = "invalid_request", message = "x", retriable = false, scope = "item" },
            }, "write_error_with_dest_ref")
            assert_schema_invalid(write_schema, {
                success = true,
                result = "created", -- missing required dest_ref!
            }, "write_created_missing_dest_ref")
        end)

        test.it("handles random-order same-second SIDs, inclusive backfill_since, delayed post-midnight transitions, date_sent=null queued messages, and distinct occurred_at vs date_updated", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            local pullable_schema = load_contract_output_schema("kickside.data:pullable", "pull")
            local msg_payload_schema = assert(json.decode(assert(registry.get("kickside.twilio.source:twilio_messages")).data.output_schema))
            local call_payload_schema = assert(json.decode(assert(registry.get("kickside.twilio.source:twilio_calls")).data.output_schema))

            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-auth-token",
                access_mode = "read_only",
            })

            local poll_round = 0
            local seen_list_urls: { string } = {}
            api._http = {
                request = function(_m: string, url: string)
                    if url:find("/Messages/" .. TEST_SM_QUEUED .. ".json", 1, true) then
                        -- Poll 2 re-polls queued message after midnight UTC -> now delivered with date_sent & date_updated!
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                sid = TEST_SM_QUEUED,
                                account_sid = TEST_ACCT,
                                to = "+14155552671",
                                from = "+14155550100",
                                body = "Queued before midnight",
                                status = "delivered",
                                date_created = "Mon, 28 Dec 2026 23:59:58 +0000",
                                date_sent = "Mon, 28 Dec 2026 23:59:59 +0000",
                                date_updated = "Tue, 29 Dec 2026 00:00:05 +0000",
                            }),
                        }, nil
                    elseif url:find("/Messages.json", 1, true) then
                        seen_list_urls[#seen_list_urls + 1] = url
                        -- Enforce real Twilio API semantics: DateSent> excludes rows where date_sent == null!
                        local has_date_sent_filter = url:find("DateSent", 1, true) ~= nil
                        poll_round = poll_round + 1
                        if poll_round == 1 then
                            local msgs: { any } = {
                                {
                                    sid = TEST_SM_HIGH,
                                    account_sid = TEST_ACCT,
                                    to = "+14155552671",
                                    from = "+14155550100",
                                    body = "High-hex SID at boundary",
                                    status = "delivered",
                                    date_created = "Mon, 28 Dec 2026 23:59:58 +0000",
                                    date_sent = "Mon, 28 Dec 2026 23:59:58 +0000",
                                    date_updated = "Mon, 28 Dec 2026 23:59:58 +0000",
                                },
                            }
                            if not has_date_sent_filter then
                                msgs[#msgs + 1] = {
                                    sid = TEST_SM_QUEUED,
                                    account_sid = TEST_ACCT,
                                    to = "+14155552671",
                                    from = "+14155550100",
                                    body = "Queued before midnight",
                                    status = "queued",
                                    date_created = "Mon, 28 Dec 2026 23:59:58 +0000",
                                    date_sent = nil,
                                    date_updated = "Mon, 28 Dec 2026 23:59:58 +0000",
                                }
                            end
                            msgs[#msgs + 1] = {
                                sid = "SM" .. string.rep("9999", 8),
                                account_sid = TEST_ACCT,
                                to = "+14155552671",
                                from = "+14155550100",
                                body = "Before backfill_since",
                                status = "delivered",
                                date_created = "Mon, 28 Dec 2026 23:59:57 +0000",
                                date_sent = "Mon, 28 Dec 2026 23:59:57 +0000",
                                date_updated = "Mon, 28 Dec 2026 23:59:57 +0000",
                            }
                            return {
                                status_code = 200,
                                url = url,
                                body = json.encode({
                                    messages = msgs,
                                    -- Even though Twilio advertises an older page, crossing backfill_since MUST stop pagination early!
                                    next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json?PageSize=10&Page=1",
                                }),
                            }, nil
                        else
                            return {
                                status_code = 200,
                                url = url,
                                body = json.encode({
                                    messages = {
                                        {
                                            sid = TEST_SM_LOW,
                                            account_sid = TEST_ACCT,
                                            to = "+14155552671",
                                            from = "+14155550100",
                                            body = "Low-hex SID in same second",
                                            status = "delivered",
                                            date_created = "Mon, 28 Dec 2026 23:59:58 +0000",
                                            date_sent = "Mon, 28 Dec 2026 23:59:58 +0000",
                                            date_updated = "Mon, 28 Dec 2026 23:59:58 +0000",
                                        },
                                        {
                                            sid = TEST_SM_HIGH,
                                            account_sid = TEST_ACCT,
                                            to = "+14155552671",
                                            from = "+14155550100",
                                            body = "High-hex SID at boundary",
                                            status = "delivered",
                                            date_created = "Mon, 28 Dec 2026 23:59:58 +0000",
                                            date_sent = "Mon, 28 Dec 2026 23:59:58 +0000",
                                            date_updated = "Mon, 28 Dec 2026 23:59:58 +0000",
                                        },
                                    },
                                    next_page_uri = nil,
                                }),
                            }, nil
                        end
                    elseif url:find("/Calls.json", 1, true) then
                        -- Enforce real Twilio semantics: StartTime> excludes calls where start_time == null!
                        local has_start_filter = url:find("StartTime", 1, true) ~= nil
                        local calls_out: { any } = {
                            {
                                sid = TEST_CA_2,
                                account_sid = TEST_ACCT,
                                to = "+14155552671",
                                from = "+14155550100",
                                status = "completed",
                                duration = "42",
                                date_created = "Tue, 29 Dec 2026 13:15:00 +0000",
                                start_time = "Tue, 29 Dec 2026 13:15:01 +0000",
                                date_updated = "Tue, 29 Dec 2026 13:16:00 +0000",
                            },
                        }
                        if not has_start_filter then
                            calls_out[#calls_out + 1] = {
                                sid = TEST_CA_1,
                                account_sid = TEST_ACCT,
                                to = "+14155552671",
                                from = "+14155550100",
                                status = "ringing",
                                date_created = "Tue, 29 Dec 2026 13:15:00 +0000",
                                start_time = nil,
                                date_updated = "Tue, 29 Dec 2026 13:15:02 +0000",
                            }
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                calls = calls_out,
                                next_page_uri = nil,
                            }),
                        }, nil
                    end
                    return { status_code = 404, url = url, body = "{}" }, nil
                end,
            }

            -- Poll 1 with exact inclusive backfill_since = 2026-12-28T23:59:58Z
            local p1, p1_err = pull_core.pull_messages({
                cursor = nil,
                limit = 10,
                config = { connection_id = "c1", backfill_since = "2026-12-28T23:59:58Z" },
            })
            test.is_nil(p1_err)
            test.is_true(p1.success)
            -- Crossing backfill_since on page 1 stops pagination early (has_more=false even though Twilio returned next_page_uri)!
            test.is_false(p1.has_more)
            test.eq(#p1.items, 2) -- TEST_SM_HIGH + TEST_SM_QUEUED (date_sent=null discovered without DateSent> filter!)
            test.eq(p1.items[1].payload.sid, TEST_SM_HIGH)
            test.eq(p1.items[2].payload.sid, TEST_SM_QUEUED)
            test.eq(p1.items[2].occurred_at, "2026-12-28T23:59:58.000000000Z")
            test.not_nil(p1.next_cursor.pending)
            test.eq(#p1.next_cursor.pending, 1)
            test.eq(p1.next_cursor.pending[1].sid, TEST_SM_QUEUED)
            test.is_true(#seen_list_urls >= 1)
            for _, u in ipairs(seen_list_urls) do
                test.is_true(u:find("DateSent", 1, true) == nil, "pull_messages must omit DateSent filter: " .. u)
                test.is_true(u:find("StartTime", 1, true) == nil, "pull_messages must omit StartTime filter: " .. u)
            end
            assert_schema_valid(pullable_schema, p1, "messages_p1")
            assert_schema_valid(msg_payload_schema, p1.items[1].payload, "messages_p1_payload_1")
            assert_schema_valid(msg_payload_schema, p1.items[2].payload, "messages_p1_payload_2")

            -- Poll 2:
            --   1. Re-polls TEST_SM_QUEUED across midnight UTC -> emits delivered update with STABLE occurred_at (date_created!) vs distinct date_updated source_version!
            --   2. Emits TEST_SM_LOW (SM0a... < SMff...) in the exact same second without dropping!
            --   3. Deduplicates unchanged TEST_SM_HIGH via seen_at_wm!
            --   4. Clears TEST_SM_QUEUED from cursor.pending once terminal!
            local p2, p2_err = pull_core.pull_messages({
                cursor = p1.next_cursor,
                limit = 10,
                config = { connection_id = "c1" },
            })
            test.is_nil(p2_err)
            test.is_true(p2.success)
            test.eq(#p2.items, 2)
            test.eq(p2.items[1].payload.sid, TEST_SM_QUEUED)
            test.eq(p2.items[1].payload.status, "delivered")
            test.eq(p2.items[1].occurred_at, "2026-12-28T23:59:58.000000000Z") -- stable immutable date_created (did NOT mutate to date_sent!)
            test.eq(p2.items[1].source_version, "2026-12-29T00:00:05.000000000Z") -- distinct mutation timestamp (date_updated)
            test.eq(p2.items[2].payload.sid, TEST_SM_LOW)
            test.is_nil(p2.next_cursor.pending)
            assert_schema_valid(pullable_schema, p2, "messages_p2")

            -- Calls source: captures start_time=null ringing call + stable date_created occurred_at vs date_updated source_version
            local cp1, cp1_err = pull_core.pull_calls({
                cursor = nil,
                limit = 10,
                config = { connection_id = "c1", backfill_since = "2026-12-29T13:15:00Z" },
            })
            test.is_nil(cp1_err)
            test.is_true(cp1.success)
            test.eq(#cp1.items, 2)
            test.eq(cp1.items[1].occurred_at, "2026-12-29T13:15:00.000000000Z")
            test.eq(cp1.items[1].source_version, "2026-12-29T13:16:00.000000000Z")
            test.not_nil(cp1.next_cursor.pending)
            test.eq(cp1.next_cursor.pending[1].sid, TEST_CA_1)
            assert_schema_valid(pullable_schema, cp1, "calls_p1")
            assert_schema_valid(call_payload_schema, cp1.items[1].payload, "calls_p1_payload")

            -- Pending loop short-circuits immediately on HTTP 503 outage (1 call, NOT 5!)
            local pending_5xx_calls = 0
            local out_503 = pull_core.pull_messages({
                cursor = {
                    watermark_ts = "2026-12-28T23:59:58.000000000Z",
                    pending = {
                        { sid = "SM" .. string.rep("0001", 8), status = "queued", version = "v1" },
                        { sid = "SM" .. string.rep("0002", 8), status = "queued", version = "v1" },
                        { sid = "SM" .. string.rep("0003", 8), status = "queued", version = "v1" },
                        { sid = "SM" .. string.rep("0004", 8), status = "queued", version = "v1" },
                        { sid = "SM" .. string.rep("0005", 8), status = "queued", version = "v1" },
                    },
                },
                config = { connection_id = "c1" },
            }, {
                service = {
                    get_message = function()
                        pending_5xx_calls = pending_5xx_calls + 1
                        return { success = false, status_code = 503, error = "Twilio API error (HTTP 503): upstream server error" }, nil
                    end,
                    list_messages = function()
                        error("list_messages must not be called after pending 503 short-circuit")
                    end,
                },
            })
            test.is_false(out_503.success)
            test.eq(out_503.error.code, "provider_unavailable")
            test.eq(pending_5xx_calls, 1)
            assert_schema_valid(pullable_schema, out_503, "pending_503_short_circuit")

            -- Multi-page pull regression: Page 1 (30 newer queued SIDs) -> Page 2 (30 older queued SIDs)
            -- MUST preserve all 30 newer Page 1 pending SIDs ahead of older Page 2 SIDs at MAX_PENDING=50!
            local mp_page1: { any } = {}
            local mp_page2: { any } = {}
            for i = 1, 30 do
                mp_page1[i] = {
                    sid = string.format("SM%032x", 1000 + i),
                    account_sid = TEST_ACCT,
                    to = "+14155552671",
                    from = "+14155550100",
                    body = "Newer P1 " .. tostring(i),
                    status = "queued",
                    date_created = "Tue, 29 Dec 2026 12:00:10 +0000",
                    date_sent = nil,
                    date_updated = "Tue, 29 Dec 2026 12:00:10 +0000",
                }
                mp_page2[i] = {
                    sid = string.format("SM%032x", 2000 + i),
                    account_sid = TEST_ACCT,
                    to = "+14155552671",
                    from = "+14155550100",
                    body = "Older P2 " .. tostring(i),
                    status = "queued",
                    date_created = "Tue, 29 Dec 2026 12:00:05 +0000",
                    date_sent = nil,
                    date_updated = "Tue, 29 Dec 2026 12:00:05 +0000",
                }
            end
            local mp_urls: { string } = {}
            api._http = {
                request = function(_m: string, url: string)
                    mp_urls[#mp_urls + 1] = url
                    if url:find("Page=1", 1, true) then
                        return { status_code = 200, url = url, body = json.encode({ messages = mp_page2, next_page_uri = nil }) }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = json.encode({
                            messages = mp_page1,
                            next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json?PageSize=30&Page=1",
                        }),
                    }, nil
                end,
            }
            local mp1, mp1_err = pull_core.pull_messages({ cursor = nil, limit = 30, config = { connection_id = "c1" } })
            test.is_nil(mp1_err)
            test.is_true(mp1.success)
            test.is_true(mp1.has_more)
            test.eq(#mp1.next_cursor.pending, 30)
            local mp2, mp2_err = pull_core.pull_messages({ cursor = mp1.next_cursor, limit = 30, config = { connection_id = "c1" } })
            test.is_nil(mp2_err)
            test.is_true(mp2.success)
            test.is_false(mp2.has_more)
            test.eq(#mp2.next_cursor.pending, 50)
            -- All 30 newer Page 1 SIDs MUST occupy positions 1..30 (zero Page 1 eviction!)
            for i = 1, 30 do
                test.eq(mp2.next_cursor.pending[i].sid, string.format("SM%032x", 1000 + i))
            end
            test.eq(mp2.next_cursor.pending[31].sid, string.format("SM%032x", 2001))
            test.eq(mp2.next_cursor.pending[50].sid, string.format("SM%032x", 2020))
            for _, u in ipairs(mp_urls) do
                test.is_true(u:find("DateSent", 1, true) == nil)
                test.is_true(u:find("StartTime", 1, true) == nil)
            end
            assert_schema_valid(pullable_schema, mp1, "multipage_p1")
            assert_schema_valid(pullable_schema, mp2, "multipage_p2")

            -- Delayed message/call regression under Twilio's DateSent/StartTime-descending sort:
            -- Delayed item (date_created < watermark_ts, date_sent >= watermark_ts) appears ahead of
            -- newer items on Page 1 with unseen items on Page 2 -> MUST NOT prematurely flip has_more=false!
            local delayed_sid = "SM" .. string.rep("de01", 8)
            local newer_p1_sid = "SM" .. string.rep("de02", 8)
            local unseen_p2_sid = "SM" .. string.rep("de03", 8)
            local old_p2_sid = "SM" .. string.rep("de04", 8)
            local delayed_call_sid = "CA" .. string.rep("de01", 8)
            local unseen_call_p2_sid = "CA" .. string.rep("de02", 8)
            api._http = {
                request = function(_m: string, url: string)
                    if url:find("/Messages.json", 1, true) then
                        if url:find("Page=1", 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = json.encode({
                                    messages = {
                                        {
                                            sid = unseen_p2_sid,
                                            account_sid = TEST_ACCT,
                                            to = "+14155552671",
                                            from = "+14155550100",
                                            body = "Unseen on page 2",
                                            status = "delivered",
                                            date_created = "Tue, 29 Dec 2026 12:00:01 +0000",
                                            date_sent = "Tue, 29 Dec 2026 12:00:01 +0000",
                                            date_updated = "Tue, 29 Dec 2026 12:00:01 +0000",
                                        },
                                        {
                                            sid = old_p2_sid,
                                            account_sid = TEST_ACCT,
                                            to = "+14155552671",
                                            from = "+14155550100",
                                            body = "Old below watermark",
                                            status = "delivered",
                                            date_created = "Tue, 29 Dec 2026 11:59:50 +0000",
                                            date_sent = "Tue, 29 Dec 2026 11:59:50 +0000",
                                            date_updated = "Tue, 29 Dec 2026 11:59:50 +0000",
                                        },
                                    },
                                    next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json?PageSize=2&Page=2",
                                }),
                            }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                messages = {
                                    {
                                        sid = delayed_sid,
                                        account_sid = TEST_ACCT,
                                        to = "+14155552671",
                                        from = "+14155550100",
                                        body = "Created before wm, sent after wm",
                                        status = "delivered",
                                        date_created = "Tue, 29 Dec 2026 11:59:50 +0000",
                                        date_sent = "Tue, 29 Dec 2026 12:00:05 +0000",
                                        date_updated = "Tue, 29 Dec 2026 12:00:05 +0000",
                                    },
                                    {
                                        sid = newer_p1_sid,
                                        account_sid = TEST_ACCT,
                                        to = "+14155552671",
                                        from = "+14155550100",
                                        body = "Newer on page 1",
                                        status = "delivered",
                                        date_created = "Tue, 29 Dec 2026 12:00:02 +0000",
                                        date_sent = "Tue, 29 Dec 2026 12:00:02 +0000",
                                        date_updated = "Tue, 29 Dec 2026 12:00:02 +0000",
                                    },
                                },
                                next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json?PageSize=2&Page=1",
                            }),
                        }, nil
                    elseif url:find("/Calls.json", 1, true) then
                        if url:find("Page=1", 1, true) then
                            return {
                                status_code = 200,
                                url = url,
                                body = json.encode({
                                    calls = {
                                        {
                                            sid = unseen_call_p2_sid,
                                            account_sid = TEST_ACCT,
                                            to = "+14155552671",
                                            from = "+14155550100",
                                            status = "completed",
                                            date_created = "Tue, 29 Dec 2026 12:00:01 +0000",
                                            start_time = "Tue, 29 Dec 2026 12:00:01 +0000",
                                            date_updated = "Tue, 29 Dec 2026 12:00:02 +0000",
                                        },
                                    },
                                    next_page_uri = nil,
                                }),
                            }, nil
                        end
                        return {
                            status_code = 200,
                            url = url,
                            body = json.encode({
                                calls = {
                                    {
                                        sid = delayed_call_sid,
                                        account_sid = TEST_ACCT,
                                        to = "+14155552671",
                                        from = "+14155550100",
                                        status = "completed",
                                        date_created = "Tue, 29 Dec 2026 11:59:50 +0000",
                                        start_time = "Tue, 29 Dec 2026 12:00:05 +0000",
                                        date_updated = "Tue, 29 Dec 2026 12:00:06 +0000",
                                    },
                                },
                                next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Calls.json?PageSize=1&Page=1",
                            }),
                        }, nil
                    end
                    return { status_code = 404, url = url, body = "{}" }, nil
                end,
            }
            local dm1, dm1_err = pull_core.pull_messages({
                cursor = { watermark_ts = "2026-12-29T12:00:00.000000000Z" },
                limit = 2,
                config = { connection_id = "c1" },
            })
            test.is_nil(dm1_err)
            test.is_true(dm1.success)
            test.is_true(dm1.has_more) -- MUST stay true so Page 2 unseen_p2_sid is NOT dropped!
            test.eq(#dm1.items, 2)
            test.eq(dm1.items[1].payload.sid, delayed_sid)
            test.eq(dm1.items[1].occurred_at, "2026-12-29T11:59:50.000000000Z") -- immutable date_created preserved!
            test.eq(dm1.items[2].payload.sid, newer_p1_sid)

            local dm2, dm2_err = pull_core.pull_messages({
                cursor = dm1.next_cursor,
                limit = 2,
                config = { connection_id = "c1" },
            })
            test.is_nil(dm2_err)
            test.is_true(dm2.success)
            test.is_false(dm2.has_more) -- stops cleanly after old_p2_sid crosses DateSent below watermark
            test.eq(#dm2.items, 1)
            test.eq(dm2.items[1].payload.sid, unseen_p2_sid)
            test.eq(dm2.next_cursor.watermark_ts, "2026-12-29T12:00:05.000000000Z")
            assert_schema_valid(pullable_schema, dm1, "delayed_msg_p1")
            assert_schema_valid(pullable_schema, dm2, "delayed_msg_p2")

            -- Same delayed-item regression for Calls (StartTime-descending sort)
            local dc1, dc1_err = pull_core.pull_calls({
                cursor = { watermark_ts = "2026-12-29T12:00:00.000000000Z" },
                limit = 1,
                config = { connection_id = "c1" },
            })
            test.is_nil(dc1_err)
            test.is_true(dc1.success)
            test.is_true(dc1.has_more)
            test.eq(#dc1.items, 1)
            test.eq(dc1.items[1].payload.sid, delayed_call_sid)
            local dc2, dc2_err = pull_core.pull_calls({
                cursor = dc1.next_cursor,
                limit = 1,
                config = { connection_id = "c1" },
            })
            test.is_nil(dc2_err)
            test.is_true(dc2.success)
            test.is_false(dc2.has_more)
            test.eq(#dc2.items, 1)
            test.eq(dc2.items[1].payload.sid, unseen_call_p2_sid)
            assert_schema_valid(pullable_schema, dc1, "delayed_call_p1")
            assert_schema_valid(pullable_schema, dc2, "delayed_call_p2")

            -- Malformed cursor pending SIDs fail closed with invalid_config (Messages & Calls)
            local bad_pend_msg = pull_core.pull_messages({
                cursor = { pending = { { sid = "CA" .. string.rep("0001", 8), status = "queued", version = "v1" } } },
                config = { connection_id = "c1" },
            })
            test.is_false(bad_pend_msg.success)
            test.eq(bad_pend_msg.error.code, "invalid_config")

            local bad_pend_call = pull_core.pull_calls({
                cursor = { pending = { { sid = "SM" .. string.rep("0001", 8), status = "ringing", version = "v1" } } },
                config = { connection_id = "c1" },
            })
            test.is_false(bad_pend_call.success)
            test.eq(bad_pend_call.error.code, "invalid_config")

            -- errors.INVALID during pending refresh drops the entry cleanly (never pinned forever)
            local drop_inv = pull_core.pull_messages({
                cursor = {
                    watermark_ts = "2026-12-28T23:59:58.000000000Z",
                    pending = { { sid = TEST_SM_QUEUED, status = "queued", version = "v1" } },
                },
                config = { connection_id = "c1" },
            }, {
                service = {
                    get_message = function()
                        return nil, errors.new({ kind = errors.INVALID, message = "malformed sid" })
                    end,
                    list_messages = function()
                        return { success = true, account_sid = TEST_ACCT, messages = {} }, nil
                    end,
                },
            })
            test.is_true(drop_inv.success)
            test.is_nil(drop_inv.next_cursor.pending)

            -- Pending refresh loop short-circuits after 1 call on invalid_response (HTTP 200 HTML/WAF)
            local waf_msg_calls = 0
            local waf_msg = pull_core.pull_messages({
                cursor = {
                    watermark_ts = "2026-12-28T23:59:58.000000000Z",
                    pending = {
                        { sid = "SM" .. string.rep("aa01", 8), status = "queued", version = "v1" },
                        { sid = "SM" .. string.rep("aa02", 8), status = "queued", version = "v1" },
                        { sid = "SM" .. string.rep("aa03", 8), status = "queued", version = "v1" },
                    },
                },
                config = { connection_id = "c1" },
            }, {
                service = {
                    get_message = function()
                        waf_msg_calls = waf_msg_calls + 1
                        return { success = false, status_code = 200, error_kind = "invalid_response", error = "malformed 2xx JSON" }, nil
                    end,
                    list_messages = function()
                        return { success = true, account_sid = TEST_ACCT, messages = {} }, nil
                    end,
                },
            })
            test.is_false(waf_msg.success)
            test.eq(waf_msg.error.code, "provider_error")
            test.eq(waf_msg_calls, 1)

            local waf_call_calls = 0
            local waf_call = pull_core.pull_calls({
                cursor = {
                    watermark_ts = "2026-12-28T23:59:58.000000000Z",
                    pending = {
                        { sid = "CA" .. string.rep("aa01", 8), status = "queued", version = "v1" },
                        { sid = "CA" .. string.rep("aa02", 8), status = "ringing", version = "v1" },
                        { sid = "CA" .. string.rep("aa03", 8), status = "queued", version = "v1" },
                    },
                },
                config = { connection_id = "c1" },
            }, {
                service = {
                    get_call = function()
                        waf_call_calls = waf_call_calls + 1
                        return { success = false, status_code = 200, error_kind = "invalid_response", error = "malformed 2xx JSON" }, nil
                    end,
                    list_calls = function()
                        return { success = true, account_sid = TEST_ACCT, calls = {} }, nil
                    end,
                },
            })
            test.is_false(waf_call.success)
            test.eq(waf_call.error.code, "provider_error")
            test.eq(waf_call_calls, 1)

            -- Trailing null-sort row [delivered(below_wm), queued(date_sent=null, date_created>=wm)]
            -- with next_page_uri MUST keep has_more=true so Page 2+ queued records are drained.
            local trail_msg = pull_core.pull_messages({
                cursor = { watermark_ts = "2026-12-29T12:00:00.000000000Z" },
                limit = 2,
                config = { connection_id = "c1" },
            }, {
                service = {
                    list_messages = function()
                        return {
                            success = true,
                            account_sid = TEST_ACCT,
                            messages = {
                                {
                                    sid = "SM" .. string.rep("bb01", 8),
                                    account_sid = TEST_ACCT,
                                    to = "+14155552671",
                                    from = "+14155550100",
                                    body = "Older delivered",
                                    status = "delivered",
                                    date_created = "Tue, 29 Dec 2026 11:59:50 +0000",
                                    date_sent = "Tue, 29 Dec 2026 11:59:50 +0000",
                                    date_updated = "Tue, 29 Dec 2026 11:59:50 +0000",
                                },
                                {
                                    sid = "SM" .. string.rep("bb02", 8),
                                    account_sid = TEST_ACCT,
                                    to = "+14155552671",
                                    from = "+14155550100",
                                    body = "Trailing queued message",
                                    status = "queued",
                                    date_created = "Tue, 29 Dec 2026 12:00:05 +0000",
                                    date_sent = nil,
                                    date_updated = "Tue, 29 Dec 2026 12:00:05 +0000",
                                },
                            },
                            next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json?PageSize=2&Page=1",
                        }, nil
                    end,
                },
            })
            test.is_true(trail_msg.success)
            test.is_true(trail_msg.has_more)
            test.eq(#trail_msg.items, 1)
            test.eq(trail_msg.items[1].payload.sid, "SM" .. string.rep("bb02", 8))
            assert_schema_valid(pullable_schema, trail_msg, "trailing_null_sort_msg")

            local trail_call = pull_core.pull_calls({
                cursor = { watermark_ts = "2026-12-29T12:00:00.000000000Z" },
                limit = 2,
                config = { connection_id = "c1" },
            }, {
                service = {
                    list_calls = function()
                        return {
                            success = true,
                            account_sid = TEST_ACCT,
                            calls = {
                                {
                                    sid = "CA" .. string.rep("bb01", 8),
                                    account_sid = TEST_ACCT,
                                    to = "+14155552671",
                                    from = "+14155550100",
                                    status = "completed",
                                    date_created = "Tue, 29 Dec 2026 11:59:50 +0000",
                                    start_time = "Tue, 29 Dec 2026 11:59:50 +0000",
                                    date_updated = "Tue, 29 Dec 2026 11:59:55 +0000",
                                },
                                {
                                    sid = "CA" .. string.rep("bb02", 8),
                                    account_sid = TEST_ACCT,
                                    to = "+14155552671",
                                    from = "+14155550100",
                                    status = "queued",
                                    date_created = "Tue, 29 Dec 2026 12:00:05 +0000",
                                    start_time = nil,
                                    date_updated = "Tue, 29 Dec 2026 12:00:05 +0000",
                                },
                            },
                            next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Calls.json?PageSize=2&Page=1",
                        }, nil
                    end,
                },
            })
            test.is_true(trail_call.success)
            test.is_true(trail_call.has_more)
            test.eq(#trail_call.items, 1)
            test.eq(trail_call.items[1].payload.sid, "CA" .. string.rep("bb02", 8))
            assert_schema_valid(pullable_schema, trail_call, "trailing_null_sort_call")

            -- Short/malformed AC SID in cursor.next_page_uri fails closed (must be AC + 32 hex)
            local short_ac_cur = pull_core.pull_messages({
                cursor = { next_page_uri = "/2010-04-01/Accounts/AC1234/Messages.json?Page=1" },
                config = { connection_id = "c1" },
            })
            test.is_false(short_ac_cur.success)
            test.eq(short_ac_cur.error.code, "invalid_config")

            -- Fail-closed cursor & config validation
            local bad_hw = pull_core.pull_messages({
                cursor = { page_hw_ts = 12345 },
                config = { connection_id = "c1" },
            })
            test.is_false(bad_hw.success)
            test.eq(bad_hw.error.code, "invalid_config")
            assert_schema_valid(pullable_schema, bad_hw, "bad_hw_ts")

            local bad_seen = pull_core.pull_messages({
                cursor = { seen_at_wm = "not-a-table" },
                config = { connection_id = "c1" },
            })
            test.is_false(bad_seen.success)
            test.eq(bad_seen.error.code, "invalid_config")

            local bad_cfg_to = pull_core.pull_messages({
                cursor = nil,
                config = { connection_id = "c1", to = 12345 },
            })
            test.is_false(bad_cfg_to.success)
            test.eq(bad_cfg_to.error.code, "invalid_config")

            local bad_cur = pull_core.pull_messages({
                cursor = { next_page_uri = "/2010-04-01/Accounts/" .. OTHER_ACCT .. "/Messages.json?Page=2" },
                config = { connection_id = "c1" },
            })
            test.is_false(bad_cur.success)
            test.eq(bad_cur.error.code, "invalid_config")

            -- Empty account_sid with next_page_uri fails closed
            local empty_acct_res = pull_core.pull_messages({
                cursor = nil,
                config = { connection_id = "c1" },
            }, {
                service = {
                    list_messages = function()
                        return {
                            success = true,
                            account_sid = "",
                            messages = {},
                            next_page_uri = "/2010-04-01/Accounts/" .. TEST_ACCT .. "/Messages.json?Page=1",
                        }, nil
                    end,
                },
            })
            test.is_false(empty_acct_res.success)
            test.eq(empty_acct_res.error.code, "provider_error")
            assert_schema_valid(pullable_schema, empty_acct_res, "empty_acct_next_uri")

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("passes through capacity-scoped errors.RATE_LIMITED as typed RPC error without shadowing error.code", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil

            local retry_at = 1900000005000
            local cap_err = errors.new({
                kind = errors.RATE_LIMITED,
                retryable = true,
                message = "connection capacity is unavailable until its retry floor",
                details = {
                    code = "connection_capacity_wait",
                    scope = "capacity",
                    connection_id = "c1",
                    retry_after_ms = 5000,
                    retry_at_ms = retry_at,
                },
            })
            api._capacity = {
                invoke = function()
                    return nil, cap_err
                end,
            }
            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-auth-token",
                from_number = "+14155550100",
                access_mode = "read_write",
            })

            local m_res, m_err = pull_core.pull_messages({ cursor = nil, config = { connection_id = "c1" } })
            test.is_nil(m_res)
            test.is_true(errors.is(m_err, errors.RATE_LIMITED))
            local m_det = (m_err :: any):details()
            test.eq(m_det.code, "connection_capacity_wait")
            test.eq(m_det.scope, "capacity")
            test.eq(m_det.retry_at_ms, retry_at)

            local c_res, c_err = pull_core.pull_calls({ cursor = nil, config = { connection_id = "c1" } })
            test.is_nil(c_res)
            test.is_true(errors.is(c_err, errors.RATE_LIMITED))
            test.eq(((c_err :: any):details()).code, "connection_capacity_wait")

            local s_res, s_err = sms_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+14155552671", body = "Alert" },
                idempotency_key = "idem-cap-1",
            })
            test.is_nil(s_res)
            test.is_true(errors.is(s_err, errors.RATE_LIMITED))
            test.eq(((s_err :: any):details()).code, "connection_capacity_wait")
            test.eq(((s_err :: any):details()).retry_at_ms, retry_at)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("enforces writable SMS sink upsert op, missing sender invalid_config, non-string fail-closed, origin, allowlist, read_write mode, and live schema conformance", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            local writable_schema = load_contract_output_schema("kickside.data:writable", "write")
            local port_out_schema = assert(json.decode(assert(registry.get("kickside.twilio.sink:twilio_sms")).data.output_schema))

            -- 1. Missing origin rejected
            local no_orig = sms_sink.write({
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+14155552671", body = "Hi" },
                idempotency_key = "idem-1",
            })
            test.is_false(no_orig.success)
            test.eq(no_orig.error.code, "invalid_request")
            assert_schema_valid(writable_schema, no_orig, "sink_no_orig")
            assert_schema_valid(port_out_schema, no_orig, "sink_no_orig_port")

            -- 2. Non-string config.from fails closed as invalid_config (scope="flow")
            local bad_cfg_from = sms_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", from = 12345 },
                sink_op = "upsert",
                input = { to = "+14155552671", body = "Hi" },
                idempotency_key = "idem-2a",
            })
            test.is_false(bad_cfg_from.success)
            test.eq(bad_cfg_from.error.code, "invalid_config")
            test.eq(bad_cfg_from.error.scope, "flow")
            assert_schema_valid(writable_schema, bad_cfg_from, "sink_bad_cfg_from")

            -- 3. Missing sender across connection, config, and input classified as invalid_config scope="connection" (NOT item!)
            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-tok",
                access_mode = "read_write",
            })
            local no_sender = sms_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+14155552671", body = "Hello" },
                idempotency_key = "idem-3",
            })
            test.is_false(no_sender.success)
            test.eq(no_sender.error.code, "invalid_config")
            test.eq(no_sender.error.scope, "connection")
            assert_schema_valid(writable_schema, no_sender, "sink_no_sender")

            -- 4. Valid read_write connection with default sender & allowed_recipient_prefixes
            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-tok",
                from_number = "+14155550100",
                access_mode = "read_write",
                allowed_recipient_prefixes = "+1415",
            })

            -- Non-string input.from fails closed as invalid_request scope="item"
            local bad_in_from = sms_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+14155552671", body = "Hi", from = 999 },
                idempotency_key = "idem-4a",
            })
            test.is_false(bad_in_from.success)
            test.eq(bad_in_from.error.code, "invalid_request")
            test.eq(bad_in_from.error.scope, "item")
            assert_schema_valid(writable_schema, bad_in_from, "sink_bad_in_from")

            api._http = {
                request = function(_m: string, url: string)
                    return {
                        status_code = 201,
                        url = url,
                        body = json.encode({
                            sid = TEST_SM_HIGH,
                            account_sid = TEST_ACCT,
                            to = "+14155552671",
                            from = "+14155550100",
                            body = "Incident Alert",
                            status = "queued",
                        }),
                    }, nil
                end,
            }

            -- upsert op succeeds with result="created" and conforms to live contract & port schemas
            local ok_res, ok_err = sms_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+14155552671", body = "Incident Alert" },
                idempotency_key = "idem-4",
            })
            test.is_nil(ok_err)
            test.is_true(ok_res.success)
            test.eq(ok_res.result, "created")
            test.eq(ok_res.dest_ref.message_sid, TEST_SM_HIGH)
            test.eq(ok_res.dest_ref.account_sid, TEST_ACCT)
            test.eq(ok_res.dest_ref.to, "+14155552671")
            test.eq(ok_res.dest_version, "queued")
            assert_schema_valid(writable_schema, ok_res, "sink_ok_contract")
            assert_schema_valid(port_out_schema, ok_res, "sink_ok_port")

            -- Disallowed recipient prefix returns item-scoped invalid_request DataError
            -- (NEVER RPC PERMISSION_DENIED, which would park the entire drive in BLOCKED_ACCESS!)
            local dis_res, dis_err = sms_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+442071838750", body = "Blocked" },
                idempotency_key = "idem-5",
            })
            test.is_nil(dis_err)
            test.is_false(dis_res.success)
            test.eq(dis_res.error.code, "invalid_request")
            test.eq(dis_res.error.scope, "item")
            test.is_false(dis_res.error.retriable)
            assert_schema_valid(writable_schema, dis_res, "sink_disallowed_recipient_item_error")
            assert_schema_valid(port_out_schema, dis_res, "sink_disallowed_recipient_port_error")

            -- Unsupported sink_op ("create" or "delete") rejected as invalid_request scope="item"
            for _, bad_op_name in ipairs({ "create", "delete" }) do
                local bad_op = sms_sink.write({
                    origin = "auto-1",
                    config = { connection_id = "c1" },
                    sink_op = bad_op_name,
                    input = { to = "+14155552671", body = "Hi" },
                    idempotency_key = "idem-6-" .. bad_op_name,
                })
                test.is_false(bad_op.success)
                test.eq(bad_op.error.code, "invalid_request")
                test.eq(bad_op.error.scope, "item")
                assert_schema_valid(writable_schema, bad_op, "sink_bad_op_" .. bad_op_name)
            end

            -- read_only connection refused with PERMISSION_DENIED
            service._component = mock_component_with({
                account_sid = TEST_ACCT,
                auth_token = "demo-tok",
                from_number = "+14155550100",
                access_mode = "read_only",
            })
            local _, ro_err = sms_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+14155552671", body = "Blocked" },
                idempotency_key = "idem-7",
            })
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("dispatches live contract-bound kickside.data:pullable and kickside.data:writable bindings cleanly", function()
            local pullable_schema = load_contract_output_schema("kickside.data:pullable", "pull")
            local writable_schema = load_contract_output_schema("kickside.data:writable", "write")

            -- Register a real read_only Twilio connection in component DB
            local svc = assert(component.get_service())
            local conn_id = uuid.v4()
            test.is_true(svc:register({
                component_id = conn_id,
                impl_id = "kickside.twilio.connection:connection",
                meta = { class = "connection", provider = "twilio", title = "Contract Pull/Write Twilio" },
                private_context = {
                    account_sid = TEST_ACCT,
                    auth_token = "demo-contract-tok",
                    from_number = "+14155550100",
                    access_mode = "read_only",
                },
            }).success)

            -- 1. Live kickside.data:pullable contract dispatch (messages & calls):
            --    Mismatched config.connection_id vs bound component_id returns DataError permission_denied (no HTTP)
            local pull_def = assert(contract.get("kickside.data:pullable"))
            local msg_src = assert(pull_def:open("kickside.twilio.source:twilio_messages_source", { component_id = conn_id }))
            local mp, mp_err = msg_src:pull({
                cursor = nil,
                config = { connection_id = uuid.v4() },
            })
            test.is_nil(mp_err)
            test.is_false(mp.success)
            test.eq(mp.error.code, "permission_denied")
            assert_schema_valid(pullable_schema, mp, "live_pull_msg_mismatch")

            local call_src = assert(pull_def:open("kickside.twilio.source:twilio_calls_source", { component_id = conn_id }))
            local cp, cp_err = call_src:pull({
                cursor = nil,
                config = { connection_id = conn_id, status = "bogus_status" },
            })
            test.is_nil(cp_err)
            test.is_false(cp.success)
            test.eq(cp.error.code, "invalid_config")
            assert_schema_valid(pullable_schema, cp, "live_pull_call_bad_status")

            -- 2. Live kickside.data:writable contract dispatch (twilio_sms_sink):
            --    read_only connection refused cleanly via live contract open + write
            local write_def = assert(contract.get("kickside.data:writable"))
            local sink_inst = assert(write_def:open("kickside.twilio.sink:twilio_sms_sink"))
            local wr, wr_err = sink_inst:write({
                origin = "auto-live-1",
                config = { connection_id = conn_id },
                sink_op = "upsert",
                input = { to = "+14155552671", body = "Live contract test" },
                idempotency_key = "idem-live-1",
            })
            test.is_nil(wr)
            test.not_nil(wr_err)
            test.is_true(errors.is(wr_err, errors.PERMISSION_DENIED))

            -- Missing origin over live writable contract returns schema-valid DataError
            local wr_no_orig, wr_no_orig_err = sink_inst:write({
                origin = "",
                config = { connection_id = conn_id },
                sink_op = "upsert",
                input = { to = "+14155552671", body = "Hi" },
                idempotency_key = "idem-live-2",
            })
            test.is_nil(wr_no_orig_err)
            test.is_false(wr_no_orig.success)
            test.eq(wr_no_orig.error.code, "invalid_request")
            assert_schema_valid(writable_schema, wr_no_orig, "live_write_no_origin")
        end)
    end)
end

return { run = test.run_cases(define_tests) }

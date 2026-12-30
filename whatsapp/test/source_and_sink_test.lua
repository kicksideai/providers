-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Tests for kickside.whatsapp.source (whatsapp_templates pullable source +
-- reconcile.pull_keys) and kickside.whatsapp.sink (whatsapp_message_sink writable
-- sink) including live kickside.data:pullable / kickside.data:writable JSON schema
-- conformance validation and capacity-scoped errors.RATE_LIMITED pass-through.

local test = require("test")
local contract = require("contract")
local funcs = require("funcs")
local json = require("json")
local registry = require("registry")
local security = require("security")
local uuid = require("uuid")
local component = require("component")
local pull_core = require("pull_core")
local message_sink = require("message_sink")
local service = require("service")
local api = require("api")
local url_guard = require("url_guard")
local capacity_http = require("capacity_http")

local PHONE_ID = "106540352242922"
local WABA_ID = "102290129340398"
local TEST_TOKEN = "wa-source-sink-token"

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

local function is_array(v: any): boolean
    if type(v) ~= "table" then return false end
    local n = #(v :: { any })
    local count = 0
    for k, _ in pairs(v :: { [any]: any }) do
        count = count + 1
        if type(k) ~= "number" or k < 1 or k > n or math.floor(k) ~= k then
            return false
        end
    end
    return count == n
end

local function resolve_ref(root: { [string]: any }, ref: string): { [string]: any }?
    local name = ref:match("^#/%$defs/(.+)$")
    if name and type(root["$defs"]) == "table" then
        return (root["$defs"] :: { [string]: any })[name]
    end
    return nil
end

-- Strict JSON Schema 2020-12 subset validator covering type, const, enum,
-- required, properties, additionalProperties, items, $ref, allOf/if/then, anyOf.
local function validate_schema(val: any, schema: any, root: { [string]: any }, path: string): string?
    if schema == false then
        if val ~= nil then return path .. " is disallowed by schema" end
        return nil
    end
    if type(schema) ~= "table" then return nil end
    local s = schema :: { [string]: any }
    if type(s["$ref"]) == "string" then
        local target = resolve_ref(root, s["$ref"] :: string)
        if not target then return path .. ": unresolved $ref " .. tostring(s["$ref"]) end
        return validate_schema(val, target, root, path)
    end
    if s.const ~= nil and val ~= s.const then
        return path .. ": expected const " .. tostring(s.const) .. ", got " .. tostring(val)
    end
    if type(s.enum) == "table" then
        local ok = false
        for _, opt in ipairs(s.enum :: { any }) do
            if val == opt then ok = true; break end
        end
        if not ok then return path .. ": value " .. tostring(val) .. " not in enum" end
    end
    if s.type ~= nil then
        local types: { string } = type(s.type) == "string" and { s.type :: string } or (s.type :: { string })
        local matched = false
        for _, t in ipairs(types) do
            if t == "null" and val == nil then matched = true
            elseif t == "boolean" and type(val) == "boolean" then matched = true
            elseif t == "string" and type(val) == "string" then matched = true
            elseif t == "integer" and type(val) == "number" and math.floor(val) == val then matched = true
            elseif t == "number" and type(val) == "number" then matched = true
            elseif t == "array" and is_array(val) then matched = true
            elseif t == "object" and type(val) == "table" and (next(val :: { [any]: any }) == nil or not is_array(val)) then matched = true
            end
        end
        if not matched then
            return path .. ": type mismatch (got " .. type(val) .. ")"
        end
    end
    if type(val) == "string" and type(s.minLength) == "number" and #val < s.minLength then
        return path .. ": shorter than minLength"
    end
    if type(val) == "number" and type(s.minimum) == "number" and val < s.minimum then
        return path .. ": below minimum"
    end
    if is_array(val) then
        local arr = val :: { any }
        if type(s.maxItems) == "number" and #arr > s.maxItems then
            return path .. ": exceeds maxItems"
        end
        if s.items ~= nil then
            for i, item in ipairs(arr) do
                local err = validate_schema(item, s.items, root, path .. "[" .. tostring(i) .. "]")
                if err then return err end
            end
        end
    elseif type(val) == "table" then
        local obj = val :: { [string]: any }
        if type(s.required) == "table" then
            for _, req_k in ipairs(s.required :: { string }) do
                if obj[req_k] == nil then
                    return path .. ": missing required field '" .. req_k .. "'"
                end
            end
        end
        local props = type(s.properties) == "table" and (s.properties :: { [string]: any }) or {}
        for k, v in pairs(obj) do
            if props[k] ~= nil then
                local err = validate_schema(v, props[k], root, path .. "." .. tostring(k))
                if err then return err end
            elseif s.additionalProperties == false then
                return path .. ": undeclared property '" .. tostring(k) .. "'"
            elseif type(s.additionalProperties) == "table" then
                local err = validate_schema(v, s.additionalProperties, root, path .. "." .. tostring(k))
                if err then return err end
            end
        end
    end
    if type(s.allOf) == "table" then
        for _, branch in ipairs(s.allOf :: { any }) do
            local b = branch :: { [string]: any }
            if b["if"] ~= nil then
                local if_err = validate_schema(val, b["if"], root, path)
                if if_err == nil and b["then"] ~= nil then
                    local then_err = validate_schema(val, b["then"], root, path)
                    if then_err then return then_err end
                end
            else
                local err = validate_schema(val, b, root, path)
                if err then return err end
            end
        end
    end
    if type(s.anyOf) == "table" then
        local any_ok = false
        for _, opt in ipairs(s.anyOf :: { any }) do
            if validate_schema(val, opt, root, path) == nil then
                any_ok = true
                break
            end
        end
        if not any_ok then return path .. ": failed anyOf" end
    end
    return nil
end

local function load_contract_output_schema(contract_id: string, method_name: string): { [string]: any }
    local entry = assert(registry.get(contract_id), contract_id)
    for _, m in ipairs(entry.data.methods) do
        if m.name == method_name then
            return assert(json.decode(m.output_schemas[1].definition))
        end
    end
    error("method not found: " .. contract_id .. "." .. method_name)
end

local function define_tests()
    test.describe("whatsapp pullable source and writable sink", function()
        test.it("declares valid automation ports conforming to recursive binding_validation rules (pullable source and at_most_once writable sink)", function()
            local allowed_ops = { upsert = true, delete = true, list_keys = true }
            local allowed_op_fields = { ["function"] = true, requires_dest_ref = true }
            local allowed_port_fields = {
                binding = true, event = true, operations = true,
                input_schema = true, output_schema = true, config_schema = true, reconcile = true, input_mode = true,
            }
            local allowed_input_modes = { source_payload = true, transform_output = true }

            local function check_no_bare_schema(schema: any, path: string)
                if type(schema) ~= "table" then return end
                local s = schema :: { [string]: any }
                test.is_true(next(s) ~= nil, "bare {} schema at " .. path)
                if type(s.properties) == "table" then
                    for pname, child in pairs(s.properties :: { [string]: any }) do
                        check_no_bare_schema(child, path .. "." .. tostring(pname))
                    end
                end
                if type(s.items) == "table" then
                    check_no_bare_schema(s.items, path .. "[]")
                end
            end

            local function check_config_schema(cfg_schema: any, label: string)
                if type(cfg_schema) ~= "table" then return end
                local picker_count = 0
                local primary_count = 0
                for key, def in pairs(cfg_schema :: { [string]: any }) do
                    if type(def) == "table" then
                        local f = def :: { [string]: any }
                        local has_picker = type(f.picker) == "string" and f.picker ~= "" and f.picker ~= "wc-schema-form"
                        if f.role == "editor" then
                            test.is_true(type(f.picker) == "string" and f.picker ~= "", label .. "." .. tostring(key) .. " editor missing picker")
                        elseif has_picker then
                            picker_count = picker_count + 1
                        end
                        if f.role == "primary" then
                            primary_count = primary_count + 1
                            test.is_true(has_picker, label .. "." .. tostring(key) .. " primary missing picker")
                        end
                    end
                end
                test.is_true(picker_count <= 1, label .. " has >1 picker")
                test.is_true(primary_count <= 1, label .. " has >1 primary")
            end

            local src_port = assert(registry.get("kickside.whatsapp.source:whatsapp_templates"))
            test.eq(src_port.meta.type, "kickside.automation.port")
            test.is_true(type(src_port.meta.title) == "string" and src_port.meta.title ~= "")
            test.eq(src_port.data.binding, "kickside.whatsapp.source:whatsapp_templates_source")
            test.eq(src_port.data.reconcile.pull_keys, "kickside.whatsapp.source:pull_templates_keys")
            test.is_nil(src_port.data.input_mode)
            for k, _ in pairs(src_port.data) do
                test.is_true(allowed_port_fields[k] == true, "unknown source port field: " .. tostring(k))
            end
            check_config_schema(src_port.data.config_schema, "whatsapp_templates")

            local src_binding = assert(registry.get("kickside.whatsapp.source:whatsapp_templates_source"))
            test.eq(src_binding.data.contracts[1].contract, "kickside.data:pullable")
            test.eq(src_binding.data.contracts[1].context_required[1], "component_id")

            local sink_binding = assert(registry.get("kickside.whatsapp.sink:whatsapp_message_sink"))
            test.eq(sink_binding.meta.delivery, "at_most_once")
            test.eq(sink_binding.meta.input_shape, "record")
            test.eq(sink_binding.data.contracts[1].contract, "kickside.data:writable")
            test.eq(sink_binding.data.contracts[1].methods.write, "kickside.whatsapp.sink:write_message")

            local sink_port = assert(registry.get("kickside.whatsapp.sink:whatsapp_message"))
            test.eq(sink_port.meta.type, "kickside.automation.port")
            test.is_true(type(sink_port.meta.title) == "string" and sink_port.meta.title ~= "")
            test.eq(sink_port.data.binding, "kickside.whatsapp.sink:whatsapp_message_sink")
            test.is_nil(sink_port.data.reconcile)
            if sink_port.data.input_mode ~= nil then
                test.is_true(allowed_input_modes[sink_port.data.input_mode] == true)
            end
            for k, _ in pairs(sink_port.data) do
                test.is_true(allowed_port_fields[k] == true, "unknown sink port field: " .. tostring(k))
            end
            check_config_schema(sink_port.data.config_schema, "whatsapp_message")
            test.not_nil(sink_port.data.operations.upsert)
            test.is_nil(sink_port.data.operations.create)
            for op_name, op_decl in pairs(sink_port.data.operations) do
                test.is_true(allowed_ops[op_name] == true, "store port declares disallowed operation: " .. tostring(op_name))
                if type(op_decl) == "table" then
                    for op_k, _ in pairs(op_decl :: { [string]: any }) do
                        test.is_true(allowed_op_fields[op_k] == true, "unknown op field: " .. tostring(op_k))
                    end
                end
            end
            -- Recursively verify nested properties and items contain zero bare {} schemas
            for _, pair in ipairs({
                { "source.output_schema", src_port.data.output_schema },
                { "sink.input_schema", sink_port.data.input_schema },
                { "sink.output_schema", sink_port.data.output_schema },
            }) do
                local dec = assert(json.decode(pair[2]), pair[1])
                check_no_bare_schema(dec, pair[1])
            end
        end)

        test.it("pulls templates with Graph cursor pagination, deterministic source_version, reconcile.pull_keys, live schema validation, and capacity RATE_LIMITED pass-through", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()
            service._component = mock_component_with({
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                access_mode = "read_only",
            })

            local pull_schema = load_contract_output_schema("kickside.data:pullable", "pull")
            local src_port = assert(registry.get("kickside.whatsapp.source:whatsapp_templates"))
            local payload_schema = assert(json.decode(src_port.data.output_schema))

            local page_num = 0
            api._http = {
                request = function(_m: string, url: string)
                    page_num = page_num + 1
                    if page_num == 1 then
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"data":[{"id":"101","name":"order_update","status":"APPROVED","category":"UTILITY","language":"en_US","components":[{"type":"BODY","text":"Hello {{1}}"}]}],"paging":{"cursors":{"after":"cur_page_2"},"next":"https://graph.facebook.com/v22.0/next"}}',
                        }, nil
                    end
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"data":[{"id":"102","name":"welcome_msg","status":"APPROVED","category":"MARKETING","language":"en_US","components":[{"type":"BODY","text":"Welcome"}]}],"paging":{"cursors":{"after":"cur_end"}}}',
                    }, nil
                end,
            }

            local p1, p1_err = pull_core.pull_templates({
                cursor = nil,
                limit = 1,
                config = { connection_id = "c1", status = "APPROVED" },
            })
            test.is_nil(p1_err)
            test.is_true(p1.success)
            test.is_true(p1.has_more)
            test.eq(p1.next_cursor.after, "cur_page_2")
            test.eq(#p1.items, 1)
            test.eq(p1.items[1].item_key, "whatsapp:template:" .. WABA_ID .. ":101")
            test.is_nil(validate_schema(p1, pull_schema, pull_schema, "pull_p1"))
            test.is_nil(validate_schema(p1.items[1].payload, payload_schema, payload_schema, "payload_p1"))

            -- Deterministic source_version across replays AND distinct across status/content changes
            local saved_ver = p1.items[1].source_version
            page_num = 0
            local p1_again, _ = pull_core.pull_templates({
                cursor = nil,
                limit = 1,
                config = { connection_id = "c1", status = "APPROVED" },
            })
            test.eq(p1_again.items[1].source_version, saved_ver)

            local saved_req = api._http.request
            local function pull_template_ver(st: string, body_text: string): string
                api._http = {
                    request = function(_m: string, url: string)
                        return {
                            status_code = 200,
                            url = url,
                            body = '{"data":[{"id":"101","name":"order_update","status":"' .. st .. '","category":"UTILITY","language":"en_US","components":[{"type":"BODY","text":"' .. body_text .. '"}]}]}',
                        }, nil
                    end,
                }
                local r = pull_core.pull_templates({ cursor = nil, config = { connection_id = "c1" } })
                return tostring(r.items[1].source_version)
            end
            local v_pending = pull_template_ver("PENDING", "Hello {{1}}")
            local v_approved = pull_template_ver("APPROVED", "Hello {{1}}")
            local v_edited = pull_template_ver("APPROVED", "Updated {{1}}")
            test.is_true(v_pending ~= v_approved)
            test.is_true(v_approved ~= v_edited)
            test.eq(pull_template_ver("APPROVED", "Updated {{1}}"), v_edited)
            api._http = { request = saved_req }
            page_num = 1

            -- Page 2 completes
            local p2, p2_err = pull_core.pull_templates({
                cursor = p1.next_cursor,
                limit = 1,
                config = { connection_id = "c1", status = "APPROVED" },
            })
            test.is_nil(p2_err)
            test.is_true(p2.success)
            test.is_false(p2.has_more)
            test.is_nil(validate_schema(p2, pull_schema, pull_schema, "pull_p2"))
            test.is_nil(validate_schema(p2.items[1].payload, payload_schema, payload_schema, "payload_p2"))

            -- Reconcile pull_keys matches item_key and dedup_key exactly
            page_num = 0
            local k1, k1_err = pull_core.pull_templates_keys({
                cursor = nil,
                limit = 1,
                config = { connection_id = "c1", status = "APPROVED" },
            })
            test.is_nil(k1_err)
            test.is_true(k1.success)
            test.is_true(k1.has_more)
            test.eq(k1.keys[1].item_key, p1.items[1].item_key)
            test.eq(k1.keys[1].dedup_key, p1.items[1].dedup_key)

            -- The reconcile listing ignores source filters.
            local key_url = ""
            local paged = api._http
            api._http = {
                request = function(_m: string, url: string)
                    key_url = url
                    return { status_code = 200, url = url, body = '{"data":[]}' }, nil
                end,
            }
            local all = pull_core.pull_templates_keys({
                config = { connection_id = "c1", status = "APPROVED", category = "UTILITY", language = "en_US" },
            })
            api._http = paged
            test.is_true(all.success)
            test.is_nil(key_url:find("status=", 1, true))
            test.is_nil(key_url:find("category=", 1, true))
            test.is_nil(key_url:find("language=", 1, true))

            -- Non-advancing cursor guard fails cleanly instead of looping
            api._http = {
                request = function(_m: string, url: string)
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"data":[],"paging":{"cursors":{"after":"cur_page_2"},"next":"https://graph.facebook.com/v22.0/next"}}',
                    }, nil
                end,
            }
            local stuck, stuck_err = pull_core.pull_templates({
                cursor = { after = "cur_page_2" },
                limit = 1,
                config = { connection_id = "c1" },
            })
            test.is_nil(stuck_err)
            test.is_false(stuck.success)
            test.eq(stuck.error.code, "provider_error")
            test.is_nil(validate_schema(stuck, pull_schema, pull_schema, "pull_stuck"))

            -- Capacity-scoped errors.RATE_LIMITED MUST pass through as typed RPC error preserving retry_at_ms
            local cap_err = capacity_http.rate_limit("WhatsApp capacity exhausted", 5000, 1735488005000)
            local fake_svc = {
                list_templates = function() return nil, cap_err end,
            }
            local cap_res, cap_out_err = pull_core.pull_templates(
                { cursor = nil, config = { connection_id = "c1" } },
                { service = fake_svc }
            )
            test.is_nil(cap_res)
            test.not_nil(cap_out_err)
            test.is_true(errors.is(cap_out_err, errors.RATE_LIMITED))
            local det = cap_out_err:details()
            test.eq(det.scope, "capacity")
            test.eq(det.retry_at_ms, 1735488005000)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("enforces writable sink origin, live kickside.data:writable output schema, text & template sends, allowlists, capacity pass-through, and invalid_config vs invalid_request", function()
            local saved_http = api._http
            local saved_cap = api._capacity
            local saved_cmp = service._component
            local saved_ep = url_guard._endpoints
            url_guard._endpoints = nil
            api._capacity = stub_capacity()

            local writable_schema = load_contract_output_schema("kickside.data:writable", "write")

            -- 1. Missing origin rejected by writable_sink.origin
            local no_orig = message_sink.write({
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "14155550199", body = "Hi" },
                idempotency_key = "idem-1",
            })
            test.is_false(no_orig.success)
            test.eq(no_orig.error.code, "invalid_request")
            test.is_nil(validate_schema(no_orig, writable_schema, writable_schema, "no_orig"))

            -- 1b. Unknown/disallowed sink_op ("create", "delete") rejected cleanly
            for _, bad_op in ipairs({ "create", "delete", "unknown" }) do
                local bad_op_res = message_sink.write({
                    origin = "auto-1",
                    config = { connection_id = "c1" },
                    sink_op = bad_op,
                    input = { to = "14155550199", body = "Hi" },
                    idempotency_key = "idem-bad-op",
                })
                test.is_false(bad_op_res.success, bad_op)
                test.eq(bad_op_res.error.code, "invalid_request", bad_op)
                test.eq(bad_op_res.error.scope, "item", bad_op)
            end

            -- 2. Mismatched automation_ref.id vs origin rejected
            local bad_orig = message_sink.write({
                origin = "auto-a",
                automation_ref = { kind = "automation", id = "auto-b", revision = 1 },
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "14155550199", body = "Hi" },
                idempotency_key = "idem-1",
            })
            test.is_false(bad_orig.success)
            test.eq(bad_orig.error.code, "invalid_request")

            -- 3. Broken connection config -> invalid_config scope="connection" BEFORE item validation
            service._component = mock_component_with({
                phone_number_id = "not-digits!",
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                access_mode = "read_write",
            })
            local bad_conn = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "bad", body = "" },
                idempotency_key = "idem-2",
            })
            test.is_false(bad_conn.success)
            test.eq(bad_conn.error.code, "invalid_config")
            test.eq(bad_conn.error.scope, "connection")
            test.is_nil(validate_schema(bad_conn, writable_schema, writable_schema, "bad_conn"))

            -- 4. read_only connection refused with PERMISSION_DENIED
            service._component = mock_component_with({
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                access_mode = "read_only",
            })
            local _, ro_err = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "14155550199", body = "Hi" },
                idempotency_key = "idem-3",
            })
            test.not_nil(ro_err)
            test.is_true(errors.is(ro_err, errors.PERMISSION_DENIED))

            -- 5. Valid read_write connection with allowed_recipient_prefixes
            service._component = mock_component_with({
                phone_number_id = PHONE_ID,
                waba_id = WABA_ID,
                access_token = TEST_TOKEN,
                access_mode = "read_write",
                allowed_recipient_prefixes = "1415",
            })

            local http_calls = 0
            api._http = {
                request = function(_m: string, url: string)
                    http_calls = http_calls + 1
                    return {
                        status_code = 200,
                        url = url,
                        body = '{"messaging_product":"whatsapp","messages":[{"id":"wamid.sink999"}]}',
                    }, nil
                end,
            }

            -- Text send succeeds via upsert and returns result="created" conforming strictly to kickside.data:writable
            local txt_res, txt_err = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+14155550199", body = "Hello from sink" },
                idempotency_key = "idem-4",
            })
            test.is_nil(txt_err)
            test.is_true(txt_res.success)
            test.eq(txt_res.result, "created")
            test.eq(txt_res.dest_ref.wamid, "wamid.sink999")
            test.eq(txt_res.dest_ref.message_type, "text")
            test.eq(http_calls, 1)
            test.is_nil(validate_schema(txt_res, writable_schema, writable_schema, "sink_text"))

            -- Re-upserting an already-delivered record with existing dest_ref MUST NOT re-send (0 HTTP calls, result="noop")
            local noop_res, noop_err = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+14155550199", body = "Updated body should not duplicate" },
                dest_ref = txt_res.dest_ref,
                idempotency_key = "idem-4-resync",
            })
            test.is_nil(noop_err)
            test.is_true(noop_res.success)
            test.eq(noop_res.result, "noop")
            test.eq(noop_res.dest_ref.wamid, "wamid.sink999")
            test.eq(http_calls, 1)
            test.is_nil(validate_schema(noop_res, writable_schema, writable_schema, "sink_noop"))

            -- Re-upserting via dest_refs[map_slot].dest_ref also returns result="noop" with 0 HTTP calls
            local slot_noop, slot_err = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                map_slot = "notify",
                dest_refs = { notify = { dest_ref = txt_res.dest_ref } },
                input = { to = "+14155550199", body = "Slot resync" },
                idempotency_key = "idem-4-slot",
            })
            test.is_nil(slot_err)
            test.is_true(slot_noop.success)
            test.eq(slot_noop.result, "noop")
            test.eq(http_calls, 1)

            -- Malformed dest_ref (extra property / missing required field) rejected cleanly as invalid_request
            local bad_ref_extra = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                dest_ref = { phone_number_id = PHONE_ID, wamid = "wamid.1", to = "14155550199", message_type = "text", extra = "nope" },
                input = { to = "+14155550199", body = "x" },
                idempotency_key = "idem-4-badref1",
            })
            test.is_false(bad_ref_extra.success)
            test.eq(bad_ref_extra.error.code, "invalid_request")
            test.eq(bad_ref_extra.error.scope, "item")
            test.eq(http_calls, 1)

            -- Cross-phone_number_id dest_ref mismatch rejected cleanly as invalid_request
            local bad_ref_pid = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                dest_ref = { phone_number_id = "999999999999999", wamid = "wamid.1", to = "14155550199", message_type = "text" },
                input = { to = "+14155550199", body = "x" },
                idempotency_key = "idem-4-badref2",
            })
            test.is_false(bad_ref_pid.success)
            test.eq(bad_ref_pid.error.code, "invalid_request")
            test.eq(bad_ref_pid.error.scope, "item")
            test.eq(http_calls, 1)

            -- Strict type validation: non-string input.to, input.message_type, input.language_code MUST fail (never fall back to defaults)
            for _, bad_in in ipairs({
                { to = 14155550199, body = "x" },
                { to = "+14155550199", message_type = 123, body = "x" },
                { to = "+14155550199", template_name = "order_update", language_code = 123 },
            }) do
                local bad_type = message_sink.write({
                    origin = "auto-1",
                    config = { connection_id = "c1", default_recipient = "+14155550199", default_language_code = "en_US" },
                    sink_op = "upsert",
                    input = bad_in,
                    idempotency_key = "idem-4-badtype",
                })
                test.is_false(bad_type.success)
                test.eq(bad_type.error.code, "invalid_request")
                test.eq(bad_type.error.scope, "item")
            end
            test.eq(http_calls, 1)

            -- Template send succeeds using default_recipient and default_language_code
            local tmpl_res, tmpl_err = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1", default_recipient = "+14155550199", default_language_code = "en_US" },
                sink_op = "upsert",
                input = { template_name = "order_update" },
                idempotency_key = "idem-5",
            })
            test.is_nil(tmpl_err)
            test.is_true(tmpl_res.success)
            test.eq(tmpl_res.result, "created")
            test.eq(tmpl_res.dest_ref.message_type, "template")
            test.is_nil(validate_schema(tmpl_res, writable_schema, writable_schema, "sink_template"))

            -- Disallowed recipient prefix refused with PERMISSION_DENIED
            local _, pref_err = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "+12125550199", body = "Blocked" },
                idempotency_key = "idem-6",
            })
            test.not_nil(pref_err)
            test.is_true(errors.is(pref_err, errors.PERMISSION_DENIED))

            -- Capacity-scoped errors.RATE_LIMITED passes through as typed RPC error
            local cap_err = capacity_http.rate_limit("WhatsApp capacity exhausted", 4000, 1735488004000)
            local fake_svc = {
                validate_connection = function() return true, nil end,
                send_text = function() return nil, cap_err end,
            }
            local cap_res, cap_out_err = message_sink.write({
                origin = "auto-1",
                config = { connection_id = "c1" },
                sink_op = "upsert",
                input = { to = "14155550199", body = "Wait" },
                idempotency_key = "idem-7",
            }, { service = fake_svc })
            test.is_nil(cap_res)
            test.not_nil(cap_out_err)
            test.is_true(errors.is(cap_out_err, errors.RATE_LIMITED))
            test.eq(cap_out_err:details().scope, "capacity")
            test.eq(cap_out_err:details().retry_at_ms, 1735488004000)

            api._http = saved_http
            api._capacity = saved_cap
            service._component = saved_cmp
            url_guard._endpoints = saved_ep
        end)

        test.it("dispatches real pullable, pull_templates_keys, and writable contract entrypoints under least-privilege module_access + module_runtime", function()
            local conn_id = uuid.v4()
            local svc = assert(component.get_service())
            local reg = svc:register({
                component_id = conn_id,
                impl_id = "kickside.whatsapp.connection:connection",
                meta = { class = "connection", provider = "whatsapp", title = "Contract Source Sink WA" },
                private_context = {
                    phone_number_id = PHONE_ID,
                    waba_id = WABA_ID,
                    access_token = TEST_TOKEN,
                    api_version = "v22.0",
                    access_mode = "read_write",
                    timeout_seconds = "30",
                },
            })
            test.is_true(reg.success, tostring(reg.error))

            local ma_pol = assert(security.policy("kickside.whatsapp.security:module_access"))
            local mr_pol = assert(security.policy("kickside.whatsapp.security:module_runtime"))
            local cmp_ma = assert(security.policy("kickside.component.security:module_access"))
            local cmp_mr = assert(security.policy("kickside.component.security:module_runtime"))
            local db_pol = assert(security.policy("app:db_only"))
            local lp_scope = assert(security.new_scope({ ma_pol, mr_pol, cmp_ma, cmp_mr, db_pol }))

            local pull_schema = load_contract_output_schema("kickside.data:pullable", "pull")
            local writable_schema = load_contract_output_schema("kickside.data:writable", "write")

            -- 1. Real contract.get("kickside.data:pullable"):open(...) under least-privilege scope
            local pull_def = assert(contract.get("kickside.data:pullable"))
            local pull_inst, po_err = pull_def:with_scope(lp_scope):with_context({ component_id = conn_id })
                :open("kickside.whatsapp.source:whatsapp_templates_source")
            test.is_nil(po_err, "open pullable: " .. tostring(po_err))
            -- Invalid status traverses real function.lua entrypoint + component runtime_context without outbound HTTP
            local pull_res, pull_err = pull_inst:pull({
                cursor = nil,
                config = { connection_id = conn_id, status = "NOT_A_REAL_STATUS" },
            })
            test.is_nil(pull_err)
            test.is_false(pull_res.success)
            test.eq(pull_res.error.code, "invalid_config")
            test.is_nil(validate_schema(pull_res, pull_schema, pull_schema, "lp_pull"))

            -- 2. Real reconcile pull_keys function.lua entrypoint under least-privilege scope
            local lp_funcs = funcs.new():with_scope(lp_scope)
            local keys_res, keys_err = lp_funcs:call("kickside.whatsapp.source:pull_templates_keys", {
                cursor = { after = 7 },
                config = { connection_id = conn_id },
                component_id = conn_id,
            })
            test.is_nil(keys_err)
            test.is_false(keys_res.success)
            test.eq(keys_res.error.code, "invalid_config")

            -- 3. Real contract.get("kickside.data:writable"):open(...) under least-privilege scope
            local write_def = assert(contract.get("kickside.data:writable"))
            local write_inst, wo_err = write_def:with_scope(lp_scope):with_context({ component_id = conn_id })
                :open("kickside.whatsapp.sink:whatsapp_message_sink")
            test.is_nil(wo_err, "open writable: " .. tostring(wo_err))
            local existing_ref = {
                phone_number_id = PHONE_ID,
                wamid = "wamid.lp123",
                to = "14155550199",
                message_type = "text",
            }
            local w_res, w_err = write_inst:write({
                origin = "auto-lp",
                config = { connection_id = conn_id },
                sink_op = "upsert",
                input = { to = "14155550199", body = "Already delivered" },
                dest_ref = existing_ref,
                idempotency_key = "idem-lp-1",
            })
            test.is_nil(w_err, "writable call: " .. tostring(w_err))
            test.is_true(w_res.success)
            test.eq(w_res.result, "noop")
            test.eq(w_res.dest_ref.wamid, "wamid.lp123")
            test.is_nil(validate_schema(w_res, writable_schema, writable_schema, "lp_write"))
        end)
    end)
end

return { run = test.run_cases(define_tests) }

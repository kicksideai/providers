local test = require("test")
local registry = require("registry")

local function value(entry: any, key: string): any
    if type(entry) ~= "table" then return nil end
    if key == "id" or key == "kind" or key == "meta" then return entry[key] end
    if type(entry.data) == "table" then return entry.data[key] end
    return nil
end

local function meta(entry: any): any
    return type(entry) == "table" and (entry.meta or (entry.data and entry.data.meta)) or nil
end

local function get(id: string): any
    local entry, err = registry.get(id)
    test.is_nil(err)
    test.not_nil(entry, id .. " is missing")
    return entry
end

local function field_keys(schema: any): any
    local keys: any = {}
    if type(schema) == "table" and type(schema.fields) == "table" then
        for _, f in ipairs(schema.fields) do keys[tostring(f.key)] = tostring(f.type) end
    end
    return keys
end

local function define_tests()
    test.describe("kickside.telegram packaging", function()
        test.it("publishes a connection + reply_provider binding", function()
            local binding = get("kickside.telegram.connection:telegram_connection")
            local m = meta(binding)
            test.eq(m.provider, "telegram")
            test.not_nil(m.credential_schema)

            local keys = field_keys(m.credential_schema)
            test.eq(keys["bot_token"], "password")
            test.eq(keys["default_chat_id"], "text")
            test.eq(m.reply.max_length, 4096)

            local contracts: any = value(binding, "contracts")
            test.not_nil(contracts)
            local has_connection = false
            local has_reply = false
            local component_has_ctx = false
            for _, c in ipairs(contracts) do
                if c.contract == "kickside.connection:connection" then has_connection = true end
                if c.contract == "kickside.connection:reply_provider" then has_reply = true end
                if c.contract == "kickside.contract:component" and type(c.context_required) == "table" and c.context_required[1] == "component_id" then
                    component_has_ctx = true
                end
            end
            test.eq(has_connection, true)
            test.eq(has_reply, true)
            test.eq(component_has_ctx, true)

            local get_status_entry = get("kickside.telegram.connection:get_status")
            local sec = value(get_status_entry, "security")
            test.is_nil(sec and sec.policies, "get_status must be config-only with no secret_context policies")

            local delete_entry = get("kickside.telegram.connection:delete")
            local del_sec = value(delete_entry, "security") or {}
            local del_has_storage, del_has_registry = false, false
            for _, p in ipairs(del_sec.policies or {}) do
                if p == "kickside.telegram.polling:polling_offset_storage" then del_has_storage = true end
                if p == "kickside.telegram.polling:polling_offset_registry" then del_has_registry = true end
            end
            test.is_true(del_has_storage, "connection delete must attach polling_offset_storage")
            test.is_true(del_has_registry, "connection delete must attach polling_offset_registry")
        end)

        test.it("declares a content writable port and requires references for delete", function()
            local binding = get("kickside.telegram.sink:message_sink")
            test.eq(meta(binding).delivery, "at_most_once")
            test.eq(meta(binding).input_shape, "content")
            local contracts = value(binding, "contracts")
            test.eq(contracts[1].contract, "kickside.data:writable")
            test.eq(contracts[1].methods.write, "kickside.telegram.sink:message_write")
            local port = get("kickside.telegram.sink:chat_message")
            test.eq(value(port, "binding"), "kickside.telegram.sink:message_sink")
            test.is_true(value(port, "operations").delete.requires_dest_ref)
        end)

        test.it("publishes the inbound adapter", function()
            get("kickside.telegram.inbound:receive_message")
            get("kickside.telegram.inbound:receive_channel_message")
            get("kickside.telegram.inbound:normalize_message")
            local fetcher = get("kickside.telegram.inbound:attachment_fetcher")
            test.eq(meta(fetcher).type, "attachment.fetcher")
            test.eq(value(fetcher, "provider"), "telegram")
            test.eq(value(fetcher, "fetch_func"), "kickside.telegram.inbound:fetch_attachment")
        end)

        test.it("publishes the agent traits", function()
            get("kickside.telegram.traits:telegram_reader")
            get("kickside.telegram.traits:telegram_operator")
            get("kickside.telegram.traits:telegram_manager")
        end)

        test.it("publishes the supervised polling service", function()
            get("kickside.telegram.polling:polling.service")
            local worker_entry = get("kickside.telegram.polling:worker")
            local sec = value(worker_entry, "security") or {}
            local has_storage, has_registry = false, false
            for _, p in ipairs(sec.policies or {}) do
                if p == "kickside.telegram.polling:polling_offset_storage" then has_storage = true end
                if p == "kickside.telegram.polling:polling_offset_registry" then has_registry = true end
            end
            test.is_true(has_storage, "polling worker must attach polling_offset_storage")
            test.is_true(has_registry, "polling worker must attach polling_offset_registry")
            get("kickside.telegram.polling:dm_dispatch_proc")
            get("kickside.telegram.polling:channel_dispatch_proc")
        end)

        test.it("declares every foreign package used by production entries", function()
            for _, expected in ipairs({
                { "component", "kickside/component", ">=0.3.23" },
                { "connection", "kickside/connection", ">=0.3.0" },
                { "contract", "kickside/contract", ">=0.3.8" },
                { "dm", "kickside/dm" },
                { "channel", "kickside/channel" },
            }) do
                local dep = get("kickside.telegram:dep.kickside." .. expected[1])
                test.eq(value(dep, "component"), expected[2])
                test.eq(tostring(value(dep, "version") or ""), expected[3] or "*", expected[2] .. " must retain its compatibility bound")
            end
            local migration = get("kickside.telegram:dep.wippy.migration")
            test.eq(value(migration, "component"), "wippy/migration")
            test.eq(value(migration, "version"), ">=0.3.29", "wippy/migration must bring the wait the listener uses")
        end)

        test.it("binds polling startup, offset store, scoped policy, and migration to the host database without a provider default", function()
            local requirement = get("kickside.telegram.polling:target_db")
            test.is_nil(value(requirement, "default"))
            local targets = value(requirement, "targets")
            test.eq(#targets, 4)
            test.eq(targets[1].entry, "kickside.telegram.polling:polling.service")
            test.eq(targets[1].path, ".lifecycle.depends_on +=")
            test.eq(targets[2].entry, "kickside.telegram.polling:db_config")
            test.eq(targets[2].path, ".meta.db_id")
            test.eq(targets[3].entry, "kickside.telegram.polling:polling_offset_storage")
            test.eq(targets[3].path, ".policy.resources")
            test.eq(targets[4].entry, "kickside.telegram.migrations:01_polling_offsets")
            test.eq(targets[4].path, ".meta.target_db")

            local db_cfg = get("kickside.telegram.polling:db_config")
            test.eq(meta(db_cfg).db_id, "app:db")

            local storage_pol = get("kickside.telegram.polling:polling_offset_storage")
            local pol_body = value(storage_pol, "policy") or {}
            test.eq(pol_body.resources, "app:db", "polling_offset_storage must be scoped to target_db, never wildcard")

            local reg_pol = get("kickside.telegram.polling:polling_offset_registry")
            local reg_body = value(reg_pol, "policy") or {}
            test.eq(reg_body.resources[1], "kickside.telegram.polling:db_config")

            local mig = get("kickside.telegram.migrations:01_polling_offsets")
            test.eq(meta(mig).type, "migration")
            test.eq(meta(mig).target_db, "app:db")
        end)

        test.it("waits for the configured application database", function()
            local lifecycle = value(get("kickside.telegram.polling:polling.service"), "lifecycle") or {}
            test.eq(#lifecycle.depends_on, 2)
            test.eq(lifecycle.depends_on[1], "wippy.bootloader:bootloader.service")
            test.eq(lifecycle.depends_on[2], "app:db")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

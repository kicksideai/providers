local test = require("test")
local hub = require("hub")
local registry = require("registry")

local function fixture(options)
    local inbox, events = {}, {}
    inbox.case_receive = function() return inbox end
    events.case_receive = function() return events end
    local selected, scans, inbox_ready, registered = 0, 0, false, false
    local migrated = false
    options.scans_seen = 0
    return hub.new({
        migrations_ready = function()
            migrated = true
            if options.ready_cause then return nil, options.ready_cause end
            return true, nil
        end,
        process = {
            event = {CANCEL = "cancel"},
            set_options = function() return true end,
            events = function() return events end,
            inbox = function() inbox_ready = true; return inbox end,
        },
        notifier = {register = function()
            if options.registration then test.is_true(inbox_ready, "hub publishes its name before opening its inbox") end
            registered = true
            return true
        end},
        component = {list_runtime_context = function()
            test.is_true(registered, "startup scan precedes wake registration")
            scans = scans + 1
            options.scans_seen = scans
            test.is_true(migrated, "startup scan follows the component migrations wait")
            if scans == options.fail_scan then return nil, options.cause end
            return {}, nil
        end},
        channel = {select = function(cases)
            if options.no_timer then test.eq(#cases, 2, "hub still reconciles on a periodic timer") end
            selected = selected + 1
            if selected == 1 and options.wake then return {channel = inbox} end
            return {channel = events, value = {kind = "cancel"}}
        end},
        env = {get = function(key) if key == "KICKSIDE_DISCORD_PROC_HOST" then return "app:processes" end end},
    })
end

local function define_tests()
    test.describe("Discord hub readiness and wake delivery", function()
        test.it("opens its inbox before publishing its wake address", function()
            fixture({registration = true}).main({})
        end)
        test.it("waits for events without a reconcile timer", function()
            fixture({no_timer = true}).main({})
        end)
        test.it("returns a failed migrations wait to the service supervisor without scanning", function()
            local cause = errors.new({kind = errors.UNAVAILABLE, retryable = true, message = "migrations pending"})
            local options = {ready_cause = cause}
            local ok, err = pcall(fixture(options).main, {})
            test.eq(ok, false)
            test.contains(tostring(err), cause:message())
            test.eq(options.scans_seen, 0)
        end)
        test.it("returns a canceled migrations wait to the service supervisor without scanning", function()
            local cause = errors.new({kind = errors.CANCELED, message = "migrations wait canceled"})
            local options = {ready_cause = cause}
            local ok, err = pcall(fixture(options).main, {})
            test.eq(ok, false)
            test.contains(tostring(err), cause:message())
            test.eq(options.scans_seen, 0)
        end)
        test.it("returns startup store failures to the existing service supervisor", function()
            local cause = errors.new({kind = errors.UNAVAILABLE, retryable = true, message = "store not ready"})
            local ok, err = pcall(fixture({fail_scan = 1, cause = cause}).main, {})
            test.eq(ok, false)
            test.contains(tostring(err), cause:message())
        end)
        test.it("returns failed wake scans to the existing service supervisor", function()
            local cause = errors.new({kind = errors.UNAVAILABLE, retryable = true, message = "store read failed"})
            local ok, err = pcall(fixture({fail_scan = 2, cause = cause, wake = true}).main, {})
            test.eq(ok, false)
            test.contains(tostring(err), cause:message())
        end)
        test.it("orders the gateway service after migration boot", function()
            local service, err = registry.get("kickside.discord.gateway:gateway.service")
            test.is_nil(err, tostring(err))
            local boot = false
            for _, dependency in ipairs(service.data.lifecycle.depends_on) do
                if dependency == "wippy.bootloader:bootloader.service" then boot = true end
            end
            test.is_true(boot, "gateway store dependency does not wait for schema readiness")
        end)
        test.it("retries transient raft registration errors with backoff until registration succeeds", function()
            local inbox, events = {}, {}
            inbox.case_receive = function() return inbox end
            events.case_receive = function() return events end
            local attempts, delays, pending_timer = 0, {}, nil
            hub.new({
                migrations_ready = function() return true, nil end,
                process = {
                    event = {CANCEL = "cancel", OUTDATED = "outdated"},
                    set_options = function() return true end,
                    events = function() return events end,
                    inbox = function() return inbox end,
                },
                notifier = {register = function()
                    attempts = attempts + 1
                    if attempts == 1 then
                        return false, errors.new({kind = errors.UNAVAILABLE, retryable = true, message = "no raft leader"})
                    elseif attempts == 2 then
                        return false, errors.new({kind = errors.TIMEOUT, message = "raft commit timed out"})
                    end
                    return true, nil
                end},
                time = {after = function(delay)
                    delays[#delays + 1] = delay
                    pending_timer = {case_receive = function(self) return self end}
                    return pending_timer
                end},
                component = {list_runtime_context = function() return {}, nil end},
                channel = {select = function(cases)
                    if #cases == 2 and pending_timer then
                        local t = pending_timer
                        pending_timer = nil
                        return {ok = true, channel = t, value = true}
                    end
                    return {ok = true, channel = events, value = {kind = "cancel"}}
                end},
                env = {get = function(key) if key == "KICKSIDE_DISCORD_PROC_HOST" then return "app:processes" end end},
            }).main({})
            test.eq(attempts, 3)
            test.eq(#delays, 2)
            test.eq(delays[1], "250ms")
            test.eq(delays[2], "500ms")
        end)
        test.it("fails fast on non-transient registration errors", function()
            local inbox, events = {}, {}
            inbox.case_receive = function() return inbox end
            events.case_receive = function() return events end
            local attempts = 0
            local ok, err = pcall(hub.new({
                migrations_ready = function() return true, nil end,
                process = {
                    event = {CANCEL = "cancel", OUTDATED = "outdated"},
                    set_options = function() return true end,
                    events = function() return events end,
                    inbox = function() return inbox end,
                },
                notifier = {register = function()
                    attempts = attempts + 1
                    return false, errors.new({kind = errors.PERMISSION_DENIED, message = "policy denied"})
                end},
                component = {list_runtime_context = function() return {}, nil end},
                channel = {select = function() return {ok = true, channel = events, value = {kind = "cancel"}} end},
                env = {get = function(key) if key == "KICKSIDE_DISCORD_PROC_HOST" then return "app:processes" end end},
            }).main, {})
            test.eq(ok, false)
            test.eq(attempts, 1)
            test.contains(tostring(err), "policy denied")
        end)
    end)
end
return {run = test.run_cases(define_tests)}

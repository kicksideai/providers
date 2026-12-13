-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local funcs = require("funcs")
local security = require("security")
local uuid = require("uuid")
local user_repo = require("user_repo")
local user_groups_repo = require("user_groups_repo")

local MANAGE = "kickside.automation.agent:automations_manage"
local READ = "kickside.automation.agent:automations_read"

local run = test.run_cases(function()
    test.describe("Google Drive scope edits", function()
        test.it("requires confirmation to disable subfolders on a Drive sync that propagates removals", function()
            local user_id = uuid.v7()
            local user, create_err = user_repo.create_passwordless({
                user_id = user_id, email = user_id .. "@test.local", status = "active",
            })
            test.is_nil(create_err, tostring(create_err))
            test.not_nil(user)
            local _, group_err = user_groups_repo.assign_user_to_group(user_id, "app:user")
            test.is_nil(group_err, tostring(group_err))
            local actor = security.new_actor(user_id, {security_groups = {"google_test"}})
            local caller = funcs.new():with_actor(actor):with_scope(security.named_scope("wippy.security:process"))
            local input: any = {
                title = "Google Drive scope test",
                trigger = {
                    v = 2,
                    source = "kickside.google.source:drive_folder",
                    config = {
                        drive_selection = {kind = "folder", id = "drive-folder"},
                        include_subfolders = true,
                        propagate_removals = true,
                    },
                    schedule = {type = "interval", expression = "1h"},
                    backfill = "all",
                },
                sink_port = "app.drive_scope:sink",
                sink_config = {},
                transform = {kind = "none"},
                enabled = false,
                reconcile = true,
            }
            local installed, install_err = caller:call(MANAGE, {action = "install", type = "kickside.sync:sync", input = input})
            test.is_nil(install_err, tostring(install_err))
            local id = installed.id
            local function read_config(): any
                local config, err = caller:call(READ, {action = "read_config", id = id})
                test.is_nil(err, tostring(err))
                return config.config
            end

            local before = read_config()
            test.is_true(before.source.config.include_subfolders)
            local edit = {
                action = "call", id = id, method = "reconfigure",
                args = {declaration = input, expected_revision = before._context_revision},
            }
            input.trigger.config.include_subfolders = false
            local refused, err = caller:call(MANAGE, edit)
            test.is_nil(refused)
            test.not_nil(err)
            test.eq(err:details().field, "confirm_scope_narrowing")
            local unchanged = read_config()
            test.is_true(unchanged.source.config.include_subfolders)
            test.eq(unchanged._context_revision, before._context_revision)

            input.confirm_scope_narrowing = true
            local saved, save_err = caller:call(MANAGE, edit)
            test.is_nil(save_err, tostring(save_err))
            test.not_nil(saved)
            test.is_false(read_config().source.config.include_subfolders)
        end)
    end)
end)

local function write()
    error("The paused Drive sync must never write to its sink")
end

return {run = run, write = write}

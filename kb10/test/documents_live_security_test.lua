-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local live = require("live")
local fixture = require("fixture")

return {
    run = test.run_cases(function()
        test.describe("documents_live security guards", function()
            test.it("requires ADMIN access for destructive seed force reset", function()
                fixture.reset({
                    access_mask = 3, -- READ | WRITE only
                    body = { update_b64 = "AQ==", seed = true, force = true },
                })
                live.post_update()
                test.eq(fixture.status, 403)
                test.is_false(fixture.reply_body.success)
                test.eq(fixture.reply_body.code, "permission_denied")
                test.eq(#fixture.room_calls, 0)

                -- ADMIN user succeeds.
                fixture.reset({
                    access_mask = 15, -- FULL (includes ADMIN)
                    body = { update_b64 = "AQ==", seed = true, force = true },
                })
                live.post_update()
                test.eq(fixture.status, 200)
                test.is_true(fixture.reply_body.success)
                test.eq(#fixture.room_calls, 1)
                test.eq(fixture.room_calls[1].op, "seed")
                test.is_true(fixture.room_calls[1].payload.force)
            end)

            test.it("does not run wiki_structure.sync_document write side-effects on READ join or presence", function()
                fixture.reset({
                    access_mask = 1, -- READ only
                    body = { name = "Spoofed Name", kind = "agent" },
                })
                live.join()
                test.eq(fixture.status, 200)
                test.eq(fixture.sync_calls, 0)
                test.eq(fixture.room_calls[1].payload.name, "Authenticated Alice")
                test.eq(fixture.room_calls[1].payload.kind, "human")

                fixture.reset({
                    access_mask = 1, -- READ only
                    body = { name = "Spoofed Name", kind = "agent", payload = "{}" },
                })
                live.presence()
                test.eq(fixture.status, 200)
                test.eq(fixture.sync_calls, 0)
                test.eq(fixture.room_calls[1].payload.name, "Authenticated Alice")
                test.eq(fixture.room_calls[1].payload.kind, "human")
            end)

            test.it("does not let human actors spoof author_kind=agent on apply_update", function()
                fixture.reset({
                    access_mask = 3,
                    body = { update_b64 = "AQ==", author_kind = "agent" },
                })
                live.post_update()
                test.eq(fixture.status, 200)
                test.eq(fixture.room_calls[1].op, "apply_update")
                test.eq(fixture.room_calls[1].payload.author_kind, "human")
            end)

            test.it("falls back to actor:id() instead of untrusted body.name when actor meta has no name", function()
                fixture.reset({
                    access_mask = 1,
                    actor_id = "user-42",
                    actor_meta = {},
                    body = { name = "Spoofed Admin" },
                })
                live.join()
                test.eq(fixture.status, 200)
                test.eq(fixture.room_calls[1].payload.name, "user-42")
            end)
        end)
    end),
}

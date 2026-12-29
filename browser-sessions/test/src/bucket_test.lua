-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The pictures of the history in an S3 bucket (see make test-bucket).
local test = require("test")
local fs = require("fs")
local time = require("time")
local cloudstorage = require("cloudstorage")
local helper = require("helper")
local upkeep = require("upkeep")

local ALICE = "alice"
local PREFIX = "s3://app:bucket/"

local function record(page_id: string, picture: string): any
    return assert(helper.history(ALICE, "record", { page_id = page_id, kind = "tool", name = "browser_click", ok = true, url = "https://shop.example/", picture = picture, mime = "image/jpeg" }))
end

local function address(page_id: string, step: integer): string
    return helper.query("SELECT picture_file FROM kickside_browser_run_steps WHERE page_id = $1 AND step = $2", { page_id, step })[1].picture_file
end

local function stored(place: string): boolean
    local bucket = assert(cloudstorage.get("app:bucket"))
    local head, err = bucket:head_object(place:sub(#PREFIX + 1))
    bucket:release()
    if head == nil and not errors.is(err, errors.NOT_FOUND) then error(tostring(err)) end
    return head ~= nil
end

local run = test.run_cases(function()
    test.describe("pictures in a bucket", function()
        test.it("a picture goes to the bucket, comes back, and goes with its run", function()
            helper.execute("DELETE FROM kickside_browser_runs WHERE page_id = 'none'")
            local first, second = string.rep("A", 90000) .. "\0\255", "SECOND"
            record("p1", first)
            record("p1", second)
            local one, two = address("p1", 1), address("p1", 2)
            test.eq(one:sub(1, #PREFIX), PREFIX)
            test.is_true(stored(one))
            test.eq(assert(helper.history(ALICE, "picture", { page_id = "p1", step = 1 })).picture == first, true)
            test.eq(assert(helper.history(ALICE, "picture", { page_id = "p1", step = 2 })).picture, second)
            for entry in assert(fs.get("app:uploads")):readdir("/") do test.is_nil((entry.name:match("^%.browser%-picture%-"))) end
            test.eq(assert(helper.history(ALICE, "delete", { page_id = "p1" })).deleted, true)
            test.is_false(stored(one))
            test.is_false(stored(two))
        end)

        test.it("the sweep empties the bucket, and a picture from before the bucket is still shown and deleted", function()
            record("p2", "OLD")
            record("p3", "KEPT")
            local folder = assert(fs.get("app:uploads"))
            local place = address("p2", 1)
            helper.execute("UPDATE kickside_browser_runs SET started_at = 1 WHERE page_id = 'p2'")
            test.eq(upkeep.retention().success, true)
            test.is_false(stored(place))
            test.is_true(stored(address("p3", 1)))
            local moved = address("p3", 1)
            local bucket = assert(cloudstorage.get("app:bucket"))
            local path = moved:sub(#PREFIX + 1)
            local copy = "from-before-" .. tostring(time.now():unix_nano())
            local file = assert(folder:open(copy, "w"))
            assert(bucket:download_object(path, file))
            file:close()
            bucket:release()
            local id = path:match("([^/]+)$")
            folder:mkdir("before")
            assert(folder:writefile("before/" .. id, assert(folder:readfile(copy))))
            folder:remove(copy)
            helper.execute("UPDATE kickside_browser_run_steps SET picture_file = $1 WHERE page_id = 'p3'", { "fs://app:uploads/before/" .. id })
            test.eq(assert(helper.history(ALICE, "picture", { page_id = "p3", step = 1 })).picture, "KEPT")
            test.eq(assert(helper.history(ALICE, "delete", { page_id = "p3" })).deleted, true)
            test.is_false((folder:exists("before/" .. id)))
        end)
    end)
end)

return { run = function(o) return run(o) end }

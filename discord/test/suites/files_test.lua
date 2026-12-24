-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local files = require("files")

local MIB = 1024 * 1024

local function stored(uploads: any, reads: { string }): any
    return function(upload_id: string): (any?, any?)
        local upload = uploads[upload_id]
        if not upload then
            return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "access denied" })
        end
        return {
            get_info = function(): (any?, any?)
                if upload.error then return nil, upload.error end
                return { success = true, size = upload.size or #upload.content, filename = upload.filename,
                    content_type = "image/png" }, nil
            end,
            get_content = function(): (any?, any?)
                reads[#reads + 1] = upload_id
                return { success = true, content = upload.content }, nil
            end,
        }, nil
    end
end

local function define_tests()
    test.describe("Discord message files", function()
        local original = files._open
        local reads: { string } = {}
        local function store(uploads: any)
            reads = {}
            files._open = stored(uploads, reads)
        end
        test.after_each(function() files._open = original end)

        test.it("reads each upload with its name and type", function()
            store({ u1 = { filename = "a.png", content = "PNG" } })
            local loaded, refusal, err = files.load({ "u1" })
            test.is_nil(refusal)
            test.is_nil(err)
            test.eq((loaded :: any)[1].filename, "a.png")
            test.eq((loaded :: any)[1].content, "PNG")
            test.eq((loaded :: any)[1].content_type, "image/png")
        end)

        test.it("refuses an upload the caller cannot read", function()
            store({})
            local loaded, refusal = files.load({ "u1" })
            test.is_nil(loaded)
            test.eq(refusal, "Upload u1 cannot be read with your access.")
        end)

        test.it("refuses a too large file without reading it", function()
            store({ u1 = { filename = "big.png", content = "x", size = 20 * MIB + 1 } })
            local loaded, refusal = files.load({ "u1" })
            test.is_nil(loaded)
            test.eq(refusal, "File big.png is larger than Discord's 20 MiB limit.")
            test.eq(#reads, 0)
        end)

        test.it("refuses files that exceed one request together", function()
            store({ u1 = { filename = "a.png", content = "x", size = 13 * MIB },
                u2 = { filename = "b.png", content = "x", size = 13 * MIB } })
            local loaded, refusal = files.load({ "u1", "u2" })
            test.is_nil(loaded)
            test.eq(refusal, "The files together are larger than Discord's 25 MiB message limit.")
        end)

        test.it("refuses more than ten files and entries that are no upload id", function()
            store({})
            local ids: { string } = {}
            for index = 1, 11 do ids[index] = "u" .. tostring(index) end
            local _, many = files.load(ids)
            test.eq(many, "A Discord message takes at most 10 files.")
            local _, blank = files.load({ "" })
            test.eq(blank, "upload_ids must be a list of upload ids.")
        end)

        test.it("returns a storage failure as an error, not as a refusal", function()
            store({ u1 = { filename = "a.png", content = "x",
                error = errors.new({ kind = errors.UNAVAILABLE, message = "storage unavailable" }) } })
            local loaded, refusal, err = files.load({ "u1" })
            test.is_nil(loaded)
            test.is_nil(refusal)
            test.is_true(errors.is(err, errors.UNAVAILABLE))
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

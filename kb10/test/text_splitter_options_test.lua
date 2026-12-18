-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local text = require("text")

local INPUT = string.rep("alpha beta gamma delta epsilon ", 20):gsub(" $", "")

local function check(kind, splitter, split_err)
    test.is_nil(split_err, kind .. " splitter options are accepted")
    local chunks = assert(splitter:split_text(INPUT))
    test.is_true(#chunks > 1)
    for _, chunk in ipairs(chunks) do
        test.is_true(#chunk <= 64, "Integer chunk size is ignored: " .. #chunk)
    end
    test.eq(table.concat(chunks, " "), INPUT, "Zero overlap repeats source text")
end

return { run = test.run_cases(function()
    test.describe("Text splitter options", function()
        test.it("recursive applies integer chunk size and zero overlap", function()
            local splitter, err = text.splitter.recursive({ chunk_size = 64, chunk_overlap = 0 })
            check("recursive", splitter, err)
        end)
        test.it("markdown applies integer chunk size and zero overlap", function()
            local splitter, err = text.splitter.markdown({ chunk_size = 64, chunk_overlap = 0 })
            check("markdown", splitter, err)
        end)
    end)
end) }

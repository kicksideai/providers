-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local text = require("text")

return { run = test.run_cases(function()
    test.describe("Text splitter options", function()
    for _, kind in ipairs({ "recursive", "markdown" }) do
        test.it(kind .. " applies integer chunk size and zero overlap", function()
            local input = string.rep("alpha beta gamma delta epsilon ", 20):gsub(" $", "")
            local splitter = assert(text.splitter[kind]({ chunk_size = 64, chunk_overlap = 0 }))
            local chunks = assert(splitter:split_text(input))
            test.is_true(#chunks > 1)
            for _, chunk in ipairs(chunks) do test.is_true(#chunk <= 64, "Integer chunk size is ignored: " .. #chunk) end
            test.eq(table.concat(chunks, " "), input, "Zero overlap repeats source text")
        end)
    end
    end)
end) }

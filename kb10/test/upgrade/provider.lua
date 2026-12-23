-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Fixture model provider of the upgrade test. Every call lands in
-- kb10_upgrade_calls, so verify counts what the updated module asks a model for.
local funcs = require("funcs")
local sql = require("sql")

local DIMENSIONS = 512

local function record(kind: string, detail: string)
    local db = assert(sql.get("app:db"))
    assert(db:execute("INSERT INTO kb10_upgrade_calls (kind, detail) VALUES ($1, $2)", { kind, detail }))
    db:release()
end

local function text_of(message: any): string
    local content = message and message.content
    if type(content) == "table" then content = content[1] and content[1].text end
    return tostring(content or "")
end

-- Passages of the maintenance bases share one vector. Every other text is a bag
-- of hashed words, so each data set query ranks its own document first, and has a
-- small share of its own in the first direction, so no two texts are equally far
-- from a query and a search has one order.
local function vector(text: string): { number }
    local out = {}
    for i = 1, DIMENSIONS do out[i] = 0 end
    if text:find("Horizon", 1, true) then
        out[1] = 1
        return out
    end
    local own = 0
    for i = 1, #text do own = (own * 31 + text:byte(i)) % 1000003 end
    for word in text:lower():gmatch("%a+") do
        local hash = 0
        for i = 1, #word do hash = (hash * 31 + word:byte(i)) % 1000003 end
        local slot = hash % (DIMENSIONS - 1) + 2
        out[slot] = out[slot] + 1
    end
    local norm = 0
    for i = 1, DIMENSIONS do norm = norm + out[i] * out[i] end
    if norm == 0 then out[1] = 1 return out end
    norm = math.sqrt(norm)
    out[1] = norm * (0.05 + 0.05 * own / 1000003)
    norm = norm * math.sqrt(1 + (out[1] / norm) ^ 2)
    for i = 1, DIMENSIONS do out[i] = out[i] / norm end
    return out
end

local function embed(args: any): any
    local vectors = {}
    for _, input in ipairs(args.input) do
        local text = tostring(input)
        record("embed", text:sub(1, 200))
        vectors[#vectors + 1] = vector(text)
    end
    return { success = true, result = { embeddings = vectors } }
end

local function generate(args: any): any
    local last = text_of(args.messages[#args.messages])
    record("generate", last:sub(1, 200))
    local system = text_of(args.messages[1])
    if system:find("summarizing knowledge base contents", 1, true) or last:find("Horizon", 1, true) then
        return assert(funcs.call("app.analysis:generate", args))
    end
    return { success = true, result = { content = "Summary: " .. last:gsub("%s+", " "):sub(-160) },
        finish_reason = "stop" }
end

local function structured_output(args: any): (any, any)
    record("structured_output", text_of(args.messages[1]):sub(1, 200))
    return funcs.call("app.analysis:structured_output", args)
end

local function status(): any
    return { success = true }
end

return { embed = embed, generate = generate, structured_output = structured_output, status = status }

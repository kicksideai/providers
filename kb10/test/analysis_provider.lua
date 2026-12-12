-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local function embed(args: any): any
    local vectors = {}
    for _ in ipairs(args.input) do
        local vector = {}
        for i = 1, 512 do vector[i] = i == 1 and 1 or 0 end
        vectors[#vectors + 1] = vector
    end
    return { success = true, result = { embeddings = vectors } }
end
local function structured_output(args: any): (any, any)
    if args.model == "unavailable" then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "No models found for class: provider response" })
    end
    if args.schema.properties.rankings then
        if args.model == "length" then
            return { success = true, result = { data = { rankings = { 1 } } }, finish_reason = "length" }, nil
        end
        if args.model == "length-error" then
            return nil, errors.new({ kind = errors.INTERNAL, message = "Invalid JSON",
                details = { operation = "structured_output", finish_reason = "length" } })
        end
        if args.model == "invalid" then
            return nil, errors.new({ kind = errors.INTERNAL, message = "Invalid JSON",
                details = { operation = "structured_output", raw_content = '{"rankings": [' } })
        end
        local count = args.schema.properties.rankings.maxItems
        if args.model == "model-limited" then
            assert(count == 24)
        elseif args.model == "configured" then
            assert(count == 32)
        else
            assert(count == 40)
        end
        assert(args.options.max_tokens == 64 + count * 8)
        assert(args.schema.properties.rankings.items.type == "integer")
        local prompt_text = args.messages[1].content
        if type(prompt_text) == "table" then prompt_text = prompt_text[1].text end
        assert(not prompt_text:find("result_id", 1, true))
        local json = require("json")
        local candidates = assert(json.decode(assert(prompt_text:match("Search results to rank:\n(.-)\n"))))
        assert(#candidates == count)
        local rankings = {}
        for i = count, 1, -1 do rankings[#rankings + 1] = i end
        return { success = true, result = { data = { rankings = rankings } }, finish_reason = "stop" }, nil
    end
    if args.model == "rewrite-invalid" then
        return { success = true, result = { data = { documents = {} } }, finish_reason = "stop" }, nil
    end
    if args.model == "rewrite-length" then
        return nil, errors.new({ kind = errors.INTERNAL, message = "Invalid JSON",
            details = { operation = "structured_output", finish_reason = "length" } })
    end
    local documents = {}
    for _, id in ipairs(args.schema.properties.documents.items.properties.document_id.enum) do
        documents[#documents + 1] = { document_id = id, relevant = true, search_query = "reference" }
    end
    return { success = true, result = { data = { documents = documents } } }, nil
end
local function generate(args: any): any
    if args.model == "published-upgrade" then
        local system = args.messages[1].content
        if type(system) == "table" then system = system[1].text end
        local content = "Horizon document summary"
        if system:find("summarizing knowledge base contents", 1, true) then
            local sources = args.messages[2].content
            if type(sources) == "table" then sources = sources[1].text end
            local _, count = sources:gsub("Horizon document summary", "")
            content = string.format('{"summary":"Horizon","description":"Horizon digest of %d at %d tokens"}',
                count, args.options.max_tokens)
        end
        return { success = true, result = { content = content }, finish_reason = "stop" }
    end
    if args.model == "digest-invalid" then
        return { success = true, result = { content = '{"summary":"Partial"}' }, finish_reason = "stop" }
    end
    if args.model == "digest-length" then
        return { success = true, result = { content = '{"summary":"Partial","description":"Partial"}' }, finish_reason = "length" }
    end
    if args.model == "batch-good" then
        assert(args.options.max_tokens == 64 + 40 * 48)
        local items = {}
        for i = 1, 40 do items[i] = '"Context "' end
        return { success = true, result = { content = "[" .. table.concat(items, ",") .. "]" }, finish_reason = "stop" }
    end
    if args.model == "batch-length" then
        return { success = true, result = { content = '["Complete-looking prefix."]' }, finish_reason = "length" }
    end
    return { success = true, result = { content = "An apparently complete sentence." }, finish_reason = "length" }
end

return { embed = embed, generate = generate, structured_output = structured_output, status = function() return { success = true } end }

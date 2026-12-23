-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- What a user of the installation can observe, one string per item.
local common = require("common")
local fs = require("fs")
local hash = require("hash")
local json = require("json")
local kb_nodes = require("kb_nodes")
local sql = require("sql")
local store = require("store")
local test = require("test")
local upload_query_repo = require("upload_query_repo")

local M = {}

local function canonical(value: any): string
    if type(value) ~= "table" then
        if type(value) == "string" then return json.encode(value) end
        return tostring(value)
    end
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, key in ipairs(keys) do parts[#parts + 1] = tostring(key) .. "=" .. canonical(value[key]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function digest(text: any): string
    return assert(hash.sha256(tostring(text or "")))
end

local function original(upload_id: any): string?
    if type(upload_id) ~= "string" or upload_id == "" then return nil end
    local record = assert(upload_query_repo.get(upload_id))
    local files = assert(fs.get(record.storage_id))
    return digest(assert(files:readfile(record.storage_path)))
end

local function read_base(base: any, out: table)
    local node_store = select(1, kb_nodes.resolve(base.id))
    local row = assert(store.get_store(base.id))
    local nodes = assert(node_store:browse_all_nodes({ store_id = row.id, opts = { include_content = true } }))
    local children = {}
    for _, node in ipairs(nodes) do
        if node.parent_id and node.parent_id ~= "" then
            children[node.parent_id] = children[node.parent_id] or {}
            table.insert(children[node.parent_id], node)
        end
    end
    local db = assert(sql.get("app:db"))
    local vector_text = assert(db:type()) == sql.type.SQLITE and "vec_to_json(embedding)" or "embedding::text"
    local function subtree(node: any, found: table)
        found[#found + 1] = node
        for _, child in ipairs(children[node.id] or {}) do subtree(child, found) end
    end
    local function relations(node_id: string): { string }
        local edges = assert(node_store:get_all_edges({ store_id = row.id, node_id = node_id }))
        local list = {}
        for _, edge in ipairs(edges) do
            list[#list + 1] = table.concat({ edge.edge_type, edge.from_node_id, edge.to_node_id }, " ")
        end
        table.sort(list)
        return list
    end
    local prefix = base.name .. " / "
    for _, node in ipairs(nodes) do
        if node.node_type == "document" or node.node_type == "concept" then
            local meta = node.metadata or {}
            local key = prefix .. node.node_type .. " " .. node.id
            out[key .. " title"] = tostring(meta.title or meta.label)
            out[key .. " external id"] = tostring(meta.external_id)
            out[key .. " text"] = digest(node.content)
            out[key .. " content type"] = tostring(node.content_type)
            out[key .. " metadata"] = canonical(meta)
            out[key .. " status"] = tostring(meta.status)
            out[key .. " relations"] = canonical(relations(node.id))
            local found, summaries, chunks, vectors, values = {}, {}, 0, 0, {}
            subtree(node, found)
            for _, part in ipairs(found) do
                if part.node_type == "summary" then summaries[#summaries + 1] = digest(part.content) end
                if part.node_type == "chunk" then chunks = chunks + 1 end
                local stored = assert(db:query("SELECT " .. vector_text .. " AS vector FROM kb10_embeddings WHERE node_id = $1",
                    { part.id }))
                vectors = vectors + #stored
                for _, embedding in ipairs(stored) do values[#values + 1] = part.id .. digest(embedding.vector) end
            end
            table.sort(summaries)
            table.sort(values)
            out[key .. " vector values"] = digest(table.concat(values))
            out[key .. " summary"] = canonical(summaries)
            out[key .. " chunks and vectors"] = chunks .. " chunks, " .. vectors .. " vectors"
            out[key .. " original upload"] = tostring(original(meta.upload_id))
        end
    end
    db:release()
    out[prefix .. "node total"] = tostring(#nodes)
    out[prefix .. "digest"] = tostring(row.auto_description)
    for _, user in ipairs({ common.OWNER, common.READER, common.STRANGER }) do
        out[prefix .. "readable by " .. user] = tostring(common.executor(user)
            :call("app.kb10_upgrade:as_user", { action = "can_read", kb_id = base.id }))
    end
end

-- Stored content and access, read without a model call.
function M.content(manifest: table): table
    local out = {}
    for _, base in ipairs(manifest) do read_base(base, out) end
    return out
end

-- The picture holds something to compare: uploads, chunks, vectors and grants.
function M.check_seeded(manifest: table, content: table)
    for _, base in ipairs(manifest) do
        local prefix = base.name .. " / "
        test.is_true(content[prefix .. "digest"]:find("digest of", 1, true) ~= nil, "the base digest is written")
        test.eq(content[prefix .. "readable by " .. common.OWNER], "true")
        test.eq(content[prefix .. "readable by " .. common.READER], tostring(base.shared))
        test.eq(content[prefix .. "readable by " .. common.STRANGER], "false")
        for _, document in ipairs(base.documents) do
            local key = prefix .. "document " .. document.node_id
            if document.key == "pdf" or document.key == "docx" then
                test.is_true(content[key .. " original upload"] ~= "nil", document.key .. " upload is readable")
            end
            if document.key ~= "failed" then
                test.is_nil(content[key .. " chunks and vectors"]:match("^0 chunks"), document.key)
                test.is_nil(content[key .. " chunks and vectors"]:match(" 0 vectors$"), document.key)
            end
        end
    end
end

-- One fixed search per document: the passages in order, each with its similarity,
-- or "by words" for a passage that only its words find. A question whose words stand
-- nowhere is answered by similarity alone.
-- Each search embeds its query text.
function M.answers(manifest: table): table
    local out = {}
    for _, base in ipairs(manifest) do
        local queryable = common.open("kickside.contract:queryable", base.query_binding, base.id)
        for _, document in ipairs(base.documents) do
            local result = assert(queryable:query({ query = document.query, limit = 5 }))
            local entries: { { score: string, line: string } } = {}
            for _, item in ipairs(result.items or {}) do
                local meta = item.meta
                local by_words = meta.lexical_rank and not meta.vector_similarity
                local score = by_words and "by words" or string.format("%.6f", meta.vector_similarity or meta.similarity)
                entries[#entries + 1] = {
                    score = score,
                    line = tostring(item.content):gsub("%s+", " "):sub(1, 60) .. " #" .. digest(item.content):sub(1, 12)
                        .. " " .. score,
                }
            end
            -- Stabilize only contiguous items with identical rendered scores so
            -- pgvector/HNSW tie-breaks do not cause false upgrade diffs.
            local list: { string } = {}
            local idx = 1
            while idx <= #entries do
                local stop = idx
                while stop < #entries and entries[stop + 1].score == entries[idx].score do
                    stop = stop + 1
                end
                local group: { string } = {}
                for k = idx, stop do group[#group + 1] = entries[k].line end
                table.sort(group)
                for _, line in ipairs(group) do list[#list + 1] = line end
                idx = stop + 1
            end
            out[base.name .. " / answers for " .. document.key .. " (" .. document.query .. ")"] = canonical(list)
        end
    end
    return out
end

-- Documents that the answer to their own question leaves out. The failed document
-- has no passages to find.
function M.unfound(manifest: table): { string }
    local out = {}
    for _, base in ipairs(manifest) do
        local queryable = common.open("kickside.contract:queryable", base.query_binding, base.id)
        for _, document in ipairs(base.documents) do
            local found = document.key == "failed"
            for _, item in ipairs(assert(queryable:query({ query = document.query, limit = 5 })).items or {}) do
                found = found or (item.meta.node_type == "document" and item.id or item.meta.parent_id) == document.node_id
            end
            if not found then out[#out + 1] = base.name .. " / " .. document.key .. " (" .. document.query .. ")" end
        end
    end
    return out
end

function M.save(items: table)
    local db = assert(sql.get("app:db"))
    for key, value in pairs(items) do
        assert(db:execute("INSERT INTO kb10_upgrade_picture (item, value) VALUES ($1, $2)", { key, value }))
    end
    db:release()
end

-- Lists every item that differs from the saved picture under the same selector.
function M.differences(items: table, answers: boolean): { string }
    local db = assert(sql.get("app:db"))
    local rows = assert(db:query("SELECT item, value FROM kb10_upgrade_picture"))
    db:release()
    local before, out = {}, {}
    for _, row in ipairs(rows) do
        if (row.item:find(" / answers for ", 1, true) ~= nil) == answers then before[row.item] = row.value end
    end
    for key, value in pairs(before) do
        if items[key] ~= value then
            out[#out + 1] = key .. "\n  before: " .. value:sub(1, 600) .. "\n  after:  " .. tostring(items[key]):sub(1, 600)
        end
    end
    for key in pairs(items) do
        if before[key] == nil then out[#out + 1] = key .. "\n  appears after the update" end
    end
    table.sort(out)
    return out
end

return M

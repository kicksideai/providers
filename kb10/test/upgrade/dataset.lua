-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- One data set for every released state, written through the interfaces that the
-- installed release offers.
local common = require("common")
local contract = require("contract")
local fs = require("fs")
local json = require("json")
local kb_nodes = require("kb_nodes")
local registry = require("registry")
local sql = require("sql")
local kb_store = require("kb_store")
local kv = require("store")
local test = require("test")
local time = require("time")
local upload_query_repo = require("upload_query_repo")

local M = {}

local BASES = {
    { name = "Dataset document", kind = "document", shared = true },
    { name = "Dataset wiki", kind = "wiki", shared = false },
}
local LIMIT_CHARS = 400000
local DOCX = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

local function words(marker: string): string
    return "Notes about the " .. marker .. " collection.\n\nThe " .. marker .. " register is kept by the night shift."
end

local function long_text(marker: string, size: number): string
    local parts, length, number = {}, 0, 0
    while length < size do
        number = number + 1
        local line = "Entry " .. number .. " of the " .. marker .. " ledger records shelf " .. (number % 97)
            .. " and drawer " .. (number % 89) .. ".\n"
        parts[#parts + 1] = line
        length = length + #line
    end
    return table.concat(parts)
end

local function documents(base: any): { any }
    local store_row = assert(kb_store.get_store(base.id))
    local node_store = select(1, kb_nodes.resolve(base.id))
    return assert(node_store:browse_all_nodes({ store_id = store_row.id,
        opts = { node_type = "document", include_content = true } }))
end

local function find_document(base: any, marker: string): any
    for _, node in ipairs(documents(base)) do
        if tostring(node.content):find(marker, 1, true) then return node end
    end
end

local function wait_for_document(base: any, marker: string, status: string?): any
    return common.wait_for(base.name .. " document " .. marker, function()
        local node = find_document(base, marker)
        if node and (status == nil or (node.metadata or {}).status == status) then return node end
    end, "90s")
end

local function embed(base: any, request: table)
    local engine = common.open("kickside.contract:embeddable", base.embed_binding, base.id)
    local result = assert(engine:embed_content(request))
    test.eq(result.status, "queued", tostring(result.error))
end

local function upload(base: any, filename: string, mime_type: string)
    local files = assert(fs.get("app:sheet_fixture"))
    local bytes = assert(files:readfile(filename))
    -- Each account holds one upload per content, so both bases ingest one upload.
    local upload_id = assert(common.executor():call("app.kb10_upgrade:as_user",
        { action = "upload", bytes = bytes, filename = filename, mime_type = mime_type }))
    common.wait_for("conversion of " .. filename, function()
        local record = assert(upload_query_repo.get(upload_id))
        assert(record.storage_state ~= "failed", "conversion failed for " .. filename)
        return record.storage_state == "completed"
    end, "90s")
    assert(common.executor():call("app.kb10_upgrade:as_user",
        { action = "ingest", kb_id = base.id, upload_id = upload_id }))
end

local function sink(base: any, content: string, delivery: string)
    local result = assert(common.executor():call("kickside.knowledge.sink:kb_embed_write", {
        config = { kb_id = base.id }, input = { content = content },
        origin = "automation-kb10-upgrade", identity_key = "automation-record-1", idempotency_key = delivery,
    }))
    test.is_true(result.success, result.error and tostring(result.error.message))
end

M.sink = sink
M.embed = embed
M.wait_for_document = wait_for_document

local function add(base: any, key: string, marker: string)
    local node = wait_for_document(base, marker)
    base.documents[#base.documents + 1] = { key = key, node_id = node.id, query = marker }
end

local function fill(base: any)
    upload(base, "upgrade-manual.pdf", "application/pdf")
    add(base, "pdf", "quillfeather")
    upload(base, "upgrade-rota.docx", DOCX)
    add(base, "docx", "marrowbloom")

    -- The fetch tool refuses non-public hosts and the harness has no network, so
    -- the page arrives with the source_url identity that the tool assigns.
    embed(base, { content = words("tidewrack"), title = "Harbour page", content_type = "text/plain",
        metadata = { source_url = "https://pages.invalid/harbour" } })
    add(base, "web", "tidewrack")
    embed(base, { content = words("cinderpath"), title = "Pasted note", external_id = "pasted-1" })
    add(base, "pasted", "cinderpath")

    local written = assert(common.executor(nil, { kb_id = base.id }):call(
        "kickside.knowledge.traits.kb_ingest:embed_content",
        { content = words("foxglove"), title = "Agent note", external_id = "agent-1" }))
    test.is_true(written.success)
    add(base, "agent", "foxglove")

    sink(base, words("saltmarsh"), "automation-delivery-1")
    add(base, "automation", "saltmarsh")

    local engine = common.open("kickside.contract:embeddable", base.embed_binding, base.id)
    local empty, empty_err = engine:embed_content({ content = "", title = "Empty note", external_id = "empty-1" })
    test.is_true(empty_err ~= nil or empty.success == false, "an empty document is refused")

    embed(base, { content = long_text("glasswort", 300000), title = "Large ledger", external_id = "large-1" })
    add(base, "large", "glasswort")

    embed(base, { content = long_text("ironreed", LIMIT_CHARS + 1000), title = "Oversized ledger",
        external_id = "oversized-1" })
    local failed = wait_for_document(base, "ironreed", "failed")
    base.documents[#base.documents + 1] = { key = "failed", node_id = failed.id, query = "ironreed" }

    embed(base, { content = words("bramblecombe"), title = "Handbook", external_id = "handbook-1",
        external_version = "1" })
    local first = wait_for_document(base, "bramblecombe")
    embed(base, { content = words("hollowfen"), title = "Handbook", external_id = "handbook-1",
        external_version = "2" })
    add(base, "replaced", "hollowfen")
    common.wait_for("replacement of handbook-1", function()
        return find_document(base, "bramblecombe") == nil
    end)
    test.eq(base.documents[#base.documents].node_id, first.id, "a newer version keeps the node id")
end

local function route(base: any, method: string, node_id: string?, body: table)
    local _, call_err = common.executor(nil, { component_id = base.id, node_id = node_id,
        request_body = json.encode(body) }):call("kickside.kb10.api:" .. method, {})
    test.is_nil(call_err, tostring(call_err))
    local responses = assert(kv.get("app:key_owner_responses"))
    local response = assert(json.decode(assert(responses:get(base.id))))
    responses:release()
    test.is_true(response.body.success, method .. ": " .. tostring(response.body.error))
    return response.body
end

local function concepts(base: any)
    local store_row = assert(kb_store.get_store(base.id))
    local node_store = select(1, kb_nodes.resolve(base.id))
    local root_id = assert(node_store:concept_taxonomy({ store_id = store_row.id })).root_id
    local function tool(method: string, args: table)
        local result = assert(common.executor(nil, { graph_store_id = store_row.id, graph_component_id = base.id })
            :call("kickside.kb10.graph:" .. method, args))
        test.is_true(result.success, method .. ": " .. tostring(result.error))
        return result
    end
    -- Agent concepts accept documents; a user edit locks a concept against attachment.
    local tides = tool("create_concept",
        { label = "Tides", description = "Harbour and shore notes", parent_id = root_id }).concept_id
    local garden = tool("create_concept",
        { label = "Garden", description = "Greenhouse notes", parent_id = root_id }).concept_id
    local by_key = {}
    for _, document in ipairs(base.documents) do by_key[document.key] = document.node_id end
    for key, concept in pairs({ web = tides, automation = tides, docx = garden }) do
        tool("attach_document", { document_node_id = by_key[key], concept_id = concept })
    end
    route(base, "concepts_update", garden, { label = "Kitchen garden" })
    route(base, "concepts_create", nil, { label = "Workshop", description = "Created by hand" })
end

local function users()
    local db = assert(sql.get("app:db"))
    for _, id in ipairs({ common.READER, common.STRANGER }) do
        assert(db:execute("INSERT INTO app_users (user_id,email,password_hash) VALUES ($1,$2,'!fixture')",
            { id, id .. "@test.invalid" }))
        assert(db:execute("INSERT INTO app_user_groups (user_id,group_id) VALUES ($1,'app:user')", { id }))
    end
    db:release()
end

local function share(base: any)
    local service = assert(assert(contract.get("kickside.component:component_service"))
        :with_actor(common.actor()):with_scope(common.scope()):open())
    local result = assert(service:grant_subtree({ root_component_id = base.id,
        subject = { subject_type = "user", subject_id = common.READER }, access_mask = 1 }))
    test.is_true(result.success, tostring(result.error))
end

-- Model calls stop once ingestion, indexing and digests have drained. The quiet
-- span outlasts the digest debounce of 15 seconds.
function M.settle()
    local db = assert(sql.get("app:db"))
    local function count() return assert(db:query("SELECT COUNT(*) AS total FROM kb10_upgrade_calls"))[1].total end
    local last, quiet_since = count(), time.now()
    common.wait_for("model calls to stop", function()
        local current = count()
        if current ~= last then last, quiet_since = current, time.now() end
        return time.now():sub(quiet_since):seconds() > 20
    end, "120s")
    db:release()
end

-- Returns the manifest that verify reads back.
function M.seed()
    users()
    local manifest = {}
    for _, spec in ipairs(BASES) do
        local meta = assert(registry.get("kickside.kb10:engine_" .. spec.kind)).meta
        local config = {}
        for key, value in pairs(meta.default_config) do config[key] = value end
        config.chunk_size = 400
        config.chunk_overlap = 0
        config.summary_model = common.MODEL
        config.chunk_enrichment_model = false
        config.analysis_model = false
        config.enable_reranking = false
        config.max_document_content_chars = LIMIT_CHARS
        local id = common.knowledge("kb_create", { name = spec.name, kb_type = spec.kind,
            embedding_model = common.MODEL, config = config }).component_id
        local base = { name = spec.name, shared = spec.shared, id = id, kind = spec.kind, documents = {},
            embed_binding = meta.embed_binding, query_binding = meta.query_binding }
        fill(base)
        if spec.kind == "wiki" then concepts(base) end
        if spec.shared then share(base) end
        manifest[#manifest + 1] = base
    end
    return manifest
end

return M

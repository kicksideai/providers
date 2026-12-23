-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Deterministic content-defined Markdown segmentation and selective chunk reuse
-- planning. Edits to one section keep unchanged chunks' node IDs, contextual
-- prefixes, and stored vectors intact so only affected chunks are re-embedded.

local trim = require("text_trim").trim

local M = {}

-- Content-defined segment boundary average length (bytes) and large table cut
-- cadence (rows per segment, preserving the header + separator lines).
local SEGMENT_TARGET_BYTES = 4000
local TABLE_SEGMENT_ROWS = 20
local RESUMMARIZE_CHANGE_RATIO = 0.20

M.SEGMENT_TARGET_BYTES = SEGMENT_TARGET_BYTES
M.TABLE_SEGMENT_ROWS = TABLE_SEGMENT_ROWS
M.RESUMMARIZE_CHANGE_RATIO = RESUMMARIZE_CHANGE_RATIO

local function djb2(s: string): integer
    local h = 5381
    for i = 1, #s do
        h = (h * 33 + s:byte(i)) % 1000003
    end
    return h
end

local function is_table_line(line: string): boolean
    return line:find("^%s*|") ~= nil
end

local function is_table_separator(line: string): boolean
    return line:find("^%s*|%s*[:%-]") ~= nil
end

-- Split Markdown into deterministic content-defined segments so inserting or
-- editing text in one section never cascades chunk boundary shifts across the
-- rest of the document. Cuts on:
--   1. Top-level headings (outside fenced code blocks),
--   2. Content-defined block/list boundaries (djb2(block) % TARGET < #block),
--   3. Large Markdown tables every TABLE_SEGMENT_ROWS data rows (repeating header).
function M.segments(md: string): { string }
    if type(md) ~= "string" or trim(md) == "" then return {} end
    local parts: { string } = {}
    local current: { string } = {}
    local size = 0
    local fenced = false
    local fence_char = ""
    local item: { string } = {}

    local function cut()
        if size > 0 or #current > 0 then
            local joined = trim(table.concat(current, "\n"))
            if joined ~= "" then
                parts[#parts + 1] = joined
            end
            current, size = {}, 0
        end
    end

    local function flush_table_item(lines: { string })
        if #lines <= TABLE_SEGMENT_ROWS + 2 or not is_table_separator(lines[2] or "") then
            local value = table.concat(lines, "\n")
            for _, l in ipairs(lines) do current[#current + 1] = l end
            size = size + #value
            if #value > 0 and djb2(value) % SEGMENT_TARGET_BYTES < #value then cut() end
            return
        end
        -- Large Markdown table: emit bounded slices repeating the 2-line header.
        cut()
        local header1, header2 = lines[1], lines[2]
        local i = 3
        while i <= #lines do
            local slice = { header1, header2 }
            local count = 0
            while i <= #lines and count < TABLE_SEGMENT_ROWS do
                slice[#slice + 1] = lines[i]
                i = i + 1
                count = count + 1
            end
            parts[#parts + 1] = table.concat(slice, "\n")
        end
    end

    local function close_item()
        if #item == 0 then return end
        if is_table_line(item[1]) and #item >= 3 and is_table_separator(item[2]) then
            local table_lines = item
            item = {}
            flush_table_item(table_lines)
            return
        end
        local value = table.concat(item, "\n")
        for _, l in ipairs(item) do current[#current + 1] = l end
        size = size + #value
        item = {}
        if #value > 0 and djb2(value) % SEGMENT_TARGET_BYTES < #value then cut() end
    end

    for line in (md .. "\n"):gmatch("(.-)\n") do
        local fence = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
        if fence then
            local ch = fence:sub(1, 1)
            if not fenced then
                fenced = true
                fence_char = ch
            elseif ch == fence_char then
                fenced = false
                fence_char = ""
            end
        end
        if not fenced and line:find("^#+ ") then
            close_item()
            cut()
        end
        if not fenced and (line:find("^[%-%*%+] ") or line:find("^%d+[%.%)] ")) then
            close_item()
        end
        if line == "" and not fenced then
            close_item()
            if #current > 0 then current[#current + 1] = "" end
        else
            item[#item + 1] = line
        end
    end
    close_item()
    cut()
    return parts
end

-- Run chunk_fn on each content-defined segment and concatenate resulting chunks.
function M.chunk_segmented(md: string, size: integer, overlap: integer, chunk_fn: (string, integer, integer) -> { string }): { string }
    local segs = M.segments(md)
    if #segs == 0 then return {} end
    if #segs == 1 then return chunk_fn(segs[1], size, overlap) end
    local all: { string } = {}
    for _, seg in ipairs(segs) do
        local pieces = chunk_fn(seg, size, overlap)
        for _, piece in ipairs(pieces) do
            all[#all + 1] = piece
        end
    end
    return all
end

local function normalize_model(value: any): string
    if type(value) ~= "string" then return "" end
    return trim(value)
end

-- Determine which existing summary and chunk nodes can be safely reused without
-- re-calling the summarizer, contextual enricher, or embedding provider.
--
-- Safety invariants:
--   1. Vector space match: embedding_model MUST match the stored embedding_model
--      (and vector dimensions must match) or zero embeddings are reused.
--   2. Summary stability: existing summary is reused ONLY when its model, prompt,
--      and document title are unchanged AND fewer than RESUMMARIZE_CHANGE_RATIO
--      (20%) of chunks changed.
--   3. Contextual prefix stability: when chunk_enrichment_model is active, a
--      chunk's stored contextual prefix + embedding are reused ONLY when the
--      summary was reused AND chunk_enrichment_model matches what produced it.
--   4. Unmatched existing children are listed in removed_node_ids for atomic
--      cleanup (no orphan nodes, embeddings, or FTS rows).
function M.plan_reuse(existing: any, new_chunks: { string }, doc: any, opts: any, embedding_model: string, dims: integer, expected_deterministic_summary: string?): any
    if type(existing) ~= "table" or type(existing.root_id) ~= "string" or existing.root_id == "" then
        return nil
    end

    local current_embed_model = normalize_model(embedding_model)
    local root_meta = type(existing.root_metadata) == "table" and existing.root_metadata or {}
    local stored_mat = type(root_meta.materialization) == "table" and root_meta.materialization or {}
    local stored_embed_model = normalize_model(root_meta.embedding_model or existing.embedding_model)
    local stored_dims = tonumber(root_meta.embedding_dimensions)

    -- Never mix vectors across embedding models or vector dimensions.
    if current_embed_model == "" or stored_embed_model ~= current_embed_model then
        return nil
    end
    if stored_dims ~= nil and dims ~= nil and stored_dims ~= dims then
        return nil
    end

    local want_enrich_model = normalize_model(opts and opts.chunk_enrichment_model)
    local stored_enrich_model = normalize_model(stored_mat.chunk_enrichment_model)
    local want_summary_model = normalize_model(opts and opts.summary_model)
    local stored_summary_model = normalize_model(stored_mat.summary_model)
    local want_summary_prompt = trim(opts and opts.summary_prompt)
    local stored_summary_prompt = trim(stored_mat.summary_prompt)
    local want_summary_max = tonumber(opts and opts.summary_max_chars) or 0
    local stored_summary_max = tonumber(stored_mat.summary_max_chars)

    -- Index existing text chunks by exact text content (FIFO queue per text so
    -- duplicate chunks claim distinct stored node IDs deterministically).
    local pool: { [string]: { any } } = {}
    local existing_summary: any = nil
    local all_existing_ids: { string } = {}
    for _, child in ipairs(existing.children or {}) do
        all_existing_ids[#all_existing_ids + 1] = child.id
        local cmeta = type(child.metadata) == "table" and child.metadata or {}
        if child.node_type == "summary" and not existing_summary then
            existing_summary = child
        elseif child.node_type == "chunk" and cmeta.role ~= "image" then
            local key = type(child.content) == "string" and child.content or ""
            if key ~= "" and child.has_embedding == true then
                local list = pool[key]
                if not list then
                    list = {}
                    pool[key] = list
                end
                list[#list + 1] = child
            end
        end
    end

    -- First pass: tentative text match to compute exact change ratio.
    local matched_candidates: { [integer]: any } = {}
    local pool_cursor: { [string]: integer } = {}
    local text_matched_count = 0
    for i, chunk_text in ipairs(new_chunks) do
        local list = pool[chunk_text]
        local cursor = (pool_cursor[chunk_text] or 0) + 1
        if list and list[cursor] then
            matched_candidates[i] = list[cursor]
            pool_cursor[chunk_text] = cursor
            text_matched_count = text_matched_count + 1
        end
    end

    local total = #new_chunks
    local changed_count = total - text_matched_count
    local change_ratio = total > 0 and (changed_count / total) or 1.0

    -- Decide whether the existing summary can be reused.
    -- When no LLM summary_model is configured, the summary is a deterministic
    -- head excerpt of the document: only reuse it if the excerpt is identical
    -- so search never serves stale replaced text from an old head excerpt.
    local doc_title = trim(doc and doc.title or (doc and doc.metadata and doc.metadata.title))
    local old_title = trim(root_meta.title)
    local deterministic_match = want_summary_model ~= ""
        or expected_deterministic_summary == nil
        or existing_summary == nil
        or existing_summary.content == expected_deterministic_summary
    local summary_reused: any = nil
    if existing_summary
        and existing_summary.has_embedding == true
        and trim(existing_summary.content) ~= ""
        and want_summary_max > 0
        and (stored_summary_max == nil or stored_summary_max == want_summary_max)
        and want_summary_model == stored_summary_model
        and want_summary_prompt == stored_summary_prompt
        and doc_title == old_title
        and deterministic_match
        and change_ratio < RESUMMARIZE_CHANGE_RATIO then
        summary_reused = existing_summary
    end

    -- Second pass: verify enrichment compatibility for each matched chunk.
    local enrich_compatible = (want_enrich_model == stored_enrich_model)
        and (want_enrich_model == "" or summary_reused ~= nil)

    local reused_by_index: { [integer]: any } = {}
    local claimed_ids: { [string]: boolean } = {}
    local reused_chunk_count = 0

    if summary_reused then
        claimed_ids[summary_reused.id] = true
    end

    for i = 1, total do
        local cand = matched_candidates[i]
        if cand then
            local cmeta = type(cand.metadata) == "table" and cand.metadata or {}
            local stored_prefix = trim(cmeta.contextual_prefix)
            local chunk_embed_model = normalize_model(cmeta.embedding_model or stored_embed_model)
            local can_reuse = (chunk_embed_model == current_embed_model) and (
                (want_enrich_model == "" and stored_prefix == "")
                or (want_enrich_model ~= "" and enrich_compatible)
            )
            if can_reuse then
                reused_by_index[i] = {
                    node_id = cand.id,
                    content = cand.content,
                    contextual_prefix = stored_prefix,
                    metadata = cmeta,
                }
                claimed_ids[cand.id] = true
                reused_chunk_count = reused_chunk_count + 1
            end
        end
    end

    -- If nothing can be reused, return nil so caller uses the simple full replace.
    if reused_chunk_count == 0 and not summary_reused then
        return nil
    end

    local removed_node_ids: { string } = {}
    for _, id in ipairs(all_existing_ids) do
        if not claimed_ids[id] then
            removed_node_ids[#removed_node_ids + 1] = id
        end
    end

    return {
        root_id = existing.root_id,
        summary_reused = summary_reused,
        reused_by_index = reused_by_index,
        removed_node_ids = removed_node_ids,
        stats = {
            total_chunks = total,
            reused_chunks = reused_chunk_count,
            embedded_chunks = total - reused_chunk_count,
            removed_chunks = #removed_node_ids,
            summary_reused = summary_reused ~= nil,
            change_ratio = change_ratio,
        },
    }
end

return M

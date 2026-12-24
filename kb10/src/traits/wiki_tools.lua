-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Read-only Wiki browsing MCP/agent tools (ListWikiPages / ReadWikiPage /
-- GetWikiLinks). Reads kb10's wiki hierarchy and explicit [[Page#Section]]
-- links through kickside.kb10.persist:wiki_structure and kb_nodes, enforcing
-- component READ access and strict store_id scoping on every call.

local render = require("render")
local kb_nodes = require("kb_nodes")
local wiki_structure = require("wiki_structure")
local component = require("component")
local tool_result = require("tool_result")
local text_trim = require("text_trim")
local uuid = require("uuid")

local M = {}

local trim = text_trim.trim
local pick_kb_ids = render.pick_kb_ids

local function single_kb(args: any, context: any): (string?, any?)
    local kb_id = render.pick_kb_id(args, context)
    if kb_id then return kb_id, nil end
    local kb_ids = pick_kb_ids(args, context)
    if #kb_ids >= 2 then
        return nil, tool_result.domain_error("kb_id is required: several KBs are configured; pass kb_id (the @kbid from QueryKB results)",
            { kb_ids = kb_ids })
    end
    return nil, tool_result.domain_error("kb_id is required")
end

local function check_read(kb_id: string): error?
    local _, err = component.validate_access(kb_id, component.ACCESS.READ)
    return err
end

local function clamp_int(v: any, default_val: integer, min_val: integer, max_val: integer): integer
    if type(v) ~= "number" then return default_val end
    local n = math.floor(v)
    if n < min_val then return min_val end
    if n > max_val then return max_val end
    return n
end

local function page_title(node: any): string
    if type(node) ~= "table" then return "Untitled page" end
    local meta = (type(node.metadata) == "table") and (node.metadata :: { [string]: any }) or {}
    local t = trim(meta.title or meta.label or meta.filename or meta.original_filename or meta.source_url)
    if t ~= "" then return t end
    local id = tostring(node.id or "")
    return id ~= "" and id:sub(1, 8) or "Untitled page"
end

local function require_wiki_page(kb_id: string, raw_page_id: any): (string?, any?, error?)
    local page_id = trim(raw_page_id)
    if page_id == "" or not uuid.validate(page_id) then
        return nil, nil, errors.new({ kind = errors.INVALID, retryable = false, message = "valid page_id UUID is required" })
    end
    local _, store_id, _, res_err = kb_nodes.resolve(kb_id)
    if res_err or not store_id then return nil, nil, res_err end
    local node, node_err = kb_nodes.get_node(kb_id, page_id)
    if node_err or not node then
        return nil, nil, node_err or errors.new({ kind = errors.NOT_FOUND, retryable = false, message = "wiki page not found" })
    end
    local n = node :: { node_type: any, parent_id: any }
    if n.node_type ~= "document" or n.parent_id ~= nil then
        return nil, nil, errors.new({ kind = errors.NOT_FOUND, retryable = false, message = "wiki page not found" })
    end
    return store_id, node, nil
end

local function sort_pages(list: { any })
    table.sort(list, function(a: any, b: any): boolean
        if a.is_home ~= b.is_home then return a.is_home == true end
        local pa, pb = tonumber(a.position) or 0, tonumber(b.position) or 0
        if pa ~= pb then return pa < pb end
        local ta, tb = tostring(a.title or ""), tostring(b.title or "")
        if ta ~= tb then return ta < tb end
        return tostring(a.id or "") < tostring(b.id or "")
    end)
end

-- Extract one Markdown section starting at the heading matching slug or title
-- (case-insensitive), stopping before the next heading of level <= matched level
-- outside fenced code blocks.
local function extract_section(content: string, query: string): ({ slug: string, title: string, level: integer }?, string?)
    local q_trim = trim(query)
    local q_lower = q_trim:lower()
    local q_slug = wiki_structure.slugify(q_trim)
    local used: { [string]: integer } = {}
    local in_fence = false
    local active: { slug: string, title: string, level: integer }? = nil
    local collected: { string } = {}

    for line in (content .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local trimmed = trim(line)
        if trimmed:sub(1, 3) == "```" then
            in_fence = not in_fence
            if active then collected[#collected + 1] = line end
        elseif not in_fence then
            local hashes, raw_title = trimmed:match("^(#+)%s+(.+)$")
            if hashes and raw_title and #hashes >= 1 and #hashes <= 4 then
                local clean_title = trim(raw_title:gsub("%s+#+%s*$", ""))
                if clean_title ~= "" then
                    local base = wiki_structure.slugify(clean_title)
                    local count = (used[base] or 0) + 1
                    used[base] = count
                    local slug = count == 1 and base or (base .. "-" .. tostring(count))
                    local lvl = #hashes
                    if active then
                        if lvl <= active.level then break end
                        collected[#collected + 1] = line
                    elseif slug == q_slug or slug == q_lower or clean_title:lower() == q_lower then
                        active = { slug = slug, title = clean_title, level = lvl }
                        collected[#collected + 1] = line
                    end
                elseif active then
                    collected[#collected + 1] = line
                end
            elseif active then
                collected[#collected + 1] = line
            end
        elseif active then
            collected[#collected + 1] = line
        end
    end

    if not active then return nil, nil end
    -- Trim trailing blank lines cleanly.
    while #collected > 0 and trim(collected[#collected]) == "" do
        collected[#collected] = nil
    end
    return active, table.concat(collected, "\n")
end

local function format_link_line(item: any, arrow: string): string
    local from_sec = trim(item.from_section_slug)
    local to_sec = trim(item.to_section_slug)
    local sec_part = ""
    if from_sec ~= "" or to_sec ~= "" then
        sec_part = " (" .. (from_sec ~= "" and ("#" .. from_sec) or "page") .. " " .. arrow .. " " .. (to_sec ~= "" and ("#" .. to_sec) or "page") .. ")"
    end
    local line = "- " .. tostring(item.page_id or "") .. " · " .. tostring(item.page_title or "Untitled page") .. sec_part
    local lt = trim(item.link_text)
    if lt ~= "" then line = line .. " · \"" .. lt .. "\"" end
    local snip = trim(item.context_snippet)
    if snip ~= "" then line = line .. " — " .. snip end
    return line
end

function M.list_pages(args: any, context: any): (any?, error?)
    local a = (type(args) == "table") and (args :: { parent_page_id: any, limit: any, offset: any }) or {}
    local kb_id, missing = single_kb(args, context)
    if not kb_id then return missing end
    local access_err = check_read(kb_id)
    if access_err then return nil, access_err end

    local parent_filter: string? = nil
    if a.parent_page_id ~= nil and trim(a.parent_page_id) ~= "" then
        local pid = trim(a.parent_page_id)
        if not uuid.validate(pid) then
            return nil, errors.new({ kind = errors.INVALID, retryable = false, message = "parent_page_id must be a valid UUID" })
        end
        parent_filter = pid
    end

    local _, store_id, _, res_err = kb_nodes.resolve(kb_id)
    if res_err or not store_id then return nil, res_err end

    local tree, t_err = wiki_structure.get_wiki_tree(store_id)
    if t_err or not tree then return nil, t_err end

    local pages = (tree.pages :: { any }) or {}
    local by_id: { [string]: any } = {}
    local children: { [string]: { any } } = {}
    local roots: { any } = {}

    for _, p in ipairs(pages) do
        by_id[tostring(p.id)] = p
    end
    for _, p in ipairs(pages) do
        local pid = p.parent_page_id and tostring(p.parent_page_id) or ""
        if pid ~= "" and by_id[pid] then
            local bucket = children[pid]
            if not bucket then bucket = {}; children[pid] = bucket end
            bucket[#bucket + 1] = p
        else
            roots[#roots + 1] = p
        end
    end
    sort_pages(roots)

    local ordered: { { page: any, depth: integer } } = {}
    if parent_filter then
        if not by_id[parent_filter] then
            return nil, errors.new({ kind = errors.NOT_FOUND, retryable = false, message = "parent wiki page not found" })
        end
        local kids = children[parent_filter] or {}
        sort_pages(kids)
        for _, kid in ipairs(kids) do
            ordered[#ordered + 1] = { page = kid, depth = 0 }
        end
    else
        local visited: { [string]: boolean } = {}
        local function walk(p: any, depth: integer)
            local id = tostring(p.id)
            if visited[id] then return end
            visited[id] = true
            ordered[#ordered + 1] = { page = p, depth = depth }
            local kids = children[id]
            if kids then
                sort_pages(kids)
                for _, kid in ipairs(kids) do walk(kid, depth + 1) end
            end
        end
        for _, root in ipairs(roots) do walk(root, 0) end
        for _, p in ipairs(pages) do
            if not visited[tostring(p.id)] then walk(p, 0) end
        end
    end

    local limit = clamp_int(a.limit, 50, 1, 100)
    local offset = clamp_int(a.offset, 0, 0, 1000000)
    local total = #ordered

    local header = parent_filter and ("# Wiki child pages of " .. parent_filter) or "# Wiki pages"
    if total == 0 then
        return header .. " (0)\n\n_No wiki pages here._"
    end

    local start_idx = offset + 1
    local stop_idx = math.min(total, offset + limit)
    local shown = start_idx <= stop_idx and (stop_idx - start_idx + 1) or 0
    local lines: { string } = { header .. " (" .. tostring(shown) .. " of " .. tostring(total) .. ")" }
    if not parent_filter then
        local meta_parts: { string } = {}
        if tree.home and tree.home.id then
            meta_parts[#meta_parts + 1] = "home: " .. tostring(tree.home.id) .. " (" .. tostring(tree.home.title or "Home") .. ")"
        end
        meta_parts[#meta_parts + 1] = "total links: " .. tostring(tree.total_links or 0)
        lines[#lines + 1] = table.concat(meta_parts, " · ")
    end

    local body: { string } = {}
    for i = start_idx, stop_idx do
        local entry = ordered[i]
        local p = entry.page
        local indent = string.rep("  ", entry.depth)
        local flags: { string } = {}
        if p.is_home then flags[#flags + 1] = "home" end
        if p.pinned then flags[#flags + 1] = "pinned" end
        local flag_str = #flags > 0 and (" [" .. table.concat(flags, ", ") .. "]") or ""
        local heading_count = type(p.headings) == "table" and #(p.headings :: { any }) or 0
        local in_n = tonumber(p.incoming_links) or 0
        local out_n = tonumber(p.outgoing_links) or 0
        local row = indent .. "- " .. tostring(p.id) .. " · " .. tostring(p.title or "Untitled page") .. flag_str
            .. " · headings:" .. tostring(heading_count)
            .. " · links:↓" .. tostring(in_n) .. "/↑" .. tostring(out_n)
        if type(p.topics) == "table" and #(p.topics :: { any }) > 0 then
            local tnames: { string } = {}
            for _, t in ipairs(p.topics :: { any }) do
                if type(t) == "table" and trim(t.label) ~= "" then
                    tnames[#tnames + 1] = trim(t.label)
                end
            end
            if #tnames > 0 then row = row .. " · topics: " .. table.concat(tnames, ", ") end
        end
        body[#body + 1] = row
    end

    if #body > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = table.concat(body, "\n")
    end
    if stop_idx < total then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "_More pages: pass offset=" .. tostring(stop_idx) .. "._"
    end
    return table.concat(lines, "\n")
end

function M.read_page(args: any, context: any): (any?, error?)
    local a = (type(args) == "table") and (args :: { page_id: any, section: any }) or {}
    local kb_id, missing = single_kb(args, context)
    if not kb_id then return missing end
    local access_err = check_read(kb_id)
    if access_err then return nil, access_err end

    local _, node, page_err = require_wiki_page(kb_id, a.page_id)
    if page_err or not node then return nil, page_err end

    local n = node :: { id: any, content: any, metadata: any }
    local page_id = tostring(n.id)
    local title = page_title(n)
    local content = type(n.content) == "string" and (n.content :: string) or ""
    local section_q = trim(a.section)

    if section_q ~= "" then
        local sec, slice = extract_section(content, section_q)
        if not sec or not slice then
            local headings = wiki_structure.extract_headings(content)
            local avail: { string } = {}
            for _, h in ipairs(headings) do avail[#avail + 1] = h.slug end
            local hint = #avail > 0 and (" (available: " .. table.concat(avail, ", ") .. ")") or " (page has no headings)"
            return nil, errors.new({ kind = errors.NOT_FOUND, retryable = false, message = "section not found: " .. section_q .. hint })
        end
        return "# " .. title .. " · " .. sec.title .. " (" .. page_id .. "#" .. sec.slug .. ")\n\n" .. slice
    end

    local headings = wiki_structure.extract_headings(content)
    local blocks: { string } = { "# " .. title .. " (" .. page_id .. ")" }
    if #headings > 0 then
        local toc: { string } = { "## Sections" }
        for _, h in ipairs(headings) do
            local indent = string.rep("  ", math.max(0, h.level - 1))
            toc[#toc + 1] = indent .. "- #" .. h.slug .. " · " .. h.title
        end
        blocks[#blocks + 1] = table.concat(toc, "\n")
    end
    blocks[#blocks + 1] = "---"
    blocks[#blocks + 1] = content
    return table.concat(blocks, "\n\n")
end

function M.get_links(args: any, context: any): (any?, error?)
    local a = (type(args) == "table") and (args :: { page_id: any, limit: any }) or {}
    local kb_id, missing = single_kb(args, context)
    if not kb_id then return missing end
    local access_err = check_read(kb_id)
    if access_err then return nil, access_err end

    local store_id, node, page_err = require_wiki_page(kb_id, a.page_id)
    if page_err or not store_id or not node then return nil, page_err end

    local page_id = tostring((node :: { id: any }).id)
    local title = page_title(node)
    local limit = clamp_int(a.limit, 25, 1, 50)

    local conn, c_err = wiki_structure.get_page_connections(store_id, page_id)
    if c_err or not conn then return nil, c_err end

    local incoming = (conn.incoming :: { any }) or {}
    local outgoing = (conn.outgoing :: { any }) or {}
    local topics = (conn.topics :: { any }) or {}

    local blocks: { string } = { "# Wiki links: " .. title .. " (" .. page_id .. ")" }

    local in_lines: { string } = { "## Incoming backlinks (" .. tostring(#incoming) .. ")" }
    if #incoming == 0 then
        in_lines[#in_lines + 1] = "_No incoming links._"
    else
        for i = 1, math.min(#incoming, limit) do
            in_lines[#in_lines + 1] = format_link_line(incoming[i], "->")
        end
        if #incoming > limit then
            in_lines[#in_lines + 1] = "_Showing " .. tostring(limit) .. " of " .. tostring(#incoming) .. " incoming links._"
        end
    end
    blocks[#blocks + 1] = table.concat(in_lines, "\n")

    local out_lines: { string } = { "## Outgoing links (" .. tostring(#outgoing) .. ")" }
    if #outgoing == 0 then
        out_lines[#out_lines + 1] = "_No outgoing links._"
    else
        for i = 1, math.min(#outgoing, limit) do
            out_lines[#out_lines + 1] = format_link_line(outgoing[i], "->")
        end
        if #outgoing > limit then
            out_lines[#out_lines + 1] = "_Showing " .. tostring(limit) .. " of " .. tostring(#outgoing) .. " outgoing links._"
        end
    end
    blocks[#blocks + 1] = table.concat(out_lines, "\n")

    if #topics > 0 then
        local t_lines: { string } = { "## Topics (" .. tostring(#topics) .. ")" }
        for _, t in ipairs(topics) do
            t_lines[#t_lines + 1] = "- " .. tostring(t.id or "") .. " · " .. tostring(t.label or "")
        end
        blocks[#blocks + 1] = table.concat(t_lines, "\n")
    end

    return table.concat(blocks, "\n\n")
end

return M

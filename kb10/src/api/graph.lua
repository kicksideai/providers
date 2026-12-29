local http = require("http")
local logger = require("logger"):named("kb10.graph")
local security = require("security")
local component = require("component")
local http_errors = require("http_errors")
local node_store = require("node_store")
local kc = require("kc")
local query_params = require("query_params")
local thread_ingest = require("thread_ingest")
local wiki_structure = require("wiki_structure")
local document_collab = require("document_collab")
local room_client = require("room_client")


local function handler()
    local res = http.response()
    local req = http.request()
    if not res or not req then
        return nil, "failed to get http context"
    end

    res:set_content_type(http.CONTENT.JSON)

    local actor = security.actor()
    if not actor then
        res:set_status(http.STATUS.UNAUTHORIZED)
        res:write_json({ success = false, error = "authentication required" })
        return
    end

    local kb_id = req:param("id")
    if not kb_id or kb_id == "" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "knowledge base id is required" })
        return
    end

    local _, access_err = component.validate_access(kb_id, component.ACCESS.READ)
    if access_err then
        local status, classification = http_errors.classify(access_err)
        if status >= 500 then
            logger:error("kb10 graph access check failed", { kb_id = kb_id, status = status, error = tostring(access_err) })
            res:set_status(status)
            res:write_json({ success = false, error = "Internal server error." })
            return
        end
        local msg = classification.kind ~= nil and access_err:message() or tostring(access_err or "access denied")
        res:set_status(status)
        res:write_json({ success = false, error = msg })
        return
    end

    local service, svc_err = component.get_service()
    if svc_err or not service then
        logger:error("kb10 graph component service unavailable", { kb_id = kb_id, error = tostring(svc_err) })
        res:set_status(http.STATUS.INTERNAL_ERROR)
        res:write_json({ success = false, error = "component service unavailable" })
        return
    end

    local comp, comp_err = service:get({ component_id = kb_id })
    if not comp or not comp.success then
        if comp_err then logger:warn("kb10 graph component lookup failed", { kb_id = kb_id, error = tostring(comp_err) }) end
        res:set_status(http.STATUS.NOT_FOUND)
        res:write_json({ success = false, error = "knowledge base not found" })
        return
    end

    -- Enrichment attention flags maintained by the enrichment service on public
    -- meta; the KB surface renders them as a needs-attention state with the reason.
    -- Cleared flags are written as empty values, so empty normalizes to absent.
    local comp_meta = type(comp.meta) == "table" and comp.meta or {}
    local function present(value: any): string?
        if type(value) == "string" and value ~= "" then return value :: string end
        return nil
    end
    local enrichment = {
        error = present(comp_meta.enrichment_error),
        agent_missing = comp_meta.enrichment_agent_missing == true,
        agent_error = present(comp_meta.enrichment_agent_error),
    }

    local kb_store = node_store
    if not kb_store then
        res:set_status(http.STATUS.INTERNAL_ERROR)
        res:write_json({ success = false, error = "knowledge store unavailable" })
        return
    end

    local store_row, store_err = kb_store:get_store({ component_id = kb_id })
    if store_err or not store_row then
        local status = http.STATUS.NOT_FOUND
        if store_err then
            local classified = http_errors.classify(store_err)
            if classified >= 500 then
                logger:error("kb10 graph store lookup failed", { kb_id = kb_id, error = tostring(store_err) })
                res:set_status(http.STATUS.INTERNAL_ERROR)
                res:write_json({ success = false, error = "failed to get store" })
                return
            end
            status = classified
        end
        res:set_status(status)
        res:write_json({ success = false, error = "store not found" })
        return
    end

    local node_id = req:query("node_id")
    local depth, depth_err = query_params.query_int(req, "depth", 2, 1, 10)
    if depth_err then
        query_params.bad_request(res, depth_err)
        return
    end

    -- The full graph carries each concept's summary (stored as the node's content) for the inspector description.
    local taxonomy, taxonomy_err = kb_store:concept_taxonomy({ store_id = store_row.id :: string, include_content = not (node_id and node_id ~= "") })
    if taxonomy_err then
        local conflict = type(taxonomy_err) == "userdata" and (taxonomy_err :: any):kind() == errors.CONFLICT
        if not conflict then
            logger:error("kb10 graph concept taxonomy failed", { kb_id = kb_id, error = tostring(taxonomy_err) })
            res:set_status(http.STATUS.INTERNAL_ERROR)
            res:write_json({ success = false, error = "load concept taxonomy failed" })
            return
        end
        logger:warn("kb10 graph concept taxonomy conflict", { kb_id = kb_id, error = tostring(taxonomy_err) })
        res:set_status(http.STATUS.CONFLICT)
        res:write_json({ success = false, error = "concept taxonomy conflict" })
        return
    end
    local root_id = taxonomy.root_id

    if node_id and node_id ~= "" then
        local graph, graph_err = kb_store:graph_traverse({ store_id = store_row.id :: string, start_node_id = node_id, opts = { depth = depth, limit = 100 } })
        if graph_err then
            logger:error("kb10 graph traversal failed", { kb_id = kb_id, node_id = node_id, error = tostring(graph_err) })
            res:set_status(http.STATUS.INTERNAL_ERROR)
            res:write_json({ success = false, error = "traversal failed" })
            return
        end

        local node_label_map = {}
        for _, n in ipairs(graph.nodes or {}) do
            local meta = n.metadata or {}
            node_label_map[n.id] = meta.label or "Concept"
        end

        local parent_map = {}
        local doc_count_map = {}
        local enriched_edges = {}
        for _, e in ipairs(graph.edges or {}) do
            if e.edge_type == kc.EDGE_TYPE.SUBTOPIC_OF then
                parent_map[e.from_node_id] = e.to_node_id
            end
            if e.edge_type == kc.EDGE_TYPE.CATEGORIZED_AS then
                if not parent_map[e.from_node_id] then
                    parent_map[e.from_node_id] = e.to_node_id
                end
                doc_count_map[e.to_node_id] = (doc_count_map[e.to_node_id] or 0) + 1
            end
            table.insert(enriched_edges, {
                id = e.id,
                from_node_id = e.from_node_id,
                to_node_id = e.to_node_id,
                from_label = node_label_map[e.from_node_id] or e.from_node_id:sub(1, 8),
                to_label = node_label_map[e.to_node_id] or e.to_node_id:sub(1, 8),
                edge_type = e.edge_type,
                weight = e.weight,
            })
        end

        local enriched_nodes = {}
        for _, n in ipairs(graph.nodes or {}) do
            local meta = n.metadata or {}
            table.insert(enriched_nodes, {
                id = n.id,
                label = meta.label or "Concept",
                concept_type = meta.concept_type or "",
                description = n.content or "",
                is_root = n.id == root_id,
                parent_id = parent_map[n.id],
                document_count = doc_count_map[n.id] or 0,
            })
        end

        res:set_status(http.STATUS.OK)
        res:write_json({
            success = true,
            nodes = enriched_nodes,
            edges = enriched_edges,
            enrichment = enrichment,
        })
    else
        local concepts = taxonomy.concepts

        local node_label_map = {}
        for _, c in ipairs(concepts) do
            local meta = c.metadata or {}
            node_label_map[c.id] = meta.label or "Concept"
        end

        local concept_ids = {}
        for _, c in ipairs(concepts) do
            table.insert(concept_ids, c.id)
        end

        local edges = {}
        local doc_count_map = {}
        local parent_map = {}
        local doc_ids = {}

        -- Fetch all in/out edges for the whole concept set in two batched
        -- queries. edges is deduped by id. A store read failure is surfaced as an
        -- error, never rendered as a partial/empty graph.
        local in_edges, in_edges_err = kb_store:get_all_edges_batch({ store_id = store_row.id :: string, node_ids = concept_ids, opts = { direction = "in" } })
        if in_edges_err then
            logger:error("kb10 graph load in-edges failed", { kb_id = kb_id, error = tostring(in_edges_err) })
            res:set_status(http.STATUS.INTERNAL_ERROR)
            res:write_json({ success = false, error = "load in-edges failed" })
            return
        end
        for _, e in ipairs(in_edges or {}) do
            if not edges[e.id] then
                if e.edge_type == kc.EDGE_TYPE.CATEGORIZED_AS then
                    doc_count_map[e.to_node_id] = (doc_count_map[e.to_node_id] or 0) + 1
                    if not parent_map[e.from_node_id] then
                        parent_map[e.from_node_id] = e.to_node_id
                    end
                    doc_ids[e.from_node_id] = true
                end
                if e.edge_type == kc.EDGE_TYPE.SUBTOPIC_OF then
                    parent_map[e.from_node_id] = e.to_node_id
                end
                edges[e.id] = {
                    id = e.id,
                    from_node_id = e.from_node_id,
                    to_node_id = e.to_node_id,
                    edge_type = e.edge_type,
                    weight = e.weight,
                }
            end
        end

        local out_edges, out_edges_err = kb_store:get_all_edges_batch({ store_id = store_row.id :: string, node_ids = concept_ids, opts = { direction = "out" } })
        if out_edges_err then
            logger:error("kb10 graph load out-edges failed", { kb_id = kb_id, error = tostring(out_edges_err) })
            res:set_status(http.STATUS.INTERNAL_ERROR)
            res:write_json({ success = false, error = "load out-edges failed" })
            return
        end
        for _, e in ipairs(out_edges or {}) do
            if not edges[e.id] then
                if e.edge_type == kc.EDGE_TYPE.SUBTOPIC_OF then
                    parent_map[e.from_node_id] = e.to_node_id
                end
                edges[e.id] = {
                    id = e.id,
                    from_node_id = e.from_node_id,
                    to_node_id = e.to_node_id,
                    edge_type = e.edge_type,
                    weight = e.weight,
                }
            end
        end

        -- Resolve every linked document node in ONE batch and index it by id, an
        -- O(docs) lookup.
        local doc_id_list: { string } = {}
        for doc_id in pairs(doc_ids) do doc_id_list[#doc_id_list + 1] = doc_id end
        local doc_nodes, doc_nodes_err = kb_store:get_nodes({ store_id = store_row.id :: string, node_ids = doc_id_list })
        if doc_nodes_err then
            logger:error("kb10 graph load document nodes failed", { kb_id = kb_id, error = tostring(doc_nodes_err) })
            res:set_status(http.STATUS.INTERNAL_ERROR)
            res:write_json({ success = false, error = "load document nodes failed" })
            return
        end
        local doc_by_id: { [string]: any } = {}
        for _, doc_node in ipairs(doc_nodes or {}) do
            doc_by_id[doc_node.id] = doc_node
        end
        for _, did in ipairs(doc_id_list) do
            local doc_node = doc_by_id[did]
            if doc_node then
                local meta = doc_node.metadata or {}
                node_label_map[did] = meta.title or meta.filename or meta.original_filename or meta.source_url or (did :: string):sub(1, 8)
            end
        end

        -- Enrich edges with labels
        local edge_list = {}
        for _, e in pairs(edges) do
            e.from_label = node_label_map[e.from_node_id] or e.from_node_id:sub(1, 8)
            e.to_label = node_label_map[e.to_node_id] or e.to_node_id:sub(1, 8)
            table.insert(edge_list, e)
        end

        local enriched_nodes = {}
        for _, c in ipairs(concepts) do
            local meta = c.metadata or {}
            table.insert(enriched_nodes, {
                id = c.id,
                node_type = kc.NODE_TYPE.CONCEPT,
                label = meta.label or "Concept",
                concept_type = meta.concept_type or "",
                description = c.content or "",
                is_root = c.id == root_id,
                parent_id = parent_map[c.id],
                document_count = doc_count_map[c.id] or 0,
                edge_count = doc_count_map[c.id] or 0,
            })
        end

        for doc_id, _ in pairs(doc_ids) do
            local doc_node = doc_by_id[tostring(doc_id)]
            if doc_node then
                local meta = doc_node.metadata or {}
                table.insert(enriched_nodes, {
                    id = doc_id,
                    node_type = kc.NODE_TYPE.DOCUMENT,
                    label = meta.title or meta.filename or meta.original_filename or meta.source_url or doc_id:sub(1, 8),
                    concept_type = kc.CONCEPT_TYPE.DOCUMENT,
                    description = "",
                    is_root = false,
                    parent_id = parent_map[doc_id],
                    document_count = 0,
                    edge_count = 1,
                })
            end
        end

        local include_sections = req:query("include_sections") == "true"
        local include_tree = req:query("include_tree") == "true"
        local wiki_tree_payload: { [string]: any }? = nil

        if include_sections or include_tree then
            local wiki_tree = wiki_structure.get_wiki_tree(store_row.id, nil, nil, { include_links = include_sections })
            if include_tree and type(wiki_tree) == "table" then
                local tree_doc_ids: { string } = {}
                for _, p in ipairs(wiki_tree.pages or {}) do
                    tree_doc_ids[#tree_doc_ids + 1] = p.id
                end
                if #tree_doc_ids > 0 then
                    local sug_map = document_collab.batch_pending_suggestion_counts(store_row.id, tree_doc_ids) or {}
                    local live_map = room_client.peek_editors(store_row.id, tree_doc_ids) or {}
                    for _, p in ipairs(wiki_tree.pages or {}) do
                        p.pending_suggestions = sug_map[p.id] or 0
                        p.active_editors = live_map[p.id] or 0
                    end
                end
                wiki_tree_payload = {
                    home = wiki_tree.home,
                    description = wiki_tree.description,
                    pages = wiki_tree.pages,
                    topics = wiki_tree.topics,
                    top_sections = wiki_tree.top_sections,
                    total_links = wiki_tree.total_links,
                }
            end

            if include_sections then
                local existing_doc_node: { [string]: any } = {}
                for _, n in ipairs(enriched_nodes) do
                    if n.node_type == kc.NODE_TYPE.DOCUMENT then
                        existing_doc_node[n.id] = n
                    end
                end
                if type(wiki_tree) == "table" and type(wiki_tree.pages) == "table" then
                    for _, p in ipairs(wiki_tree.pages) do
                        node_label_map[p.id] = p.title
                        local en = existing_doc_node[p.id]
                        if en then
                            en.description = p.excerpt or ""
                            en.is_home = p.is_home == true
                            en.pinned = p.pinned == true
                            en.parent_page_id = p.parent_page_id
                            en.headings = p.headings or {}
                            en.incoming_links = p.incoming_links or 0
                            en.outgoing_links = p.outgoing_links or 0
                            en.topics = p.topics or {}
                            en.updated_at = p.updated_at
                            en.created_at = p.created_at
                        else
                            local added = {
                                id = p.id,
                                node_type = kc.NODE_TYPE.DOCUMENT,
                                label = p.title,
                                concept_type = kc.CONCEPT_TYPE.DOCUMENT,
                                description = p.excerpt or "",
                                is_root = false,
                                is_home = p.is_home == true,
                                pinned = p.pinned == true,
                                parent_id = p.parent_page_id,
                                parent_page_id = p.parent_page_id,
                                headings = p.headings or {},
                                incoming_links = p.incoming_links or 0,
                                outgoing_links = p.outgoing_links or 0,
                                topics = p.topics or {},
                                updated_at = p.updated_at,
                                created_at = p.created_at,
                                document_count = 0,
                                edge_count = (p.incoming_links or 0) + (p.outgoing_links or 0),
                            }
                            table.insert(enriched_nodes, added)
                            existing_doc_node[p.id] = added
                        end
                    end
                    for _, p in ipairs(wiki_tree.pages) do
                        if p.parent_page_id and existing_doc_node[p.parent_page_id] ~= nil then
                            table.insert(edge_list, {
                                id = "subpage:" .. p.id .. "->" .. p.parent_page_id,
                                from_node_id = p.id,
                                to_node_id = p.parent_page_id,
                                from_label = p.title,
                                to_label = node_label_map[p.parent_page_id] or p.parent_page_id:sub(1, 8),
                                edge_type = "subpage_of",
                                weight = 1,
                            })
                        end
                    end
                end

                local store_links = type(wiki_tree) == "table" and type(wiki_tree.links) == "table"
                    and wiki_tree.links
                    or wiki_structure.list_store_links(store_row.id)
                if type(store_links) == "table" then
                    local section_nodes: { [string]: any } = {}
                    local function ensure_section_node(page_id: string, slug: string, title: string): string
                        local sid = "sec:" .. page_id .. "#" .. slug
                        if not section_nodes[sid] then
                            local sec_label = title ~= "" and title or slug
                            local snode = {
                                id = sid,
                                node_type = "section",
                                label = sec_label,
                                concept_type = "section",
                                description = "",
                                is_root = false,
                                parent_id = page_id,
                                page_id = page_id,
                                page_title = node_label_map[page_id] or page_id:sub(1, 8),
                                section_slug = slug,
                                document_count = 0,
                                edge_count = 1,
                            }
                            section_nodes[sid] = snode
                            table.insert(enriched_nodes, snode)
                            table.insert(edge_list, {
                                id = "has_sec:" .. page_id .. "->" .. sid,
                                from_node_id = page_id,
                                to_node_id = sid,
                                from_label = snode.page_title,
                                to_label = sec_label,
                                edge_type = "has_section",
                                weight = 1,
                            })
                        end
                        return sid
                    end

                    for _, l in ipairs(store_links) do
                        local src_id = l.from_node_id
                        local src_label = node_label_map[l.from_node_id] or l.from_node_id:sub(1, 8)
                        if l.from_section_slug ~= "" then
                            src_id = ensure_section_node(l.from_node_id, l.from_section_slug, l.from_section_title)
                            src_label = (l.from_section_title ~= "" and l.from_section_title or l.from_section_slug)
                        end

                        local dst_id = l.to_node_id
                        local dst_label = node_label_map[l.to_node_id] or l.to_node_id:sub(1, 8)
                        if l.to_section_slug ~= "" then
                            dst_id = ensure_section_node(l.to_node_id, l.to_section_slug, l.to_section_title)
                            dst_label = (l.to_section_title ~= "" and l.to_section_title or l.to_section_slug)
                        end

                        table.insert(edge_list, {
                            id = "seclink:" .. l.id,
                            from_node_id = src_id,
                            to_node_id = dst_id,
                            from_page_id = l.from_node_id,
                            to_page_id = l.to_node_id,
                            from_section_slug = l.from_section_slug,
                            to_section_slug = l.to_section_slug,
                            from_label = src_label,
                            to_label = dst_label,
                            link_text = l.link_text,
                            context_snippet = l.context_snippet,
                            edge_type = "section_link",
                            weight = 1,
                        })
                    end
                end
            end
        end

        local pending_source
        if req:query("include_indexing") == "true" then
            pending_source = thread_ingest.pending_source(kb_id, comp.impl_id)
        end
        res:set_status(http.STATUS.OK)
        res:write_json({
            success = true,
            root_id = root_id,
            nodes = enriched_nodes,
            edges = edge_list,
            enrichment = enrichment,
            pending_source = pending_source,
            wiki_tree = wiki_tree_payload,
        })
    end
end

return { handler = handler }

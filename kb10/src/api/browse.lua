local http = require("http")
local logger = require("logger"):named("kb10.api.browse")
local security = require("security")
local component = require("component")
local http_errors = require("http_errors")
local node_store = require("node_store")
local query_params = require("query_params")
local thread_ingest = require("thread_ingest")
local failed_upload_source = require("failed_upload_source")
local library_org = require("library_org")
local document_collab = require("document_collab")
local room_client = require("room_client")
local uuid = require("uuid")
local registry = require("registry")

local function new(dependencies: any?): any
    local deps = dependencies or {}
    local http = deps.http or http
    local security = deps.security or security
    local component = deps.component or component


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
            logger:error("kb10 browse access check failed", { kb_id = kb_id, status = status, error = tostring(access_err) })
            local public_msg = status == http.STATUS.SERVICE_UNAVAILABLE and "Service unavailable."
                or (status == http.STATUS.GATEWAY_TIMEOUT and "Request timed out." or "Internal server error.")
            res:set_status(status)
            res:write_json({ success = false, error = public_msg })
            return
        end
        local msg = classification.kind ~= nil and access_err:message() or tostring(access_err or "access denied")
        res:set_status(status)
        res:write_json({ success = false, error = msg })
        return
    end

    local service, svc_err = component.get_service()
    if svc_err or not service then
        logger:error("kb10 browse component service unavailable", { kb_id = kb_id, error = tostring(svc_err) })
        res:set_status(http.STATUS.INTERNAL_ERROR)
        res:write_json({ success = false, error = "component service unavailable" })
        return
    end

    local comp, comp_err = service:get({ component_id = kb_id })
    if not comp or not comp.success then
        res:set_status(http.STATUS.NOT_FOUND)
        res:write_json({ success = false, error = "knowledge base not found" })
        return
    end

    local parent_id = req:query("parent_id")
    local node_type = req:query("node_type")
    local scope = req:query("scope")
    local folder_id = req:query("folder_id")
    if folder_id and folder_id ~= "" then
        if not uuid.validate(folder_id) then
            query_params.bad_request(res, "folder_id must be a valid UUID")
            return
        end
    else
        folder_id = nil
    end
    if scope and scope ~= "" then
        if scope ~= "documents" and scope ~= "failures" and scope ~= "templates" and scope ~= "trash" then
            query_params.bad_request(res, "scope must be documents, failures, templates, or trash")
            return
        end
        if (parent_id and parent_id ~= "") or (node_type and node_type ~= "" and node_type ~= "document") then
            query_params.bad_request(res, "scope requires a top-level document browse")
            return
        end
    end
    local include_content = req:query("include_content") == "true"
    local limit, limit_err = query_params.query_int(req, "limit", 50, 1, 500)
    if limit_err then
        query_params.bad_request(res, limit_err)
        return
    end
    local offset, offset_err = query_params.query_int(req, "offset", 0, 0, nil)
    if offset_err then
        query_params.bad_request(res, offset_err)
        return
    end

    local kb_store = node_store
    if not kb_store then
        res:set_status(http.STATUS.INTERNAL_ERROR)
        res:write_json({ success = false, error = "knowledge store unavailable" })
        return
    end

    local store_row, store_err = kb_store:get_store({ component_id = kb_id })
    if store_err or not store_row then
        res:set_status(http.STATUS.NOT_FOUND)
        res:write_json({ success = false, error = "knowledge base not found" })
        return
    end

    -- Targeted single-node read: the wiki reader fetches a DOCUMENT node's
    -- original ingested source by id (document nodes are top-level, so a
    -- parent_id browse cannot reach them). Returns the node with its content.
    local node_id = req:query("node_id")
    if node_id and node_id ~= "" then
        local node, node_err = kb_store:get_node({ store_id = store_row.id, node_id = node_id })
        if node_err or not node then
            res:set_status(http.STATUS.NOT_FOUND)
            res:write_json({ success = false, error = "node not found" })
            return
        end
        local metadata = node.metadata
        if type(metadata) ~= "table" then metadata = {} end
        local payload: { [string]: any } = {
            id = node.id,
            parent_id = node.parent_id,
            node_type = node.node_type,
            external_source = node.external_source,
            external_id = node.external_id,
            content_type = node.content_type,
            content = node.content,
            metadata = metadata,
            created_at = node.created_at,
            updated_at = node.updated_at,
        }
        if node.node_type == "document" and node.parent_id == nil then
            local org_map = library_org.batch_org_meta(store_row.id, { node.id }) or {}
            local sug_map = document_collab.batch_pending_suggestion_counts(store_row.id, { node.id }) or {}
            local live_map = room_client.peek_editors(store_row.id, { node.id }) or {}
            local org = org_map[node.id]
            payload.folder_id = org and org.folder_id or nil
            payload.is_template = org and org.is_template == true or false
            payload.trashed_at = org and org.trashed_at or nil
            payload.last_editor_id = org and org.last_editor_id or nil
            payload.last_editor_name = org and org.last_editor_name or nil
            payload.last_editor_kind = org and org.last_editor_kind or nil
            payload.pending_suggestions = sug_map[node.id] or 0
            payload.active_editors = live_map[node.id] or 0
        end
        res:set_status(http.STATUS.OK)
        res:write_json({
            success = true,
            node = payload,
        })
        return
    end

    -- This endpoint lists the top-level (parent IS NULL) nodes when no parent_id is
    -- given. The store spans all parents for a bare node_type browse, so request
    -- top_level explicitly here to preserve the roots-only contract.
    local browse_parent = (parent_id and parent_id ~= "") and parent_id or nil

    local page, query_err = kb_store:browse_page({
        store_id = store_row.id,
        opts = {
            scope = scope,
            folder_id = folder_id,
            parent_id = browse_parent,
            top_level = browse_parent == nil,
            node_type = (node_type and node_type ~= "") and node_type or nil,
            limit = limit,
            offset = offset,
            include_content = include_content,
        },
    })

    if query_err then
        logger:error("kb10 browse query failed", { kb_id = kb_id, error = tostring(query_err) })
        res:set_status(http.STATUS.INTERNAL_ERROR)
        res:write_json({ success = false, error = "browse query failed" })
        return
    end

    local doc_ids: { string } = {}
    for _, row in ipairs(page.nodes) do
        if row.node_type == "document" and row.parent_id == nil then
            doc_ids[#doc_ids + 1] = row.id
        end
    end
    local org_meta = (#doc_ids > 0) and (library_org.batch_org_meta(store_row.id, doc_ids) or {}) or {}
    local sug_counts = (#doc_ids > 0) and (document_collab.batch_pending_suggestion_counts(store_row.id, doc_ids) or {}) or {}
    local live_editors = (#doc_ids > 0) and room_client.peek_editors(store_row.id, doc_ids) or {}

    local can_retry = scope == "failures" and registry.get("kickside.knowledge.api:retry_source.endpoint")
        and select(2, component.validate_access(kb_id, component.ACCESS.WRITE)) == nil
    local nodes = {}
    for _, row in ipairs(page.nodes) do
        local metadata = row.metadata
        if type(metadata) ~= "table" then metadata = {} end
        local org = org_meta[row.id]

        local node = {
            id = row.id,
            parent_id = row.parent_id,
            node_type = row.node_type,
            external_source = row.external_source,
            external_id = row.external_id,
            content_type = row.content_type,
            metadata = metadata,
            created_at = row.created_at,
            updated_at = row.updated_at,
            folder_id = org and org.folder_id or nil,
            is_template = org and org.is_template == true or false,
            trashed_at = org and org.trashed_at or nil,
            last_editor_id = org and org.last_editor_id or nil,
            last_editor_name = org and org.last_editor_name or nil,
            last_editor_kind = org and org.last_editor_kind or nil,
            pending_suggestions = sug_counts[row.id] or 0,
            active_editors = live_editors[row.id] or 0,
        }

        if include_content then
            node.content = row.content
        end
        if can_retry then
            local failed = failed_upload_source.current(row, actor:id())
            node.retry_source_event_id = failed and failed.failed_event_id or nil
        end

        table.insert(nodes, node)
    end

    local pending_source
    if req:query("include_indexing") == "true" then
        pending_source = thread_ingest.pending_source(kb_id, comp.impl_id)
    end
    local scope_counts
    if scope == "documents" or scope == "templates" or scope == "trash" then
        scope_counts = library_org.scope_counts(store_row.id)
    end
    res:set_status(http.STATUS.OK)
    res:write_json({
        success = true,
        nodes = nodes,
        count = #nodes,
        total = page.total,
        pending_source = pending_source,
        scope_counts = scope_counts,
    })
end

return { handler = handler }
end

local default = new()
default.new = new
return default

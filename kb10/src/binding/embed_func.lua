local ctx = require("ctx")
local logger = require("logger"):named("kb10.binding.embed")
local component = require("component")
local request = require("request")
local upload_query_repo = require("upload_query_repo")
local original_read = require("original_read")
local thread_ingest = require("thread_ingest")

type Map = { [string]: any }

local trim = require("text_trim").trim

local function shallow_copy(input: any): Map
    local out: Map = {}
    if type(input) == "table" then
        for key, value in pairs(input) do out[key] = value end
    end
    return out
end

local function collect_upload_ids(req: Map, metadata: Map): { string }
    local ids: { string } = {}
    local seen: { [string]: boolean } = {}
    local function add(value: any)
        local uid = type(value) == "string" and trim(value) or ""
        if uid ~= "" and not seen[uid] then
            seen[uid] = true
            ids[#ids + 1] = uid
        end
    end
    add(metadata.upload_id)
    if type(metadata.source_ref) == "table" then add(metadata.source_ref.upload_id) end
    if type(req.source_ref) == "table" then add(req.source_ref.upload_id) end
    return ids
end

local function authorize_upload_refs(req: Map, metadata: Map): string?
    local ids = collect_upload_ids(req, metadata)
    for _, upload_id in ipairs(ids) do
        local upload, upload_err = upload_query_repo.get(upload_id)
        if upload_err or not upload then
            return "upload read access denied"
        end
        local _, access_err = original_read.authorize(upload :: any)
        if access_err then
            return "upload read access denied"
        end
    end
    return nil
end

local function default_source_ref(req: Map, metadata: Map, content_type: string, title: string): Map
    if type(req.source_ref) == "table" then return shallow_copy(req.source_ref) end
    if type(metadata.source_ref) == "table" then return shallow_copy(metadata.source_ref) end

    local kind = trim(metadata.kind)
    if kind == "" then
        if trim(metadata.upload_id) ~= "" then
            kind = "upload"
        elseif trim(metadata.source_url) ~= "" then
            kind = "url"
        elseif trim(metadata.reference_component_id) ~= "" then
            kind = "reference"
        else
            kind = "manual"
        end
    end

    return {
        kind = kind,
        origin = "kb10.embed_content",
        title = title,
        content_type = content_type,
        upload_id = metadata.upload_id,
        source_url = metadata.source_url,
        reference_component_id = metadata.reference_component_id,
        reference_context = metadata.reference_context,
    }
end

local function handle(req_in: any)
    local req = (type(req_in) == "table" and req_in or {}) :: Map

    local component_id = trim(ctx.get("component_id"))
    if component_id == "" then
        return { success = false, error = "component_id not found in context" }
    end

    local allowed, refusal = request.validate_access(component_id, component.ACCESS.WRITE)
    if not allowed then
        return { success = false, error = refusal or "access denied" }
    end

    local content = req.content
    if trim(content) == "" then
        return { success = false, error = "content is required" }
    end

    local content_type = trim(req.content_type)
    if content_type == "" then content_type = "text/plain" end

    local metadata = shallow_copy(req.metadata)
    local upload_ref_err = authorize_upload_refs(req, metadata)
    if upload_ref_err then
        return { success = false, error = upload_ref_err }
    end

    metadata.source = trim(metadata.source) ~= "" and metadata.source or "kb10.embed_content"
    local title = trim(req.title or metadata.title or metadata.filename or metadata.source_url)

    local queued, ingest_err = thread_ingest.append_content(component_id, {
        content = content,
        content_type = content_type,
        metadata = metadata,
        title = title ~= "" and title or nil,
        external_id = req.external_id,
        external_version = req.external_version,
        source_ref = default_source_ref(req, metadata, content_type, title),
        trace_context = req.trace_context,
    })
    if ingest_err or not queued then
        logger:error("kb10 embed_content ingest enqueue failed", { component_id = component_id, error = tostring(ingest_err) })
        if type(ingest_err) == "userdata" and (ingest_err :: any):kind() == errors.INVALID then
            return { success = false, error = (ingest_err :: any):message() }
        end
        return { success = false, error = "ingest enqueue failed" }
    end

    return {
        success = true,
        status = "queued",
        kb_id = component_id,
        thread_id = queued.thread_id,
        projection_id = queued.projection_id,
        cursor_id = queued.cursor_id,
        external_source = queued.external_source,
        external_id = queued.external_id,
        external_version = queued.external_version,
        source_ref = queued.source_ref,
        trace_context = queued.trace_context,
        content_length = #content,
    }
end

return { handle = handle }

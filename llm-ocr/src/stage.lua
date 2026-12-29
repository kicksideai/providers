local trim = require("text_trim").trim
local contract = require("contract")
local logger = require("logger")
local channel = require("channel")
local security = require("security")
local artifact_content_repo = require("artifact_content_repo")
local artifact_parts_repo = require("artifact_parts_repo")
local upload_query_repo = require("upload_query_repo")
local ocr = require("ocr")
local page_images = require("page_images")
local doc2md = require("doc2md")
local jobs = require("jobs")

-- Bounded-concurrency map: page transcription is network-bound (one vision call each),
-- so fan the pages across a few cooperative workers and overlap the calls. Results are
-- placed back by index, so page order is preserved regardless of completion order.
local function parallel_map(items: { any }, fn: any, concurrency: integer): { any }
    local n = #items
    local out: { any } = {}
    if n == 0 then return out end
    local workers = concurrency
    if workers > n then workers = n end
    if workers < 1 then workers = 1 end

    local work = channel.new(n)
    local results = channel.new(n)
    for i = 1, n do work:send({ index = i, value = items[i] }) end
    work:close()

    for _ = 1, workers do
        coroutine.spawn(function()
            while true do
                local job, ok = work:receive()
                if not ok then return end
                local call_ok, value, err = pcall(fn, job.value)
                if not call_ok then err, value = value, nil end
                results:send({ index = job.index, value = value, error = err })
            end
        end)
    end

    for _ = 1, n do
        local res = results:receive()
        out[res.index] = { value = res.value, error = res.error }
    end
    return out
end

-- Transcribe sparse pages after rasterization, preserving the other pages from
-- the primary markdown. Page images stay stored and failures remain in metadata.

local SETTINGS_CONTRACT = "kickside.settings:settings"
local SETTINGS_NS = "kickside.llm_ocr"
local RASTERIZE_NS = "kickside.uploads.rasterize"
local DEFAULT_MODEL = "class:fast"
local MAX_ERROR_DETAIL_BYTES = 4096
-- Pages are transcribed in small batches so a cancel/terminate is honored between
-- batches and each batch's text is checkpointed as it completes -- a later failure
-- or termination keeps the pages already transcribed.
local DEFAULT_BATCH_SIZE = 4
local MAX_BATCH_SIZE = 16
-- Per-page OCR call timeout override; 0 leaves the call to the model provider's
-- request timeout. A hung provider is bounded by that timeout and by the job's
-- execution ceiling, which each completed page renews.
local DEFAULT_CALL_TIMEOUT_MS = 0
-- The longest side, in pixels, of a page image the model is sent.
local MAX_OCR_EDGE = 8000

local log = logger:named("llm_ocr")

local function get_setting(ns: string, key: string): any
    local def = contract.get(SETTINGS_CONTRACT)
    if not def then return nil end
    local inst = def:open()
    if not inst then return nil end
    local r = inst:get({ namespace = ns, key = key })
    if r and r.success then return r.value end
    return nil
end

local function setting_bool(key: string, default: boolean): boolean
    local v = get_setting(SETTINGS_NS, key)
    if v == nil or v == "" then return default end
    return v == true or tostring(v):lower() == "true"
end

local function setting_str(key: string, default: string): string
    local v = get_setting(SETTINGS_NS, key)
    if type(v) == "string" and (v :: string) ~= "" then return v :: string end
    return default
end

local function setting_int(ns: string, key: string, default: integer): integer
    local v = tonumber(get_setting(ns, key))
    if v == nil or v ~= v or v == math.huge or v == -math.huge then return default end
    return math.floor(v) :: integer
end

local function clamp_batch_size(value: any, default: integer): integer
    local v = tonumber(value)
    if v == nil or v ~= v or v == math.huge or v == -math.huge or v < 1 then return default end
    local floored = math.floor(v) :: integer
    if floored > MAX_BATCH_SIZE then return MAX_BATCH_SIZE end
    return floored
end

local function is_safe_storage_path(path: any): boolean
    if type(path) ~= "string" or path == "" then return false end
    local s = path :: string
    if s:find("%z") or s:find("\\", 1, true) then return false end
    if s:sub(1, 1) == "/" then return false end
    if s == ".." or s:sub(1, 3) == "../" or s:sub(-3) == "/.." or s:find("/../", 1, true) then
        return false
    end
    return true
end

local function verify_upload_access(upload_id: string, storage_id: any, storage_path: any, get_upload: any, get_actor: any): (boolean, string?)
    local actor = get_actor()
    if actor == nil then
        return false, "permission denied"
    end
    local actor_id = actor:id()
    if type(actor_id) ~= "string" or actor_id == "" then
        return false, "permission denied"
    end
    if not is_safe_storage_path(storage_path) then
        return false, "storage pointer is invalid"
    end
    local upload, lookup_err = get_upload(upload_id)
    if lookup_err or type(upload) ~= "table" then
        return false, "upload not found"
    end
    if upload.actor_id ~= actor_id then
        return false, "permission denied"
    end
    if upload.storage_id ~= nil and upload.storage_id ~= "" and upload.storage_id ~= storage_id then
        return false, "storage pointer does not match upload"
    end
    if upload.storage_path ~= storage_path then
        return false, "storage pointer does not match upload"
    end
    return true, nil
end

local function page_number(artifact: any, fallback: integer): integer
    local meta = type(artifact.metadata) == "table" and artifact.metadata or {}
    return (tonumber(meta.page) or fallback) :: integer
end

local build_markdown = page_images.build_markdown

-- A transcript carries text when any page body, or unmarked content, has a
-- non-whitespace character; page markers alone are not text.
local function carries_text(markdown: string): boolean
    return doc2md.strip_markers(markdown):match("%S") ~= nil
end

-- The image processor stores the uploaded image as its own primary artifact; it
-- is not a text primary and therefore is deliberately distinct from the markdown
-- primary created after OCR.
local function image_page(upload_id: string): { any }
    local artifacts = artifact_parts_repo.list_artifacts(upload_id) or {}
    for _, artifact in ipairs(artifacts) do
        if artifact.kind == "image" and artifact.role == "primary" then return { artifact } end
    end
    return {}
end

-- Rendered screenshots and extracted images share explicit page identity.
local function resolve_pages(upload_id: string, max_text: integer, min_bytes: integer, selection: string?, mime: string): ({ any }, string)
    local primary, primary_err = artifact_parts_repo.read_primary_content(upload_id)
    local content = not primary_err and type(primary) == "table" and type(primary.content) == "string" and primary.content or ""
    if mime ~= "" and mime ~= "application/pdf" and content:match("%S") then return {}, content end

    local candidates = page_images.page_set(upload_id, min_bytes)
    local text_pages = page_images.text_pages(content, primary and primary.metadata and primary.metadata.ocr_page_outcomes)
    local identified = true
    for _, image in ipairs(candidates) do
        local number = type(image.metadata) == "table" and tonumber(image.metadata.page) or nil
        if not number or number < 1 or number % 1 ~= 0 then identified = false; break end
    end
    if #text_pages > 0 and identified then
        local by_page = {}
        for _, image in ipairs(candidates) do by_page[image.metadata.page] = image end
        local selected = {}
        for _, page in ipairs(text_pages) do
            if page_images.needs_ocr_text(page.text, 1, max_text, page.status, selection) then
                selected[#selected + 1] = by_page[page.page] or {metadata = {page = page.page}}
            end
        end
        return selected, content
    end
    if not page_images.needs_ocr_text(content, #candidates, max_text, nil, selection) then return {}, content end
    return candidates, content
end

-- Commit page text and outcomes together on the primary artifact.
local CANONICAL_METADATA_FIELDS = {
    "source", "source_url", "source_mime", "external_id", "external_version",
    "source_ref", "title", "reference_component_id", "reference_context",
}

local function put_if_present(target: any, key: string, value: any)
    if value == nil or (type(value) == "string" and value == "") then return end
    target[key] = value
end

-- Creating the transcript makes it the upload's primary content, so it must carry
-- the provenance normally established by the text/document processors. Upload
-- metadata has the caller-supplied source fields; the image artifact has fields
-- produced by the images processor itself.
local function transcript_metadata(upload_id: string, params: any, page: any): any
    local upload_meta = type(params.metadata) == "table" and params.metadata or {}
    local image_meta = type(page) == "table" and type(page.metadata) == "table" and page.metadata or {}
    local out: any = { converter = "llm-ocr", conversion = true, original_upload_id = upload_id }
    for _, key in ipairs(CANONICAL_METADATA_FIELDS) do
        put_if_present(out, key, upload_meta[key])
    end
    put_if_present(out, "source_mime", out.source_mime or params.mime_type)
    put_if_present(out, "filename", upload_meta.filename or image_meta.original_filename)
    put_if_present(out, "original_filename", upload_meta.original_filename or upload_meta.filename or image_meta.original_filename)
    put_if_present(out, "original_mime_type", params.mime_type or image_meta.original_mime_type or (page and page.mime_type))
    put_if_present(out, "original_size", params.size or image_meta.original_size or image_meta.file_size or (page and page.size))
    put_if_present(out, "original_storage_id", params.storage_id or image_meta.original_storage_id)
    put_if_present(out, "original_storage_path", params.storage_path or image_meta.original_storage_path)
    put_if_present(out, "original_image_artifact_id", page and page.artifact_id)
    return out
end

local function persist_primary(upload_id: string, storage_id: any, markdown: string, params: any, page: any, outcomes: any): (boolean, string?)
    local primary, primary_err = artifact_parts_repo.get_primary_content_artifact(upload_id)
    if not primary_err and primary then
        local _, upd_err = artifact_content_repo.update_content(upload_id, primary.artifact_id, markdown, { mime_type = "text/markdown", metadata = {ocr_page_outcomes = outcomes}, cancel_ref = params.cancel_ref })
        if upd_err then return false, tostring(upd_err) end
        return true, nil
    end
    if primary_err and not errors.is(primary_err, errors.NOT_FOUND) then return false, tostring(primary_err) end
    local metadata = transcript_metadata(upload_id, params, page)
    metadata.ocr_page_outcomes = outcomes
    local _, create_err = artifact_content_repo.create_artifact({
        upload_id = upload_id,
        cancel_ref = params.cancel_ref,
        kind = "markdown",
        role = "primary",
        mime_type = "text/markdown",
        label = "ocr.md",
        ordinal = 1,
        content = markdown,
        storage_id = storage_id,
        metadata = metadata,
    })
    if create_err then return false, tostring(create_err) end
    return true, nil
end

-- The progress and cancellation gate checked between batches. An injected
-- deps.should_continue wins (tests); otherwise the job carried in
-- params.cancel_ref is heartbeated, which keeps a job that declares a heartbeat
-- timeout alive while batches complete and stops OCR promptly once the job is
-- cancelled or reclaimed. With neither, OCR runs to completion.
local function build_should_continue(deps: any, params: any): () -> boolean
    if type(deps.should_continue) == "function" then
        return function(): boolean return deps.should_continue() ~= false end
    end
    local ref = type(params.cancel_ref) == "table" and params.cancel_ref or nil
    if ref and type(ref.job_id) == "string" and ref.job_id ~= "" and type(ref.lease_token) == "string" and ref.lease_token ~= "" then
        return function(): boolean
            local running, err = jobs.heartbeat(ref.job_id, {token = ref.lease_token, execution_seq = ref.execution_seq})
            if err ~= nil then error(tostring(err)) end
            return running == true
        end
    end
    return function(): boolean return true end
end

-- A failed page's error text; a length-cut generation adds the tail of its output.
local function page_error_text(err: any): string
    local text = tostring(err)
    if errors.is(err, errors.INTERNAL) then
        local tail = ((err :: error):details() or {}).output_tail
        if type(tail) == "string" and tail ~= "" then text = text .. "\n" .. tail end
    end
    return text
end

-- The first `limit` bytes of text, ending on a UTF-8 character boundary.
local function utf8_head(text: string, limit: integer): string
    if limit <= 0 then return "" end
    if #text <= limit then return text end
    local stop = limit
    while stop > 0 do
        local byte = text:byte(stop + 1)
        if byte < 0x80 or byte >= 0xC0 then break end
        stop = stop - 1
    end
    return text:sub(1, stop)
end

-- Page errors in order up to the size cap; a checkpoint failure is kept whole after them.
local function error_detail(page_errors: { string }, persist_error: string?): any
    local checkpoint = persist_error and utf8_head("Transcript checkpoint: " .. persist_error, MAX_ERROR_DETAIL_BYTES) or nil
    local pages = utf8_head(table.concat(page_errors, "\n"), MAX_ERROR_DETAIL_BYTES - (checkpoint and #checkpoint + 1 or 0))
    if checkpoint then return pages == "" and checkpoint or pages .. "\n" .. checkpoint end
    return pages ~= "" and pages or false
end

-- Checkpoints retain their page records. Replace only a changed record so a
-- later batch cannot alter what the last successful write reported.
local function updated_outcome(by_page: any, page: integer): any
    local updated = {}
    for key, value in pairs(by_page[page]) do updated[key] = value end
    by_page[page] = updated
    return updated
end

local function run(params: any, deps: any): any
    local should_verify_upload = deps == nil
        or (type(deps) == "table" and (deps.verify_upload == true
            or type(deps.get_upload) == "function"
            or type(deps.get_actor) == "function"))
    deps = type(deps) == "table" and deps or {}
    local transcribe = deps.transcribe
    local persist = type(deps.persist) == "function" and deps.persist or persist_primary

    -- A universal best-effort stage must never fail the upload: malformed params is a
    -- no-op, not a throw (which the pipeline would record as a failed upload).
    if type(params) ~= "table" or type(params.upload_id) ~= "string" then
        return { success = true }
    end
    local upload_id = params.upload_id :: string

    if params.storage_path ~= nil and not is_safe_storage_path(params.storage_path) then
        return { success = false, error = "storage pointer is invalid", retriable = false }
    end

    if should_verify_upload then
        local get_upload = type(deps.get_upload) == "function" and deps.get_upload or upload_query_repo.get
        local get_actor = type(deps.get_actor) == "function" and deps.get_actor or security.actor
        local allowed, auth_err = verify_upload_access(upload_id, params.storage_id, params.storage_path, get_upload, get_actor)
        if not allowed then
            log:warn("ocr: upload authorization failed", { upload_id = upload_id, reason = tostring(auth_err) })
            return { success = false, error = tostring(auth_err), retriable = false }
        end
    end

    if not setting_bool("ocr_enabled", true) then return { success = true } end

    local default_max_text = (tonumber(page_images.DEFAULT_MAX_TEXT_BYTES_PER_PAGE) or 800) :: integer
    local default_min_bytes = (tonumber(page_images.DEFAULT_MIN_PAGE_BYTES) or 200000) :: integer
    local max_text = setting_int(SETTINGS_NS, "ocr_max_text_bytes", default_max_text)
    local min_bytes = setting_int(RASTERIZE_NS, "rasterize_min_page_bytes", default_min_bytes)
    local configured_selection = get_setting(RASTERIZE_NS, "rasterize_page_selection")
    local selection: string? = type(configured_selection) == "string" and configured_selection or nil
    local declared = type(params.mime_type) == "string" and (params.mime_type :: string):lower() or ""
    local mime = trim(declared:match("^[^;]*"))
    local pages: { any } = {}
    local original: string = ""
    if mime:sub(1, 6) == "image/" then
        -- SVG is markup, not a raster image. Trim the declared base type first so
        -- valid `image/svg+xml ; charset=utf-8` forms cannot bypass this guard.
        if mime == "image/svg+xml" then return { success = true } end
        if not setting_bool("ocr_images", true) then return { success = true } end
        pages = image_page(upload_id)
    else
        pages, original = resolve_pages(upload_id, max_text, min_bytes, selection, mime)
    end
    local primary, primary_err = artifact_parts_repo.read_primary_content(upload_id)
    if primary_err and not errors.is(primary_err, errors.NOT_FOUND) then
        return {success = false, error = tostring(primary_err)}
    end
    if original == "" and primary and type(primary.content) == "string" then
        original = primary.content :: string
    end
    local raw_previous = primary and type(primary.metadata) == "table" and primary.metadata.ocr_page_outcomes or nil
    local previous = type(raw_previous) == "table" and raw_previous or {}
    local by_page = {}
    for _, outcome in ipairs(previous) do
        if type(outcome) == "table" and outcome.page ~= nil then
            by_page[outcome.page] = outcome
        end
    end
    local document_pages = page_images.text_pages(original)
    local marked = #document_pages > 0
    local targets = {}
    for index, page in ipairs(pages) do
        local number = page_number(page, index)
        local outcome = by_page[number]
        if not outcome or (outcome.status ~= "readable" and outcome.status ~= "blank") then targets[#targets + 1] = {page = page, index = number} end
    end
    if #document_pages == 0 then
        for index, page in ipairs(pages) do
            document_pages[#document_pages + 1] = {page = page_number(page, index), text = ""}
        end
    end
    if #document_pages == 0 then return {success = true} end
    local target_numbers = {}
    for _, item in ipairs(targets) do target_numbers[item.index] = true end
    for _, page in ipairs(document_pages) do
        local outcome = by_page[page.page]
        if not outcome then
            outcome = {page = page.page, source = target_numbers[page.page] and "ocr" or "text"}
            if not target_numbers[page.page] then outcome.status = "readable" end
        end
        by_page[page.page] = outcome
    end

    local model = setting_str("ocr_model", DEFAULT_MODEL)
    local user_prompt = setting_str("ocr_prompt", "")
    local batch_size = clamp_batch_size(deps.batch_size or setting_int(SETTINGS_NS, "ocr_batch_size", DEFAULT_BATCH_SIZE), DEFAULT_BATCH_SIZE)
    local configured_timeout = setting_int(SETTINGS_NS, "ocr_call_timeout_ms", DEFAULT_CALL_TIMEOUT_MS)
    local call_timeout: integer? = configured_timeout > 0 and configured_timeout or nil
    local should_continue = build_should_continue(deps, params)
    local sections, page_errors = {}, {}
    local rasterizer_failures = {}
    local render_failures = params.metadata and params.metadata.rasterize_failures
    if type(render_failures) == "table" then
        for _, failure in ipairs(render_failures) do
            if type(failure) == "table" and type(failure.page) == "number" and type(failure.code) == "string" then
                rasterizer_failures[failure.page] = failure
            end
        end
    end
    local function fail_page(item: any, err: any, image: any?): boolean
        local outcome = by_page[item.index]
        local code = image and image.code or "transcription_failed"
        local size, width, height, max_bytes, max_edge
        if image then
            size, width, height = tonumber(image.size), tonumber(image.width), tonumber(image.height)
            max_bytes, max_edge = tonumber(image.max_bytes), tonumber(image.max_edge)
        end
        local changed = outcome.status ~= "failed" or outcome.error ~= code or outcome.size ~= size
            or outcome.width ~= width or outcome.height ~= height
            or outcome.max_bytes ~= max_bytes or outcome.max_edge ~= max_edge
        if changed then
            outcome = updated_outcome(by_page, item.index)
            outcome.status, outcome.error = "failed", code
            outcome.size, outcome.width, outcome.height = size, width, height
            outcome.max_bytes, outcome.max_edge = max_bytes, max_edge
        end
        page_errors[#page_errors + 1] = "Page " .. item.index .. ": " .. page_error_text(err)
        return changed
    end
    -- A rendered PDF page must be a format the model reads and fit the budget; an uploaded image is
    -- kept in its own format and held to the same size and edge budget.
    local function fit_error(page_mime: any, size: number, edge: number): string?
        local code = page_images.ocr_image_error(page_mime, size, edge, page_images.MAX_OCR_BYTES, MAX_OCR_EDGE)
        if mime == "application/pdf" or code == "image_too_large" then return code end
        return nil
    end
    -- An image over the budget names the budget it was held to.
    local function image_error(code: string, size: number?, width: number?, height: number?): any
        local failure: any = {code = code, size = size, width = width, height = height}
        if code == "image_too_large" then failure.max_bytes, failure.max_edge = page_images.MAX_OCR_BYTES, MAX_OCR_EDGE end
        return failure
    end
    local function transcribe_page(item: any): any
        local page = item.page
        local failure = rasterizer_failures[item.index]
        if failure then return {image_error = failure} end
        if not page.artifact_id then return nil, "page image is unavailable" end
        local meta = page.metadata or {}
        local size, width, height = tonumber(page.size), tonumber(meta.width), tonumber(meta.height)
        local code = fit_error(page.mime_type, size or 0, math.max(width or 0, height or 0))
        if code then return {image_error = image_error(code, size, width, height)} end
        local bytes, read_err = artifact_content_repo.read_artifact_content(upload_id, page.artifact_id)
        if read_err or type(bytes) ~= "string" then return nil, tostring(read_err or "page image content is unavailable") end
        local read_width, read_height = page_images.pixel_size(bytes)
        local read_code = fit_error(page.mime_type, #bytes, math.max(read_width or 0, read_height or 0))
        if read_code then return {image_error = image_error(read_code, #bytes, read_width, read_height)} end
        local text, ocr_err = transcribe(bytes, {mime = page.mime_type, model = model, prompt = user_prompt, timeout = call_timeout})
        if ocr_err then return nil, ocr_err end
        if type(text) ~= "string" then return nil, "OCR returned invalid text" end
        return {page = item.index, text = text}
    end
    local committed_outcomes, committed_markdown = previous, original
    local function checkpoint(): (boolean, string?)
        local markdown
        if marked then markdown = page_images.replace_pages(original, sections)
        else
            local replacements = {}
            for _, section in ipairs(sections) do replacements[section.page] = section.text end
            local ordered = {}
            for _, page in ipairs(document_pages) do ordered[#ordered + 1] = {page = page.page, text = replacements[page.page] or page.text} end
            markdown = page_images.replace_pages(original, ordered)
        end
        -- Unmarked text retains the whole original until replacement can carry every transcript.
        local retain_original = not marked and markdown == original
        local checkpoint_outcomes = {}
        for _, page in ipairs(document_pages) do
            local outcome = by_page[page.page]
            if not retain_original or outcome.status == "failed" or outcome.status == "blank" then
                checkpoint_outcomes[#checkpoint_outcomes + 1] = outcome
            end
        end
        local ok, err = persist(upload_id, params.storage_id, markdown, params, pages[1], checkpoint_outcomes)
        if ok then committed_outcomes, committed_markdown = checkpoint_outcomes, markdown end
        return ok, err
    end
    local start, persist_error, cancelled, backend_error, model_missing = 1, nil, false, nil, false
    if #targets > 0 and not should_continue() then
        cancelled, start = true, #targets + 1
    elseif transcribe == nil and #targets > 0 then
        local prepare_err
        transcribe, prepare_err = ocr.new().prepare({model = model, prompt = user_prompt, timeout = call_timeout})
        if prepare_err then
            local changed = false
            for _, item in ipairs(targets) do
                if fail_page(item, prepare_err) then changed = true end
            end
            if changed then
                local ok, err = checkpoint()
                if not ok then persist_error = tostring(err) end
            end
            start = #targets + 1
        end
    end
    while start <= #targets do
        local last = math.min(start + batch_size - 1, #targets)
        local batch = {}
        for index = start, last do batch[#batch + 1] = targets[index] end
        local results = parallel_map(batch, transcribe_page, batch_size)
        local changed = false
        for index, item in ipairs(batch) do
            local result = results[index]
            -- An unavailable backend never read the page: the page stays pending
            -- and the stage fails so the job retries it.
            if errors.is(result.error, errors.UNAVAILABLE) then
                backend_error = result.error
            -- Without a model the page stays pending: the same upload reads it once one exists.
            elseif errors.is(result.error, errors.NOT_FOUND)
                and type((result.error :: any).details) == "function"
                and ((result.error :: any):details() or {}).code == ocr.MODEL_MISSING then
                model_missing = true
            elseif result.error ~= nil then
                if fail_page(item, result.error) then changed = true end
            elseif result.value.image_error then
                local image = result.value.image_error
                if fail_page(item, image.code, image) then changed = true end
            else
                changed = true
                local text = result.value.text
                local outcome = updated_outcome(by_page, item.index)
                outcome.status, outcome.error = text:match("%S") and "readable" or "blank", nil
                outcome.width, outcome.height, outcome.size = nil, nil, nil
                outcome.max_bytes, outcome.max_edge = nil, nil
                sections[#sections + 1] = result.value
            end
        end
        if changed then
            local ok, err = checkpoint()
            if not ok then persist_error = tostring(err); break end
        end
        -- The model never read the page; the upload retries and, once it gives up,
        -- names the failure. wippy/llm reports a refused or unreachable provider as
        -- unavailable; its error stays the stage's error text.
        if backend_error then
            return {success = false, error = tostring(backend_error), failure = {code = "recognition_unavailable"}}
        end
        if model_missing then break end
        start = last + 1
        if start <= #targets and not should_continue() then cancelled = true; break end
    end
    if #targets == 0 and #previous == 0 then
        local ok, err = checkpoint()
        if not ok then persist_error = tostring(err) end
    end
    local failed, transcribed = 0, 0
    for _, outcome in ipairs(committed_outcomes) do
        if outcome.status == "readable" then
            if outcome.source == "ocr" then transcribed = transcribed + 1 end
        elseif outcome.status == "failed" then failed = failed + 1 end
    end
    local code: any = persist_error and "persist_failed" or (model_missing and ocr.MODEL_MISSING)
        or (failed > 0 and "transcription_failed" or false)
    local metadata = {ocr_pages = transcribed, ocr_total_pages = #document_pages, ocr_page_outcomes = committed_outcomes,
        ocr_error = code, _ocr_error_detail = error_detail(page_errors, persist_error)}
    -- Failed pages are page outcomes. The stage fails only when it could not run
    -- (cancelled, checkpoint not stored) or when pages failed and the transcript
    -- holds no text at all: nothing was transcribed and no text layer remains.
    -- Without a model the unread pages are no failure: the stage names the reason.
    if model_missing and not persist_error then
        log:warn("ocr has no model", {upload_id = upload_id, pages = transcribed, total_pages = #document_pages, model = model})
        return {success = true, metadata = metadata}
    end
    if persist_error or cancelled or (failed > 0 and not carries_text(committed_markdown)) then
        return {success = false, error = code or "OCR cancelled", metadata = metadata}
    end
    if failed > 0 then
        log:warn("ocr completed with failed pages", {upload_id = upload_id, pages = transcribed, failed_pages = failed,
            total_pages = #document_pages, model = model})
    else
        log:info("ocr transcribed document", {upload_id = upload_id, pages = transcribed, total_pages = #document_pages, model = model})
    end
    return {success = true, metadata = metadata}
end

local function process(params: any): any
    return run(params, { verify_upload = true })
end

return {
    process = process,
    run = run,
    build_markdown = build_markdown,
    is_safe_storage_path = is_safe_storage_path,
    MAX_BATCH_SIZE = MAX_BATCH_SIZE,
}

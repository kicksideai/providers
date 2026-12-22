local test = require("test")
local sql = require("sql")
local process = require("process")
local uuid_v4 = require("uuid").v4
local artifact_content_repo = require("artifact_content_repo")
local artifact_parts_repo = require("artifact_parts_repo")
local upload_record_repo = require("upload_record_repo")
local upload_job = require("upload_job")
local llm = require("llm")
local ocr = require("ocr")
local stage = require("stage")
local contract = require("contract")
local jobs = require("jobs")
local proc_supervisor = require("proc_supervisor")
local pipeline = require("pipeline")
local upload_type = require("upload_type")

local STORAGE_ID = "app:temp_fs"

local function with_heartbeat_owners(job_id: string, tokens: { string }, run): any
    local channel = process.listen(proc_supervisor.CONTROL_TOPIC)
    local names = {}
    local ok, result = pcall(function()
        for _, token in ipairs(tokens) do
            local name = proc_supervisor.execution_name(job_id, token)
            local registered, err = process.registry.register(name, nil, process.registry.CONSISTENT)
            test.is_true(registered, tostring(err))
            names[#names + 1] = name
        end
        return run()
    end)
    for _, name in ipairs(names) do process.registry.unregister(name, process.registry.CONSISTENT) end
    process.unlisten(channel)
    if not ok then error(result) end
    return result
end

-- Fakes keep the model seam under test without requiring a live LLM.
local function fake_prompt(): any
    return {
        ROLE = { USER = "user" },
        new = function(): any
            return { add_system = function() end, add_message = function() end }
        end,
        text = function(value: any): any return value end,
        image_base64 = function(mime: any, encoded: any): any return { mime = mime, data = encoded } end,
    }
end

local function fake_llm(reply: any, err: any, finish_reason: string?): any
    return { FINISH_REASON = llm.FINISH_REASON, resolve_model = function(name: string): (any, any)
        return { name = name }, nil
    end, generate = function(_prompt: any, options: any): (any, any)
        if err ~= nil then return nil, err end
        return { result = type(reply) == "function" and reply(options) or reply, finish_reason = finish_reason or llm.FINISH_REASON.STOP }, nil
    end }
end

local function ocr_with(reply: any, err: any, finish_reason: string?): any
    return ocr.new({
        llm = fake_llm(reply, err, finish_reason),
        prompt = fake_prompt(),
        base64 = { encode = function(value: any): (any, any) return value, nil end },
    })
end

local function seed(markdown: string?, pages: { any }): (string, any)
    local upload_id = uuid_v4()
    local upload, upload_err = upload_record_repo.create(
        upload_id, "user-ocr", 5000, "application/pdf",
        STORAGE_ID, upload_id .. ".pdf", "documents", { filename = "scan.pdf" }, "completed"
    )
    test.is_nil(upload_err)

    local source, source_err = artifact_content_repo.create_artifact({
        upload_id = upload_id, kind = "file", role = "source", mime_type = "application/pdf",
        label = "scan.pdf", ordinal = 0,
        locator = { type = "upload.original", upload_id = upload_id, storage_id = STORAGE_ID, storage_path = upload_id .. ".pdf" },
        metadata = { original_upload_id = upload_id },
    })
    test.is_nil(source_err)
    test.not_nil(source)

    if markdown ~= nil then
        local _, md_err = artifact_content_repo.create_artifact({
            upload_id = upload_id, parent_artifact_id = source.artifact_id,
            kind = "markdown", role = "primary", mime_type = "text/markdown",
            label = "scan.md", ordinal = 1, content = markdown, storage_id = STORAGE_ID,
            metadata = { source_artifact_id = source.artifact_id },
        })
        test.is_nil(md_err)
    end

    for _, page in ipairs(pages) do
        local _, img_err = artifact_content_repo.create_artifact({
            upload_id = upload_id, parent_artifact_id = source.artifact_id,
            kind = "image", role = "rendered-page", mime_type = "image/png",
            label = "page_" .. tostring(page) .. ".png", ordinal = 2000 + page,
            content = "PNGBYTES-page-" .. tostring(page), storage_id = STORAGE_ID,
            metadata = { name = "page_" .. tostring(page) .. ".png", page = page },
        })
        test.is_nil(img_err)
    end
    return upload_id, upload
end

local function seed_extracted(markdown: string?, count: integer, legacy: boolean?): string
    local upload_id = uuid_v4()
    local _, upload_err = upload_record_repo.create(
        upload_id, "user-ocr", 5000, "application/pdf",
        STORAGE_ID, upload_id .. ".pdf", "documents", { filename = "scan.pdf" }, "completed"
    )
    test.is_nil(upload_err)

    local source, source_err = artifact_content_repo.create_artifact({
        upload_id = upload_id, kind = "file", role = "source", mime_type = "application/pdf",
        label = "scan.pdf", ordinal = 0,
        locator = { type = "upload.original", upload_id = upload_id, storage_id = STORAGE_ID, storage_path = upload_id .. ".pdf" },
        metadata = { original_upload_id = upload_id },
    })
    test.is_nil(source_err)
    test.not_nil(source)

    if markdown ~= nil then
        local _, md_err = artifact_content_repo.create_artifact({
            upload_id = upload_id, parent_artifact_id = source.artifact_id,
            kind = "markdown", role = "primary", mime_type = "text/markdown",
            label = "scan.md", ordinal = 1, content = markdown, storage_id = STORAGE_ID,
            metadata = { source_artifact_id = source.artifact_id },
        })
        test.is_nil(md_err)
    end

    for i = 1, count do
        local _, img_err = artifact_content_repo.create_artifact({
            upload_id = upload_id, parent_artifact_id = source.artifact_id,
            kind = "image", role = "extracted-image", mime_type = "image/jpeg",
            label = "page" .. tostring(i) .. ".jpg", ordinal = 1000 + i,
            content = string.rep("J", 60000), storage_id = STORAGE_ID,
            metadata = { name = "page" .. tostring(i) .. ".jpg", page = not legacy and i or nil },
        })
        test.is_nil(img_err)
    end
    return upload_id
end

local function primary_text(upload_id: string): string?
    local primary, err = artifact_parts_repo.read_primary_content(upload_id)
    test.is_nil(err)
    return primary and primary.content or nil
end

local function define_tests()
    test.describe("artifact_content_repo.update_content", function()
        test.it("replaces an artifact's content with new bytes", function()
            local upload_id = seed("old empty content", {})
            local primary = artifact_parts_repo.get_primary_content_artifact(upload_id)
            test.not_nil(primary)
            local old_blob = primary.blob_id

            local updated, err = artifact_content_repo.update_content(upload_id, primary.artifact_id, "brand new content")
            test.is_nil(err)
            test.not_nil(updated.blob_id)
            test.is_true(updated.blob_id ~= old_blob)
            test.eq(primary_text(upload_id), "brand new content")
        end)
    end)

    test.describe("all-page text preservation", function()
        for _, marked in ipairs({false, true}) do
            for _, result in ipairs({"blank", "failed", "readable", "mixed"}) do
                test.it("preserves text through " .. result .. " OCR, marked=" .. tostring(marked), function()
                    local body = string.rep("Original embedded document text. ", 60)
                    local original = marked and ("<!-- page 1 -->\n\n" .. body .. "\n\n<!-- page 2 -->\n\n" .. body) or body
                    local id = seed(original, {1, 2})
                    local settings = assert(assert(contract.get("kickside.settings:settings")):open())
                    test.is_true(settings:set({namespace = "kickside.uploads.rasterize", key = "rasterize_page_selection", value = "all"}).success)
                    local calls = 0
                    local params = {upload_id = id, storage_id = STORAGE_ID, mime_type = "application/pdf"}
                    local response = stage.run(params, {transcribe = function(bytes)
                        calls = calls + 1
                        if result == "failed" then return nil, "OCR request failed" end
                        if result == "blank" or (result == "mixed" and bytes:match("page%-2")) then return " \t\n", nil end
                        return "Real OCR text", nil
                    end})
                    test.eq(calls, 2)
                    test.is_true(response.success)
                    test.eq(response.metadata.ocr_error, result == "failed" and "transcription_failed" or false)
                    if result == "readable" then
                        test.eq(primary_text(id), "<!-- page 1 -->\n\nReal OCR text\n\n<!-- page 2 -->\n\nReal OCR text")
                    elseif result == "mixed" and marked then
                        test.eq(primary_text(id), "<!-- page 1 -->\n\nReal OCR text\n\n<!-- page 2 -->\n\n" .. body)
                    else test.eq(primary_text(id), original) end
                    if result == "blank" then
                        local retried = stage.run(params, {transcribe = function() calls = calls + 1; return "Later OCR text", nil end})
                        test.is_true(retried.success)
                        test.eq(calls, 2)
                        test.eq(primary_text(id), original)
                    end
                    test.is_true(settings:set({namespace = "kickside.uploads.rasterize", key = "rasterize_page_selection", value = "sparse"}).success)
                end)
            end
        end
    end)

    test.describe("unmarked transcript checkpoints", function()
        for _, selection in ipairs({"all", "sparse"}) do
            for _, interrupted in ipairs({false, true}) do
                test.it("retranscribes unstored readable pages, selection=" .. selection .. ", cancelled=" .. tostring(interrupted), function()
                    local settings = assert(assert(contract.get("kickside.settings:settings")):open())
                    test.is_true(settings:set({namespace = "kickside.uploads.rasterize", key = "rasterize_page_selection", value = selection}).success)
                    local original = "Original unmarked text"
                    local id = seed(original, {1, 2})
                    local params = {upload_id = id, storage_id = STORAGE_ID, mime_type = "application/pdf"}
                    local calls = 0
                    local first = stage.run(params, {batch_size = 1,
                        should_continue = function() return not interrupted or calls == 0 end,
                        transcribe = function(bytes)
                            calls = calls + 1
                            if bytes:match("page%-2") then return nil, "OCR request failed" end
                            return "First page transcript", nil
                        end})
                    test.eq(first.success, not interrupted)
                    test.eq(calls, interrupted and 1 or 2)
                    test.eq(primary_text(id), original)
                    local stored = assert(artifact_parts_repo.read_primary_content(id)).metadata.ocr_page_outcomes
                    test.eq(#stored, interrupted and 0 or 1)
                    if not interrupted then
                        test.eq(stored[1].page, 2)
                        test.eq(stored[1].status, "failed")
                    end
                    test.eq(first.metadata.ocr_pages, 0)
                    test.eq(#first.metadata.ocr_page_outcomes, #stored)
                    local retried_pages = {}
                    local retried = stage.run(params, {batch_size = 1, transcribe = function(bytes)
                        local page = tonumber(bytes:match("page%-(%d+)"))
                        retried_pages[#retried_pages + 1] = page
                        return page == 1 and "First page transcript" or "Second page transcript", nil
                    end})
                    test.is_true(retried.success)
                    test.eq(#retried_pages, 2)
                    test.eq(retried_pages[1], 1)
                    test.eq(retried_pages[2], 2)
                    test.eq(primary_text(id), "<!-- page 1 -->\n\nFirst page transcript\n\n<!-- page 2 -->\n\nSecond page transcript")
                    test.eq(retried.metadata.ocr_pages, 2)
                    stored = assert(artifact_parts_repo.read_primary_content(id)).metadata.ocr_page_outcomes
                    test.eq(#stored, 2)
                    test.eq(stored[1].status, "readable")
                    test.eq(stored[2].status, "readable")
                    test.is_true(settings:set({namespace = "kickside.uploads.rasterize", key = "rasterize_page_selection", value = "sparse"}).success)
                end)
            end
        end
    end)

    test.describe("page transcription failures", function()
        local function scanned_except(failing: { [integer]: boolean }): any
            return function(bytes: string): (any, any)
                local page = tonumber(bytes:match("page%-(%d+)"))
                if failing[page] then return nil, "vision request failed" end
                return "Scanned page " .. tostring(page), nil
            end
        end

        -- Runs the upload pipeline with the OCR stage as its only stage, so the
        -- pipeline's handling of the stage result is exercised end to end.
        local function process_upload(upload: any, transcribe: any, final_attempt: boolean, batch_size: integer?): (boolean, any, any, any)
            local get_pipeline, stage_executor = upload_type.get_pipeline, pipeline.upload_stage_executor
            upload_type.get_pipeline = function() return {{func = "kickside.llm_ocr:stage", title = "Transcribing pages"}} end
            pipeline.upload_stage_executor = function()
                return {call = function(_, _func: any, params: any) return stage.run(params, {transcribe = transcribe, batch_size = batch_size}) end}
            end
            local ok, processed, err, record, retriable = pcall(pipeline.process_upload, upload, {final_attempt = final_attempt})
            upload_type.get_pipeline, pipeline.upload_stage_executor = get_pipeline, stage_executor
            if not ok then error(processed) end
            return processed, err, record, retriable
        end

        test.it("completes the stage with a failed page outcome when one page cannot be transcribed", function()
            local upload_id = seed("", {1, 2, 3})
            local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {transcribe = scanned_except({[2] = true})})
            test.is_true(result.success)
            test.eq(result.metadata.ocr_error, "transcription_failed")
            test.eq(result.metadata.ocr_pages, 2)
            test.eq(result.metadata.ocr_total_pages, 3)
            local outcomes = result.metadata.ocr_page_outcomes
            test.eq(outcomes[1].status, "readable")
            test.eq(outcomes[2].status, "failed")
            test.eq(outcomes[2].error, "transcription_failed")
            test.eq(outcomes[3].status, "readable")
            test.eq(primary_text(upload_id), "<!-- page 1 -->\n\nScanned page 1\n\n<!-- page 2 -->\n\n<!-- page 3 -->\n\nScanned page 3")
        end)

        test.it("fails the stage when every page fails and the document has no text", function()
            local upload_id = seed("", {1, 2})
            local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {transcribe = scanned_except({[1] = true, [2] = true})})
            test.is_false(result.success)
            test.eq(result.error, "transcription_failed")
            test.eq(result.metadata.ocr_pages, 0)
            test.eq(result.metadata.ocr_page_outcomes[1].status, "failed")
            test.eq(result.metadata.ocr_page_outcomes[2].status, "failed")
        end)

        test.it("keeps a fully transcribed document successful without an OCR error", function()
            local upload_id = seed("", {1, 2})
            local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {transcribe = scanned_except({})})
            test.is_true(result.success)
            test.is_false(result.metadata.ocr_error)
            test.is_false(result.metadata._ocr_error_detail)
            test.eq(result.metadata.ocr_pages, 2)
            test.eq(primary_text(upload_id), "<!-- page 1 -->\n\nScanned page 1\n\n<!-- page 2 -->\n\nScanned page 2")
        end)

        test.it("retries a page failure and completes the upload with the failed page on the final attempt", function()
            local upload_id, upload = seed("", {1, 2, 3})
            local transcribe = scanned_except({[2] = true})
            local processed, err, _, retriable = process_upload(upload, transcribe, false)
            test.is_false(processed)
            test.contains(tostring(err), "ocr_error: transcription_failed")
            test.is_true(retriable)
            local completed, final_err, record = process_upload(upload, transcribe, true)
            test.is_true(completed, tostring(final_err))
            test.eq(record.metadata.ocr_error, "transcription_failed")
            local outcomes = record.metadata.ocr_page_outcomes
            test.eq(outcomes[1].status, "readable")
            test.eq(outcomes[2].status, "failed")
            test.eq(outcomes[3].status, "readable")
            local primary = assert(artifact_parts_repo.read_primary_content(upload_id))
            test.eq(primary.content, "<!-- page 1 -->\n\nScanned page 1\n\n<!-- page 2 -->\n\n<!-- page 3 -->\n\nScanned page 3")
            test.eq(primary.metadata.ocr_page_outcomes[2].status, "failed")
            test.eq(primary.metadata.ocr_page_outcomes[2].error, "transcription_failed")
        end)

        test.it("fails the upload on the final attempt when no page of a document without text is transcribed", function()
            local _, upload = seed("", {1, 2})
            local processed, err = process_upload(upload, scanned_except({[1] = true, [2] = true}), true)
            test.is_false(processed)
            test.contains(tostring(err), "transcription_failed")
        end)

        test.it("completes a fully transcribed upload on its first attempt", function()
            local _, upload = seed("", {1, 2})
            local processed, err, record = process_upload(upload, scanned_except({}), false)
            test.is_true(processed, tostring(err))
            test.is_false(record.metadata.ocr_error)
            test.eq(record.metadata.ocr_pages, 2)
        end)

        -- The model backend answers page 2 with an unavailable error, so the model
        -- never read that page.
        local function backend_down_on(down: integer): any
            local unavailable = errors.new({kind = errors.UNAVAILABLE, retryable = true, message = "model backend unavailable"})
            return function(bytes: string, opts: any): (any, any)
                local page = tonumber(bytes:match("page%-(%d+)"))
                if page == down then return ocr_with(nil, unavailable).transcribe(bytes, opts) end
                return ocr_with("Scanned page " .. tostring(page)).transcribe(bytes, opts)
            end
        end

        local function with_checkpoint_writes(fn: any)
            local update_content = artifact_content_repo.update_content
            local writes = 0
            artifact_content_repo.update_content = function(...: any): any
                writes = writes + 1
                return update_content(...)
            end
            local ok, err = pcall(fn, function(): integer return writes end)
            artifact_content_repo.update_content = update_content
            if not ok then error(err) end
        end

        for _, batch_size in ipairs({1, 4}) do
            test.it("resumes after an outage without rewriting checkpoints, batch=" .. batch_size, function()
                local upload_id, upload = seed("", {1, 2, 3})
                local calls = {0, 0, 0}
                local down = true
                local transcribe = function(bytes: string, opts: any): (any, any)
                    local page = tonumber(bytes:match("page%-(%d+)"))
                    calls[page] = assert(calls[page]) + 1
                    if down and page == 2 then return backend_down_on(2)(bytes, opts) end
                    return ocr_with(page == 3 and ocr.NO_TEXT_REPLY or "Scanned page " .. page).transcribe(bytes, opts)
                end
                with_checkpoint_writes(function(writes)
                    local committed
                    for attempt = 1, 3 do
                        local processed, err, _, retriable = process_upload(upload, transcribe, false, batch_size)
                        test.is_false(processed)
                        test.is_true(retriable)
                        test.contains(tostring(err), "model backend unavailable")
                        if attempt == 1 then committed = writes() end
                        test.eq(writes(), committed, "unchanged outage retries do not write a checkpoint")
                    end
                    test.eq(calls[1], 1, "a readable page is not transcribed again")
                    test.eq(calls[2], 3)
                    test.eq(calls[3], batch_size == 1 and 0 or 1)
                    test.eq(committed, 1, "the mixed batch checkpoints finished pages")
                    down = false
                    local completed, err, record = process_upload(upload, transcribe, true, batch_size)
                    test.is_true(completed, tostring(err))
                    test.eq(calls[1], 1)
                    test.eq(calls[2], 4)
                    test.eq(calls[3], 1, "a blank page is not transcribed again")
                    test.eq(writes(), batch_size == 1 and 3 or 2)
                    test.eq(record.metadata.ocr_page_outcomes[1].status, "readable")
                    test.eq(record.metadata.ocr_page_outcomes[2].status, "readable")
                    test.eq(record.metadata.ocr_page_outcomes[3].status, "blank")
                    test.eq((primary_text(upload_id):gsub("%s+$", "")), "<!-- page 1 -->\n\nScanned page 1\n\n<!-- page 2 -->\n\nScanned page 2\n\n<!-- page 3 -->")
                end)
            end)
        end

        for _, batch_size in ipairs({1, 4}) do
            test.it("does not rewrite an identical page failure during an outage, batch=" .. batch_size, function()
                local upload_id, upload = seed("", {1, 2})
                local calls = {0, 0}
                local recovered = false
                local transcribe = function(bytes: string, opts: any): (any, any)
                    local page = tonumber(bytes:match("page%-(%d+)"))
                    calls[page] = assert(calls[page]) + 1
                    if recovered then return ocr_with("Scanned page " .. page).transcribe(bytes, opts) end
                    if page == 1 then
                        return ocr_with("partial text", nil, llm.FINISH_REASON.LENGTH).transcribe(bytes, opts)
                    end
                    return backend_down_on(2)(bytes, opts)
                end
                with_checkpoint_writes(function(writes)
                    for attempt = 1, 3 do
                        local processed, err, record, retriable = process_upload(upload, transcribe, false, batch_size)
                        test.is_false(processed)
                        test.is_nil(record)
                        test.is_true(retriable)
                        test.contains(tostring(err), "model backend unavailable")
                        test.eq(writes(), 1, "an identical failed outcome does not write another checkpoint")
                        local primary = assert(artifact_parts_repo.read_primary_content(upload_id))
                        test.eq(primary.content, "<!-- page 1 -->\n\n<!-- page 2 -->")
                        test.eq(primary.metadata.ocr_page_outcomes[1].status, "failed")
                        test.eq(primary.metadata.ocr_page_outcomes[1].error, "transcription_failed")
                        test.is_nil(primary.metadata.ocr_page_outcomes[2].status)
                    end
                    test.eq(calls[1], 3)
                    test.eq(calls[2], 3)
                    recovered = true
                    local completed, err, record = process_upload(upload, transcribe, true, batch_size)
                    test.is_true(completed, tostring(err))
                    test.eq(writes(), batch_size == 1 and 3 or 2, "recovery persists changed text and outcomes")
                    test.eq(calls[1], 4)
                    test.eq(calls[2], 4)
                    test.eq(record.metadata.ocr_page_outcomes[1].status, "readable")
                    test.is_nil(record.metadata.ocr_page_outcomes[1].error)
                    test.eq(record.metadata.ocr_page_outcomes[2].status, "readable")
                    test.eq(primary_text(upload_id):gsub("%s+$", ""), "<!-- page 1 -->\n\nScanned page 1\n\n<!-- page 2 -->\n\nScanned page 2")
                end)
            end)
        end

        for _, preparation in ipairs({false, true}) do
            test.it("does not rewrite repeated failures without an outage, preparation=" .. tostring(preparation), function()
                local upload_id = seed("", {1})
                local new_ocr = ocr.new
                ocr.new = function(): any
                    return {prepare = function(): (any, any) return nil, "invalid OCR configuration" end}
                end
                local ok, err = pcall(function()
                    with_checkpoint_writes(function(writes)
                        for attempt = 1, 3 do
                            local deps = preparation and {} or {transcribe = function(): (any, any)
                                return nil, "page request failed"
                            end}
                            local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, deps)
                            test.is_false(result.success)
                            test.eq(result.metadata.ocr_error, "transcription_failed")
                            test.eq(writes(), 1, "only the first failure changes the stored outcome")
                        end
                    end)
                end)
                ocr.new = new_ocr
                if not ok then error(err) end
            end)
        end

        for _, all_down in ipairs({false, true}) do
            test.it("ends a persistent outage at the job retry budget, all pages=" .. tostring(all_down), function()
                local upload_id, upload = seed("", {1, 2})
                local calls = {0, 0}
                local job = {id = uuid_v4(), attempt_no = 0, max_attempts = 3}
                local transcribe = function(bytes: string, opts: any): (any, any)
                    local page = tonumber(bytes:match("page%-(%d+)"))
                    calls[page] = assert(calls[page]) + 1
                    return backend_down_on(all_down and page or 2)(bytes, opts)
                end
                with_checkpoint_writes(function(writes)
                    repeat
                        job.attempt_no = job.attempt_no + 1
                        local processed, err, record, retriable = process_upload(upload, transcribe,
                            job.attempt_no >= job.max_attempts)
                        test.is_false(processed)
                        test.is_nil(record)
                        test.is_true(retriable)
                        test.contains(tostring(err), "model backend unavailable")
                        test.eq(writes(), all_down and 0 or 1)
                        test.eq(upload_job.terminal_failure(job, retriable), job.attempt_no == job.max_attempts)
                    until upload_job.terminal_failure(job, true) or job.attempt_no > job.max_attempts
                    test.eq(job.attempt_no, job.max_attempts)
                    test.eq(calls[1], all_down and job.max_attempts or 1)
                    test.eq(calls[2], job.max_attempts)
                    local primary = assert(artifact_parts_repo.read_primary_content(upload_id))
                    if all_down then
                        test.eq(primary.content, "")
                        test.is_nil(primary.metadata.ocr_page_outcomes)
                    else
                        test.eq(primary.metadata.ocr_page_outcomes[1].status, "readable")
                        test.is_nil(primary.metadata.ocr_page_outcomes[2].status)
                    end
                end)
            end)
        end

        for _, kind in ipairs({errors.INTERNAL, errors.INVALID, errors.PERMISSION_DENIED,
            errors.TIMEOUT, errors.CANCELED, errors.NOT_FOUND, errors.RATE_LIMITED}) do
            test.it("keeps non-unavailable model errors as page failures: " .. tostring(kind), function()
                local native = errors.new({kind = kind, retryable = true, message = "model rejected request",
                    details = {source = "model"}})
                local model = ocr_with(nil, native)
                local _, err = model.transcribe("img", {model = "class:fast"})
                test.is_true(errors.is(err, kind))
                test.is_true(err:retryable())
                test.eq(err:details().source, "model")
                local upload_id = seed("", {1})
                local result, stage_err = stage.run({upload_id = upload_id, storage_id = STORAGE_ID},
                    {transcribe = model.transcribe})
                test.is_nil(stage_err)
                test.is_false(result.success)
                test.eq(result.metadata.ocr_error, "transcription_failed")
                test.eq(result.metadata.ocr_page_outcomes[1].status, "failed")
            end)
        end

        test.it("fails the stage, retriably and named recognition_unavailable, when the model backend is unavailable", function()
            local upload_id = seed("", {1, 2})
            local result, err = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {batch_size = 1, transcribe = backend_down_on(2)})
            test.is_nil(err)
            test.is_false(result.success)
            test.neq(result.retriable, false)
            test.eq(result.failure.code, "recognition_unavailable")
            test.contains(tostring(result.error), "model backend unavailable")
            local primary = assert(artifact_parts_repo.read_primary_content(upload_id))
            test.eq(primary.content, "<!-- page 1 -->\n\nScanned page 1\n\n<!-- page 2 -->")
            test.eq(primary.metadata.ocr_page_outcomes[1].status, "readable")
            test.neq(primary.metadata.ocr_page_outcomes[2].status, "failed")
        end)

        test.it("leaves the upload retriable on the final attempt when the model backend is unavailable", function()
            local _, upload = seed("", {1, 2})
            local processed, err, record, retriable = process_upload(upload, backend_down_on(2), true)
            test.is_false(processed)
            test.is_nil(record)
            test.is_true(retriable)
            test.contains(tostring(err), "model backend unavailable")
        end)
    end)

    test.describe("kickside.llm_ocr:ocr lib", function()
        test.it("transcribes image bytes via the model", function()
            local text, err = ocr_with(function(options) return "TEXT[" .. options.model .. "]" end).transcribe(
                "imgbytes", { model = "class:fast", mime = "image/png" })
            test.is_nil(err)
            test.eq(text, "TEXT[class:fast]")
        end)

        test.it("transcribes when the provider omits finish_reason", function()
            local model = ocr.new({
                llm = { FINISH_REASON = llm.FINISH_REASON, generate = function()
                    return { result = "Full page body." }, nil
                end },
                prompt = fake_prompt(),
                base64 = { encode = function(value: any): (any, any) return value, nil end },
            })
            local text, err = model.transcribe("img", { model = "class:fast" })
            test.is_nil(err)
            test.eq(text, "Full page body.")
        end)

        test.it("preserves model text with a megabyte of internal whitespace", function()
            local reply = "Before" .. string.rep(" ", 1024 * 1024) .. "after"
            local text, err = ocr_with(reply).transcribe("img", { model = "class:fast" })
            test.is_nil(err, tostring(err))
            test.is_true(text == reply)
        end)

        test.it("requires image bytes and a model", function()
            local _, image_err = ocr_with("x").transcribe("", { model = "class:fast" })
            test.not_nil(image_err)
            local _, model_err = ocr_with("x").transcribe("img", {})
            test.not_nil(model_err)
        end)

        test.it("fails a generation that stops at the token limit", function()
            local text, err = ocr_with("PAGE HEADER\n" .. string.rep(".", 200), nil, "length").transcribe(
                "img", { model = "class:fast" })
            test.is_nil(text)
            test.not_nil(err)
            test.is_true(tostring(err):find("token limit", 1, true) ~= nil, tostring(err))
        end)

        test.it("reports the output length and tail of a generation stopped at the token limit", function()
            local reply = "PAGE HEADER\n" .. string.rep("| 12 | Lot 4 |\n", 400)
            local text, err = ocr_with(reply, nil, llm.FINISH_REASON.LENGTH).transcribe("img", { model = "class:fast" })
            test.is_nil(text)
            test.contains(tostring(err), "token limit")
            test.contains(tostring(err), tostring(#reply) .. " bytes")
            local details = (err :: any):details()
            test.eq(details.output_bytes, #reply)
            test.eq(details.output_tail, reply:sub(-ocr.LENGTH_TAIL_BYTES))
            test.eq(ocr.LENGTH_TAIL_BYTES, 2048)
            test.eq(#details.output_tail, 2048)
        end)

        test.it("starts the reported tail of a cut generation on a character boundary", function()
            -- Each repeated unit is 3 bytes, so the tail boundary lands inside a character.
            local reply = string.rep("\226\148\128", 1000)
            local _, err = ocr_with(reply, nil, llm.FINISH_REASON.LENGTH).transcribe("img", { model = "class:fast" })
            local tail = (err :: any):details().output_tail
            local lead = tail:byte(1)
            test.is_true(lead < 0x80 or lead >= 0xC0, "tail starts with a continuation byte")
            test.is_true(#tail <= ocr.LENGTH_TAIL_BYTES)
            test.eq(#tail, 2046)
            test.eq(tail, reply:sub(-2046))
        end)

        test.it("asks the model for an explicit no-text reply and returns empty text for it", function()
            test.is_true(type(ocr.NO_TEXT_REPLY) == "string" and ocr.NO_TEXT_REPLY ~= "")
            test.contains(ocr.system_prompt, ocr.NO_TEXT_REPLY)
            for _, reply in ipairs({ ocr.NO_TEXT_REPLY, "  " .. tostring(ocr.NO_TEXT_REPLY) .. "\n" }) do
                local text, err = ocr_with(reply).transcribe("img", { model = "class:fast" })
                test.is_nil(err)
                test.eq(text, "")
            end
        end)

        test.it("keeps a transcription that quotes the no-text reply among page text", function()
            local reply = "Form field: " .. tostring(ocr.NO_TEXT_REPLY)
            local text, err = ocr_with(reply).transcribe("img", { model = "class:fast" })
            test.is_nil(err)
            test.eq(text, reply)
        end)

        test.it("records a length-cut no-text reply as failed instead of blank or readable", function()
            for _, reply in ipairs({
                ocr.NO_TEXT_REPLY,
                "  " .. tostring(ocr.NO_TEXT_REPLY) .. "\n",
                "Form field: " .. tostring(ocr.NO_TEXT_REPLY),
            }) do
                local text, err = ocr_with(reply, nil, llm.FINISH_REASON.LENGTH).transcribe(
                    "img", { model = "class:fast" })
                test.is_nil(text)
                test.contains(tostring(err), "token limit")
                local upload_id = seed("", {1})
                local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {
                    transcribe = ocr_with(reply, nil, llm.FINISH_REASON.LENGTH).transcribe,
                })
                test.is_false(result.success)
                test.eq(result.metadata.ocr_error, "transcription_failed")
                test.eq(result.metadata.ocr_pages, 0)
                local primary = assert(artifact_parts_repo.read_primary_content(upload_id))
                test.eq(primary.metadata.ocr_page_outcomes[1].status, "failed")
                test.eq(primary.metadata.ocr_page_outcomes[1].error, "transcription_failed")
                test.is_nil((primary.content:find(tostring(ocr.NO_TEXT_REPLY), 1, true)))
            end
        end)

        test.it("surfaces a generation error", function()
            local text, err = ocr_with(nil, errors.new({kind = errors.INTERNAL, message = "model exploded"})).transcribe("img", { model = "class:fast" })
            test.is_nil(text)
            test.not_nil(err)
            test.is_true(tostring(err):find("generate failed", 1, true) ~= nil)
            test.is_true(errors.is(err, errors.INTERNAL))
        end)
    end)

    test.describe("kickside.llm_ocr:stage build_markdown", function()
        test.it("emits a page marker for a single page", function()
            test.eq(stage.build_markdown({ { page = 1, text = "only page" } }), "<!-- page 1 -->\n\nonly page")
        end)
        test.it("emits page markers for multiple pages including blanks", function()
            local markdown = stage.build_markdown({
                { page = 1, text = "alpha" }, { page = 2, text = "  " }, { page = 3, text = "gamma" },
            })
            test.eq(markdown, "<!-- page 1 -->\n\nalpha\n\n<!-- page 2 -->\n\n<!-- page 3 -->\n\ngamma")
        end)
    end)

    test.describe("kickside.llm_ocr:stage document pages", function()
        test.it("checks the existing job lease between page batches", function()
            for _, sequence in ipairs({1, 2}) do
                local upload_id = seed("", {1,2,3})
                local job_id = uuid_v4()
                local db = assert(sql.get("app:db"))
                local _, err = sql.builder.insert("kickside_job"):set_map({id = job_id,
                    job_type = "ocr.fixture", job_identity = job_id, owner_kind = "installation", owner_id = "ocr-fixture",
                    status = "running", lease_token = "ocr-lease", execution_seq = 1, lease_until = "2100-01-01 00:00:00"})
                    :run_with(db):exec()
                test.is_nil(err)
                local calls = 0
                local result = with_heartbeat_owners(job_id, { "ocr-lease" }, function()
                    return stage.run({upload_id = upload_id, storage_id = STORAGE_ID,
                        cancel_ref = {job_id = job_id, lease_token = "ocr-lease", execution_seq = sequence}}, {
                        batch_size = 1, transcribe = function() calls = calls + 1; return "Scanned words", nil end})
                end)
                test.eq(calls, sequence == 1 and 3 or 0)
                test.eq(result.success, sequence == 1)
                if sequence == 1 then
                    test.eq(result.metadata.ocr_pages, 3)
                    test.contains(primary_text(upload_id), "Scanned words")
                end
                local _, delete_err = sql.builder.delete("kickside_job"):where("id = ?", job_id):run_with(db):exec()
                db:release()
                test.is_nil(delete_err)
            end
        end)

        test.it("renews the progress deadline between successive page batches", function()
            local upload_id = seed("", {1,2,3})
            local job_id = uuid_v4()
            local db = assert(sql.get("app:db"))
            local _, err = sql.builder.insert("kickside_job"):set_map({id = job_id,
                job_type = "ocr.fixture", job_identity = job_id, owner_kind = "installation", owner_id = "ocr-fixture",
                status = "running", lease_token = "ocr-lease", execution_seq = 1, lease_until = "2100-01-01 00:00:00"})
                :run_with(db):exec()
            test.is_nil(err)
            local original = jobs.heartbeat
            local clock, deadline, reports = 0, 0, 0
            local observed = {}
            -- The provider tests the reporting boundary independently of the installed Jobs version.
            jobs.heartbeat = function(id, lease)
                test.eq(id, job_id)
                test.eq(lease.token, "ocr-lease")
                test.eq(lease.execution_seq, 1)
                local valid, lease_err = jobs.lease_valid(id, lease)
                if lease_err or not valid then return valid, lease_err end
                reports = reports + 1
                deadline = clock + 600000
                return true, nil
            end
            local ok, result = pcall(stage.run, {upload_id = upload_id, storage_id = STORAGE_ID,
                cancel_ref = {job_id = job_id, lease_token = "ocr-lease", execution_seq = 1}}, {
                batch_size = 1, transcribe = function()
                    observed[#observed + 1] = deadline
                    test.is_true(clock < deadline, "the batch has a live progress deadline")
                    clock = clock + 540000
                    return "Scanned words", nil
                end})
            jobs.heartbeat = original
            local _, delete_err = sql.builder.delete("kickside_job"):where("id = ?", job_id):run_with(db):exec()
            db:release()
            test.is_nil(delete_err)
            test.is_true(ok, tostring(result))
            test.is_true(result.success)
            test.eq(reports, 3)
            test.eq(#observed, 3)
            for i, actual in ipairs(observed) do
                test.eq(actual, (i - 1) * 540000 + 600000, "each batch advances its progress deadline")
            end
            test.is_true(clock > 600000, "total work exceeds one progress interval")
        end)

        test.it("uses the document-wide decision for marked legacy images", function()
            local pages = {}
            for page = 1, 12 do
                pages[#pages + 1] = "<!-- page " .. page .. " -->\n\n" .. (page == 1 and string.rep("Original text. ", 100) or "")
            end
            local upload_id = seed_extracted(table.concat(pages, "\n\n"), 12, true)
            local calls = 0
            local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {transcribe = function()
                calls = calls + 1
                return "Legacy scan", nil
            end})
            test.is_true(result.success)
            test.eq(calls, 12, "legacy images keep the document-wide threshold decision")
        end)

        test.it("preserves legacy page bodies on failures and partial retries", function()
            local original = "<!-- page 1 -->\n\nOriginal first caption\n\n<!-- page 2 -->\n\nOriginal second caption"
            local upload_id = seed_extracted(original, 2, true)
            local params = {upload_id = upload_id, storage_id = STORAGE_ID}
            local calls = 0
            local first = stage.run(params, {batch_size = 1, transcribe = function()
                calls = calls + 1
                if calls == 2 then return nil, "vision request failed" end
                return "First transcription", nil
            end})
            test.is_true(first.success)
            test.eq(first.metadata.ocr_error, "transcription_failed")
            test.eq(calls, 2)
            local expected = "<!-- page 1 -->\n\nFirst transcription\n\n<!-- page 2 -->\n\nOriginal second caption"
            test.eq(primary_text(upload_id), expected)
            local primary = assert(artifact_parts_repo.read_primary_content(upload_id))
            test.eq(primary.metadata.ocr_page_outcomes[1].status, "readable")
            test.eq(primary.metadata.ocr_page_outcomes[2].status, "failed")
            calls = 0
            local failed_retry = stage.run(params, {transcribe = function()
                calls = calls + 1
                return nil, "vision request still fails"
            end})
            test.is_true(failed_retry.success)
            test.eq(failed_retry.metadata.ocr_error, "transcription_failed")
            test.eq(calls, 1)
            test.eq(primary_text(upload_id), expected)
            calls = 0
            local retry = stage.run(params, {transcribe = function()
                calls = calls + 1
                return "Second transcription", nil
            end})
            test.is_true(retry.success)
            test.eq(calls, 1)
            test.eq(primary_text(upload_id), "<!-- page 1 -->\n\nFirst transcription\n\n<!-- page 2 -->\n\nSecond transcription")
        end)

        test.it("keeps the tail of a length-cut transcription in the stage error detail", function()
            local upload_id = seed("", {1})
            local reply = "PAGE HEADER\n" .. string.rep("N 89 12 E 100.00\n", 300)
            local cut = stage.run({upload_id = upload_id, storage_id = STORAGE_ID},
                {transcribe = ocr_with(reply, nil, llm.FINISH_REASON.LENGTH).transcribe})
            test.is_false(cut.success)
            local detail = cut.metadata._ocr_error_detail
            test.contains(detail, "Page 1: ocr: generation stopped at the token limit after " .. #reply .. " bytes")
            test.contains(detail, string.rep("N 89 12 E 100.00\n", 20))
            test.eq(detail:sub(-#reply:sub(-100)), reply:sub(-100))
        end)

        test.it("keeps a checkpoint failure whole when page tails fill the error detail", function()
            local upload_id = seed("", {1, 2})
            local reply = "HEAD\n" .. string.rep("N 89 12 E 100.00\n", 300)
            local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {
                transcribe = ocr_with(reply, nil, llm.FINISH_REASON.LENGTH).transcribe,
                persist = function() return false, "transcript storage unavailable" end,
            })
            test.eq(result.metadata.ocr_error, "persist_failed")
            local detail = result.metadata._ocr_error_detail
            test.is_true(#detail <= 4096)
            test.eq(detail:sub(-#"Transcript checkpoint: transcript storage unavailable"),
                "Transcript checkpoint: transcript storage unavailable")
        end)

        test.it("cuts the stage error detail on a character boundary", function()
            local upload_id = seed("", {1})
            local lead = "Transcript checkpoint: "
            local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {
                transcribe = function() return "text", nil end,
                persist = function() return false, string.rep("a", 4095 - #lead) .. "\226\148\128" end,
            })
            local detail = result.metadata._ocr_error_detail
            test.eq(#detail, 4095)
            test.eq(detail:sub(-1), "a")
        end)

        test.it("records a length-cut transcription as a failed page and retries it", function()
            local upload_id = seed("", {1})
            local params = {upload_id = upload_id, storage_id = STORAGE_ID}
            local cut = stage.run(params, {transcribe = ocr_with("PAGE HEADER", nil, "length").transcribe})
            test.is_false(cut.success)
            test.eq(cut.metadata.ocr_error, "transcription_failed")
            test.eq(cut.metadata.ocr_pages, 0)
            local primary = assert(artifact_parts_repo.read_primary_content(upload_id))
            test.eq(primary.metadata.ocr_page_outcomes[1].status, "failed")
            test.eq(primary.metadata.ocr_page_outcomes[1].error, "transcription_failed")
            test.is_nil((primary.content:find("PAGE HEADER", 1, true)))
            local retry = stage.run(params, {transcribe = ocr_with("PAGE HEADER\n\nFull page body.").transcribe})
            test.is_true(retry.success)
            test.eq(retry.metadata.ocr_page_outcomes[1].status, "readable")
            test.eq(primary_text(upload_id), "<!-- page 1 -->\n\nPAGE HEADER\n\nFull page body.")
        end)

        test.it("keeps a length-cut page failed when the upload retry budget is exhausted", function()
            local upload_id = seed("", {1})
            local calls = 0
            local model = ocr_with(function()
                calls = calls + 1
                return "Incomplete page body."
            end, nil, llm.FINISH_REASON.LENGTH)
            local job = { id = uuid_v4(), attempt_no = 0, max_attempts = 3 }
            repeat
                job.attempt_no = job.attempt_no + 1
                local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {
                    transcribe = model.transcribe,
                })
                test.is_false(result.success)
                test.eq(result.metadata.ocr_error, "transcription_failed")
                test.eq(result.metadata.ocr_pages, 0)
                local primary = assert(artifact_parts_repo.read_primary_content(upload_id))
                test.eq(primary.metadata.ocr_page_outcomes[1].status, "failed")
                test.eq(primary.metadata.ocr_page_outcomes[1].error, "transcription_failed")
                test.is_nil((primary.content:find("Incomplete page body.", 1, true)))
            until upload_job.terminal_failure(job, nil) or job.attempt_no > job.max_attempts
            test.eq(job.attempt_no, job.max_attempts)
            test.eq(calls, job.max_attempts)
        end)

        test.it("records a page the model reports as having no text as blank", function()
            local upload_id = seed("", {1, 2})
            local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {transcribe = ocr_with(function()
                return tostring(ocr.NO_TEXT_REPLY)
            end).transcribe})
            test.is_true(result.success)
            test.eq(result.metadata.ocr_pages, 0)
            test.eq(result.metadata.ocr_page_outcomes[1].status, "blank")
            test.eq(result.metadata.ocr_page_outcomes[2].status, "blank")
            test.eq(primary_text(upload_id), "<!-- page 1 -->\n\n<!-- page 2 -->")
        end)

        test.it("retains sparse text when its image is missing or transcription fails", function()
            for _, images in ipairs({{}, {1}}) do
                local original = "<!-- page 1 -->\n\nA short caption already extracted."
                local upload_id = seed(original, images)
                local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {transcribe = function()
                    return nil, "vision request failed"
                end})
                test.is_true(result.success)
                test.eq(result.metadata.ocr_error, "transcription_failed")
                test.eq(primary_text(upload_id), original)
                test.eq(assert(artifact_parts_repo.read_primary_content(upload_id)).metadata.ocr_page_outcomes[1].status, "failed")
            end
        end)

        test.it("fences checkpoints when a newer attempt commits during transcription", function()
            for _, original in ipairs({"absent", "<!-- page 1 -->\n\nOriginal caption"}) do
                if original == "absent" then original = nil end
                local upload_id = seed(original, {1})
                local job_id = uuid_v4()
                local db = assert(sql.get("app:db"))
                local _, err = sql.builder.insert("kickside_job"):set_map({id = job_id,
                    job_type = "ocr.fixture", job_identity = job_id, owner_kind = "installation", owner_id = "ocr-fixture",
                    status = "running", lease_token = "old-lease", execution_seq = 1, lease_until = "2100-01-01 00:00:00"})
                    :run_with(db):exec()
                test.is_nil(err)
                local params = {upload_id = upload_id, storage_id = STORAGE_ID,
                    cancel_ref = {job_id = job_id, lease_token = "old-lease", execution_seq = 1}}
                local result = with_heartbeat_owners(job_id, { "old-lease", "new-lease" }, function()
                    return stage.run(params, {transcribe = function()
                        local _, update_err = sql.builder.update("kickside_job"):set_map({lease_token = "new-lease", execution_seq = 2})
                            :where("id = ?", job_id):run_with(db):exec()
                        test.is_nil(update_err)
                        local newer = stage.run({upload_id = upload_id, storage_id = STORAGE_ID,
                            cancel_ref = {job_id = job_id, lease_token = "new-lease", execution_seq = 2}}, {
                            transcribe = function() return "New attempt text", nil end})
                        test.is_true(newer.success)
                        return "Stale attempt text", nil
                    end})
                end)
                test.is_false(result.success)
                test.eq(primary_text(upload_id), "<!-- page 1 -->\n\nNew attempt text")
                local primary = assert(artifact_parts_repo.get_primary_content_artifact(upload_id))
                local updated, stale_err = artifact_content_repo.update_content(upload_id, primary.artifact_id, "Stale direct write", {
                    cancel_ref = params.cancel_ref, metadata = {ocr_page_outcomes = {{page = 1, status = "failed"}}}})
                test.is_nil(updated)
                test.not_nil(stale_err)
                local created, create_err = artifact_content_repo.create_artifact({upload_id = upload_id,
                    kind = "markdown", role = "primary", mime_type = "text/markdown", content = "Stale create",
                    storage_id = STORAGE_ID, cancel_ref = params.cancel_ref})
                test.is_nil(created)
                test.not_nil(create_err)
                test.eq(primary_text(upload_id), "<!-- page 1 -->\n\nNew attempt text")
                test.eq(assert(artifact_parts_repo.read_primary_content(upload_id)).metadata.ocr_page_outcomes[1].status, "readable")
                local _, delete_err = sql.builder.delete("kickside_job"):where("id = ?", job_id):run_with(db):exec()
                db:release()
                test.is_nil(delete_err)
            end
        end)

        test.it("resumes pages that have no outcome in an interrupted checkpoint", function()
            local markdown = "<!-- page 1 -->\n\nAlready read\n\n<!-- page 2 -->\n\n<!-- page 3 -->"
            local upload_id = seed(markdown, {1,2,3})
            local primary = assert(artifact_parts_repo.get_primary_content_artifact(upload_id))
            local _, err = artifact_content_repo.update_content(upload_id, primary.artifact_id, markdown, {metadata = {
                ocr_page_outcomes = {{page = 1, status = "readable", source = "ocr"}, {page = 2, source = "ocr"}, {page = 3, source = "ocr"}}
            }})
            test.is_nil(err)
            local calls = 0
            local result = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {transcribe = function(bytes)
                calls = calls + 1
                return "Read page " .. bytes:match("page%-(%d+)"), nil
            end})
            test.is_true(result.success)
            test.eq(calls, 2)
            test.contains(primary_text(upload_id), "Already read")
            test.contains(primary_text(upload_id), "Read page 2")
            test.contains(primary_text(upload_id), "Read page 3")
        end)

        test.it("keeps failed and blank page markers, records outcomes and retries only failed pages", function()
            local text = string.rep("The original text page keeps its wording. ", 60)
            local markdown = "<!-- page 1 -->\n\n<!-- page 2 -->\n\n<!-- page 3 -->\n\n<!-- page 4 -->\n\n" .. text
            local upload_id = seed(markdown, {1,2,3})
            local calls = {}
            local function transcribe(bytes)
                local page = tonumber(bytes:match("page%-(%d+)"))
                calls[#calls + 1] = page
                if page == 3 then return nil, "vision request failed" end
                return page == 1 and "A scanned fact" or "", nil
            end
            local first = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {batch_size = 1, transcribe = transcribe})
            test.is_true(first.success)
            test.eq(first.metadata.ocr_error, "transcription_failed")
            test.eq(#calls, 3)
            for page = 1, 4 do test.contains(primary_text(upload_id), "<!-- page " .. page .. " -->") end
            test.contains(primary_text(upload_id), text)
            local primary = assert(artifact_parts_repo.read_primary_content(upload_id))
            local outcomes = primary.artifact.metadata.ocr_page_outcomes
            test.eq(outcomes[1].status, "readable")
            test.eq(outcomes[2].status, "blank")
            test.eq(outcomes[3].status, "failed")
            test.eq(outcomes[4].status, "readable")
            local retried = stage.run({upload_id = upload_id, storage_id = STORAGE_ID}, {transcribe = function(bytes)
                calls[#calls + 1] = tonumber(bytes:match("page%-(%d+)"))
                return "The previously failed scanned fact", nil
            end})
            test.is_true(retried.success)
            test.eq(#calls, 4)
            test.eq(calls[4], 3)
            test.contains(primary_text(upload_id), "A scanned fact")
            test.contains(primary_text(upload_id), "The previously failed scanned fact")
        end)

        local function transcriber(text: string): any
            return function(_bytes: any, _options: any): (any, any) return text, nil end
        end

        test.it("transcribes a single rendered page into the primary content", function()
            local upload_id = seed("", { 1 })
            local result = stage.run({ upload_id = upload_id, storage_id = STORAGE_ID },
                { transcribe = transcriber("Transcribed page text") })
            test.is_true(result.success)
            test.eq(result.metadata.ocr_pages, 1)
            test.eq(result.metadata.ocr_total_pages, 1)
            test.eq(primary_text(upload_id), "<!-- page 1 -->\n\nTranscribed page text")
        end)

        test.it("keeps the page screenshots after transcription", function()
            local upload_id = seed("", { 1, 2 })
            stage.run({ upload_id = upload_id, storage_id = STORAGE_ID }, { transcribe = transcriber("page text") })
            local artifacts = artifact_parts_repo.list_artifacts(upload_id)
            local images = 0
            for _, artifact in ipairs(artifacts) do
                if artifact.kind == "image" and artifact.role == "rendered-page" then images = images + 1 end
            end
            test.eq(images, 2)
        end)

        test.it("joins multiple pages with markers", function()
            local upload_id = seed("", { 1, 2 })
            local result = stage.run({ upload_id = upload_id, storage_id = STORAGE_ID }, { transcribe = transcriber("body") })
            test.eq(result.metadata.ocr_pages, 2)
            test.eq(result.metadata.ocr_total_pages, 2)
            local content = primary_text(upload_id) :: string
            test.is_true(content:find("<!-- page 1 -->", 1, true) ~= nil)
            test.is_true(content:find("<!-- page 2 -->", 1, true) ~= nil)
        end)

        test.it("no-ops when there are no page images at all", function()
            local upload_id = seed("existing text", {})
            local result = stage.run({ upload_id = upload_id, storage_id = STORAGE_ID }, { transcribe = transcriber("should not run") })
            test.is_true(result.success)
            test.is_nil(result.metadata)
            test.eq(primary_text(upload_id), "existing text")
        end)

        test.it("transcribes large extracted page images when no rendered pages exist", function()
            local upload_id = seed_extracted("", 2)
            local result = stage.run({ upload_id = upload_id, storage_id = STORAGE_ID }, { transcribe = transcriber("page body") })
            test.is_true(result.success)
            test.eq(result.metadata.ocr_pages, 2)
            test.eq(result.metadata.ocr_total_pages, 2)
            local content = primary_text(upload_id) :: string
            test.is_true(content:find("<!-- page 1 -->", 1, true) ~= nil)
        end)

        test.it("transcribes extracted page images when extracted text is sparse", function()
            local upload_id = seed_extracted(
                "Drawing Number Description Revision Date\n\n" ..
                "| 28495-01.dwg Robot Number | ing Standard | 0 5 - 21 -0 8 |", 1)
            local result = stage.run({ upload_id = upload_id, storage_id = STORAGE_ID }, { transcribe = transcriber("corrected OCR text") })
            test.is_true(result.success)
            test.eq(result.metadata.ocr_pages, 1)
            test.eq(result.metadata.ocr_total_pages, 1)
            test.eq(primary_text(upload_id), "<!-- page 1 -->\n\ncorrected OCR text")
        end)

        test.it("transcribes extracted page images when text cannot cover every page", function()
            local upload_id = seed_extracted(string.rep("real text from one page. ", 130), 3)
            local result = stage.run({ upload_id = upload_id, storage_id = STORAGE_ID }, { transcribe = transcriber("page body") })
            test.is_true(result.success)
            test.eq(result.metadata.ocr_pages, 3)
            test.eq(result.metadata.ocr_total_pages, 3)
        end)

        test.it("does not transcribe extracted images when the document already has text", function()
            local upload_id = seed_extracted(string.rep("real text here. ", 240), 2)
            local result = stage.run({ upload_id = upload_id, storage_id = STORAGE_ID }, { transcribe = transcriber("should not run") })
            test.is_true(result.success)
            test.is_nil(result.metadata)
        end)
        test.it("keeps sparse Word body text when an embedded image contains different facts", function()
            local body = "Revenue 2400. Jonah Reed dispatches Orchard at 09:30."
            local upload_id = seed_extracted(body, 1)
            local calls = 0
            local result = stage.run({ upload_id = upload_id, storage_id = STORAGE_ID,
                mime_type = "application/vnd.openxmlformats-officedocument.wordprocessingml.document" }, {
                transcribe = function() calls = calls + 1 return "NW-AI-731, returns within 17 days", nil end,
            })
            test.is_true(result.success)
            test.eq(calls, 0)
            test.eq(primary_text(upload_id), body)
        end)

        test.it("no-ops on malformed params instead of failing the upload", function()
            local result = stage.run({}, { transcribe = transcriber("should not run") })
            test.is_true(result.success)
            test.is_nil(result.metadata)
        end)
    end)
end

local function run(options: any): any
    return test.run_cases(define_tests)(options)
end

return { run = run }

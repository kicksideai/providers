local trim = require("text_trim").trim
local contract = require("contract")
local fs = require("fs")
local logger = require("logger")
local security = require("security")
local artifact_content_repo = require("artifact_content_repo")
local artifact_parts_repo = require("artifact_parts_repo")
local upload_query_repo = require("upload_query_repo")

local SETTINGS_CONTRACT = "kickside.settings:settings"
local TRANSCRIBER_CONTRACT = "kickside.asr:transcriber"
local SETTINGS_NS = "kickside.asr"

-- A transcriber holds the whole clip in memory.
local DEFAULT_MAX_BYTES = 25 * 1024 * 1024
local MAX_BYTES_CAP = 100 * 1024 * 1024
local DEFAULT_MAX_TRANSCRIPT_BYTES = 5 * 1024 * 1024
local MAX_TRANSCRIPT_BYTES_CAP = 20 * 1024 * 1024
local DEFAULT_CALL_TIMEOUT_MS = 120000
local MIN_CALL_TIMEOUT_MS = 1000
local MAX_CALL_TIMEOUT_MS = 600000

local log = logger:named("asr")

-- Video is in because the speech is: extracting the audio track is the binding's
-- side of the contract.
local function is_transcribable(mime: any): boolean
    if type(mime) ~= "string" then return false end
    local family = (mime :: string):lower()
    return family:sub(1, 6) == "audio/" or family:sub(1, 6) == "video/"
end

local function is_finite_number(value: any): boolean
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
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

local function open_settings_reader(): (string) -> any
    local inst: any = nil
    local def = contract.get(SETTINGS_CONTRACT)
    if def then inst = def:open() end
    return function(key: string): any
        if not inst then return nil end
        local result = inst:get({ namespace = SETTINGS_NS, key = key })
        if result and result.success then return result.value end
        return nil
    end
end

local function setting_bool(get_setting: (string) -> any, key: string, default: boolean): boolean
    local value = get_setting(key)
    if value == nil or value == "" then return default end
    if type(value) == "boolean" then return value end
    local lower = tostring(value):lower()
    if lower == "true" or lower == "1" then return true end
    if lower == "false" or lower == "0" then return false end
    return default
end

local function setting_str(get_setting: (string) -> any, key: string, default: string): string
    local value = get_setting(key)
    if type(value) == "string" and (value :: string) ~= "" then return value :: string end
    return default
end

local function setting_int(get_setting: (string) -> any, key: string, default: integer): integer
    local value = tonumber(get_setting(key))
    if not is_finite_number(value) then return default end
    return math.floor(value :: number) :: integer
end

-- Stat before reading so an untrusted upload size cannot make us allocate a
-- whole over-limit object. The post-read check remains necessary because a
-- storage object may change between stat and read.
local function read_audio(storage_id: any, storage_path: any, max_bytes: integer, get_storage: any): (string?, string?, string?)
    if type(storage_id) ~= "string" or storage_id == "" or not is_safe_storage_path(storage_path) then
        return nil, "storage_pointer_missing", "upload has no valid storage pointer"
    end

    local storage, storage_err = get_storage(storage_id :: string)
    if not storage then
        return nil, "storage_unavailable", "storage " .. tostring(storage_id) .. " is unavailable: " .. tostring(storage_err)
    end

    local info, stat_err = storage:stat(storage_path :: string)
    if stat_err ~= nil or type(info) ~= "table" then
        return nil, "storage_stat_failed", tostring(stat_err)
    end
    local reported_size = tonumber((info :: any).size)
    if not is_finite_number(reported_size) or (reported_size :: number) < 0 then
        return nil, "storage_stat_failed", "storage returned an invalid object size"
    end
    if (reported_size :: number) > max_bytes then
        return nil, "too_large", "storage reported " .. tostring(reported_size) .. " bytes"
    end

    local bytes, read_err = storage:readfile(storage_path :: string)
    if type(bytes) ~= "string" or (bytes :: string) == "" then
        return nil, "storage_read_failed", tostring(read_err)
    end
    if #(bytes :: string) > max_bytes then
        return nil, "too_large", "storage returned " .. tostring(#(bytes :: string)) .. " bytes after stat"
    end
    return bytes :: string, nil, nil
end

local TRANSCRIBER_MISSING = "transcriber_missing"
local TRANSCRIBER_UNAVAILABLE = "transcriber_unavailable"

-- The runtime answers a contract without a default binding with NotFound naming the contract.
local function no_default_binding(err: any): boolean
    if not errors.is(err, errors.NOT_FOUND) then return false end
    local details = err:details()
    return type(details) == "table" and details.contract_id == TRANSCRIBER_CONTRACT and details.method == nil
end

local function unavailable(cause: any): (nil, nil, nil, string)
    log:error("asr: the transcriber could not be started", { error = tostring(cause) })
    return nil, nil, nil, TRANSCRIBER_UNAVAILABLE
end

local function transcribe_through_contract(request: any, contracts: any): (string?, string?, boolean?, string?)
    local def, def_err = contracts.get(TRANSCRIBER_CONTRACT)
    if def_err or not def then return unavailable(def_err or "the transcriber contract is missing") end

    local instance, open_err = def:open()
    if no_default_binding(open_err) then return nil, nil, nil, TRANSCRIBER_MISSING end
    if open_err or not instance then return unavailable(open_err or "no instance") end

    local result, call_err = instance:transcribe(request)
    if call_err then return nil, tostring(call_err) end
    if type(result) ~= "table" then return nil, "transcriber returned no result" end

    local reported = tostring((result :: any).error or "")
    if reported ~= "" then return nil, reported end

    local text = (result :: any).text
    if type(text) ~= "string" then return nil, "transcriber returned no text" end
    return text :: string, nil, (result :: any).truncated == true
end

-- Primary content, so the thread, the agent and the knowledge base read words
-- rather than a file name.
-- get_info answers "unknown" when the primary artifact carries no filename, so a
-- voice note would lose its name the moment it was transcribed.
local CANONICAL_METADATA_FIELDS = {
    "source", "source_url", "source_mime", "external_id", "external_version",
    "source_ref", "title", "reference_component_id", "reference_context",
}

local function put_if_present(target: any, key: string, value: any)
    if value == nil or (type(value) == "string" and value == "") then return end
    target[key] = value
end

local function transcript_metadata(params: any): any
    local upload_metadata = type(params.metadata) == "table" and params.metadata or {}
    local carried: any = { converter = "asr", conversion = true }
    for _, key in ipairs(CANONICAL_METADATA_FIELDS) do
        put_if_present(carried, key, upload_metadata[key])
    end
    put_if_present(carried, "filename", upload_metadata.filename)
    put_if_present(carried, "original_filename", upload_metadata.original_filename or upload_metadata.filename)
    put_if_present(carried, "original_mime_type", params.mime_type)
    put_if_present(carried, "source_mime", carried.source_mime or params.mime_type)
    put_if_present(carried, "original_upload_id", params.upload_id)
    put_if_present(carried, "original_storage_id", params.storage_id)
    put_if_present(carried, "original_storage_path", params.storage_path)
    put_if_present(carried, "original_size", params.size)
    return carried
end

local function persist_primary(upload_id: string, storage_id: any, text: string, metadata: any, cancel_ref: any?): (boolean, string?)
    local primary, primary_err = artifact_parts_repo.get_primary_content_artifact(upload_id)
    if not primary_err and primary then
        local _, update_err = artifact_content_repo.update_content(upload_id, primary.artifact_id, text, {
            mime_type = "text/markdown",
            metadata = metadata,
            cancel_ref = cancel_ref,
        })
        if update_err then return false, tostring(update_err) end
        return true, nil
    end
    if primary_err and not errors.is(primary_err, errors.NOT_FOUND) then
        return false, tostring(primary_err)
    end

    local _, create_err = artifact_content_repo.create_artifact({
        upload_id = upload_id,
        cancel_ref = cancel_ref,
        kind = "markdown",
        role = "primary",
        mime_type = "text/markdown",
        label = "transcript.md",
        ordinal = 1,
        content = text,
        storage_id = storage_id,
        metadata = metadata,
    })
    if create_err then return false, tostring(create_err) end
    return true, nil
end

local function positive_limit(value: any, default: integer, cap: integer): integer
    local parsed = tonumber(value)
    if not is_finite_number(parsed) or (parsed :: number) < 1 then return default end
    local floored = math.floor(parsed :: number) :: integer
    if floored > cap then return cap end
    return floored
end

local function clamp_timeout_ms(value: any, default: integer): integer
    local parsed = tonumber(value)
    if not is_finite_number(parsed) or (parsed :: number) < 1 then return default end
    local floored = math.floor(parsed :: number) :: integer
    if floored < MIN_CALL_TIMEOUT_MS then return MIN_CALL_TIMEOUT_MS end
    if floored > MAX_CALL_TIMEOUT_MS then return MAX_CALL_TIMEOUT_MS end
    return floored
end

local function verify_upload_access(
    upload_id: string,
    storage_id: any,
    storage_path: any,
    get_upload: any,
    get_actor: any
): (boolean, string?)
    local actor = get_actor()
    if actor == nil then
        return false, "permission denied"
    end
    local actor_id = actor:id()
    if type(actor_id) ~= "string" or actor_id == "" then
        return false, "permission denied"
    end
    local upload, lookup_err = get_upload(upload_id)
    if lookup_err or type(upload) ~= "table" then
        return false, "upload not found"
    end
    if actor_id ~= upload.actor_id then
        return false, "permission denied"
    end
    if type(storage_id) ~= "string" or storage_id == "" or upload.storage_id ~= storage_id or upload.storage_path ~= storage_path then
        return false, "storage pointer does not match upload"
    end
    return true, nil
end

local function public_read_error(code: any): string
    local allowed = {
        storage_pointer_missing = true,
        storage_unavailable = true,
        storage_stat_failed = true,
        storage_read_failed = true,
        too_large = true,
    }
    local name = tostring(code or "")
    if allowed[name] then return name end
    return "storage_read_failed"
end

local function run(params: any, deps: any): any
    deps = type(deps) == "table" and deps or {}
    local transcribe = type(deps.transcribe) == "function" and deps.transcribe or function(request: any)
        return transcribe_through_contract(request, deps.contracts or contract)
    end
    local read = type(deps.read) == "function" and deps.read or function(storage_id: any, storage_path: any, max_bytes: integer)
        local get_storage = type(deps.get_storage) == "function" and deps.get_storage or fs.get
        return read_audio(storage_id, storage_path, max_bytes, get_storage)
    end
    local persist = type(deps.persist) == "function" and deps.persist or persist_primary
    local should_verify_upload = deps.verify_upload == true
        or type(deps.get_upload) == "function"
        or type(deps.get_actor) == "function"
        or (deps.read == nil and deps.persist == nil)
    local get_upload = type(deps.get_upload) == "function" and deps.get_upload or upload_query_repo.get
    local get_actor = type(deps.get_actor) == "function" and deps.get_actor or security.actor

    -- Throwing here would record the upload as failed.
    if type(params) ~= "table" or type(params.upload_id) ~= "string" then
        return { success = true }
    end
    local upload_id = params.upload_id :: string

    if not is_transcribable(params.mime_type) then return { success = true } end

    local get_setting = type(deps.get_setting) == "function" and deps.get_setting or open_settings_reader()
    if not setting_bool(get_setting, "asr_enabled", true) then return { success = true } end

    if not is_safe_storage_path(params.storage_path) then
        return { success = true, metadata = { asr_error = "storage_pointer_missing" } }
    end

    if should_verify_upload then
        local allowed, auth_err = verify_upload_access(upload_id, params.storage_id, params.storage_path, get_upload, get_actor)
        if not allowed then
            log:warn("asr: upload authorization failed", { upload_id = upload_id, reason = tostring(auth_err) })
            return { success = false, error = tostring(auth_err), retriable = false }
        end
    end

    local max_bytes = positive_limit(
        deps.max_bytes or setting_int(get_setting, "asr_max_bytes", DEFAULT_MAX_BYTES),
        DEFAULT_MAX_BYTES,
        MAX_BYTES_CAP
    )
    local max_transcript_bytes = positive_limit(
        deps.max_transcript_bytes or setting_int(get_setting, "asr_max_transcript_bytes", DEFAULT_MAX_TRANSCRIPT_BYTES),
        DEFAULT_MAX_TRANSCRIPT_BYTES,
        MAX_TRANSCRIPT_BYTES_CAP
    )
    local timeout_ms = clamp_timeout_ms(
        deps.timeout_ms or setting_int(get_setting, "asr_call_timeout_ms", DEFAULT_CALL_TIMEOUT_MS),
        DEFAULT_CALL_TIMEOUT_MS
    )
    local size = tonumber(params.size)
    if not is_finite_number(size) then size = 0 end
    if (size :: number) > max_bytes then
        log:info("asr: audio larger than the configured cap", { upload_id = upload_id, size = size, max_bytes = max_bytes })
        return { success = true, metadata = { asr_error = "too_large" } }
    end

    local bytes, read_code, read_detail = read(params.storage_id, params.storage_path, max_bytes)
    if read_code ~= nil or bytes == nil then
        log:warn("asr: could not read the stored audio", {
            upload_id = upload_id,
            code = tostring(read_code),
            error = tostring(read_detail),
        })
        return { success = true, metadata = { asr_error = public_read_error(read_code) } }
    end

    if #(bytes :: string) > max_bytes then
        log:info("asr: stored audio larger than the configured cap", { upload_id = upload_id, bytes = #(bytes :: string), max_bytes = max_bytes })
        return { success = true, metadata = { asr_error = "too_large" } }
    end

    local text, transcribe_err, truncated, outcome = transcribe({
        audio = bytes,
        mime = tostring(params.mime_type),
        language = setting_str(get_setting, "asr_language", ""),
        timeout_ms = timeout_ms,
    })
    if outcome ~= nil then
        return { success = true, metadata = { asr_error = outcome } }
    end
    -- Record a stable public code; raw transcriber errors stay in logs only.
    if transcribe_err ~= nil then
        log:warn("asr: transcription failed", { upload_id = upload_id, error = tostring(transcribe_err) })
        return { success = true, metadata = { asr_error = "transcription_failed" } }
    end
    if type(text) ~= "string" or not (text :: string):match("%S") then
        return { success = true, metadata = { asr_error = false } }
    end

    local trimmed = trim(text)
    if #trimmed > max_transcript_bytes then
        log:warn("asr: transcript larger than the configured cap", {
            upload_id = upload_id,
            bytes = #trimmed,
            max_transcript_bytes = max_transcript_bytes,
        })
        return { success = true, metadata = { asr_error = "transcript_too_large" } }
    end
    local ok, persist_err = persist(upload_id, params.storage_id, trimmed, transcript_metadata(params), params.cancel_ref)
    if not ok then
        log:warn("asr: could not store the transcript", { upload_id = upload_id, error = tostring(persist_err) })
        return { success = true, metadata = { asr_error = "persist_failed" } }
    end

    log:info("asr transcribed audio", { upload_id = upload_id, bytes = #trimmed })
    return { success = true, metadata = { asr_bytes = #trimmed, asr_error = false, asr_truncated = truncated == true } }
end

local function process(params: any): any
    return run(params, { verify_upload = true })
end

return {
    process = process,
    run = run,
    is_transcribable = is_transcribable,
    is_safe_storage_path = is_safe_storage_path,
    persist_primary = persist_primary,
    MAX_BYTES_CAP = MAX_BYTES_CAP,
    MAX_TRANSCRIPT_BYTES_CAP = MAX_TRANSCRIPT_BYTES_CAP,
    MIN_CALL_TIMEOUT_MS = MIN_CALL_TIMEOUT_MS,
    MAX_CALL_TIMEOUT_MS = MAX_CALL_TIMEOUT_MS,
}

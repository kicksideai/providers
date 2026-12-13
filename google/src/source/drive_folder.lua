-- SPDX-License-Identifier: MPL-2.0
local ctx = require("ctx")
local drive = require("drive")
local transport = require("transport")
local google_types = require("types")
local hash = require("hash")
local tree = require("tree")

local M = {}

local FOLDER = "application/vnd.google-apps.folder"
local DRIVE_SCOPE = "https://www.googleapis.com/auth/drive"
local FILE_FIELDS = "id,name,version,modifiedTime,mimeType,size,webViewLink,parents,driveId,trashed"
local FOLDER_FIELDS = "id,mimeType,driveId,trashed,capabilities(canListChildren)"
local MAX_ITEMS = 100
local MAX_EXPORT_BYTES = 10 * 1024 * 1024
local MAX_DOWNLOAD_BYTES = 50 * 1024 * 1024
local NATIVE_PREFIX = "application/vnd.google-apps."
local EXPORTS = {
    [NATIVE_PREFIX .. "document"] = {mime = "text/plain", extension = ".txt"},
    [NATIVE_PREFIX .. "spreadsheet"] = {
        mime = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", extension = ".xlsx",
    },
    [NATIVE_PREFIX .. "presentation"] = {
        mime = "application/vnd.openxmlformats-officedocument.presentationml.presentation", extension = ".pptx",
    },
    [NATIVE_PREFIX .. "drawing"] = {mime = "application/pdf", extension = ".pdf"},
}

type Map = { [string]: any }
type JsonMap = { [string]: unknown }
type FolderPage = { files: { unknown }, nextPageToken: string? }
type Connection = google_types.Connection
type Result = google_types.Result
type Connect = (string?) -> (Connection?, error?)
type DriveAPI = {
    get_file: (Connection, string, string?) -> (Result?, error?),
    list_files: (Connection, string?, number?, string?, string?, string?) -> (Result?, error?),
    list_shared_drives: (Connection, number, string?) -> (Result?, error?),
    start_changes: (Connection, string?) -> (Result?, error?),
    list_changes: (Connection, string?, string, number, string, boolean?) -> (Result?, error?),
    export_file: (Connection, string, string, number?) -> (Result?, error?),
    read_file: (Connection, string, string?, number?) -> (Result?, error?),
}
type Dependencies = { drive: DriveAPI, connect: Connect }
type FileChange = { id: string, file: JsonMap?, removed: boolean }
type ResolvedItem = { id: string, kind: "folder" | "file", name: string, source_url: string }

local function nonempty(value: unknown): string?
    if type(value) == "string" and value ~= "" then return value end
    return nil
end

local function drive_id(value: unknown): string?
    local id = nonempty(value)
    if id and #id <= 256 and id:match("^[%w_-]+$") then return id end
    return nil
end

-- Links are intentionally parsed here, next to the Google API boundary.  The
-- UI is a convenience; callers must not be able to turn an arbitrary URL into
-- a persisted source link or use the provider as an open URL fetcher.
local function linked_id(value: unknown): (string?, string?)
    if type(value) ~= "string" then return nil, "Paste a Google Drive folder or file link" end
    local input = nonempty(value:match("^%s*(.-)%s*$")) or value
    local id = drive_id(input)
    if id then return id, nil end
    id = drive_id(input:match("^https://drive%.google%.com/file/d/([%w_-]+)")
        or input:match("^https://drive%.google%.com/drive/folders/([%w_-]+)")
        or input:match("^https://drive%.google%.com/drive/u/%d+/folders/([%w_-]+)")
        or input:match("^https://docs%.google%.com/document/d/([%w_-]+)")
        or input:match("^https://docs%.google%.com/spreadsheets/d/([%w_-]+)")
        or input:match("^https://docs%.google%.com/presentation/d/([%w_-]+)")
        or input:match("^https://drive%.google%.com/open%?id=([%w_-]+)")
        or input:match("^https://drive%.google%.com/open%?[^#]-&id=([%w_-]+)"))
    if id then return id, nil end
    return nil, "Paste a Google Drive folder or file link, or its Drive ID"
end

local function source_url(file: JsonMap, id: string): string
    local url = nonempty(file.webViewLink)
    if url and (url:match("^https://drive%.google%.com/") or url:match("^https://docs%.google%.com/")) then return url end
    return "https://drive.google.com/open?id=" .. id
end

local function valid_version(value: unknown): string?
    local version = nonempty(value)
    if version and #version <= 20 and version:match("^%d+$") then return version end
    return nil
end

local function failure(kind: string, code: string, message: string, retryable: boolean): error
    return errors.new({kind = kind, message = message, retryable = retryable, details = {code = code}})
end

local function answer(result: Result?, err: error?, operation: string): (Map?, error?)
    if err then return nil, err end
    if type(result) == "table" and result.success == true and type(result.data) == "table" then return result.data, nil end
    local raw: Result = type(result) == "table" and result or {success = false}
    if type(raw.kind) == "string" and type(raw.details) == "table" then
        return nil, errors.new({kind = raw.kind, message = raw.message or operation,
            retryable = raw.retryable, details = raw.details})
    end
    local code = tonumber(raw.status_code)
    if code == 429 or raw.error_kind == "rate_limited" then
        return nil, errors.new({kind = errors.RATE_LIMITED, retryable = true, message = operation .. ": Google Drive rate limited",
            details = {code = "rate_limited", retry_after_ms = raw.retry_after_ms}})
    end
    if code == 401 or code == 403 then
        return nil, failure(errors.PERMISSION_DENIED, "google_drive_access_denied", operation .. ": Google Drive access denied", false)
    end
    if code == 404 then
        return nil, failure(errors.NOT_FOUND, "google_drive_not_found", operation .. ": Google Drive item is unavailable", false)
    end
    if code == 410 then
        return nil, failure(errors.INVALID, "google_drive_cursor_expired", operation .. ": Drive cursor expired. Resync the automation.", false)
    end
    return nil, failure(errors.UNAVAILABLE, "google_drive_provider_error", operation .. ": Google Drive returned no valid result", true)
end

local function open_drive(connection: string?, connect: Connect): (Connection?, error?, string?)
    local conn, conn_err = connect(connection)
    if conn_err then return nil, conn_err end
    if not conn or not conn.get_info then
        return nil, failure(errors.PERMISSION_DENIED, "google_drive_connection", "Google connection is unavailable", false)
    end
    -- Verify the OAuth provider before using the token against a Google host.
    local info, info_err = (conn :: {get_info: (unknown?) -> (unknown?, error?)}):get_info({})
    if info_err then return nil, info_err end
    local metadata = type(info) == "table" and info :: JsonMap or {}
    if metadata.provider ~= "google" then
        return nil, failure(errors.INVALID, "google_drive_connection", "Select a Google OAuth connection", false)
    end
    local readable = false
    for scope in tostring(metadata.scopes_granted or ""):gmatch("%S+") do
        if scope == DRIVE_SCOPE or scope == DRIVE_SCOPE .. ".readonly" then readable = true; break end
    end
    if not readable then
        return nil, failure(errors.PERMISSION_DENIED, "google_drive_scope", "Grant View Google Drive to this connection", false)
    end
    local id = connection or nonempty(conn.component_id) or nonempty(metadata.component_id)
    if not id then
        return nil, failure(errors.INTERNAL, "google_drive_connection", "Google connection identity is unavailable", false)
    end
    return conn, nil, id
end

local function read_folder(api: DriveAPI, conn: Connection, folder: string, fields: string, root_alias: boolean?): (Map?, error?)
    local result, request_err = api.get_file(conn, folder, fields)
    local meta, meta_err = answer(result, request_err, "Read selected folder")
    if meta_err or not meta then return nil, meta_err end
    if not drive_id(meta.id) or (not root_alias and meta.id ~= folder) or meta.mimeType ~= FOLDER or meta.trashed == true then
        return nil, failure(errors.INVALID, "google_drive_folder", "The selected ID must name a live Drive folder", false)
    end
    if type(meta.capabilities) ~= "table" or meta.capabilities.canListChildren ~= true then
        return nil, failure(errors.PERMISSION_DENIED, "google_drive_folder", "The selected connection cannot list the folder", false)
    end
    if meta.driveId ~= nil and not drive_id(meta.driveId) then
        return nil, failure(errors.UNAVAILABLE, "google_drive_folder", "Drive returned an invalid shared drive ID", true)
    end
    return meta, nil
end

local function read_file(api: DriveAPI, conn: Connection, id: string): (JsonMap?, error?)
    local result, request_err = api.get_file(conn, id, FILE_FIELDS)
    local file, read_err = answer(result, request_err, "Read selected Drive file")
    if read_err or not file then return nil, read_err end
    if file.id ~= id or file.trashed == true then
        return nil, failure(errors.NOT_FOUND, "google_drive_file_removed", "The selected Drive file is unavailable", false)
    end
    if not nonempty(file.mimeType) or file.mimeType == FOLDER then
        return nil, failure(errors.INVALID, "google_drive_file", "The selected ID must name a live Drive file", false)
    end
    if not nonempty(file.name) or not valid_version(file.version) then
        return nil, failure(errors.UNAVAILABLE, "google_drive_file_metadata", "Drive returned incomplete file metadata", true)
    end
    if file.driveId ~= nil and not drive_id(file.driveId) then
        return nil, failure(errors.UNAVAILABLE, "google_drive_file", "Drive returned an invalid shared drive ID", true)
    end
    return file, nil
end

local function selected(req: Map, api: DriveAPI, connect: Connect): (Connection?, Map?, error?)
    local config = type(req.config) == "table" and req.config :: JsonMap or {}
    local configured = nonempty(config.connection_id)
    local kind, folder, file
    if config.drive_selection ~= nil then
        local choice = config.drive_selection
        if type(choice) == "table" then
            kind = choice.kind
            if kind == "folder" then folder = drive_id(choice.id) end
            if kind == "file" then file = drive_id(choice.id) end
        end
    else
        -- Read the raw IDs and prefixed values stored by earlier pickers.
        local value = nonempty(config.folder_id)
        local id
        if value then kind, id = value:match("^(%a+):(.*)$") end
        folder = kind == "folder" and drive_id(id) or drive_id(value)
        file = kind == "file" and drive_id(id) or (not kind and drive_id(config.file_id) or nil)
    end
    local bound = req.component_id or ctx.get("component_id")
    if (folder and file) or (not folder and not file) or (bound ~= nil and configured ~= nil and bound ~= configured) then
        return nil, nil, failure(errors.INVALID, "google_drive_config",
            "Select a Google connection and exactly one Drive folder or file", false)
    end
    local conn, conn_err, connection = open_drive(configured or bound, connect)
    if conn_err or not conn then return nil, nil, conn_err end
    if file then
        local direct, direct_err = read_file(api, conn, file)
        if direct_err or not direct then return nil, nil, direct_err end
        local requested = not kind and nonempty(config.source_url) or nil
        if requested and not (requested:match("^https://drive%.google%.com/") or requested:match("^https://docs%.google%.com/")) then
            requested = nil
        end
        local selection: Map = {connection_id = connection, file_id = file, drive_id = direct.driveId or "",
            source_url = requested or source_url(direct, file), file = direct}
        local cursor = req.cursor
        if type(cursor) == "table" and (cursor.connection_id ~= connection or cursor.file_id ~= file
                or cursor.folder_id ~= nil or cursor.drive_id ~= selection.drive_id) then
            return nil, nil, failure(errors.INVALID, "google_drive_cursor_scope",
                "The cursor belongs to another connection or file. Resync the automation.", false)
        end
        return conn, selection, nil
    end
    local meta, meta_err = read_folder(api, conn, folder :: string, FOLDER_FIELDS)
    if meta_err or not meta then return nil, nil, meta_err end
    local selection: Map = {connection_id = connection, folder_id = folder, drive_id = meta.driveId or ""}
    local cursor = req.cursor
    if type(cursor) == "table" and (cursor.connection_id ~= connection or cursor.folder_id ~= folder or cursor.file_id ~= nil
            or cursor.drive_id ~= selection.drive_id) then
        return nil, nil, failure(errors.INVALID, "google_drive_cursor_scope",
            "The cursor belongs to another connection or folder. Resync the automation.", false)
    end
    return conn, selection, nil
end

local function position(selection: Map, phase: string, page_token: string?, change_token: string?): Map
    return {connection_id = selection.connection_id, folder_id = selection.folder_id, file_id = selection.file_id, drive_id = selection.drive_id,
        phase = phase, page_token = page_token, change_token = change_token}
end

local function list_folder(api: DriveAPI, conn: Connection, selection: Map, token: string?, limit: number): (FolderPage?, error?)
    local query = "'" .. selection.folder_id .. "' in parents and mimeType != '" .. FOLDER .. "'"
    local corpus = nonempty(selection.drive_id) or ""
    local result, request_err = api.list_files(conn, query, limit, token, FILE_FIELDS, corpus)
    local status = type(result) == "table" and tonumber(result.status_code) or nil
    if token and not request_err and (status == 400 or status == 410) then
        -- Drive rejects expired listing tokens. Restart once from the first page.
        result, request_err = api.list_files(conn, query, limit, nil, FILE_FIELDS, corpus)
    end
    local page, err = answer(result, request_err, "List selected folder")
    if err or not page then return nil, err end
    local files: unknown = page.files
    if page.incompleteSearch == true or type(files) ~= "table" or #files > limit then
        return nil, failure(errors.UNAVAILABLE, "google_drive_incomplete_listing",
            "Drive did not return a complete folder page", true)
    end
    local next_token = nonempty(page.nextPageToken)
    if page.nextPageToken ~= nil and not next_token then
        return nil, failure(errors.UNAVAILABLE, "google_drive_incomplete_listing", "Drive returned an invalid folder page token", true)
    end
    return {files = files :: { unknown }, nextPageToken = next_token}, nil
end

local function page_limit(value: any): integer
    return math.floor(math.max(1, math.min(MAX_ITEMS, tonumber(value) or MAX_ITEMS)))
end

local function same_folder(file: JsonMap, selection: Map): boolean
    if file.trashed == true or (file.driveId or "") ~= selection.drive_id or type(file.parents) ~= "table" then return false end
    for _, id in ipairs(file.parents) do if id == selection.folder_id then return true end end
    return false
end

function M.browse(input: any, deps: Dependencies?): (Map?, error?)
    local request: Map = type(input) == "table" and input or {}
    local action = request.action
    local configured = nonempty(request.connection_id)
    local bound = ctx.get("component_id")
    if (bound ~= nil and configured ~= nil and bound ~= configured)
        or (action ~= "list_folders" and action ~= "list_shared_drives") then
        return nil, failure(errors.INVALID, "google_drive_browse", "Invalid Drive connection or listing action", false)
    end
    local requested_connection = configured or bound
    local shared = (request.drive_id == nil or request.drive_id == "") and "" or drive_id(request.drive_id)
    local parent = drive_id(request.parent_id)
    if shared == nil or (request.parent_id ~= nil and not parent)
        or (action == "list_shared_drives" and (shared ~= "" or parent ~= nil)) then
        return nil, failure(errors.INVALID, "google_drive_browse", "Invalid Drive listing location", false)
    end
    local cursor = request.cursor
    local page_token: string?
    if cursor ~= nil then
        if type(cursor) ~= "table" or cursor.action ~= action
            or (requested_connection ~= nil and cursor.connection_id ~= requested_connection)
            or cursor.drive_id ~= shared or not nonempty(cursor.page_token) or #cursor.page_token > 4096
            or (action == "list_shared_drives" and cursor.parent_id ~= nil) then
            return nil, failure(errors.INVALID, "google_drive_cursor_scope", "The page belongs to another Drive listing", false)
        end
        page_token = nonempty(cursor.page_token)
    end

    local api = deps and deps.drive or drive
    local conn, conn_err, connection = open_drive(requested_connection, deps and deps.connect or transport.connect)
    if conn_err or not conn then return nil, conn_err end
    if cursor and cursor.connection_id ~= connection then
        return nil, failure(errors.INVALID, "google_drive_cursor_scope", "The page belongs to another Drive listing", false)
    end
    local limit = page_limit(request.limit)
    local page, read_err, parent_ref
    if action == "list_folders" then
        local id = parent or (shared ~= "" and shared or "root")
        local folder, folder_err = read_folder(api, conn, id, FOLDER_FIELDS .. ",name", id == "root" and shared == "")
        if folder_err or not folder then return nil, folder_err end
        if (folder.driveId or "") ~= shared or (cursor and cursor.parent_id ~= folder.id) then
            return nil, failure(errors.INVALID, "google_drive_cursor_scope", "The folder belongs to another Drive listing", false)
        end
        if not nonempty(folder.name) then
            return nil, failure(errors.UNAVAILABLE, "google_drive_folder", "Drive returned an unnamed folder", true)
        end
        parent_ref = {id = folder.id, name = folder.name, drive_id = shared}
        local query = "'" .. folder.id .. "' in parents and mimeType = '" .. FOLDER .. "'"
        local result, err = api.list_files(conn, query, limit, page_token, FOLDER_FIELDS .. ",name,parents", shared)
        page, read_err = answer(result, err, "List Drive folders")
    else
        local result, err = api.list_shared_drives(conn, limit, page_token)
        page, read_err = answer(result, err, "List shared drives")
    end
    if read_err or not page then return nil, read_err end
    local rows = page[action == "list_folders" and "files" or "drives"]
    if rows == nil then rows = {} end
    local next_token = page.nextPageToken
    local invalid_page = failure(errors.UNAVAILABLE, "google_drive_incomplete_listing", "Drive returned an incomplete discovery page", true)
    if page.incompleteSearch == true or type(rows) ~= "table" or #rows > limit
        or (next_token ~= nil and (not nonempty(next_token) or #next_token > 4096)) then
        return nil, invalid_page
    end
    local items: { Map } = {}
    local selection: Map = {folder_id = parent_ref and parent_ref.id, drive_id = shared}
    for _, row in ipairs(rows) do
        if type(row) ~= "table" or not drive_id(row.id) or not nonempty(row.name) then return nil, invalid_page end
        if not parent_ref then
            items[#items + 1] = {id = row.id, name = row.name}
        elseif row.mimeType ~= FOLDER or not same_folder(row, selection) then
            return nil, invalid_page
        elseif type(row.capabilities) == "table" and row.capabilities.canListChildren == true then
            items[#items + 1] = {id = row.id, name = row.name, drive_id = shared}
        end
    end
    local next_cursor = next_token and {connection_id = connection, action = action, drive_id = shared,
        parent_id = selection.folder_id, page_token = next_token} or nil
    return {items = items, parent = parent_ref, next_cursor = next_cursor}, nil
end

-- Resolve before an automation is installed. This is deliberately one
-- metadata read, not a Drive listing, so linking a single document remains
-- bounded even for large shared drives and "Shared with me" files.
function M.resolve(input: unknown, deps: Dependencies?): (ResolvedItem?, error?)
    local request = type(input) == "table" and input :: JsonMap or {}
    local connection = nonempty(request.connection_id)
    local bound = ctx.get("component_id")
    local id, locator_err = linked_id(request.value)
    if bound ~= nil and connection ~= nil and bound ~= connection then
        return nil, failure(errors.INVALID, "google_drive_resolve", "Invalid Google connection", false)
    end
    if not id then return nil, failure(errors.INVALID, "google_drive_link", locator_err or "Invalid Google Drive link", false) end
    local api = deps and deps.drive or drive
    local conn, conn_err = open_drive(connection or bound, deps and deps.connect or transport.connect)
    if conn_err or not conn then return nil, conn_err end
    local result, request_err = api.get_file(conn, id, FILE_FIELDS .. ",capabilities(canListChildren)")
    local item, read_err = answer(result, request_err, "Read selected Drive item")
    if read_err or not item then return nil, read_err end
    local name = nonempty(item.name)
    if item.id ~= id or item.trashed == true or not name then
        return nil, failure(errors.NOT_FOUND, "google_drive_link", "The selected Drive item is unavailable", false)
    end
    if item.mimeType == FOLDER then
        if type(item.capabilities) ~= "table" or item.capabilities.canListChildren ~= true then
            return nil, failure(errors.PERMISSION_DENIED, "google_drive_folder",
                "The selected connection cannot list the folder", false)
        end
        return {id = id, kind = "folder", name = name, source_url = source_url(item, id)}, nil
    end
    if not valid_version(item.version) then
        return nil, failure(errors.UNAVAILABLE, "google_drive_file_metadata", "Drive returned incomplete file metadata", true)
    end
    return {id = id, kind = "file", name = name, source_url = source_url(item, id)}, nil
end

local function item_key(id: string): string
    return "google:drive:" .. id
end

local function item_from(selection: Map, file: JsonMap, path: {string}?): (Map?, error?)
    local id = drive_id(file.id)
    local version = valid_version(file.version)
    if not id or not version then
        return nil, failure(errors.UNAVAILABLE, "google_drive_file_metadata", "Drive returned incomplete file metadata", true)
    end

    local key = item_key(id)
    local ordered_version = string.rep("0", 20 - #version) .. version
    local url = selection.source_url or source_url(file, id)
    local ref: Map = {file_id = id, version = version, drive_id = selection.drive_id, source_url = url}
    if selection.folder_id then ref.folder_id = selection.folder_id end
    local dedup_key = key .. ":" .. ordered_version
    if path then
        local name = nonempty(file.name)
        if not name then
            return nil, failure(errors.UNAVAILABLE, "google_drive_file_metadata", "Drive returned an unnamed file", true)
        end
        local directory = table.concat(path, "/")
        local digest, digest_err = hash.sha256(directory)
        if digest_err or not digest then return nil, digest_err end
        dedup_key = dedup_key .. ":path:" .. tostring(digest)
        ref.include_subfolders = true
        ref.relative_path = (directory ~= "" and directory .. "/" or "") .. name
    end
    return { item_key = key, dedup_key = dedup_key, source_version = ordered_version,
        occurred_at = nonempty(file.modifiedTime), op = "upsert",
        payload = {source_version = version, source_url = url, attachment = {
            source = "google", component_id = selection.connection_id,
            ref = ref,
        }} }, nil
end

local function read_items(selection: Map, rows: { unknown }): ({ Map }?, error?)
    local latest: { [string]: integer } = {}
    local files: { {id: string, metadata: JsonMap} } = {}
    for index, row in ipairs(rows) do
        local file = type(row) == "table" and row :: JsonMap or nil
        local id = file and drive_id(file.id)
        if not file or not id then
            return nil, failure(errors.UNAVAILABLE, "google_drive_file_metadata", "Drive returned a file without a valid ID", true)
        end
        latest[id] = index
        files[index] = {id = id, metadata = file}
    end
    local items: { Map } = {}
    for index, listed in ipairs(files) do
        local file = listed.metadata
        if latest[listed.id] == index and file.mimeType ~= FOLDER and same_folder(file, selection) then
            local item, err = item_from(selection, file)
            if err or not item then return nil, err end
            items[#items + 1] = item
        end
    end
    return items, nil
end

local function validated_changes(changes: {unknown}): ({FileChange}?, error?)
    local latest: { [string]: integer } = {}
    local files: {FileChange} = {}
    for _, row in ipairs(changes) do
        if type(row) ~= "table" then
            return nil, failure(errors.UNAVAILABLE, "google_drive_cursor", "Drive returned an invalid change", true)
        end
        local change = row :: JsonMap
        if change.changeType ~= nil and change.changeType ~= "file" and change.changeType ~= "drive" then
            return nil, failure(errors.UNAVAILABLE, "google_drive_cursor", "Drive returned an unknown change type", true)
        end
        if change.changeType ~= "drive" then
            local id = drive_id(change.fileId)
            if not id then
                return nil, failure(errors.UNAVAILABLE, "google_drive_cursor", "Drive returned a change without a valid file ID", true)
            end
            local file = type(change.file) == "table" and change.file :: JsonMap or nil
            if change.file ~= nil and (not file or file.id ~= id) then
                return nil, failure(errors.UNAVAILABLE, "google_drive_cursor", "Drive returned inconsistent change metadata", true)
            end
            if file == nil and change.removed ~= true then
                return nil, failure(errors.UNAVAILABLE, "google_drive_cursor", "Drive returned an incomplete file change", true)
            end
            latest[id] = #files + 1
            files[#files + 1] = {id = id, file = file, removed = change.removed == true}
        end
    end
    local latest_files: {FileChange} = {}
    for index, change in ipairs(files) do
        if latest[change.id] == index then latest_files[#latest_files + 1] = change end
    end
    return latest_files, nil
end

-- Changes cover the whole Drive, so delete candidates may name files this
-- sync never imported. Data Sync only deletes destinations receipted under
-- its own automation and source; unknown item keys are skipped.
local function change_items(selection: Map, changes: {unknown}, token: string, propagate_removals: boolean): ({Map}?, error?)
    local files, err = validated_changes(changes)
    if err or not files then return nil, err end
    local items: { Map } = {}
    for _, change in ipairs(files) do
        local id = change.id
        local file = change.file
        local removed = change.removed
        if file and file.trashed == true then removed = true end
        if file and file.mimeType ~= FOLDER and type(file.parents) == "table"
            and not same_folder(file, selection) then removed = true end
        if removed and propagate_removals then
            -- A page token and file ID give retries a stable identity while
            -- later removals of a restored file remain distinct.
            local digest, digest_err = hash.sha256(token .. "\0" .. id)
            if digest_err then return nil, digest_err end
            if not digest then
                return nil, failure(errors.UNAVAILABLE, "google_drive_cursor", "Could not identify the Drive change", true)
            end
            items[#items + 1] = {item_key = item_key(id), dedup_key = "drive-change:" .. tostring(digest),
                op = "delete", payload = {}}
        elseif not removed and file and file.mimeType ~= FOLDER and same_folder(file, selection) then
            local item, item_err = item_from(selection, file)
            if item_err or not item then return nil, item_err end
            items[#items + 1] = item
        end
    end
    return items, nil
end

local function change_position(api: DriveAPI, conn: Connection, shared_drive: string?): (string?, error?)
    local result, request_err = api.start_changes(conn, shared_drive)
    local start, err = answer(result, request_err, "Capture Drive changes position")
    if err or not start then return nil, err end
    local token = nonempty(start.startPageToken)
    if not token then
        return nil, failure(errors.UNAVAILABLE, "google_drive_cursor", "Drive returned no changes position", true)
    end
    return token, nil
end

local function within_tree(api: DriveAPI, conn: Connection, selection: Map, file: JsonMap): (boolean?, error?, {string}?)
    if file.trashed == true or (file.driveId or "") ~= selection.drive_id then return false, nil end
    local node = file
    local seen: {[string]: boolean} = {}
    local reverse_path: {string} = {}
    for _ = 1, 128 do
        -- An omitted or ambiguous parent list does not prove that an item left
        -- the tree; reconciliation handles it after a complete key listing.
        if type(node.parents) ~= "table" or #node.parents ~= 1 then return nil, nil end
        local parent = drive_id(node.parents[1])
        if not parent or seen[parent] then return nil, nil end
        if parent == selection.folder_id then
            local path: {string} = {}
            for index = #reverse_path, 1, -1 do path[#path + 1] = reverse_path[index] end
            return true, nil, path
        end
        seen[parent] = true
        local result, request_err = api.get_file(conn, parent, FILE_FIELDS)
        local status = type(result) == "table" and tonumber(result.status_code) or nil
        if not request_err and (status == 403 or status == 404) then return nil, nil end
        local folder, read_err = answer(result, request_err, "Read Drive ancestor")
        if read_err or not folder then return nil, read_err end
        if folder.id ~= parent or folder.mimeType ~= FOLDER then
            return nil, failure(errors.UNAVAILABLE, "google_drive_incomplete_listing", "Drive returned inconsistent ancestor metadata", true)
        end
        if folder.trashed == true or (folder.driveId or "") ~= selection.drive_id then return false, nil end
        if type(folder.name) ~= "string" or folder.name == "" then
            return nil, failure(errors.UNAVAILABLE, "google_drive_incomplete_listing", "Drive returned an unnamed ancestor", true)
        end
        reverse_path[#reverse_path + 1] = folder.name
        node = folder
    end
    return nil, failure(errors.UNAVAILABLE, "google_drive_incomplete_listing", "Drive folder ancestry exceeds the limit", true)
end

-- Every recursive collection is a complete, paginated tree walk. It trades
-- extra Drive reads for safe discovery of whole subtrees moved into the root.
local function tree_page(api: DriveAPI, conn: Connection, selection: Map, walk: tree.State, limit: integer):
        (tree.State?, {tree.Row}?, error?)
    local current = walk.current
    if not current then
        return nil, nil, failure(errors.INVALID, "google_drive_cursor", "Invalid Drive tree cursor", false)
    end
    if current ~= selection.folder_id then
        local result, request_err = api.get_file(conn, current, FILE_FIELDS)
        if not request_err and type(result) == "table" and tonumber(result.status_code) == 404 then
            return nil, nil, failure(errors.UNAVAILABLE, "google_drive_tree_ancestry", "Drive could not verify a queued folder", true)
        end
        local folder, folder_err = answer(result, request_err, "Read Drive folder tree")
        if folder_err or not folder then return nil, nil, folder_err end
        if folder.id ~= current or folder.mimeType ~= FOLDER then
            return nil, nil, failure(errors.UNAVAILABLE, "google_drive_incomplete_listing", "Drive returned inconsistent folder metadata", true)
        end
        local member, member_err = within_tree(api, conn, selection, folder)
        if member_err then return nil, nil, member_err end
        if member == nil then
            return nil, nil, failure(errors.UNAVAILABLE, "google_drive_tree_ancestry", "Drive could not verify folder ancestry", true)
        end
        if not member then return tree.advance(walk, {}, nil) end
    end
    local query = "'" .. current .. "' in parents and trashed = false"
    local corpus = nonempty(selection.drive_id) or ""
    local result, request_err = api.list_files(conn, query, limit, walk.page_token, FILE_FIELDS, corpus)
    local page, page_err = answer(result, request_err, "List Drive folder tree")
    if page_err or not page then return nil, nil, page_err end
    local files: unknown = page.files
    local next_token = nonempty(page.nextPageToken)
    if page.incompleteSearch == true or type(files) ~= "table" or #files > limit
        or (page.nextPageToken ~= nil and (not next_token or next_token == walk.page_token)) then
        return nil, nil, failure(errors.UNAVAILABLE, "google_drive_incomplete_listing", "Drive returned an incomplete tree page", true)
    end
    local rows = files :: {unknown}
    for _, file in ipairs(rows) do
        if type(file) ~= "table" or ((file :: JsonMap).driveId or "") ~= selection.drive_id then
            return nil, nil, failure(errors.UNAVAILABLE, "google_drive_incomplete_listing", "Drive returned a file from another drive", true)
        end
    end
    return tree.advance(walk, rows, next_token)
end

local function tree_cursor(selection: Map, phase: string, walk: tree.State?, anchor: string?): Map
    return {connection_id = selection.connection_id, folder_id = selection.folder_id, drive_id = selection.drive_id,
        phase = phase, walk = walk, change_token = anchor, recursive = true}
end

local function restore_walk(value: unknown): (tree.State?, error?)
    local walk = tree.restore(value)
    if not walk then return nil, failure(errors.INVALID, "google_drive_cursor", "Invalid Drive tree cursor", false) end
    return walk, nil
end

local function recursive_pull(req: Map, api: DriveAPI, conn: Connection, selection: Map, root: string,
        walk: tree.State?): (Map?, error?)
    local cursor = type(req.cursor) == "table" and req.cursor :: JsonMap or nil
    if cursor and cursor.recursive ~= true then cursor = nil end
    if cursor and cursor.phase ~= "tree_listing" and cursor.phase ~= "tree_changes" then
        return nil, failure(errors.INVALID, "google_drive_cursor_scope", "Invalid Drive tree cursor. Resync the automation.", false)
    end
    local anchor = cursor and nonempty(cursor.change_token) or nil
    local phase = cursor and cursor.phase or "tree_listing"
    if not anchor then
        local err
        anchor, err = change_position(api, conn, nonempty(selection.drive_id))
        if err or not anchor then return nil, err end
    end
    if phase == "tree_listing" then
        local next_walk, rows, walk_err = tree_page(api, conn, selection, walk or tree.start(root), page_limit(req.limit))
        local walk_details = walk_err and walk_err:details() or nil
        if type(walk_details) == "table" and walk_details.code == "google_drive_tree_ancestry" then
            local latest, latest_err = change_position(api, conn, nonempty(selection.drive_id))
            if latest_err then return nil, latest_err end
            if latest ~= anchor then
                return {success = true, items = {}, has_more = true, retry_after_ms = 1000,
                    next_cursor = tree_cursor(selection, "tree_listing", tree.start(root), anchor)}, nil
            end
        end
        if walk_err or not next_walk or not rows then return nil, walk_err end
        local items: {Map} = {}
        for _, row in ipairs(rows) do
            local item, item_err = item_from(selection, row.file, row.path)
            if item_err or not item then return nil, item_err end
            items[#items + 1] = item
        end
        local more = next_walk.current ~= nil
        local next_cursor = tree_cursor(selection, more and "tree_listing" or "tree_changes", more and next_walk or nil, anchor)
        return {success = true, items = items, has_more = true,
            next_cursor = next_cursor,
            retry_after_ms = #items == 0 and 1000 or nil}, nil
    end
    local config = type(req.config) == "table" and req.config :: JsonMap or {}
    local limit = page_limit(req.limit)
    local propagate_removals = config.propagate_removals == true
    local result, request_err = api.list_changes(conn, nonempty(selection.drive_id), anchor, limit, FILE_FIELDS, propagate_removals)
    local page, page_err = answer(result, request_err, "Read Drive changes")
    if page_err or not page then return nil, page_err end
    local later = nonempty(page.nextPageToken)
    local next_token = later or nonempty(page.newStartPageToken)
    local raw_changes: unknown = page.changes
    if not next_token or later == anchor
        or (raw_changes ~= nil and (type(raw_changes) ~= "table" or #raw_changes > limit)) then
        return nil, failure(errors.UNAVAILABLE, "google_drive_cursor", "Drive returned an incomplete changes page", true)
    end
    local rows = type(raw_changes) == "table" and raw_changes :: {unknown} or {}
    local changes, change_err = validated_changes(rows)
    if change_err or not changes then return nil, change_err end
    local items: {Map} = {}
    local rebuild = cursor and cursor.rebuild == true or false
    for _, change in ipairs(changes) do
        local file, id = change.file, change.id
        if file and file.mimeType == FOLDER then
            if file.trashed ~= true then
                local member, member_err
                if id == root then member = true
                else member, member_err = within_tree(api, conn, selection, file) end
                if member_err then return nil, member_err end
                if member then rebuild = true end
            end
        else
            local member, member_err, names
            if file and not change.removed and file.trashed ~= true then
                member, member_err, names = within_tree(api, conn, selection, file)
                if member_err then return nil, member_err end
            end
            if member and file then
                local item, item_err = item_from(selection, file, names or {})
                if item_err or not item then return nil, item_err end
                items[#items + 1] = item
            elseif propagate_removals and (change.removed or (file and (file.trashed == true or member == false))) then
                local digest, digest_err = hash.sha256(anchor .. "\0" .. id)
                if digest_err or not digest then return nil, digest_err end
                items[#items + 1] = {item_key = item_key(id), dedup_key = "drive-change:" .. tostring(digest), op = "delete", payload = {}}
            end
        end
    end
    local start_rebuild = rebuild and later == nil
    local next_cursor = tree_cursor(selection, start_rebuild and "tree_listing" or "tree_changes",
        start_rebuild and tree.start(root) or nil, next_token)
    if rebuild and later ~= nil then next_cursor.rebuild = true end
    return {success = true, items = items, has_more = rebuild or later ~= nil,
        next_cursor = next_cursor,
        retry_after_ms = (rebuild or later ~= nil) and #items == 0 and 1000 or nil}, nil
end

-- Capture a change token before listing the folder so concurrent changes are
-- observable after the final listing page. Drive deltas are for an entire
-- drive; receipt-scoped deletes handle observed removals, and keys-only
-- reconciliation remains the fallback for changes without enough metadata.
function M.pull(req: Map, deps: Dependencies?): (Map?, error?)
    local config = type(req.config) == "table" and req.config :: JsonMap or {}
    local cursor = type(req.cursor) == "table" and req.cursor :: JsonMap or nil
    local walk: tree.State?
    if config.include_subfolders == true and cursor and cursor.recursive == true
        and cursor.phase == "tree_listing" and cursor.walk then
        local err
        walk, err = restore_walk(cursor.walk)
        if err then return nil, err end
    end
    local api = deps and deps.drive or drive
    local conn, selection, selection_err = selected(req, api, deps and deps.connect or transport.connect)
    if selection_err or not conn or not selection then return nil, selection_err end
    local direct = selection.file
    if type(direct) == "table" then
        if config.include_subfolders == true then return nil, failure(errors.INVALID, "google_drive_config", "A single file cannot include sub-folders", false) end
        if cursor then
            return nil, failure(errors.INVALID, "google_drive_cursor", "Single-file Drive sources do not use a cursor. Resync the automation.", false)
        end
        local item, item_err = item_from(selection, direct :: JsonMap)
        if item_err or not item then return nil, item_err end
        return {success = true, items = {item}, has_more = false}, nil
    end
    if config.include_subfolders == true then
        local root = drive_id(selection.folder_id)
        if not root then return nil, failure(errors.INVALID, "google_drive_config", "Select a Drive folder", false) end
        return recursive_pull(req, api, conn, selection, root, walk)
    end
    if cursor and cursor.recursive == true then cursor = nil end
    local shared_drive = nonempty(selection.drive_id)
    local limit = page_limit(req.limit)
    local change_token = cursor and nonempty(cursor.change_token) or nil
    local page_token = cursor and nonempty(cursor.page_token) or nil
    if cursor and (not change_token or (cursor.phase ~= "listing" and cursor.phase ~= "changes")
            or (cursor.phase == "listing" and not page_token)) then
        return nil, failure(errors.INVALID, "google_drive_cursor", "Invalid Drive cursor. Resync the automation.", false)
    end
    if not cursor then
        local err
        change_token, err = change_position(api, conn, shared_drive)
        if err then return nil, err end
    end

    local next_cursor: Map
    local items: { Map }?
    local has_more: boolean
    if not cursor or cursor.phase == "listing" then
        local page, err = list_folder(api, conn, selection, page_token, limit)
        if err or not page then return nil, err end
        local later = nonempty(page.nextPageToken)
        next_cursor = position(selection, later and "listing" or "changes", later, change_token)
        items, err = read_items(selection, page.files)
        if err or not items then return nil, err end
        has_more = true
    else
        if not change_token then
            return nil, failure(errors.INVALID, "google_drive_cursor", "Invalid Drive cursor. Resync the automation.", false)
        end
        local propagate_removals = config.propagate_removals == true
        local result, request_err = api.list_changes(conn, shared_drive, change_token, limit, FILE_FIELDS, propagate_removals)
        local page, err = answer(result, request_err, "Read Drive changes")
        if err or not page then return nil, err end
        local later = nonempty(page.nextPageToken)
        local next_change = later or nonempty(page.newStartPageToken)
        local changes: unknown = page.changes
        if not next_change or (changes ~= nil and (type(changes) ~= "table" or #changes > limit)) then
            return nil, failure(errors.UNAVAILABLE, "google_drive_cursor", "Drive returned an incomplete changes page", true)
        end
        local change_err
        local rows = type(changes) == "table" and changes :: { unknown } or {}
        items, change_err = change_items(selection, rows, change_token, propagate_removals)
        if change_err or not items then return nil, change_err end
        next_cursor = position(selection, "changes", nil, next_change)
        has_more = later ~= nil
    end
    return {success = true, items = items, next_cursor = next_cursor, has_more = has_more,
        retry_after_ms = has_more and #items == 0 and 1000 or nil}, nil
end

function M.pull_keys(req: Map, deps: Dependencies?): (Map?, error?)
    local config = type(req.config) == "table" and req.config :: JsonMap or {}
    local cursor = type(req.cursor) == "table" and req.cursor :: JsonMap or nil
    local walk: tree.State?
    if config.include_subfolders == true and cursor and cursor.recursive == true
        and cursor.phase == "tree_keys" and nonempty(cursor.change_token) then
        local err
        walk, err = restore_walk(cursor.walk)
        if err then return nil, err end
    end
    local api = deps and deps.drive or drive
    local conn, selection, selection_err = selected(req, api, deps and deps.connect or transport.connect)
    if selection_err or not conn or not selection then return nil, selection_err end
    local direct_id = drive_id(selection.file_id)
    if direct_id then
        if config.include_subfolders == true then
            return nil, failure(errors.INVALID, "google_drive_config", "A single file cannot include sub-folders", false)
        end
        if req.cursor ~= nil then
            return nil, failure(errors.INVALID, "google_drive_cursor", "Single-file Drive sources do not use a cursor. Resync the automation.", false)
        end
        return {success = true, keys = {item_key(direct_id)}, has_more = false}, nil
    end
    if config.include_subfolders == true then
        local root = drive_id(selection.folder_id)
        if not root then return nil, failure(errors.INVALID, "google_drive_config", "Select a Drive folder", false) end
        if cursor and cursor.recursive ~= true then cursor = nil end
        if cursor and cursor.phase ~= "tree_keys" and cursor.phase ~= "tree_restart" then
            return nil, failure(errors.INVALID, "google_drive_cursor", "Invalid Drive tree reconciliation cursor", false)
        end
        local anchor = cursor and cursor.phase == "tree_keys" and nonempty(cursor.change_token) or nil
        if not anchor then
            local err
            anchor, err = change_position(api, conn, nonempty(selection.drive_id))
            if err or not anchor then return nil, err end
            walk = tree.start(root)
        end
        if not walk then return nil, failure(errors.INVALID, "google_drive_cursor", "Invalid Drive tree cursor", false) end
        local next_walk, rows, walk_err = tree_page(api, conn, selection, walk, page_limit(req.limit))
        local walk_details = walk_err and walk_err:details() or nil
        if type(walk_details) == "table" and walk_details.code == "google_drive_tree_ancestry" then
            local latest, latest_err = change_position(api, conn, nonempty(selection.drive_id))
            if latest_err then return nil, latest_err end
            if latest ~= anchor then
                return {success = true, keys = {}, has_more = true, retry_after_ms = 1000,
                    next_cursor = tree_cursor(selection, "tree_restart")}, nil
            end
        end
        if walk_err or not next_walk or not rows then return nil, walk_err end
        local keys: {string} = {}
        for _, row in ipairs(rows) do keys[#keys + 1] = item_key(row.id) end
        local more = next_walk.current ~= nil
        if not more then
            local latest, change_err = change_position(api, conn, nonempty(selection.drive_id))
            if change_err then return nil, change_err end
            if latest ~= anchor then
                return {success = true, keys = {}, has_more = true, retry_after_ms = 60000,
                    next_cursor = tree_cursor(selection, "tree_restart")}, nil
            end
        end
        return {success = true, keys = keys, has_more = more,
            next_cursor = tree_cursor(selection, "tree_keys", more and next_walk or nil, anchor)}, nil

    end
    if cursor and cursor.recursive == true then cursor = nil end
    local token = cursor and nonempty(cursor.page_token) or nil
    local anchor = cursor and nonempty(cursor.change_token) or nil
    if cursor and cursor.phase ~= "keys_restart" and (cursor.phase ~= "keys" or not token or not anchor) then
        return nil, failure(errors.INVALID, "google_drive_cursor", "Invalid Drive reconciliation cursor. Resync the automation.", false)
    end
    if not anchor then
        local err
        anchor, err = change_position(api, conn, nonempty(selection.drive_id))
        if err then return nil, err end
    end
    local page, err = list_folder(api, conn, selection, token, page_limit(req.limit))
    if err or not page then return nil, err end
    local keys: { string } = {}
    for _, file in ipairs(page.files) do
        local id = type(file) == "table" and drive_id(file.id) or nil
        if not id or not same_folder(file, selection) then
            return nil, failure(errors.UNAVAILABLE, "google_drive_incomplete_listing",
                "Drive could not verify the folder membership of a listed file", true)
        end
        keys[#keys + 1] = item_key(id)
    end
    local later = nonempty(page.nextPageToken)
    if not later then
        local latest, change_err = change_position(api, conn, nonempty(selection.drive_id))
        if change_err then return nil, change_err end
        -- A changed corpus can perturb the paginated listing. Restart within
        -- the same reconciliation pass, preserving its conservative marks.
        -- Only a full listing under one token may begin the receipt sweep.
        if anchor ~= latest then
            return {success = true, keys = {}, next_cursor = position(selection, "keys_restart"),
                has_more = true, retry_after_ms = 60000}, nil
        end
    end
    return {success = true, keys = keys, next_cursor = position(selection, "keys", later, anchor), has_more = later ~= nil}, nil
end

local function current_file(req: Map, api: DriveAPI, connect: Connect): (Connection?, Map?, error?)
    local ref = type(req.ref) == "table" and req.ref or {}
    local id = drive_id(ref.file_id)
    local version = valid_version(ref.version)
    if not id or not version then
        return nil, nil, failure(errors.INVALID, "google_drive_reference", "Invalid Drive file reference", false)
    end
    local folder = drive_id(ref.folder_id)
    local conn, selected_folder, folder_err
    if folder then
        conn, selected_folder, folder_err = selected({
            component_id = req.component_id, config = {connection_id = req.component_id, folder_id = folder},
        }, api, connect)
        if folder_err or not selected_folder then return nil, nil, folder_err end
        if ref.drive_id ~= selected_folder.drive_id then
            return nil, nil, failure(errors.NOT_FOUND, "google_drive_folder_moved", "The Drive folder changed drives", false)
        end
    else
        local component_id = req.component_id
        if component_id ~= nil and type(component_id) ~= "string" then
            return nil, nil, failure(errors.INVALID, "google_drive_reference", "Invalid Drive connection reference", false)
        end
        conn, folder_err = open_drive(component_id, connect)
        if folder_err or not conn then return nil, nil, folder_err end
    end
    if not conn then return nil, nil, folder_err end
    local result, get_err = api.get_file(conn, id, FILE_FIELDS)
    local file, read_err = answer(result, get_err, "Read Drive file " .. id)
    if read_err or not file then return nil, nil, read_err end
    if file.id ~= id or not nonempty(file.mimeType) or file.trashed == true or file.mimeType == FOLDER then
        return nil, nil, failure(errors.NOT_FOUND, "google_drive_file_removed", "Drive file " .. id .. " is unavailable", false)
    end
    local member, member_err, path = true, nil, nil
    if ref.include_subfolders == true then
        if not selected_folder then return nil, nil, failure(errors.INVALID, "google_drive_reference", "A recursive reference requires a folder", false) end
        member, member_err, path = within_tree(api, conn, selected_folder, file)
        if member_err then return nil, nil, member_err end
    elseif selected_folder then
        member = same_folder(file, selected_folder)
    end
    if not member then
        return nil, nil, failure(errors.NOT_FOUND, "google_drive_file_removed",
            "Drive file " .. id .. " is no longer in the selected folder", false)
    end
    if ref.include_subfolders == true then
        local dir = table.concat(path or {}, "/")
        local actual = (dir ~= "" and dir .. "/" or "") .. tostring(file.name or "")
        if ref.relative_path ~= actual then
            return nil, nil, failure(errors.INVALID, "google_drive_file_changed", "The Drive file path changed", false)
        end
    end
    if not valid_version(file.version) then
        return nil, nil, failure(errors.UNAVAILABLE, "google_drive_file_metadata", "Drive returned no file version", true)
    end
    if file.version ~= version then
        return nil, nil, failure(errors.INVALID, "google_drive_file_changed",
            "A newer version of Drive file " .. id .. " is available", false)
    end
    return conn, file, nil
end

function M.verify(req: Map, deps: Dependencies?): (Map?, error?)
    local _, file, err = current_file(req, deps and deps.drive or drive, deps and deps.connect or transport.connect)
    if err or not file then return nil, err end
    return {current = true}, nil
end

function M.fetch(req: Map, deps: Dependencies?): (Map?, error?)
    local api = deps and deps.drive or drive
    local connect = deps and deps.connect or transport.connect
    local conn, file, err = current_file(req, api, connect)
    if err or not conn or not file then return nil, err end
    local id = drive_id(file.id)
    local mime = nonempty(file.mimeType)
    local name = nonempty(file.name)
    if not id or not mime or not name then
        return nil, failure(errors.UNAVAILABLE, "google_drive_file_metadata", "Drive returned incomplete file metadata", true)
    end
    local format = EXPORTS[mime]
    if not format and mime:sub(1, #NATIVE_PREFIX) == NATIVE_PREFIX then
        return nil, failure(errors.INVALID, "google_drive_export_format", "Drive file type cannot be exported for Knowledge", false)
    end
    if tonumber(file.size) and tonumber(file.size) > MAX_DOWNLOAD_BYTES then
        return nil, failure(errors.INVALID, "google_drive_file_size", "Drive file exceeds the 50 MiB upload limit", false)
    end
    local result, request_err
    if format then
        result, request_err = api.export_file(conn, id, format.mime, MAX_EXPORT_BYTES)
        if name:lower():sub(-#format.extension) ~= format.extension then name = name .. format.extension end
        mime = format.mime
    else
        result, request_err = api.read_file(conn, id, mime, MAX_DOWNLOAD_BYTES)
    end
    if not request_err and type(result) == "table" and tonumber(result.status_code) == 403 then
        local remote = type(result.data) == "table" and result.data.error or nil
        for _, reason in ipairs(type(remote) == "table" and remote.errors or {}) do
            if reason.reason == "exportSizeLimitExceeded" then
                return nil, failure(errors.INVALID, "google_drive_export_size", "The file exceeds Google's export limit", false)
            end
        end
    end
    local raw, bytes_err = answer(result, request_err, "Download Drive file " .. id)
    if bytes_err or not raw then return nil, bytes_err end
    local current, verify_err = M.verify(req, deps)
    if verify_err or not current then return nil, verify_err end

    local url = source_url(file, id)
    local requested = nonempty((type(req.ref) == "table" and req.ref or {}).source_url)
    if requested and (requested:match("^https://drive%.google%.com/") or requested:match("^https://docs%.google%.com/")) then
        url = requested
    end
    local ref = type(req.ref) == "table" and req.ref :: JsonMap or {}
    local relative_path = ref.include_subfolders == true and nonempty(ref.relative_path) or nil
    return {bytes = raw.text, filename = name, content_type = mime, source_url = url,
        relative_path = relative_path}, nil
end

return M

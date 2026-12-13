-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local source = require("drive_folder")
local google_types = require("types")

local DOC = "application/vnd.google-apps.document"
local FOLDER = "application/vnd.google-apps.folder"
local VERSION = "9007199254740993"

type Connection = google_types.Connection
type Result = google_types.Result
type FixtureFile = {
    id: string, parents: {string}, driveId: string, name: string,
    version: string, mimeType: string, webViewLink: string, trashed: boolean?,
}
type FixtureState = {
    file: FixtureFile, start: string, exports: integer, move_during_export: boolean,
    files: {unknown}, changes: {unknown}?, get_failure: Result?, list_failure: Result?,
    change_during_listing: boolean?, reject_page: boolean?, next_page: string?,
}
type BrowseRequest = {
    id: string?, q: string?, limit: number?, token: string?, fields: string?, corpus: string?,
}
type BrowseState = { scope: string, provider: string, requests: {BrowseRequest}, files: unknown? }

local function unexpected_request(): (Result?, error?)
    error("Unexpected Drive API request in fixture")
end

local function unexpected_token(_request: google_types.TokenRequest?): (google_types.AccessToken?, error?)
    error("Unexpected OAuth token request in Drive fixture")
end

local function fixture()
    local file: FixtureFile = {id = "file", parents = {"folder"}, driveId = "shared", name = "Spec",
        version = VERSION, mimeType = DOC, webViewLink = "https://docs.google.com/document/d/file/edit"}
    local selected = {id = "folder", name = "Folder", mimeType = FOLDER, driveId = "shared", capabilities = {canListChildren = true}}
    local state: FixtureState = {file = file, start = "token", exports = 0, move_during_export = false, files = {file}}
    local api = {
        list_shared_drives = function(_conn: Connection, _limit: number, _token: string?): (Result?, error?)
            return unexpected_request()
        end,
        read_file = function(_conn: Connection, _id: string, _mime: string?, _max: number?): (Result?, error?)
            return unexpected_request()
        end,
        list_changes = function(_conn: Connection, _drive: string?, _anchor: string, _limit: number,
                _fields: string, _removed: boolean?): (Result?, error?)
            return {success = true, data = {changes = state.changes or {}, newStartPageToken = "next"}}
        end,
        start_changes = function(_conn: Connection, shared: string?): (Result?, error?)
            test.eq(shared, "shared")
            return {success = true, data = {startPageToken = state.start}}
        end,
        get_file = function(_conn: Connection, id: string, _fields: string?): (Result?, error?)
            if state.get_failure then return state.get_failure end
            return {success = true, data = id == "folder" and selected or file}
        end,
        list_files = function(_conn: Connection, _query: string?, _limit: number?, token: string?,
                _fields: string?, shared: string?): (Result?, error?)
            test.eq(shared, "shared")
            if state.change_during_listing then state.start = "advanced" end
            if token and state.reject_page then return {success = false, status_code = 400} end
            if state.list_failure then return state.list_failure end
            return {success = true, data = {files = state.files, nextPageToken = not token and state.next_page or nil}}
        end,
        export_file = function(_conn: Connection, id: string, mime: string, max: number?): (Result?, error?)
            test.eq(id, "file")
            test.eq(mime, "text/plain")
            test.eq(max, 10 * 1024 * 1024)
            state.exports = state.exports + 1
            if state.move_during_export then file.parents = {"different-folder"} end
            return {success = true, data = {text = "Discovered contents"}}
        end,
    }
    local deps = {
        drive = api,
        connect = function(id: string?): (Connection?, error?)
            test.eq(id, "connection")
            return {get_access_token = unexpected_token, get_info = function(_request: unknown?): (unknown?, error?)
                return {provider = "google", scopes_granted = "https://www.googleapis.com/auth/drive.readonly"}
            end}
        end,
    }
    local config = {connection_id = "connection", folder_id = "folder"}
    local ref = {file_id = "file", version = VERSION, folder_id = "folder", drive_id = "shared"}
    return state, deps, config, {component_id = "connection", ref = ref}
end

local function browse_fixture(default_connection: string?)
    local function folder(id: string, name: string, parent: string?, drive_id: string?, can_list: boolean)
        return {id = id, name = name, mimeType = FOLDER, parents = parent and {parent} or nil,
            driveId = drive_id, capabilities = {canListChildren = can_list}}
    end
    local state: BrowseState = {scope = "https://www.googleapis.com/auth/drive.readonly", provider = "google", requests = {}}
    local parents = {
        root = folder("my-root", "My Drive", nil, nil, true),
        ["personal-folder"] = folder("personal-folder", "Personal folder", "my-root", nil, true),
        team = folder("team", "Team Drive", nil, "team", true),
        ["team-folder"] = folder("team-folder", "Team folder", "team", "team", true),
    }
    local api = {
        start_changes = function(_conn: Connection, _drive: string?): (Result?, error?)
            return unexpected_request()
        end,
        list_changes = function(_conn: Connection, _drive: string?, _token: string, _limit: number,
                _fields: string, _removed: boolean?): (Result?, error?)
            return unexpected_request()
        end,
        read_file = function(_conn: Connection, _id: string, _mime: string?, _max: number?): (Result?, error?)
            return unexpected_request()
        end,
        export_file = function(_conn: Connection, _id: string, _mime: string, _max: number?): (Result?, error?)
            return unexpected_request()
        end,
        get_file = function(_conn: Connection, id: string, fields: string?): (Result?, error?)
            state.requests[#state.requests + 1] = {id = id, fields = fields}
            return {success = true, data = assert(parents[id])}
        end,
        list_files = function(_conn: Connection, q: string?, limit: number?, token: string?,
                fields: string?, corpus: string?): (Result?, error?)
            state.requests[#state.requests + 1] = {q = q, limit = limit, token = token, fields = fields, corpus = corpus}
            if state.files then return {success = true, data = state.files} end
            if corpus == "team" then return {success = true, data = {files = {parents["team-folder"]}}} end
            if token then return {success = true, data = {files = {folder("another", "Another", "my-root", nil, true)}}} end
            return {success = true, data = {nextPageToken = "next-folders",
                files = {parents["personal-folder"], folder("locked", "Locked", "my-root", nil, false)}}}
        end,
        list_shared_drives = function(_conn: Connection, limit: number, token: string?): (Result?, error?)
            state.requests[#state.requests + 1] = {limit = limit, token = token}
            if token then return {success = true, data = {drives = {}}} end
            return {success = true, data = {drives = {{id = "team", name = "Team Drive"}}, nextPageToken = "next-drives"}}
        end,
    }
    local deps = {drive = api, connect = function(id: string?): (Connection?, error?)
        if default_connection then test.is_nil(id) else test.eq(id, "connection") end
        return {component_id = default_connection, get_access_token = unexpected_token, get_info = function(_request: unknown?): (unknown?, error?)
            return {provider = state.provider, scopes_granted = state.scope}, nil
        end}, nil
    end}
    return state, deps
end

return {run = test.run_cases(function()
    test.describe("Google Drive versioned folder attachments", function()
        test.it("lists a versioned descriptor without downloading and exports the exact Docs revision", function()
            local state, deps, config, request = fixture()
            local page = assert(source.pull({config = config}, deps))
            test.eq(state.exports, 0)
            test.eq(page.items[1].item_key, "google:drive:file")
            test.eq(page.items[1].payload.source_version, VERSION)
            test.eq(page.items[1].payload.attachment.ref.version, VERSION)
            test.eq(page.items[1].payload.source_url, state.file.webViewLink)
            test.eq(page.items[1].payload.attachment.ref.source_url, state.file.webViewLink)
            local result = assert(source.fetch(request, deps))
            test.eq(result.filename, "Spec.txt")
            test.eq(result.source_url, "https://docs.google.com/document/d/file/edit")
            test.eq(result.bytes, "Discovered contents")
        end)

        test.it("syncs one selected file by its immutable Drive ID without a folder listing", function()
            local state, deps = fixture()
            local config = {connection_id = "connection", file_id = "file", source_url = "https://docs.google.com/document/d/file/edit"}
            local page = assert(source.pull({config = config}, deps))
            test.eq(#page.items, 1)
            test.eq(page.items[1].item_key, "google:drive:file")
            test.eq(page.items[1].payload.attachment.ref.file_id, "file")
            test.is_nil(page.items[1].payload.attachment.ref.folder_id)
            test.eq(page.items[1].payload.attachment.ref.source_url, config.source_url)
            test.eq(state.exports, 0)
            local result = assert(source.fetch({component_id = "connection", ref = {
                file_id = "file", version = VERSION, drive_id = "shared", source_url = config.source_url,
            }}, deps))
            test.eq(result.source_url, "https://docs.google.com/document/d/file/edit")
            state.file.version = "9007199254740994"
            local changed = assert(source.pull({config = config}, deps))
            test.eq(changed.items[1].item_key, page.items[1].item_key)
            test.is_true(changed.items[1].dedup_key ~= page.items[1].dedup_key)
            local keys = assert(source.pull_keys({config = config}, deps))
            test.eq(keys.keys[1], "google:drive:file")
        end)

        test.it("keeps a direct-file source stable across moves and reports loss or access failure", function()
            local state, deps = fixture()
            local config = {connection_id = "connection", file_id = "file"}
            state.file.parents = {"a-different-folder"}
            local direct = assert(source.pull({config = config}, deps))
            test.eq(direct.items[1].item_key, "google:drive:file")
            state.file.trashed = true
            local result, err = source.pull({config = config}, deps)
            test.is_nil(result)
            test.is_true(errors.is(err, errors.NOT_FOUND))
            state.file.trashed = nil
            state.get_failure = {success = false, status_code = 403}
            result, err = source.pull({config = config}, deps)
            test.is_nil(result)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
        end)

        test.it("accepts the field editor's file and folder selections through one typed field", function()
            local _, deps = fixture()
            local config = {connection_id = "connection", drive_selection = {kind = "file", id = "file"}, file_id = "previous",
                source_url = "https://drive.google.com/open?id=previous"}
            local file = assert(source.pull({config = config}, deps))
            test.is_nil(file.items[1].payload.attachment.ref.folder_id)
            test.eq(file.items[1].payload.source_url, "https://docs.google.com/document/d/file/edit")
            local keys = assert(source.pull_keys({config = config}, deps))
            test.eq(keys.keys[1], "google:drive:file")

            config.drive_selection = {kind = "folder", id = "folder"}
            local folder = assert(source.pull({config = config}, deps))
            test.eq(folder.items[1].payload.attachment.ref.folder_id, "folder")

            config.drive_selection = nil
            config.folder_id = "file:file"
            test.is_nil(assert(source.pull({config = config}, deps)).items[1].payload.attachment.ref.folder_id)
            config.folder_id = "folder:folder"
            test.eq(assert(source.pull({config = config}, deps)).items[1].payload.attachment.ref.folder_id, "folder")

            config.folder_id = "folder"
            local ambiguous, err = source.pull({config = config}, deps)
            test.is_nil(ambiguous)
            test.is_true(errors.is(err, errors.INVALID))
        end)

        test.it("keeps direct and folder sources on one document identity without scanning the folder", function()
            local state, deps, folder_config = fixture()
            local folder = assert(source.pull({config = folder_config}, deps))
            local direct = assert(source.pull({config = {connection_id = "connection", file_id = "file"}}, deps))
            test.eq(folder.items[1].item_key, direct.items[1].item_key)
            test.eq(state.exports, 0)
        end)

        test.it("resolves file links, Docs links, folder links and bare IDs before installation", function()
            local _, deps = fixture()
            local file = assert(source.resolve({connection_id = "connection", value = "https://docs.google.com/document/d/file/edit"}, deps))
            test.eq(file.kind, "file")
            test.eq(file.id, "file")
            test.eq(file.name, "Spec")
            local by_id = assert(source.resolve({connection_id = "connection", value = "file"}, deps))
            test.eq(by_id.source_url, "https://docs.google.com/document/d/file/edit")
            local folder = assert(source.resolve({connection_id = "connection", value = "https://drive.google.com/drive/folders/folder"}, deps))
            test.eq(folder.kind, "folder")
            local result, err = source.resolve({connection_id = "connection", value = "https://example.test/not-drive"}, deps)
            test.is_nil(result)
            test.eq(err:details().code, "google_drive_link")
        end)

        test.it("refuses bytes after the file moves during export", function()
            local state, deps, _, request = fixture()
            state.move_during_export = true
            local result, err = source.fetch(request, deps)
            test.is_nil(result)
            test.is_true(errors.is(err, errors.NOT_FOUND))
        end)

        test.it("restarts a rejected listing token and keeps the change anchor", function()
            local state, deps, config = fixture()
            state.next_page = "expired"
            local first = assert(source.pull({config = config}, deps))
            test.eq(first.next_cursor.page_token, "expired")
            state.reject_page = true
            state.next_page = nil
            local restarted = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(restarted.next_cursor.change_token, first.next_cursor.change_token)
            test.eq(restarted.next_cursor.phase, "changes")
            test.eq(#restarted.items, 1)
        end)

        test.it("does not emit subfolders observed in the changes feed", function()
            local state, deps, config = fixture()
            state.changes = {{fileId = "child-folder", file = {id = "child-folder", driveId = "shared", parents = {"folder"}, mimeType = FOLDER}}}
            local first = assert(source.pull({config = config}, deps))
            local changes = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(#changes.items, 0)
            test.eq(changes.next_cursor.change_token, "next")
        end)

        test.it("does not emit deletions unless explicitly enabled", function()
            local state, deps, config = fixture()
            local first = assert(source.pull({config = config}, deps))
            state.changes = {{fileId = "file", removed = true}}
            local page = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(#page.items, 0)
        end)

        test.it("emits stable, page-specific deletes for removed and trashed files", function()
            local state, deps, config = fixture()
            config.propagate_removals = true
            local first = assert(source.pull({config = config}, deps))
            state.changes = {{fileId = "file", removed = true}}
            local removed = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(#removed.items, 1)
            test.eq(removed.items[1].item_key, "google:drive:file")
            test.eq(removed.items[1].op, "delete")
            local replay = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(replay.items[1].dedup_key, removed.items[1].dedup_key)
            local later = assert(source.pull({config = config, cursor = removed.next_cursor}, deps))
            test.is_true(later.items[1].dedup_key ~= removed.items[1].dedup_key)
            state.file.trashed = true
            state.changes = {{fileId = "file", file = state.file}}
            local trashed = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(trashed.items[1].op, "delete")
        end)

        test.it("emits a delete for a move out and the last change for a move back", function()
            local state, deps, config = fixture()
            config.propagate_removals = true
            local first = assert(source.pull({config = config}, deps))
            local moved = {id = "file", parents = {"elsewhere"}, driveId = "shared", mimeType = DOC}
            state.changes = {{fileId = "file", file = moved}}
            local out = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(out.items[1].op, "delete")
            state.changes = {{fileId = "file", file = moved}, {fileId = "file", file = state.file}}
            local back = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(#back.items, 1)
            test.eq(back.items[1].op, "upsert")
            state.changes = {{fileId = "file", file = state.file}, {fileId = "file", file = moved}}
            local out_again = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(#out_again.items, 1)
            test.eq(out_again.items[1].op, "delete")
        end)

        test.it("does not delete on ambiguous membership and rejects malformed file changes", function()
            local state, deps, config = fixture()
            local first = assert(source.pull({config = config}, deps))
            state.changes = {{fileId = "file", file = {id = "file", mimeType = DOC}}}
            local unknown = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(#unknown.items, 0)
            state.changes = {{changeType = "drive", removed = true}}
            local drive_change = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            test.eq(#drive_change.items, 0)
            state.changes = {{fileId = "file", file = {id = "other"}}}
            local bad, err = source.pull({config = config, cursor = first.next_cursor}, deps)
            test.is_nil(bad); test.is_true(errors.is(err, errors.UNAVAILABLE))
            state.changes = {{fileId = "file"}}
            bad, err = source.pull({config = config, cursor = first.next_cursor}, deps)
            test.is_nil(bad); test.is_true(errors.is(err, errors.UNAVAILABLE))
        end)

        test.it("rejects a superseded version and accepts a later descriptor", function()
            local state, deps, config, request = fixture()
            local first = assert(source.pull({config = config}, deps))
            state.file.version = "9007199254740994"
            local old, err = source.fetch(request, deps)
            test.is_nil(old); test.is_true(errors.is(err, errors.INVALID))
            test.eq(err:details().code, "google_drive_file_changed")
            state.changes = {{fileId = "file", file = state.file}}
            local page = assert(source.pull({config = config, cursor = first.next_cursor}, deps))
            local ref = page.items[1].payload.attachment.ref
            test.eq(ref.version, "9007199254740994")
            local fresh = assert(source.fetch({component_id = "connection", ref = ref}, deps))
            test.eq(fresh.bytes, "Discovered contents")
        end)

        test.it("keeps quota responses retryable without treating genuine access failures as quota", function()
            local state, deps, config = fixture()
            state.list_failure = {success = false, status_code = 403, error_kind = "rate_limited", retry_after_ms = 3000}
            local page, err = source.pull({config = config}, deps)
            test.is_nil(page)
            test.is_true(errors.is(err, errors.RATE_LIMITED))
            state.list_failure = {success = false, status_code = 403}
            page, err = source.pull({config = config}, deps)
            test.is_nil(page)
            test.is_true(errors.is(err, errors.PERMISSION_DENIED))
        end)

        test.it("delays a key sweep when the corpus changes during enumeration", function()
            local state, deps, config = fixture()
            state.change_during_listing = true
            state.files = {}
            local restart = assert(source.pull_keys({config = config}, deps))
            test.is_true(restart.has_more)
            test.eq(restart.next_cursor.phase, "keys_restart")
            test.eq(restart.retry_after_ms, 60000)
            state.change_during_listing = false
            local stable = assert(source.pull_keys({config = config, cursor = restart.next_cursor}, deps))
            test.is_false(stable.has_more)
            test.eq(#stable.keys, 0)
        end)
    end)

    test.describe("Google Drive folder discovery", function()
        test.it("resolves the My Drive root, filters inaccessible folders and resumes its page", function()
            local state, deps = browse_fixture()
            local input = {action = "list_folders", connection_id = "connection", limit = 2}
            local page = assert(source.browse(input, deps))
            test.eq(page.parent.id, "my-root")
            test.eq(page.parent.name, "My Drive")
            test.eq(#page.items, 1)
            test.eq(page.items[1].id, "personal-folder")
            test.eq(state.requests[1].id, "root")
            test.eq(state.requests[2].q, "'my-root' in parents and mimeType = '" .. FOLDER .. "'")
            test.eq(state.requests[2].corpus, "")
            input.cursor = page.next_cursor
            local next_page = assert(source.browse(input, deps))
            test.eq(next_page.items[1].id, "another")
            test.eq(state.requests[4].token, "next-folders")
            test.is_nil(next_page.next_cursor)
        end)

        test.it("pages shared drives and scopes their folders to the selected drive", function()
            local state, deps = browse_fixture()
            local drives = assert(source.browse({action = "list_shared_drives", connection_id = "connection"}, deps))
            test.eq(drives.items[1].id, "team")
            test.eq(drives.items[1].name, "Team Drive")
            local last = assert(source.browse({action = "list_shared_drives", connection_id = "connection",
                cursor = drives.next_cursor}, deps))
            test.eq(#last.items, 0)
            test.eq(state.requests[2].token, "next-drives")
            local folders = assert(source.browse({action = "list_folders", connection_id = "connection", drive_id = "team"}, deps))
            test.eq(folders.parent.id, "team")
            test.eq(folders.items[1].id, "team-folder")
            test.eq(folders.items[1].drive_id, "team")
            test.eq(state.requests[4].corpus, "team")
        end)

        test.it("browses and pages using the same default connection as a sync", function()
            local _, deps = browse_fixture("default-connection")
            local page = assert(source.browse({action = "list_folders"}, deps))
            test.eq(page.items[1].id, "personal-folder")
            test.eq(page.next_cursor.connection_id, "default-connection")
            local next = assert(source.browse({action = "list_folders", cursor = page.next_cursor}, deps))
            test.eq(next.items[1].id, "another")
            local item = assert(source.resolve({value = "personal-folder"}, deps))
            test.eq(item.kind, "folder")
            local _, pull_deps = fixture()
            local explicit = pull_deps.connect
            pull_deps.connect = function(id: string?): (Connection?, error?)
                test.is_nil(id)
                local connection = assert(explicit("connection"))
                connection.component_id = "default-connection"
                return connection, nil
            end
            local pulled = assert(source.pull({config = {folder_id = "folder"}}, pull_deps))
            test.eq(pulled.next_cursor.connection_id, "default-connection")
        end)

        test.it("rejects a page from a different connection, parent, action or drive", function()
            local state, deps = browse_fixture()
            local input = {action = "list_folders", connection_id = "connection"}
            local page = assert(source.browse(input, deps))
            input.cursor = page.next_cursor
            input.connection_id = "other"
            local result, err = source.browse(input, deps)
            test.is_nil(result)
            test.eq(err:details().code, "google_drive_cursor_scope")
            input.connection_id, input.drive_id = "connection", "team"
            result, err = source.browse(input, deps)
            test.is_nil(result)
            test.eq(err:details().code, "google_drive_cursor_scope")
            input.action, input.drive_id = "list_shared_drives", nil
            result, err = source.browse(input, deps)
            test.is_nil(result)
            test.eq(err:details().code, "google_drive_cursor_scope")
            input.action, input.parent_id = "list_folders", "personal-folder"
            result, err = source.browse(input, deps)
            test.is_nil(result)
            test.eq(err:details().code, "google_drive_cursor_scope")
            test.eq(#state.requests, 3, "only the new parent is resolved before rejecting the cursor")
        end)

        test.it("refuses mismatched OAuth scopes and incomplete child pages", function()
            local state, deps = browse_fixture()
            local input = {action = "list_folders", connection_id = "connection"}
            state.scope = "https://www.googleapis.com/auth/gmail.readonly"
            local result, err = source.browse(input, deps)
            test.is_nil(result)
            test.eq(err:details().code, "google_drive_scope")
            state.scope, state.provider = "https://www.googleapis.com/auth/drive.readonly", "github"
            result, err = source.browse(input, deps)
            test.is_nil(result)
            test.eq(err:details().code, "google_drive_connection")
            test.eq(#state.requests, 0)
            state.provider, state.files = "google", {files = {}, incompleteSearch = true}
            result, err = source.browse(input, deps)
            test.is_nil(result)
            test.eq(err:details().code, "google_drive_incomplete_listing")
        end)
    end)
end)}

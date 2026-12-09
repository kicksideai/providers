-- SPDX-License-Identifier: MPL-2.0
-- Bounded, resumable breadth-first enumeration of a Drive folder tree.
-- The caller obtains each page for state.current and then passes it to advance.
local json = require("json")
local M = {}
type JsonMap = { [string]: unknown }
type Folder = { id: string, path: {string} }
type State = {
    current: string?,
    page_token: string?,
    path: {string},
    pending: {Folder},
    seen: { [string]: boolean },
    count: number,
}
type Row = { id: string, file: JsonMap, path: {string} }
M.State = State
M.Row = Row

local MAX_FOLDERS = 5000
local MAX_DEPTH = 64
local MAX_PATH_BYTES = 3000
local MAX_CURSOR_BYTES = 512 * 1024
local FOLDER = "application/vnd.google-apps.folder"

local function id(value: unknown): string?
    if type(value) == "string" and #value > 0 and #value <= 256 and value:match("^[%w_-]+$") then return value end
    return nil
end

local function invalid(message: string): error
    return errors.new({kind = errors.UNAVAILABLE, retryable = true, message = message,
        details = {code = "google_drive_incomplete_listing"}})
end

local function copy_path(value: {string}): {string}
    local result: {string} = {}
    for _, name in ipairs(value) do result[#result + 1] = name end
    return result
end

local function array(value: unknown): {unknown}?
    if type(value) ~= "table" then return nil end
    local length, count = #value, 0
    for key in pairs(value :: {[unknown]: unknown}) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > length then return nil end
        count = count + 1
    end
    if count ~= length then return nil end
    return value :: {unknown}
end

local function read_path(value: unknown): {string}?
    local names = array(value)
    if not names then return nil end
    local path: {string} = {}
    for _, name in ipairs(names) do
        if type(name) ~= "string" or name == "" then return nil end
        path[#path + 1] = name
    end
    if #path > MAX_DEPTH or #table.concat(path, "/") > MAX_PATH_BYTES then return nil end
    return path
end

function M.start(root: string): State
    return {current = root, path = {}, pending = {}, seen = {[root] = true}, count = 1}
end

function M.restore(value: unknown): State?
    if type(value) ~= "table" then return nil end
    local raw = value :: JsonMap
    local current = id(raw.current)
    local path = read_path(raw.path)
    local queued = array(raw.pending)
    local count, page_token = raw.count, raw.page_token
    if not current or not path or not queued or type(raw.seen) ~= "table"
        or type(count) ~= "number" or count % 1 ~= 0 or count < 1 or count > MAX_FOLDERS
        or (page_token ~= nil and (type(page_token) ~= "string" or page_token == "")) then
        return nil
    end
    -- Every discovered folder, including the current and queued ones, is
    -- marked seen and counted before it can be persisted.
    local seen: {[string]: boolean} = {}
    local seen_count = 0
    for key, value in pairs(raw.seen :: {[unknown]: unknown}) do
        local folder = id(key)
        if not folder or value ~= true then return nil end
        seen[folder] = true
        seen_count = seen_count + 1
    end
    if seen_count ~= count or not seen[current] then return nil end

    local pending: {Folder} = {}
    local scheduled: {[string]: boolean} = {[current] = true}
    for _, value in ipairs(queued) do
        if type(value) ~= "table" then return nil end
        local entry = value :: JsonMap
        local folder, folder_path = id(entry.id), read_path(entry.path)
        if not folder or not folder_path or not seen[folder] or scheduled[folder] then return nil end
        scheduled[folder] = true
        pending[#pending + 1] = {id = folder, path = folder_path}
    end
    return {current = current, page_token = page_token, path = path, pending = pending, seen = seen, count = count}
end

function M.advance(state: State, files: {unknown}, next_token: string?): (State?, {Row}?, error?)
    if not id(state.current) or type(files) ~= "table"
        or (next_token ~= nil and (type(next_token) ~= "string" or next_token == "")) then
        return nil, nil, invalid("Invalid Drive tree enumeration state")
    end
    local rows: {Row} = {}
    for _, value in ipairs(files) do
        local row = type(value) == "table" and value :: JsonMap or nil
        local file_id = row and id(row.id)
        local name = row and row.name
        if not row or not file_id or type(name) ~= "string" or name == ""
            or type(row.parents) ~= "table" or row.trashed == true then
            return nil, nil, invalid("Drive returned incomplete tree metadata")
        end
        local direct = false
        for _, parent in ipairs(row.parents :: {unknown}) do
            if parent == state.current then direct = true; break end
        end
        if not direct then return nil, nil, invalid("Drive could not verify a tree item's parent") end
        if row.mimeType == FOLDER then
            if state.seen[file_id] then return nil, nil, invalid("Drive returned a repeated folder in the tree") end
            state.count = state.count + 1
            if state.count > MAX_FOLDERS then return nil, nil, invalid("Drive folder tree exceeds the enumeration limit") end
            state.seen[file_id] = true
            local path = copy_path(state.path)
            path[#path + 1] = name
            if #path > MAX_DEPTH or #table.concat(path, "/") > MAX_PATH_BYTES then
                return nil, nil, invalid("Drive folder path exceeds the enumeration limit")
            end
            state.pending[#state.pending + 1] = {id = file_id, path = path}
        elseif type(row.mimeType) ~= "string" or row.mimeType == "" then
            return nil, nil, invalid("Drive returned an item without a type")
        else
            rows[#rows + 1] = {id = file_id, file = row, path = copy_path(state.path)}
        end
    end
    if next_token then state.page_token = next_token
    else
        local next_folder = table.remove(state.pending, 1)
        if next_folder then
            state.current, state.path, state.page_token = next_folder.id, next_folder.path, nil
        else
            state.current, state.page_token = nil, nil
        end
    end
    local encoded, encode_err = json.encode(state)
    if encode_err or not encoded or #encoded > MAX_CURSOR_BYTES then
        return nil, nil, invalid("Drive folder tree exceeds the cursor limit")
    end
    return state, rows, nil
end

return M

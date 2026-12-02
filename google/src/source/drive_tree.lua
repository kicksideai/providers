-- SPDX-License-Identifier: MPL-2.0
-- Bounded, resumable breadth-first enumeration of a Drive folder tree.
-- The caller obtains each page for state.current and then passes it to advance.
local json = require("json")
local M = {}
type Map = { [string]: any }
local MAX_FOLDERS = 5000
local MAX_DEPTH = 64
local MAX_PATH_BYTES = 3000
local MAX_CURSOR_BYTES = 512 * 1024
local FOLDER = "application/vnd.google-apps.folder"

local function id(value: any): string?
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

function M.start(root: string): Map
    return {current = root, path = {}, pending = {}, seen = {[root] = true}, count = 1}
end

function M.advance(state: Map, files: {any}, next_token: string?): (Map?, {Map}?, error?)
    if type(state) ~= "table" or not id(state.current) or type(state.path) ~= "table"
        or type(state.pending) ~= "table" or type(state.seen) ~= "table" or type(state.count) ~= "number"
        or type(files) ~= "table" or (next_token ~= nil and (type(next_token) ~= "string" or next_token == "")) then
        return nil, nil, invalid("Invalid Drive tree enumeration state")
    end
    local rows: {Map} = {}
    for _, raw in ipairs(files) do
        if type(raw) ~= "table" or not id(raw.id) or type(raw.name) ~= "string" or raw.name == ""
            or type(raw.parents) ~= "table" or raw.trashed == true then
            return nil, nil, invalid("Drive returned incomplete tree metadata")
        end
        local direct = false
        for _, parent in ipairs(raw.parents) do if parent == state.current then direct = true end end
        if not direct then return nil, nil, invalid("Drive could not verify a tree item's parent") end
        if raw.mimeType == FOLDER then
            if state.seen[raw.id] then return nil, nil, invalid("Drive returned a repeated folder in the tree") end
            state.count = state.count + 1
            if state.count > MAX_FOLDERS then return nil, nil, invalid("Drive folder tree exceeds the enumeration limit") end
            state.seen[raw.id] = true
            local path = copy_path(state.path)
            path[#path + 1] = raw.name
            if #path > MAX_DEPTH or #table.concat(path, "/") > MAX_PATH_BYTES then
                return nil, nil, invalid("Drive folder path exceeds the enumeration limit")
            end
            state.pending[#state.pending + 1] = {id = raw.id, path = path}
        elseif type(raw.mimeType) ~= "string" or raw.mimeType == "" then
            return nil, nil, invalid("Drive returned an item without a type")
        else
            rows[#rows + 1] = {file = raw, path = copy_path(state.path)}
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

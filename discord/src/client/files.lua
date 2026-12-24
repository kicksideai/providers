-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local contract = require("contract")

-- Files of one Discord message, read from platform uploads under the calling
-- actor's read access.
local M = {}

local MIB = 1024 * 1024
local MAX_FILES = 10
local MAX_FILE_BYTES = 20 * MIB
local MAX_REQUEST_BYTES = 25 * MIB
-- Room in the request for the message and the part headers.
local ENVELOPE_BYTES = 64 * 1024

local function open_upload(upload_id: string): (any?, any?)
    local definition, get_err = contract.get("kickside.contract:content_provider")
    if not definition then return nil, get_err end
    return definition:with_context({ upload_id = upload_id }):open("kickside.uploads:content_provider")
end
M._open = open_upload

local function unreadable(err: any): boolean
    return errors.is(err, errors.NOT_FOUND) or errors.is(err, errors.PERMISSION_DENIED)
        or errors.is(err, errors.INVALID)
end

-- load(upload_ids) -> (files?, refusal?, err?). A refusal is one sentence about
-- the request; err is a failure to read.
function M.load(upload_ids: any): ({ any }?, string?, any?)
    if type(upload_ids) ~= "table" then return nil, "upload_ids must be a list of upload ids.", nil end
    if #upload_ids > MAX_FILES then
        return nil, "A Discord message takes at most " .. tostring(MAX_FILES) .. " files.", nil
    end
    local pending: { any } = {}
    local total = 0
    for _, upload_id in ipairs(upload_ids :: { any }) do
        if type(upload_id) ~= "string" or upload_id == "" then
            return nil, "upload_ids must be a list of upload ids.", nil
        end
        local denied = "Upload " .. upload_id .. " cannot be read with your access."
        local instance, open_err = M._open(upload_id)
        if not instance then
            if unreadable(open_err) then return nil, denied, nil end
            return nil, nil, open_err
        end
        local info, info_err = instance:get_info({ format = "raw" })
        if info_err then
            if unreadable(info_err) then return nil, denied, nil end
            return nil, nil, info_err
        end
        local name = tostring(info.filename or upload_id)
        local size = tonumber(info.size) or 0
        if size <= 0 then return nil, "File " .. name .. " is empty.", nil end
        if size > MAX_FILE_BYTES then
            return nil, "File " .. name .. " is larger than Discord's 20 MiB limit.", nil
        end
        total = total + size
        pending[#pending + 1] = { instance = instance, name = name, content_type = info.content_type, denied = denied }
    end
    if total > MAX_REQUEST_BYTES - ENVELOPE_BYTES then
        return nil, "The files together are larger than Discord's 25 MiB message limit.", nil
    end
    local files: { any } = {}
    for index, item in ipairs(pending) do
        local result, read_err = item.instance:get_content({ format = "raw", max_size = MAX_FILE_BYTES })
        if read_err then
            if unreadable(read_err) then return nil, item.denied, nil end
            return nil, nil, read_err
        end
        if type(result) ~= "table" or type(result.content) ~= "string" then
            return nil, nil, (result and result.error) or errors.new({ kind = errors.INTERNAL,
                message = "Upload content is unavailable" })
        end
        files[index] = { filename = item.name, content_type = item.content_type, content = result.content }
    end
    return files, nil, nil
end

return M

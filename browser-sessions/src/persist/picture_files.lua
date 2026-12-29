-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The files of the pictures, in the folder or in the bucket that the app chose. A file has its place as an address, fs://<resource>/<path> or
-- s3://<resource>/<key>, so the files of an earlier choice stay readable. All bytes are encrypted before they come here.
local fs = require("fs")
local cloudstorage = require("cloudstorage")
local registry = require("registry")
local uuid = require("uuid")

local M = {}

local CONFIG = "kickside.browser_sessions.persist:picture_config"
local ROOT = "browser-pictures"

type Place = { scheme: string, resource: string, path: string }

local function unavailable(cause: any): error
    return errors.new({ kind = errors.UNAVAILABLE, retryable = true, message = "the storage of the pictures did not answer: " .. tostring(cause) })
end

local function parse(address: string): Place?
    local scheme, resource, path = address:match("^(%w+)://([^/]+)/(.+)$")
    if (scheme ~= "fs" and scheme ~= "s3") or resource == nil or path == nil then return nil end
    return { scheme = scheme, resource = resource, path = path }
end

local function chosen(): (string?, string?, error?)
    local entry, err = registry.get(CONFIG)
    if err ~= nil or entry == nil then return nil, nil, unavailable(err or "no configuration") end
    return entry.meta.folder, entry.meta.bucket, nil
end

-- make creates a folder that is not there. Another step can make it at the same time.
local function make(volume: any, path: string): error?
    if volume:exists(path) then return nil end
    local _, err = volume:mkdir(path)
    if err ~= nil and not volume:exists(path) then return unavailable(err) end
    return nil
end

-- place gives a new file its id and its address.
function M.place(): (string?, string?, error?)
    local folder, bucket, err = chosen()
    if err ~= nil then return nil, nil, err end
    local id = uuid.v4()
    local path = ROOT .. "/" .. id:sub(1, 2) .. "/" .. id
    if type(bucket) == "string" and bucket ~= "" then return id, "s3://" .. bucket .. "/" .. path, nil end
    return id, "fs://" .. tostring(folder) .. "/" .. path, nil
end

-- id_of returns the id of a file, which its encryption is bound to.
function M.id_of(address: string): string return address:match("([^/]+)$") or "" end

function M.write(address: string, bytes: string): error?
    local at = parse(address)
    if at == nil then return unavailable("the address is not valid") end
    if at.scheme == "s3" then
        local bucket, err = cloudstorage.get(at.resource)
        if err ~= nil or bucket == nil then return unavailable(err) end
        local _, put_err = bucket:upload_object(at.path, bytes, { content_type = "application/octet-stream" })
        bucket:release()
        return put_err ~= nil and unavailable(put_err) or nil
    end
    local volume, err = fs.get(at.resource)
    if err ~= nil or volume == nil then return unavailable(err) end
    local made = make(volume, ROOT) or make(volume, at.path:match("^(.+)/[^/]+$") or ROOT)
    if made ~= nil then return made end
    local _, write_err = volume:writefile(at.path, bytes, "wx")
    return write_err ~= nil and unavailable(write_err) or nil
end

-- fetch copies an object to the folder for a moment, because an object is read through a file.
local function fetch(at: Place): (string?, error?)
    local folder, _, config_err = chosen()
    if config_err ~= nil or folder == nil then return nil, config_err end
    local volume, volume_err = fs.get(folder)
    if volume_err ~= nil or volume == nil then return nil, unavailable(volume_err) end
    local bucket, err = cloudstorage.get(at.resource)
    if err ~= nil or bucket == nil then return nil, unavailable(err) end
    local copy = ".browser-picture-" .. uuid.v4()
    local file, open_err = volume:open(copy, "wx")
    if open_err ~= nil or file == nil then
        bucket:release()
        return nil, unavailable(open_err)
    end
    local _, get_err = bucket:download_object(at.path, file)
    bucket:release()
    local _, close_err = file:close()
    local bytes: string? = nil
    local read_err: any = get_err or close_err
    if read_err == nil then bytes, read_err = volume:readfile(copy) end
    local _, remove_err = volume:remove(copy)
    if read_err ~= nil and errors.is(read_err, errors.NOT_FOUND) then return nil, nil end
    if read_err ~= nil or remove_err ~= nil then return nil, unavailable(read_err or remove_err) end
    return bytes, nil
end

-- read returns the bytes of a file, or nil when it is not there.
function M.read(address: string): (string?, error?)
    local at = parse(address)
    if at == nil then return nil, unavailable("the address is not valid") end
    if at.scheme == "s3" then return fetch(at) end
    local volume, err = fs.get(at.resource)
    if err ~= nil or volume == nil then return nil, unavailable(err) end
    local bytes, read_err = volume:readfile(at.path)
    if read_err ~= nil and errors.is(read_err, errors.NOT_FOUND) then return nil, nil end
    if read_err ~= nil then return nil, unavailable(read_err) end
    return bytes, nil
end

local function remove_from_folder(resource: string, paths: { string }): error?
    local volume, err = fs.get(resource)
    if err ~= nil or volume == nil then return unavailable(err) end
    for _, path in ipairs(paths) do
        local there, there_err = volume:exists(path)
        if there_err ~= nil then return unavailable(there_err) end
        if there then
            local _, remove_err = volume:remove(path)
            if remove_err ~= nil then
                local still, still_err = volume:exists(path)
                if still or still_err ~= nil then return unavailable(remove_err) end
            end
        end
    end
    return nil
end

local function remove_from_bucket(resource: string, paths: { string }): error?
    local bucket, err = cloudstorage.get(resource)
    if err ~= nil or bucket == nil then return unavailable(err) end
    local _, remove_err = bucket:delete_objects(paths)
    bucket:release()
    return remove_err ~= nil and unavailable(remove_err) or nil
end

-- remove deletes files, and returns the ones that it could not delete. A file that is not there counts as deleted.
function M.remove(addresses: { string }): ({ string }, error?)
    local groups: { [string]: { scheme: string, resource: string, paths: { string }, addresses: { string } } } = {}
    local left: { string } = {}
    local failure: error? = nil
    for _, address in ipairs(addresses) do
        local at = parse(address)
        if at == nil then
            left[#left + 1], failure = address, unavailable("the address is not valid")
        else
            local name = at.scheme .. "://" .. at.resource
            local group = groups[name] or { scheme = at.scheme, resource = at.resource, paths = {}, addresses = {} }
            groups[name] = group
            group.paths[#group.paths + 1] = at.path
            group.addresses[#group.addresses + 1] = address
        end
    end
    for _, group in pairs(groups) do
        local err: error? = nil
        if group.scheme == "s3" then err = remove_from_bucket(group.resource, group.paths) else err = remove_from_folder(group.resource, group.paths) end
        if err ~= nil then
            failure = err
            for _, address in ipairs(group.addresses) do left[#left + 1] = address end
        end
    end
    return left, failure
end

return M

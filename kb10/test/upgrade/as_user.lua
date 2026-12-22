-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Library calls of the released modules, run under the actor of the caller.
local component = require("component")
local ingest_upload = require("ingest_upload")
local upload_query_repo = require("upload_query_repo")
local uploads = require("uploads")
local security = require("security")

local function upload(args: any)
    local result = assert(uploads.upload_file(assert(security.actor()):id(), args.bytes, args.filename,
        #args.bytes, args.mime_type, nil, {}))
    return result.uuid
end

local function ingest(args: any)
    local record = assert(upload_query_repo.get(args.upload_id))
    local result, err = ingest_upload.ingest(args.kb_id, args.upload_id,
        { mime_type = record.mime_type, size = record.size, metadata = record.metadata })
    assert(result, tostring(err))
    return true
end

local function can_read(args: any)
    local engine = component.open(args.kb_id, component.ACCESS.READ, "kickside.contract:queryable")
    return engine ~= nil
end

local ACTIONS = { upload = upload, ingest = ingest, can_read = can_read }

local function run(args: any)
    return assert(ACTIONS[args.action], "unknown action")(args)
end

return { run = run }

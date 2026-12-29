-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local http = require("http")
local fs = require("fs")
local json = require("json")
local uuid = require("uuid")

local function refuse(res, status, error_type, message)
    res:set_status(status)
    if error_type and error_type ~= "" then
        res:set_header("x-amzn-ErrorType", error_type .. ":http://internal.amazon.com/coral/com.amazonaws.sesv2/")
    end
    res:write_json({message = message})
end

local function handle()
    local req = http.request()
    local res = http.response()
    local raw = assert(req:body())
    local payload = assert(json.decode(raw))
    local id = "0100" .. uuid.v4()
    local volume = assert(fs.get("app:ses_requests"))
    assert(volume:writefile(id .. ".json", assert(json.encode({
        authorization = req:header("Authorization"),
        amz_date = req:header("X-Amz-Date"),
        content_type = req:header("Content-Type"),
        host = req:host(),
        body = raw,
        payload = payload,
    }))))
    local subject = payload.Content.Simple.Subject.Data
    if subject:match("^Retry hint") then
        res:set_header("Retry-After", "120")
        return refuse(res, 429, "TooManyRequestsException", "Maximum sending rate exceeded.")
    end
    if subject:match("^Unsafe provider detail") then
        return refuse(res, 400, nil, "Fixture refusal\nAKIAFIXTUREKEY000001 ses_fixture "
            .. string.rep("é", 512))
    end
    local status, error_type, message = subject:match("^HTTP (%d+) ?([%w]*) ?(.*)$")
    if status then
        return refuse(res, assert(tonumber(status)), error_type, message ~= "" and message or "Fixture refusal")
    end
    if subject == "Non-string error message" then
        res:set_status(400)
        res:set_header("x-amzn-ErrorType", "BadRequestException:http://internal.amazon.com/coral/com.amazonaws.sesv2/")
        res:write_json({message = {nested = "detail"}, Message = 12345})
        return
    end
    if subject == "Non-string error fallback" then
        res:set_status(400)
        res:set_header("x-amzn-ErrorType", "MessageRejected:http://internal.amazon.com/coral/com.amazonaws.sesv2/")
        res:write_json({message = {nested = "detail"}, Message = "Email address is not verified."})
        return
    end
    if subject == "Accepted without ID" then
        res:write_json({})
        return
    end
    res:write_json({MessageId = id})
end

return { handle = handle }

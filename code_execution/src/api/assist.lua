-- POST /api/v1/code-execution/assist — generate sandbox Lua for an intent over a whitelist.
--
-- Body: { intent, tool_ids?, sample?, model? }. Runs the code generator (via funcs.call, keeping
-- its flow/llm closure isolated) which drafts Lua against the SDK reference and validates
-- it by a side-effect-free dry-run (the simulation sdk). Returns
-- { validated = true, code, suggested_trigger } when a draft runs clean, or
-- { validated = false, errors }. suggested_trigger (inferred by the same draft call) lets
-- the config web component pre-fill whether the automation is schedule- or event-based; the
-- WC treats it as optional. The config web component's assist panel calls this.

local http = require("http")
local http_errors = require("http_errors")
local json = require("json")
local logger = require("logger")
local security = require("security")
local funcs = require("funcs")

local GENERATE = "kickside.code_execution:generate_code"
local MAX_INTENT_BYTES = 8000
local MAX_TOOL_IDS = 100
local MAX_TOOL_ID_BYTES = 256
local MAX_SAMPLE_BYTES = 32768
local MAX_MODEL_BYTES = 128

local function public_server_message(status: number): string
    if status == http.STATUS.SERVICE_UNAVAILABLE then return "Service unavailable." end
    if status == http.STATUS.GATEWAY_TIMEOUT then return "Request timed out." end
    return "Internal server error."
end

local function is_array(t: any): boolean
    if type(t) ~= "table" then return false end
    local count = 0
    for k in pairs(t :: any) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then return false end
        count = count + 1
    end
    return count == #(t :: any)
end

local function validate_tool_ids(raw: any): ({ string }?, string?)
    if raw == nil then return {}, nil end
    if not is_array(raw) then return nil, "tool_ids must be an array of strings" end
    local ids = raw :: { any }
    if #ids > MAX_TOOL_IDS then
        return nil, "tool_ids exceeds maximum of " .. tostring(MAX_TOOL_IDS)
    end
    local out: { string } = {}
    for _, v in ipairs(ids) do
        if type(v) ~= "string" or v == "" or #(v :: string) > MAX_TOOL_ID_BYTES then
            return nil, "tool_ids entries must be non-empty strings"
        end
        out[#out + 1] = v :: string
    end
    return out, nil
end

local function validate_model(raw: any): (string?, string?)
    if raw == nil then return nil, nil end
    if type(raw) ~= "string" then return nil, "model must be a string" end
    local m = raw :: string
    if m == "" then return nil, nil end
    if #m > MAX_MODEL_BYTES or not m:match("^[A-Za-z0-9][A-Za-z0-9_.:/%-]*$") then
        return nil, "invalid model identifier"
    end
    return m, nil
end

local function handler()
    local req = http.request()
    local res = http.response()
    if not req or not res then return end
    res:set_content_type(http.CONTENT.JSON)

    if not security.actor() then
        res:set_status(http.STATUS.UNAUTHORIZED)
        res:write_json({ success = false, error = "authentication required" })
        return
    end

    local body, berr = json.decode(req:body() or "")
    if berr or type(body) ~= "table" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "invalid json" })
        return
    end

    if type(body.intent) ~= "string" or body.intent == "" then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "intent is required" })
        return
    end
    if #(body.intent :: string) > MAX_INTENT_BYTES then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = "intent exceeds maximum length of " .. tostring(MAX_INTENT_BYTES) })
        return
    end

    local tool_ids, tids_err = validate_tool_ids(body.tool_ids)
    if tids_err then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = tids_err })
        return
    end

    local model, model_err = validate_model(body.model)
    if model_err then
        res:set_status(http.STATUS.BAD_REQUEST)
        res:write_json({ success = false, error = model_err })
        return
    end

    if body.sample ~= nil then
        local encoded_sample, serr = json.encode(body.sample)
        if serr or type(encoded_sample) ~= "string" or #(encoded_sample :: string) > MAX_SAMPLE_BYTES then
            res:set_status(http.STATUS.BAD_REQUEST)
            res:write_json({ success = false, error = "sample exceeds maximum size" })
            return
        end
    end

    local proposal, err = funcs.call(GENERATE, {
        intent = body.intent,
        tool_ids = tool_ids,
        sample = body.sample,
        -- An explicit, validated selection reaches the generator; gen_node verifies
        -- that non-default models resolve against configured models before invocation.
        model = model,
    })
    if err then
        local status = http_errors.classify(err)
        if status >= 500 then
            logger:error("code_execution assist request failed", { status = status, error = tostring(err) })
            res:set_status(status)
            res:write_json({ success = false, error = public_server_message(status) })
            return
        end
        res:set_status(status)
        res:write_json({ success = false, error = tostring(err) })
        return
    end

    local out: any = { success = true }
    if type(proposal) == "table" then
        local p = proposal :: { [string]: any }
        for _, key in ipairs({ "ok", "validated", "code", "suggested_trigger", "errors" }) do
            if p[key] ~= nil then out[key] = p[key] end
        end
    end
    res:set_status(http.STATUS.OK)
    res:write_json(out)
end

return { handler = handler }

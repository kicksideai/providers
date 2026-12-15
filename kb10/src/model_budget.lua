-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local llm = require("llm")

local M = {}

function M.finish_reason(response: any, err: any): string?
    if type(response) == "table" and response.finish_reason then return response.finish_reason end
    if type(err) == "userdata" then
        local details = err:details()
        return details and details.finish_reason
    end
    return nil
end

function M.is_length(response: any, err: any): boolean
    return M.finish_reason(response, err) == llm.FINISH_REASON.LENGTH
end

function M.is_invalid_output(err: any): boolean
    local details = type(err) == "userdata" and err:details() or nil
    return details ~= nil and (details.raw_content ~= nil or
        (details.operation == "structured_output" and details.error_type == "model_error"
            and details.finish_reason == llm.FINISH_REASON.STOP))
end

function M.output_limit(model: string): number?
    local card = llm.resolve_model(model)
    local limit = card and tonumber(card.output_tokens)
    return limit and limit > 0 and math.floor(limit) or nil
end

-- An embedding card's max_tokens is the window for one input.
function M.embedding_input_limit(model: string?): number?
    if not model or model == "" then return nil end
    local card = llm.resolve_model(model)
    local limit = card and tonumber(card.max_tokens)
    if not limit or not (limit >= 1 and limit < math.huge) then return nil end
    return math.floor(limit)
end

-- Use bytes as a conservative text estimate. Providers perform their own
-- admission and may also reserve space for reasoning or non-text attachments.
function M.input_bytes(model: string?, output_tokens: number, overhead: number): (integer?, error?)
    local card = model and model ~= "" and llm.resolve_model(model) or nil
    local context = card and tonumber(card.max_tokens)
    if not context or not (context >= 1 and context < math.huge) then
        return nil, errors.new({kind = errors.INVALID, message = "model card declares no window",
            details = {code = "model_window_missing", model = model}})
    end
    local output_limit = tonumber(card.output_tokens)
    if output_limit and output_limit > 0 then output_tokens = math.min(output_tokens, output_limit) end
    return math.max(0, math.floor(context - output_tokens - overhead)) :: integer
end

return M

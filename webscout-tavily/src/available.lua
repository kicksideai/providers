local config = require("config")

-- Tavily needs one credential; the search provider descriptor's available_func
-- asks whether it is set.

local SETTINGS_NS = "kickside.webscout.providers.tavily"

type JsonMap = { [string]: unknown }

local M = {}

local function trim_nonempty(value: unknown): boolean
    if type(value) ~= "string" then return false end
    local trimmed = ((value :: string):gsub("^%s+", ""):gsub("%s+$", ""))
    return trimmed ~= ""
end

function M.available(_value: unknown, injected_config: any?): JsonMap
    local cfg: any = injected_config or config
    return { available = trim_nonempty(cfg.get("api_key", SETTINGS_NS)) }
end

return M

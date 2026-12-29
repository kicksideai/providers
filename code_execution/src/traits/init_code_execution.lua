-- Explicit whitelists carry their SDK reference in the prompt. Unrestricted agents
-- discover the actor's tools through RecommendTools and the SDK catalog methods.

local registry = require("registry")
local json = require("json")

type Map = { [string]: any }
type Contribution = { prompt: string? }

local function is_str(v: any): boolean
    return type(v) == "string" and (v :: string) ~= ""
end

local function parse_ids(v: any): { string }
    local out: { string } = {}
    if type(v) ~= "table" then return out end
    for _, x in ipairs(v :: { any }) do
        if is_str(x) then out[#out + 1] = x :: string end
    end
    return out
end

local function local_part(id: string): string
    local colon = id:find(":", 1, true)
    return colon and id:sub(colon + 1) or id
end

-- The human label run_code advertises for a tool (llm_alias, then title, then id local
-- part). Documentation only — the sandbox key is the real entry id.
local function tool_label(id: string, meta: Map): string
    if is_str(meta.llm_alias) then return meta.llm_alias :: string end
    if is_str(meta.title) then return meta.title :: string end
    return local_part(id)
end

local function describe(meta: Map): string
    if is_str(meta.llm_description) then return meta.llm_description :: string end
    if is_str(meta.comment) then return meta.comment :: string end
    return ""
end

-- decode_schema normalizes an inline JSON string or a table into a schema table, or nil.
-- Returns (schema, err?) so malformed tool schema JSON is surfaced instead of silently dropped.
local function decode_schema(schema: any): (any, string?)
    if schema == nil then return nil, nil end
    if type(schema) == "string" then
        local decoded, err = json.decode(schema :: string)
        if err then return nil, tostring(err) end
        schema = decoded
    end
    if type(schema) ~= "table" then return nil, "schema must be an object" end
    return schema, nil
end

local function tools_section(ids: { string }): string?
    local lines: { string } = {}
    for _, id in ipairs(ids) do
        local entry = registry.get(id)
        if entry then
            local meta = ((entry :: any).meta or {}) :: Map
            if (entry :: any).kind == "function.lua" and meta.type == "tool"
                and id ~= "kickside.code_execution.traits:run_code_tool"
                and id ~= "kickside.code_execution.traits:recommend_tools_tool" then
                local label = tool_label(id, meta)
                lines[#lines + 1] = "- `sdk.tools[" .. string.format("%q", id) .. "](args)` (" .. label .. ") — " .. describe(meta)
                local ischema, ierr = decode_schema(meta.input_schema)
                if ierr then
                    lines[#lines + 1] = "  input schema unavailable (malformed schema declaration)."
                elseif type(ischema) == "table" and next(ischema :: Map) ~= nil then
                    lines[#lines + 1] = "  input schema: `" .. json.encode(ischema) .. "`"
                else
                    lines[#lines + 1] = "  takes no arguments."
                end
                local oschema, oerr = decode_schema(meta.output_schema)
                if oerr then
                    lines[#lines + 1] = "  output schema unavailable (malformed schema declaration)."
                elseif type(oschema) == "table" and next(oschema :: Map) ~= nil then
                    lines[#lines + 1] = "  output schema: `" .. json.encode(oschema) .. "`"
                end
            end
        end
    end
    if #lines == 0 then return nil end
    return "**Tools inside RunCode's Lua code** — use the bracketed id key in the code argument; each call returns `result, err`:\n" ..
        table.concat(lines, "\n")
end

local function execute(base_prompt: any, context: any): Contribution
    local trait_context = (type(context) == "table" and context or {}) :: Map
    local tool_ids = parse_ids(trait_context.tool_ids)
    local allow_all = (#tool_ids == 0)
    local ts = allow_all and "" or tools_section(tool_ids)
    if not ts then return {} end

    local header: string
    if allow_all then
        header = "## Code execution SDK\n\n" ..
            "For an unfamiliar task, call **RecommendTools** first (describe what you need); it " ..
            "returns the most relevant tools with their input AND output schemas, so you can write " ..
            "**RunCode** against the discovered surface.\n\n" ..
            "When you use the **RunCode** tool, your Lua runs in an isolated sandbox where the " ..
            "`sdk` import is the ONLY way to reach anything outside pure Lua. You can call EVERY " ..
            "tool the current user can reach, keyed by its real entry id. This INCLUDES web tools " ..
            "(search / page-reading) — use them to fetch or search " ..
            "the web from your code instead of saying you cannot go online. Raw `http`/network is " ..
            "blocked, but the tools handle that for you. To inspect a tool call " ..
            "`sdk.schema(\"<entry.id>\")` — it returns BOTH its input and output schemas as " ..
            "`{ input_schema, output_schema }`; `sdk.schemas({ \"<id>\", ... })` inspects several at " ..
            "once, and `sdk.list()` enumerates the ids. Use `sdk.sleep(n)` to pace calls " ..
            "(rate-limit, poll, backoff); it is capped per call. Pick the right tool and try it; " ..
            "each `sdk` call returns `result, err`, so check `err`.\n\n"
    else
        header = "## Code execution SDK\n\n" ..
            "For an unfamiliar task, call **RecommendTools** first (describe what you need) to get " ..
            "the most relevant tools with their input AND output schemas before writing RunCode.\n\n" ..
            "When you use the **RunCode** tool, your Lua runs in an isolated sandbox where the " ..
            "`sdk` import is the ONLY way to reach anything outside pure Lua. It exposes exactly " ..
            "the whitelisted tools below — nothing else is reachable. `sdk.schema(\"<entry.id>\")` " ..
            "returns a tool's `{ input_schema, output_schema }` and `sdk.schemas({ ... })` inspects " ..
            "several at once, and `sdk.sleep(n)` (capped per call) paces calls. Return a value from " ..
            "your code; each `sdk` call returns `result, err`, so check `err`.\n\n"
    end
    local invocation = 'The outer tool-call function name is RunCode and its arguments are a JSON object containing code.\n' ..
        'For arithmetic, call RunCode with {"code":"return 24 * 12"}.\n' ..
        'SDK expressions such as sdk.tools["<entry.id>"](args) and sdk.schema("<entry.id>") belong inside that code string.\n' ..
        'RecommendTools is also a native outer tool call with JSON arguments containing need.\n' ..
        'sdk.schemas returns a table whose schemas are keyed by registry id; use schemas[id].input_schema or pairs(schemas), not ipairs(schemas).\n' ..
        'Never put an SDK expression in the outer tool-call function name.\n\n'
    return { prompt = invocation .. header .. ts }
end

return { execute = execute }

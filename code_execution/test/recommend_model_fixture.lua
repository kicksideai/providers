local state: any = {}
local M: any = {}
function M.set(value: any) state = value end
function M.last_options(): any return state.last_options end
function M.resolve_model(name: string): (any, any?)
    if state.resolve_model then return state.resolve_model(name) end
    return { name = name }, nil
end
function M.structured_output(_schema: any, _prompt: any, options: any): (any, any?)
    state.calls = (state.calls or 0) + 1
    state.last_options = options
    return state.response, state.error
end
return M

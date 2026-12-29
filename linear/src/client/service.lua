local driver = require("driver")
local config = require("config")
local types = require("types")

local ACTION_ALIASES: { [string]: string } = {
    delete_issueRelation = "delete_issue_relation",
}

local function new(dependencies: types.Object?): types.Driver
    local inner = driver.new(config.get(), dependencies)
    return {
        run = function(action: string, params: types.Object, selected: string?, write: boolean?, deadline: string?): (types.Result?, error?)
            local canonical = ACTION_ALIASES[action] or action
            return inner.run(canonical, params, selected, write, deadline)
        end,
    } :: types.Driver
end
return {new = new, config = config.definition}

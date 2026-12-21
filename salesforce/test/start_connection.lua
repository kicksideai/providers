local authorization = require("authorization")

local function handler(input: any): any
    return (authorization.start("salesforce", { name = input.name, scopes = {} }))
end

return { handler = handler }

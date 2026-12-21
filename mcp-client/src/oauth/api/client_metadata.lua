local http = require("http")
local env = require("env")
local oauth = require("oauth")
local function handler()
    local res = http.response()
    res:set_content_type(http.CONTENT.JSON)
    local configured, err = env.get("PUBLIC_API_URL")
    if err and not errors.is(err, errors.NOT_FOUND) then
        res:set_status(http.STATUS.INTERNAL_ERROR); res:write_json({error = err:message()}); return
    end
    local base = type(configured) == "string" and configured:gsub("/+$", "") or ""
    if not oauth.url(base) then res:set_status(http.STATUS.INTERNAL_ERROR); res:write_json({error = "PUBLIC_API_URL is not configured"}); return end
    res:write_json(oauth.client_metadata(base .. "/api/public/mcp-client/client-metadata.json", base .. "/api/public/oauth/callback"))
end
return {handler = handler}

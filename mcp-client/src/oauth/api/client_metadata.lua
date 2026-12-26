local http = require("http")
local env = require("env")
local logger = require("logger")
local oauth = require("oauth")

local log = logger:named("mcp_client.oauth.client_metadata")

local function handler()
    local res = http.response()
    res:set_content_type(http.CONTENT.JSON)
    local configured, err = env.get("PUBLIC_API_URL")
    if err and not errors.is(err, errors.NOT_FOUND) then
        log:error("failed to read PUBLIC_API_URL", { error = tostring(err) })
        res:set_status(http.STATUS.INTERNAL_ERROR)
        res:write_json({ error = "Internal server error" })
        return
    end
    local address = oauth.url(type(configured) == "string" and configured:gsub("/+$", "") or "")
    if not address then res:set_status(http.STATUS.INTERNAL_ERROR); res:write_json({error = "PUBLIC_API_URL is not configured"}); return end
    res:write_json(oauth.client_metadata(oauth.document_url(address), oauth.callback_url(address)))
end
return {handler = handler}

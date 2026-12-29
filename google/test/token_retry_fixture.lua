local http = require("http")
local M = {}
function M.handle(): (any?, any?)
    local req, res = http.request(), http.response()
    local mode = req:param("mode")
    local auth = req:header("Authorization")
    if mode == "forbidden" then
        res:set_status(403)
        return res:write_json({ error = { message = "Forbidden" } })
    end
    if mode == "quota-user" or mode == "quota-project" then
        local reason = mode == "quota-user" and "userRateLimitExceeded" or "rateLimitExceeded"
        res:set_status(403)
        res:set_header("Retry-After", "3")
        return res:write_json({error = {message = "Quota exceeded", errors = {{reason = reason}}}})
    end
    if mode == "always-unauthorized" or auth ~= "Bearer fresh" then
        res:set_status(401)
        return res:write_json({ error = { message = "Invalid Credentials" } })
    end
    if mode == "retry-network-error" then
        res:set_status(200)
        res:set_header("Content-Length", "4096")
        return res:write("incomplete")
    end
    if mode == "raw" then return res:write("exported") end
    if mode == "bad-retry-after" then
        res:set_status(429)
        res:set_header("Retry-After", "not-a-valid-date-or-number")
        return res:write_json({ error = { message = "Too Many Requests" } })
    end
    if mode == "malformed-json" then
        res:set_status(200)
        return res:write("<html>not json</html>")
    end
    return res:write_json({ authenticated = true, method = req:method() })
end
return M

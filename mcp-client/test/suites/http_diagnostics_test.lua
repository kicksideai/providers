local test = require("test")
local json = require("json")
local client = require("client")
local protocol = require("protocol")

local function call(result: any, rpc_error: any?): (any?, any?)
    client._set_http_client_for_test({ request = function(_, _, options)
        local request = json.decode(options.body)
        if request.method == "notifications/initialized" then return { status_code = 202, body = "" } end
        return { status_code = 200, body = json.encode({ jsonrpc = "2.0", id = request.id,
            error = request.method ~= "initialize" and rpc_error or nil,
            result = request.method == "initialize" and { protocolVersion = protocol.DEFAULT_VERSION } or result }) }
    end })
    local session, err = client.new({ endpoint_url = "https://example.test/mcp" })
    if err then client._set_http_client_for_test(nil) return nil, err end
    local value, failure = client.call_tool(session, "dispatch", {})
    client._set_http_client_for_test(nil)
    return value, failure
end

return { run = test.run_cases(function()
    test.describe("Remote MCP tool diagnostics", function()
        test.it("keeps reflected authorization out of JSON-RPC failures", function()
            local _, err = call(nil, {code = -32602, message = "Basic fixture-encoded-auth", data = "fixture-encoded-auth"})
            test.not_nil(err)
            test.is_nil(tostring(err):find("fixture-encoded-auth", 1, true), "RPC error contained Basic auth")
        end)
        test.it("keeps reflected authorization out of remote tool failures", function()
            local value, err = call({isError = true, content = {{type = "text", text = "Bearer remote-fixture"}},
                structuredContent = {authorization = "Bearer remote-fixture"}})
            test.is_nil(err)
            test.is_false(value.success)
            test.is_nil(tostring(json.encode(value)):find("remote-fixture", 1, true), "tool failure contained the bearer")
        end)

        test.it("returns the default diagnosis for an empty remote error", function()
            local result, err = call({ isError = true, content = {} })
            test.is_nil(err)
            test.is_false(result.success)
            test.eq(result.error, "remote MCP tool returned an error")
        end)
    end)
end) }

local test = require("test")
local json = require("json")
local client = require("client")
local protocol = require("protocol")

local function call(result: any, rpc_error: any?): (any?, any?)
    client._set_http_client_for_test({ request = function(_, url, options)
        local request = json.decode(options.body)
        if request.method == "notifications/initialized" then return { status_code = 202, url = url, body = "" } end
        return { status_code = 200, url = url, body = json.encode({ jsonrpc = "2.0", id = request.id,
            error = request.method ~= "initialize" and rpc_error or nil,
            result = request.method == "initialize" and { protocolVersion = protocol.DEFAULT_VERSION } or result }) }
    end })
    local session, err = client.new({ endpoint_url = "https://example.test/mcp", auth_type = "bearer", bearer_token = "fixture/key" })
    if err then client._set_http_client_for_test(nil) return nil, err end
    local value, failure = client.call_tool(session, "dispatch", {})
    client._set_http_client_for_test(nil)
    return value, failure
end

return { run = test.run_cases(function()
    test.describe("Remote MCP tool diagnostics", function()
        test.it("returns a remote tool error as a domain outcome carrying its content", function()
            local diagnostic = "Packing station is unavailable"
            local guidance = "Use session_info and find_traits to discover and activate tools."
            local result, err = call({ isError = true, content = {
                { type = "text", text = diagnostic .. " fixture/key" }, { type = "text", text = guidance },
            } })
            test.is_nil(err)
            test.is_false(result.success)
            test.is_true(result.isError)
            test.eq(result.error, diagnostic .. " [redacted]\n" .. guidance)
            test.eq(result.content[1].text, diagnostic .. " [redacted]")
            test.eq(result.content[2].text, guidance)
        end)
        test.it("returns structured diagnostics when no text block is present", function()
            local result, err = call({ isError = true, content = {}, structuredContent = { reason = "dispatch closed" } })
            test.is_nil(err)
            test.is_false(result.success)
            test.eq(result.structuredContent.reason, "dispatch closed")
            test.eq(result.error, "remote MCP tool returned an error")
        end)
        test.it("keeps JSON-RPC codes and HTTP and transport diagnostics", function()
            local _, rpc_err = call(nil, {code = -32071, message = "Dispatch disabled for fixture/key"})
            test.eq(rpc_err:details().rpc_code, -32071)
            test.eq(tostring(rpc_err), "Dispatch disabled for [redacted]")

            local config = {endpoint_url = "https://example.test/mcp", auth_type = "bearer", bearer_token = "fixture/key"}
            client._set_http_client_for_test({request = function(_, url)
                return {status_code = 403, url = url, body = '{"message":"Scope is missing for fixture/key"}'}
            end})
            local _, rejected = client.new(config)
            client._set_http_client_for_test({request = function(_, url)
                return {status_code = 502, url = url, body = "<html>upstream secret internal stack trace</html>"}
            end})
            local _, server_err = client.new(config)
            client._set_http_client_for_test({request = function(_, url)
                return nil, errors.new({kind = errors.TIMEOUT, retryable = true, message = "dial " .. url .. "?key=fixture%2Fkey"})
            end})
            local _, transport_err = client.new(config)
            client._set_http_client_for_test(nil)
            test.eq(rejected:details().status_code, 403)
            test.eq(tostring(rejected), "MCP HTTP 403: Scope is missing for [redacted]")
            test.eq(server_err:details().status_code, 502)
            test.eq(tostring(server_err), "MCP HTTP 502")
            test.is_nil((tostring(server_err):find("stack trace", 1, true)))
            test.is_true(errors.is(transport_err, errors.TIMEOUT))
            test.is_true(transport_err:retryable())
            test.eq(tostring(transport_err), "dial https://example.test/mcp?key=[redacted]")
        end)

        test.it("returns the default diagnosis for an empty remote error", function()
            local result, err = call({ isError = true, content = {} })
            test.is_nil(err)
            test.is_false(result.success)
            test.eq(result.error, "remote MCP tool returned an error")
        end)
    end)
end) }

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- A member connects an MCP server on this machine through the module's own functions.
local test = require("test")
local http = require("http_client")
local json = require("json")
local funcs = require("funcs")
local registry = require("registry")
local security = require("security")
local sql = require("sql")
local time = require("time")
local uuid = require("uuid")
local oauth_read_repo = require("oauth_read_repo")
local oauth_token_repo = require("oauth_token_repo")

local BASE = "http://127.0.0.1:19129"
local SERVERS = { "http://127.0.0.1:19129/fixture/", "http://localhost:19129/fixture/" }
local MODULES = {
    "kickside.component.security:module_access",
    "kickside.connection.security:module_access",
    "kickside.contract.security:module_access",
    "kickside.core.security:module_access",
    "kickside.core.jobs.security:module_access",
    "kickside.execution.security:module_access",
    "kickside.oauth.security:module_access",
    "kickside.mcp_client.security:module_access",
}

local function member_scope(): any
    local policies: { any } = {}
    for _, policy in ipairs(assert(security.named_scope("app:member_runtime")):policies()) do
        policies[#policies + 1] = policy
    end
    local seen: { [string]: boolean } = {}
    local function include(id: string)
        if seen[id] then return end
        seen[id] = true
        local entry = assert(registry.get(id), id)
        policies[#policies + 1] = assert(security.policy(id), id)
        for _, child in ipairs(entry.meta.includes or {}) do include(child) end
    end
    for _, id in ipairs(MODULES) do include(id) end
    return assert(security.new_scope(policies))
end

local function define_tests()
    test.describe("Remote MCP server on this machine, connected by a member", function()
        local actor: any = nil
        local scope: any = nil
        local token = ""

        test.before_all(function()
            actor = security.new_actor(assert(uuid.v4()), {})
            scope = member_scope()
            local store = assert(security.token_store("app:member_tokens"))
            token = assert(store:create(actor, scope, {}))
            store:close()
        end)

        local function request(method: string, url: string, body: any?, status: integer?): any
            local headers: { [string]: string } = { ["Content-Type"] = "application/json" }
            if url:sub(1, #BASE + 8) == BASE .. "/member/" then headers.Authorization = "Bearer " .. token end
            local response, err = http.request(method, url, { headers = headers, body = body and json.encode(body) or nil })
            test.is_nil(err, tostring(err))
            test.eq(response.status_code, status or 200, response.body)
            return assert(json.decode(response.body or ""))
        end

        local function call(context: any, id: string, input: any): any
            local result, err = funcs.new():with_actor(actor):with_scope(scope):with_context(context):call(id, input)
            test.is_nil(err, id .. ": " .. tostring(err))
            return result
        end

        local function use(id: string, message: string, expected: string?)
            local probe = call({ component_id = id }, "kickside.mcp_client:test_connection", {})
            test.is_true(probe.success)
            test.eq(probe.details.tool_count, 1)
            local found = request("POST", BASE .. "/member/connections/" .. id .. "/discover_resources", {})
            test.is_true(found.success, found.error)
            test.eq(found.resources[1].id, "echo")
            local answer = call({ connection_id = id, remote_tool_name = "echo" }, "kickside.mcp_client:invoke_tool", { message = message })
            test.eq(answer.content[1].text, expected or message)
        end

        test.it("has no private address permission of its own", function()
            for _, address in ipairs({ "127.0.0.1", "192.168.1.20" }) do
                test.eq(scope:evaluate(actor, "http_client.private_ip", address), "undefined", address)
            end
        end)

        -- sessions tells for every session the keyed server opened whether the client ended it.
        local function sessions(): { [string]: boolean }
            local db = assert(sql.get("app:db"))
            local _, create_err = db:execute("CREATE TABLE IF NOT EXISTS mcp_session_fixture (session_id TEXT PRIMARY KEY,closed INTEGER DEFAULT 0)")
            local rows, read_err = db:query("SELECT session_id,closed FROM mcp_session_fixture")
            db:release()
            test.is_nil(create_err)
            test.is_nil(read_err)
            local out: { [string]: boolean } = {}
            for _, row in ipairs(rows) do out[row.session_id] = tonumber(row.closed) == 1 end
            return out
        end

        for _, server in ipairs(SERVERS) do
            test.it("connects, discovers, calls and reconnects " .. server, function()
                local created = request("POST", BASE .. "/member/connections", {
                    impl_id = "kickside.mcp_client:remote_connection", name = "Local MCP " .. uuid.v4(),
                    private_context = { auth_type = "none", endpoint_url = server .. "open" },
                })
                test.is_true(created.success, created.error)
                use(created.component_id, "local server works")

                local address = BASE .. "/member/mcp-client/connections/" .. created.component_id
                local refused = request("PUT", address, {
                    private_context = { auth_type = "bearer", endpoint_url = server .. "keyed", bearer_token = "another-token" },
                }, 400)
                test.contains(refused.error, "401")

                local before = sessions()
                local changed = request("PUT", address, {
                    private_context = { auth_type = "bearer", endpoint_url = server .. "keyed", bearer_token = "made-up-token" },
                })
                test.is_true(changed.success, changed.error)
                test.eq(changed.tool_count, 1)
                local opened = 0
                for id, closed in pairs(sessions()) do
                    if before[id] == nil then
                        opened = opened + 1
                        test.is_true(closed, "the check ends its session with DELETE")
                    end
                end
                test.eq(opened, 1)
                use(created.component_id, "reconnect works", "keyed server: reconnect works")
            end)
        end

        test.it("signs in with OAuth, calls a tool and renews the sign-in", function()
            local name = "Local MCP sign-in " .. uuid.v4()
            local started = request("POST", BASE .. "/member/oauth/providers/mcp_remote/init", {
                name = name, scopes = {}, provider_options = { endpoint_url = BASE .. "/fixture/mcp" },
            })
            test.is_true(started.success, started.error)
            local consent = request("GET", started.authorization_url)
            local finished = request("POST", BASE .. "/api/public/oauth/callback", consent)
            test.is_true(finished.success, finished.error)

            local db = assert(sql.get("app:db"))
            local rows, read_err = db:query("SELECT component_id FROM kickside_oauth_connections WHERE connection_name=$1", { name })
            db:release()
            test.is_nil(read_err)
            test.eq(#rows, 1)
            local id = rows[1].component_id
            use(id, "signed-in server works")

            local connection = assert(oauth_read_repo.get_connection(id))
            local _, expired_err = oauth_token_repo.update_tokens(id, connection.tokens, time.now():unix() - 1)
            test.is_nil(expired_err)
            use(id, "renewed sign-in works")
            test.is_true(assert(oauth_read_repo.get_connection(id)).tokens.access_token ~= connection.tokens.access_token)
        end)
    end)
end

return { run = test.run_cases(define_tests) }

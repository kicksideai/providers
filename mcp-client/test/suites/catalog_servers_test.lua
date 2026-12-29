-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local catalog = require("catalog_servers")
local client = require("client")
local catalog_connect = require("catalog_connect")

local function define_tests()
    test.describe("Curated MCP server catalog", function()
        test.it("validates every server entry schema, unique ids, categories, tags, and HTTPS URLs", function()
            local ok, err = catalog.validate_all()
            test.is_nil(err, tostring(err))
            test.is_true(ok)
            test.is_true(#catalog.SERVERS >= 20, "expected at least 20 curated servers")
            test.is_true(#catalog.CATEGORIES >= 5, "expected at least 5 categories")

            local bad_http = catalog.get("linear")
            bad_http.url = "http://mcp.linear.app/mcp"
            local ok_http, err_http = catalog.validate_entry(bad_http)
            test.is_false(ok_http)
            test.not_nil(err_http)

            local bad_auth = catalog.get("linear")
            bad_auth.auth_type = "basic"
            local ok_auth = catalog.validate_entry(bad_auth)
            test.is_false(ok_auth)

            local bad_tags = catalog.get("linear")
            bad_tags.tags = {}
            local ok_tags = catalog.validate_entry(bad_tags)
            test.is_false(ok_tags)
        end)

        test.it("returns cloned entries so callers cannot mutate the registry", function()
            local first = catalog.get("linear")
            test.not_nil(first)
            first.name = "MUTATED"
            first.tags[1] = "corrupted"
            local second = catalog.get("linear")
            test.eq(second.name, "Linear")
            test.is_true(second.tags[1] ~= "corrupted")
        end)

        test.it("filters by category, recommended, tag, auth_type, search query, and combined criteria", function()
            local all = catalog.list({})
            test.eq(all.total, #catalog.SERVERS)

            local dev = catalog.list({ category = "developer" })
            test.is_true(dev.total >= 4)
            for _, s in ipairs(dev.servers) do test.eq(s.category, "developer") end

            local rec = catalog.list({ category = "recommended" })
            test.is_true(rec.total >= 6)
            for _, s in ipairs(rec.servers) do test.is_true(s.recommended) end

            local sql_tag = catalog.list({ tag = "postgres" })
            test.is_true(sql_tag.total >= 2)
            for _, s in ipairs(sql_tag.servers) do
                local found = false
                for _, t in ipairs(s.tags) do if t == "postgres" then found = true end end
                test.is_true(found, s.id)
            end

            local public = catalog.list({ auth_type = "none" })
            test.is_true(public.total >= 2)

            local searched = catalog.list({ q = "JIRA" })
            test.is_true(searched.total >= 1)
            test.eq(searched.servers[1].id, "atlassian")

            local empty = catalog.list({ q = "nonexistent-server-xyz-999" })
            test.eq(empty.total, 0)
            test.eq(#empty.servers, 0)
        end)

        test.it("resolves region URLs and oauth_url overrides strictly from curated entries", function()
            local dd = catalog.get("datadog")
            local us_url, us_err = catalog.resolve_endpoint(dd, { region = "us" })
            test.is_nil(us_err)
            test.eq(us_url, "https://mcp.datadoghq.com/v1/mcp")
            local eu_url, eu_err = catalog.resolve_endpoint(dd, { region = "eu" })
            test.is_nil(eu_err)
            test.eq(eu_url, "https://mcp.datadoghq.eu/v1/mcp")
            local bad_url, bad_err = catalog.resolve_endpoint(dd, { region = "mars" })
            test.is_nil(bad_url)
            test.not_nil(bad_err)
            test.is_true(errors.is(bad_err, errors.INVALID))

            local c7 = catalog.get("context7")
            local c7_oauth, c7_err = catalog.resolve_endpoint(c7, { auth_type = "oauth" })
            test.is_nil(c7_err)
            test.eq(c7_oauth, "https://mcp.context7.com/mcp/oauth")
            local c7_hdr = catalog.resolve_endpoint(c7, { auth_type = "header" })
            test.eq(c7_hdr, "https://mcp.context7.com/mcp")
        end)

        test.it("builds validated connection configs and rejects unsupported auth or missing secrets", function()
            local cfg, err = catalog.build_connection_config("deepwiki", { name = "My Wiki" })
            test.is_nil(err)
            test.eq(cfg.name, "My Wiki")
            test.eq(cfg.auth_type, "none")
            test.eq(cfg.endpoint_url, "https://mcp.deepwiki.com/mcp")

            local bearer_ok, bearer_err = catalog.build_connection_config("linear", { auth_type = "bearer", bearer_token = "tok-123" })
            test.is_nil(bearer_err)
            test.eq(bearer_ok.auth_type, "bearer")
            test.eq(bearer_ok.bearer_token, "tok-123")

            local _, missing_tok = catalog.build_connection_config("linear", { auth_type = "bearer" })
            test.not_nil(missing_tok)
            test.is_true(errors.is(missing_tok, errors.INVALID))

            local hdr_ok, hdr_err = catalog.build_connection_config("context7", { header_value = "c7-key" })
            test.is_nil(hdr_err)
            test.eq(hdr_ok.header_name, "CONTEXT7_API_KEY")
            test.eq(hdr_ok.header_value, "c7-key")

            local _, missing_hdr = catalog.build_connection_config("context7", {})
            test.not_nil(missing_hdr)
            test.is_true(errors.is(missing_hdr, errors.INVALID))

            local _, bad_auth = catalog.build_connection_config("deepwiki", { auth_type = "bearer", bearer_token = "x" })
            test.not_nil(bad_auth)
            test.is_true(errors.is(bad_auth, errors.INVALID))

            local _, missing_id = catalog.build_connection_config("unknown-id", {})
            test.not_nil(missing_id)
            test.is_true(errors.is(missing_id, errors.NOT_FOUND))
        end)

        test.it("create_from_preset pins curated endpoint_url, refuses oauth, and rolls back on probe failure", function()
            local registered: any = nil
            local deleted: { string } = {}
            local fake_service = {
                register = function(_, payload)
                    registered = payload
                    return { success = true, component_id = "comp-catalog-1" }, nil
                end,
                delete = function(_, payload)
                    deleted[#deleted + 1] = payload.component_id
                    return { success = true }, nil
                end,
            }
            local probe_error: any = nil
            local fake_component = {
                ACCESS = { WRITE = "write" },
                get_service = function() return fake_service, nil end,
                open = function()
                    return {
                        test_connection = function()
                            if probe_error then return nil, probe_error end
                            return { success = true, details = { tool_count = 7 } }, nil
                        end,
                    }, nil
                end,
            }

            -- OAuth server must be refused on non-OAuth connect endpoint.
            local oauth_res, oauth_err, oauth_status = catalog_connect.create_from_preset(fake_component, client, catalog, "linear", {})
            test.is_nil(oauth_res)
            test.not_nil(oauth_err)
            test.eq(oauth_status, 400)
            test.is_nil(registered)

            -- Spoofed endpoint_url in request body must be completely ignored.
            local ok_res, ok_err = catalog_connect.create_from_preset(fake_component, client, catalog, "deepwiki", {
                name = "Public DeepWiki",
                endpoint_url = "http://169.254.169.254/latest/meta-data",
            })
            test.is_nil(ok_err, tostring(ok_err))
            test.eq(ok_res.component_id, "comp-catalog-1")
            test.eq(ok_res.tool_count, 7)
            test.eq(ok_res.endpoint_url, "https://mcp.deepwiki.com/mcp")
            test.not_nil(registered)
            test.eq(registered.private_context.endpoint_url, "https://mcp.deepwiki.com/mcp")
            test.eq(registered.meta.catalog_id, "deepwiki")
            test.eq(#deleted, 0)

            -- Failed probe deletes the newly registered component and does not reflect raw 5xx details.
            probe_error = errors.new({ kind = errors.UNAVAILABLE, message = "MCP HTTP 500: secret upstream crash" })
            local fail_res, fail_err, fail_status = catalog_connect.create_from_preset(fake_component, client, catalog, "deepwiki", {})
            test.is_nil(fail_res)
            test.not_nil(fail_err)
            test.eq(fail_status, 400)
            test.is_nil(tostring(fail_err):find("secret upstream crash", 1, true))
            test.eq(#deleted, 1)
            test.eq(deleted[1], "comp-catalog-1")
        end)
    end)
end

local run_cases = test.run_cases(define_tests)
return { run = function(options) return run_cases(options) end }

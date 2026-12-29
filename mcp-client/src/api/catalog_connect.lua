-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local http = require("http")
local json = require("json")
local logger = require("logger")
local component = require("component")
local client = require("client")
local catalog = require("catalog_servers")

local IMPL_ID = "kickside.mcp_client:remote_connection"
local CLIENT_CONTRACT = "kickside.mcp_client:client"

local function write(res: any, status: any, payload: any)
    res:set_status(status)
    res:write_json(payload)
end

local function status_for(err: any): any
    if errors.is(err, errors.NOT_FOUND) then return http.STATUS.NOT_FOUND end
    if errors.is(err, errors.INVALID) then return http.STATUS.BAD_REQUEST end
    if errors.is(err, errors.PERMISSION_DENIED) then return http.STATUS.FORBIDDEN end
    return http.STATUS.INTERNAL_ERROR
end

-- Create a remote MCP connection strictly from a curated catalog preset so
-- endpoint_url can never be spoofed to an arbitrary internal/untrusted host.
local function create_from_preset(component_api: any, mcp_client: any, catalog_api: any, id: string, body: any): (any?, string?, any?)
    body = type(body) == "table" and body or {}
    local preset, preset_err = catalog_api.build_connection_config(id, body)
    if preset_err or not preset then
        return nil, tostring(preset_err), status_for(preset_err)
    end
    if preset.auth_type == "oauth" then
        return nil, "Use OAuth authorization (/api/v1/oauth/providers/mcp_remote/init) for " .. preset.name, http.STATUS.BAD_REQUEST
    end
    local normalized, config_err = mcp_client.validate_config({
        auth_type = preset.auth_type,
        endpoint_url = preset.endpoint_url,
        bearer_token = preset.bearer_token,
        header_name = preset.header_name,
        header_value = preset.header_value,
        protocol_version = preset.protocol_version,
    })
    if config_err or not normalized then
        return nil, tostring(config_err), http.STATUS.BAD_REQUEST
    end

    local service, svc_err = component_api.get_service()
    if svc_err or not service then
        if svc_err then logger:error("mcp catalog connect component service unavailable", { error = tostring(svc_err) }) end
        return nil, "component service unavailable", http.STATUS.INTERNAL_ERROR
    end
    local created, reg_err = service:register({
        impl_id = IMPL_ID,
        private_context = normalized,
        meta = {
            title = preset.name,
            comment = preset.description,
            class = { "connection", "mcp" },
            provider = "mcp_remote",
            catalog_id = preset.catalog_id,
        },
    })
    if reg_err or not created or created.success == false or not created.component_id then
        logger:error("mcp catalog connect registration failed", { error = tostring(reg_err or (created and created.error) or "unknown") })
        return nil, "connection creation failed", http.STATUS.INTERNAL_ERROR
    end
    local component_id = created.component_id :: string
    local tool_count = nil
    if body.validate ~= false then
        local instance, open_err = component_api.open(component_id, component_api.ACCESS.WRITE, CLIENT_CONTRACT)
        if open_err or not instance then
            logger:error("mcp catalog connect verification open failed", { component_id = component_id, error = tostring(open_err) })
            pcall(function() service:delete({ component_id = component_id }) end)
            return nil, "connection verification unavailable", http.STATUS.INTERNAL_ERROR
        end
        local probe, probe_err = instance:test_connection({})
        if probe_err or (type(probe) == "table" and probe.success == false) then
            logger:warn("mcp catalog connect verification failed", {
                component_id = component_id,
                error = tostring(probe_err or (probe and probe.error) or "connection test failed"),
            })
            pcall(function() service:delete({ component_id = component_id }) end)
            return nil, "Connection verification failed.", http.STATUS.BAD_REQUEST
        end
        tool_count = probe and probe.details and probe.details.tool_count or 0
    end
    return {
        success = true,
        component_id = component_id,
        catalog_id = preset.catalog_id,
        endpoint_url = preset.endpoint_url,
        tool_count = tool_count,
    }, nil, nil
end

local function handler()
    local req, res = http.request(), http.response()
    if not req or not res then return nil, errors.new({ kind = errors.INTERNAL, message = "no HTTP context" }) end
    res:set_content_type(http.CONTENT.JSON)
    local id = req:param("id")
    if type(id) ~= "string" or id == "" then
        write(res, http.STATUS.BAD_REQUEST, { success = false, error = "catalog server id is required" })
        return
    end
    local raw_body, body_err = req:body()
    if body_err then
        write(res, http.STATUS.BAD_REQUEST, { success = false, error = "invalid JSON" })
        return
    end
    local body = {}
    if type(raw_body) == "string" and raw_body ~= "" then
        local decoded, dec_err = json.decode(raw_body)
        if dec_err or type(decoded) ~= "table" then
            write(res, http.STATUS.BAD_REQUEST, { success = false, error = "invalid JSON" })
            return
        end
        body = decoded
    end
    local result, err, status = create_from_preset(component, client, catalog, id :: string, body)
    if err then
        write(res, status or http.STATUS.INTERNAL_ERROR, { success = false, error = err })
        return
    end
    write(res, http.STATUS.CREATED, result)
end

return { handler = handler, create_from_preset = create_from_preset }

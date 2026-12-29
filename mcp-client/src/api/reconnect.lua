local http = require("http")
local json = require("json")
local logger = require("logger")
local component = require("component")
local client = require("client")
local catalog = require("catalog")
local CLIENT_CONTRACT = "kickside.mcp_client:client"

local function write(res: any, status: any, payload: any)
    res:set_status(status); res:write_json(payload)
end

local function sanitize_private_context(value: any): { [string]: any }
    local clean: { [string]: any } = {}
    if type(value) ~= "table" then return clean end
    for k, v in pairs(value) do
        if type(k) ~= "string" or k:sub(1, 1) ~= "_" then
            clean[k] = v
        end
    end
    return clean
end

local function update_context(service: any, component_id: string, value: any): (boolean, any?)
    local result, err = service:update({
        component_id = component_id,
        commands = { { type = "SET_CONTEXT", payload = { private_context = sanitize_private_context(value) } } },
    })
    if err or not result or result.success == false then
        return false, err or (result and result.error) or "update failed"
    end
    return true, nil
end

local function probe_candidate_config(normalized: any): (any?, error?)
    local session, open_err = client.new(normalized)
    if open_err or not session then
        return nil, open_err or errors.new({ kind = errors.UNAVAILABLE, message = "MCP handshake failed" })
    end
    local count = 0
    local list_err = catalog.each_page(function(cursor: string?): (any?, error?)
        return client.list_tools(session, cursor)
    end, function(page)
        count = count + #page.tools
    end)
    pcall(function() client.close(session) end)
    if list_err then return nil, list_err end
    return { success = true, details = { tool_count = count } }, nil
end

-- Rotate the private connection context cleanly: when probe_candidate is supplied
-- (always true on live HTTP requests), probe the candidate config BEFORE writing
-- persisted credentials so failed probes never overwrite active state. If a
-- post-write step (such as metadata update or legacy instance probe) fails, roll
-- back cleanly and never reflect raw upstream/5xx error text to callers.
local function reconnect_connection(
    component_api: any,
    instance: any,
    service: any,
    component_id: string,
    old_context: any,
    normalized: any,
    name: any,
    probe_candidate: ((any) -> (any?, any?))?
): (any?, string?, any?)
    local probe: any = nil
    if type(probe_candidate) == "function" then
        local pre_probe, pre_err = probe_candidate(normalized)
        if pre_err or not pre_probe then
            logger:warn("mcp reconnect candidate probe failed", {
                component_id = component_id,
                probe_error = tostring(pre_err or "probe failed"),
            })
            return nil,
                "New credentials failed verification; the existing connection was not modified.",
                http.STATUS.BAD_REQUEST
        end
        probe = pre_probe
    end

    local updated, update_err = update_context(service, component_id, normalized)
    if not updated then
        logger:error("mcp reconnect update failed", { component_id = component_id, error = tostring(update_err) })
        return nil, "connection update failed", http.STATUS.INTERNAL_ERROR
    end

    if not probe then
        local post_probe, probe_err = instance:test_connection({})
        if probe_err then
            logger:warn("mcp reconnect post-write probe failed", {
                component_id = component_id,
                probe_error = tostring(probe_err),
            })
            local restored, restore_err = update_context(service, component_id, old_context or {})
            if not restored then
                logger:error("mcp reconnect rollback failed", {
                    component_id = component_id,
                    restore_error = tostring(restore_err),
                    probe_error = tostring(probe_err),
                })
                return nil,
                    "New credentials failed and the previous connection could not be restored.",
                    http.STATUS.INTERNAL_ERROR
            end
            return nil,
                "New credentials failed; the previous connection was restored.",
                http.STATUS.BAD_REQUEST
        end
        probe = post_probe
    end

    if type(name) == "string" and name ~= "" then
        local meta_ok, meta_err = component_api.set_meta(component_id, { title = name })
        if not meta_ok then
            local restored, restore_err = update_context(service, component_id, old_context or {})
            if not restored then
                logger:error("mcp reconnect metadata rollback failed", {
                    component_id = component_id,
                    restore_error = tostring(restore_err),
                    metadata_error = tostring(meta_err),
                })
                return nil,
                    "Connection name update failed and the previous connection could not be restored.",
                    http.STATUS.INTERNAL_ERROR
            end
            logger:error("mcp reconnect metadata update failed", {
                component_id = component_id,
                metadata_error = tostring(meta_err),
            })
            return nil,
                "Connection name update failed; the previous connection was restored.",
                http.STATUS.INTERNAL_ERROR
        end
    end

    return probe, nil, nil
end

local function handler()
    local req, res = http.request(), http.response()
    if not req or not res then return nil, errors.new({ kind = errors.INTERNAL, message = "no HTTP context" }) end
    res:set_content_type(http.CONTENT.JSON)
    local component_id = req:param("id")
    if type(component_id) ~= "string" or component_id == "" then write(res, http.STATUS.BAD_REQUEST, { success = false, error = "component id is required" }); return end
    component_id = component_id :: string
    local raw_body, body_err = req:body()
    if body_err then write(res, http.STATUS.BAD_REQUEST, { success = false, error = "invalid JSON" }); return end
    local body, decode_err = json.decode(raw_body)
    if decode_err or type(body) ~= "table" then write(res, http.STATUS.BAD_REQUEST, { success = false, error = "invalid JSON" }); return end
    local normalized, config_err = client.validate_config(body.private_context)
    if config_err or not normalized then write(res, http.STATUS.BAD_REQUEST, { success = false, error = tostring(config_err) }); return end
    local instance, open_err = component.open(component_id, component.ACCESS.WRITE, CLIENT_CONTRACT)
    if open_err or not instance then
        logger:warn("mcp reconnect connection open denied", { component_id = component_id, error = tostring(open_err) })
        write(res, http.STATUS.FORBIDDEN, { success = false, error = "connection unavailable" })
        return
    end
    local old_context, old_err = component.get_private_runtime_context(component_id)
    if old_err then
        logger:error("mcp reconnect context read failed", { component_id = component_id, error = tostring(old_err) })
        write(res, http.STATUS.INTERNAL_ERROR, { success = false, error = "Internal server error." })
        return
    end
    local service, service_err = component.get_service()
    if service_err or not service then write(res, http.STATUS.INTERNAL_ERROR, { success = false, error = "component service unavailable" }); return end
    local probe, reconnect_err, reconnect_status = reconnect_connection(
        component, instance, service, component_id, old_context, normalized, body.name, probe_candidate_config
    )
    if reconnect_err then
        write(res, reconnect_status or http.STATUS.INTERNAL_ERROR, { success = false, error = reconnect_err }); return
    end
    write(res, http.STATUS.OK, { success = true, component_id = component_id, tool_count = probe.details.tool_count })
end

return { handler = handler, reconnect_connection = reconnect_connection, probe_candidate_config = probe_candidate_config }

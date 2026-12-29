-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection-scoped Kubernetes service: enforces caller actor, component
-- READ/WRITE ACLs, NOT_FOUND hiding, and allowed_namespaces on every call.

local security = require("security")
local component = require("component")
local validate = require("validate")
local kube = require("kube")

local M = {}
M._component = component
M._kube = kube

local function parse_finite_int(raw: any, default_val: number): number
    local n = tonumber(raw)
    if not n or n ~= n or n == math.huge or n == -math.huge then
        return default_val
    end
    return math.floor(n)
end

local function load_connection(connection_id: any, write: boolean): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Kubernetes requires an authenticated caller" })
    end
    if type(connection_id) ~= "string" or connection_id == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Kubernetes connection_id is required" })
    end
    local cmp = M._component
    local required = write and cmp.ACCESS.WRITE or cmp.ACCESS.READ
    local rctx, err = cmp.get_runtime_context(connection_id, required)
    if err or type(rctx) ~= "table" then
        return nil, errors.new({ kind = errors.NOT_FOUND, message = "Kubernetes connection not found or inaccessible" })
    end
    local cfg = rctx :: { [string]: any }
    local api_url, u_err = validate.api_url(cfg.api_url)
    if not api_url then return nil, u_err end
    local _, allow_err = validate.parse_allowed_namespaces(cfg.allowed_namespaces)
    if allow_err then return nil, allow_err end
    local ns_raw = (type(cfg.namespace) == "string" and cfg.namespace ~= "") and cfg.namespace or "default"
    local valid_ns, ns_err = validate.dns_label(ns_raw, "namespace")
    if not valid_ns then return nil, ns_err end
    return {
        connection_id = connection_id,
        api_url = api_url :: string,
        token = type(cfg.token) == "string" and cfg.token or "",
        namespace = valid_ns,
        ca = type(cfg.ca) == "string" and cfg.ca or nil,
        allowed_namespaces = type(cfg.allowed_namespaces) == "string" and cfg.allowed_namespaces or nil,
        timeout_seconds = parse_finite_int(cfg.timeout_seconds, 30),
        default_tail_lines = parse_finite_int(cfg.default_tail_lines, 200),
        insecure_skip_verify = cfg.insecure_skip_verify == true,
    }, nil
end

function M.test_connection(connection_id: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    return M._kube.test_connection(conn)
end

function M.test_raw_config(cfg: any): (any?, error?)
    if not security.actor() then
        return nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Authentication required" })
    end
    if type(cfg) ~= "table" then
        return nil, errors.new({ kind = errors.INVALID, message = "Connection configuration is required" })
    end
    local c = cfg :: { [string]: any }
    local api_url, u_err = validate.api_url(c.api_url)
    if not api_url then return nil, u_err end
    if type(c.token) ~= "string" or c.token == "" then
        return nil, errors.new({ kind = errors.INVALID, message = "Bearer token is required" })
    end
    local _, allow_err = validate.parse_allowed_namespaces(c.allowed_namespaces)
    if allow_err then return nil, allow_err end
    local ns = (type(c.namespace) == "string" and c.namespace ~= "") and c.namespace or "default"
    local valid_ns, ns_err = validate.dns_label(ns, "namespace")
    if not valid_ns then return nil, ns_err end
    return M._kube.test_connection({
        api_url = api_url,
        token = c.token,
        namespace = valid_ns,
        ca = type(c.ca) == "string" and c.ca or nil,
        allowed_namespaces = type(c.allowed_namespaces) == "string" and c.allowed_namespaces or nil,
        timeout_seconds = parse_finite_int(c.timeout_seconds, 15),
        insecure_skip_verify = c.insecure_skip_verify == true,
    })
end

function M.list_namespaces(connection_id: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    return M._kube.list_namespaces(conn)
end

function M.list_pods(connection_id: any, args: any?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    return M._kube.list_pods(conn, args)
end

function M.get_pod_logs(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    return M._kube.get_pod_logs(conn, args)
end

function M.list_deployments(connection_id: any, args: any?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    return M._kube.list_deployments(conn, args)
end

function M.list_services(connection_id: any, args: any?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    return M._kube.list_services(conn, args)
end

function M.list_events(connection_id: any, args: any?): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    return M._kube.list_events(conn, args)
end

function M.describe_resource(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, false)
    if not conn then return nil, err end
    return M._kube.describe_resource(conn, args)
end

function M.scale_deployment(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    return M._kube.scale_deployment(conn, args)
end

function M.restart_deployment(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    return M._kube.restart_deployment(conn, args)
end

function M.delete_pod(connection_id: any, args: any): (any?, error?)
    local conn, err = load_connection(connection_id, true)
    if not conn then return nil, err end
    return M._kube.delete_pod(conn, args)
end

return M

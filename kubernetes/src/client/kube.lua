-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- General-purpose Kubernetes REST API client (7 read ops + 3 mutating ops).
-- Hard-denies Secret objects, bounds log output, redacts tokens/CA, and maps
-- Kubernetes Status responses to typed errors.

local http_client = require("http_client")
local json = require("json")
local time = require("time")
local validate = require("validate")

local M = {}
M._http = http_client

M.MAX_RESPONSE_BYTES = 2 * 1024 * 1024
M.MAX_LOG_BYTES = 64 * 1024
M.DEFAULT_TIMEOUT = 30
M.DEFAULT_TAIL_LINES = 200
M.MAX_TAIL_LINES = 2000
M.LIST_PAGE_LIMIT = 500
M.MAX_LIST_PAGES = 10

local function clamp_finite(raw: any, default_val: integer, min_val: integer, max_val: integer): integer
    local n = tonumber(raw)
    if not n or n ~= n or n == math.huge or n == -math.huge then
        return default_val
    end
    local v = math.floor(n)
    if v < min_val then return min_val end
    if v > max_val then return max_val end
    return v
end

local function build_query(params: { [string]: any }?): string
    if not params then return "" end
    local keys: { string } = {}
    for k, v in pairs(params) do
        if v ~= nil and tostring(v) ~= "" then keys[#keys + 1] = k end
    end
    if #keys == 0 then return "" end
    table.sort(keys)
    local parts: { string } = {}
    for _, k in ipairs(keys) do
        parts[#parts + 1] = validate.encode_query(k) .. "=" .. validate.encode_query(tostring(params[k]))
    end
    return "?" .. table.concat(parts, "&")
end

local function status_error(status: integer, body: string, secrets: { string }): error
    local msg = "Kubernetes API error (HTTP " .. tostring(status) .. ")"
    local decoded, d_err = json.decode(body)
    if not d_err and type(decoded) == "table" then
        local dt = decoded :: { [string]: any }
        if type(dt.message) == "string" and dt.message ~= "" then
            msg = validate.redact(dt.message, secrets)
        end
    end
    local kind, retryable = errors.INTERNAL, false
    if status == 401 or status == 403 then
        kind = errors.PERMISSION_DENIED
    elseif status == 404 then
        kind = errors.NOT_FOUND
    elseif status == 409 then
        kind = errors.ALREADY_EXISTS
    elseif status == 400 or status == 422 then
        kind = errors.INVALID
    elseif status == 429 then
        kind, retryable = errors.RATE_LIMITED, true
    elseif status >= 500 then
        kind, retryable = errors.UNAVAILABLE, true
    end
    return errors.new({ kind = kind, message = msg, retryable = retryable, details = { status = status } })
end

local function do_request(conn: any, method: string, path: string, query: { [string]: any }?, body: any?, content_type: string?, max_bytes: number?): (string?, integer?, error?)
    local api_url, u_err = validate.api_url(conn.api_url)
    if not api_url then return nil, nil, u_err end
    if type(conn.token) ~= "string" or conn.token == "" or (conn.token :: string):find("%c") then
        return nil, nil, errors.new({ kind = errors.INVALID, message = "Kubernetes bearer token is required" })
    end
    local timeout_sec = clamp_finite(conn.timeout_seconds, M.DEFAULT_TIMEOUT, 5, 120)
    local secrets: { string } = { conn.token :: string }
    local headers: { [string]: string } = {
        ["Authorization"] = "Bearer " .. (conn.token :: string),
        ["Accept"] = content_type == "text/plain" and "text/plain" or "application/json",
        ["User-Agent"] = "kickside-kubernetes-provider",
    }
    local opts: {
        headers: { [string]: string },
        timeout: string,
        max_response_body: number,
        body?: string,
        tls?: { ca?: string, insecure_skip_verify?: boolean },
    } = {
        headers = headers,
        timeout = tostring(timeout_sec) .. "s",
        max_response_body = max_bytes or M.MAX_RESPONSE_BYTES,
    }
    local tls_cfg: { ca?: string, insecure_skip_verify?: boolean } = {}
    local has_tls = false
    if type(conn.ca) == "string" and conn.ca ~= "" then
        tls_cfg.ca = conn.ca
        has_tls = true
    end
    if conn.insecure_skip_verify == true then
        tls_cfg.insecure_skip_verify = true
        has_tls = true
    end
    if has_tls then opts.tls = tls_cfg end

    if body ~= nil then
        local enc, enc_err = json.encode(body)
        if enc_err then return nil, nil, errors.new({ kind = errors.INVALID, message = "Failed to encode Kubernetes request body" }) end
        opts.body = enc
        headers["Content-Type"] = content_type or "application/json"
    end

    local url = (api_url :: string) .. path .. build_query(query)
    local reply, req_err = M._http.request(method, url, opts)
    if req_err then
        if errors.is(req_err, errors.PERMISSION_DENIED) then
            return nil, nil, errors.new({ kind = errors.PERMISSION_DENIED, message = "Kubernetes request blocked by outbound security policy" })
        end
        return nil, nil, errors.new({ kind = errors.UNAVAILABLE, message = "Kubernetes request failed: " .. validate.redact(tostring(req_err), secrets) })
    end
    if not reply then
        return nil, nil, errors.new({ kind = errors.UNAVAILABLE, message = "Kubernetes API returned no response" })
    end
    local code: integer = math.floor(tonumber(reply.status_code) or 0)
    if code >= 300 and code < 400 then
        return nil, code, errors.new({ kind = errors.PERMISSION_DENIED, message = "Kubernetes API redirects are not permitted" })
    end
    if type(reply.url) ~= "string" or reply.url == "" then
        return nil, code, errors.new({ kind = errors.PERMISSION_DENIED, message = "Kubernetes API response is missing final URL" })
    end
    local expected_origin = validate.origin_of(api_url)
    local final_origin = validate.origin_of(reply.url)
    if not expected_origin or not final_origin or final_origin ~= expected_origin then
        return nil, code, errors.new({ kind = errors.PERMISSION_DENIED, message = "Kubernetes API redirected to a different origin" })
    end
    local _, final_err = validate.api_url(final_origin)
    if final_err then
        return nil, code, errors.new({ kind = errors.PERMISSION_DENIED, message = "Kubernetes API redirected to a blocked endpoint" })
    end
    local raw = type(reply.body) == "string" and (reply.body :: string) or ""
    if code < 200 or code >= 300 then
        return nil, code, status_error(code, raw, secrets)
    end
    if content_type == "text/plain" then
        return validate.redact(raw, secrets), code, nil
    end
    return raw, code, nil
end

local function do_json(conn: any, method: string, path: string, query: { [string]: any }?, body: any?, content_type: string?): (any?, error?)
    local raw, _, err = do_request(conn, method, path, query, body, content_type, M.MAX_RESPONSE_BYTES)
    if err then return nil, err end
    if not raw or raw == "" then return {}, nil end
    local decoded, dec_err = json.decode(raw)
    if dec_err then return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Kubernetes API returned invalid JSON" }) end
    local secrets: { string } = {}
    if type(conn) == "table" and type(conn.token) == "string" and conn.token ~= "" then
        secrets[1] = conn.token :: string
    end
    return validate.redact_value(decoded, secrets), nil
end

local function pod_ready_and_restarts(pod: any): (string, integer)
    local st = type(pod.status) == "table" and (pod.status :: { [string]: any }) or {}
    local statuses = type(st.containerStatuses) == "table" and (st.containerStatuses :: { any }) or {}
    local ready = 0
    local total = #statuses
    local restarts = 0
    for _, cs in ipairs(statuses) do
        if type(cs) == "table" then
            local cst = cs :: { [string]: any }
            if cst.ready == true then ready = ready + 1 end
            restarts = restarts + (math.floor(tonumber(cst.restartCount) or 0))
        end
    end
    if total == 0 then
        local spec = type(pod.spec) == "table" and (pod.spec :: { [string]: any }) or {}
        total = type(spec.containers) == "table" and #(spec.containers :: { any }) or 0
    end
    return tostring(ready) .. "/" .. tostring(total), restarts
end

local function list_paginated(conn: any, path: string, base_query: { [string]: any }?): ({ any }?, error?)
    local all_items: { any } = {}
    local continue_tok: string? = nil
    local seen_tokens: { [string]: boolean } = {}
    for _ = 1, M.MAX_LIST_PAGES do
        local q: { [string]: any } = {}
        if base_query then
            for k, v in pairs(base_query) do q[k] = v end
        end
        q.limit = M.LIST_PAGE_LIMIT
        if continue_tok then q["continue"] = continue_tok end
        local data, err = do_json(conn, "GET", path, q, nil, nil)
        if err then return nil, err end
        local dt = type(data) == "table" and (data :: { [string]: any }) or {}
        local items = type(dt.items) == "table" and (dt.items :: { any }) or {}
        for _, item in ipairs(items) do
            all_items[#all_items + 1] = item
        end
        local meta = type(dt.metadata) == "table" and (dt.metadata :: { [string]: any }) or {}
        local next_tok = type(meta["continue"]) == "string" and meta["continue"] ~= "" and (meta["continue"] :: string) or nil
        if not next_tok or seen_tokens[next_tok] then break end
        seen_tokens[next_tok] = true
        continue_tok = next_tok
    end
    return all_items, nil
end

local function is_http_status_error(err: error?, wanted: integer): boolean
    if not err then return false end
    local d = err:details()
    return type(d) == "table" and (d :: { [string]: any }).status == wanted
end

function M.test_connection(conn: any): (any?, error?)
    -- Verify authentication against an endpoint that requires an authenticated
    -- identity (SelfSubjectAccessReview is granted to system:authenticated via
    -- system:basic-user, NOT system:anonymous), preventing false positives on
    -- clusters that expose /version anonymously.
    local default_ns = (type(conn.namespace) == "string" and conn.namespace ~= "") and conn.namespace or "default"
    local ssar_body = {
        apiVersion = "authorization.k8s.io/v1",
        kind = "SelfSubjectAccessReview",
        spec = {
            resourceAttributes = {
                verb = "list",
                resource = "pods",
                namespace = default_ns,
            },
        },
    }
    local _, auth_err = do_json(conn, "POST", "/apis/authorization.k8s.io/v1/selfsubjectaccessreviews", nil, ssar_body, "application/json")
    if auth_err then return nil, auth_err end

    local ver_data, v_err = do_json(conn, "GET", "/version", nil, nil, nil)
    if v_err then return nil, v_err end
    local vt = type(ver_data) == "table" and (ver_data :: { [string]: any }) or {}
    local version = type(vt.gitVersion) == "string" and vt.gitVersion or "unknown"
    local ns_count = 0
    local sample: { string } = {}
    local ns_res, ns_err = M.list_namespaces(conn)
    if ns_err then
        -- Only tolerate HTTP 403 here (authenticated least-privilege namespaced
        -- ServiceAccount without cluster-scoped list namespaces). Fail closed on
        -- 401, 5xx, invalid config, or transport errors.
        if not is_http_status_error(ns_err, 403) then
            return nil, ns_err
        end
    elseif type(ns_res) == "table" then
        local list = ns_res.namespaces or {}
        ns_count = #list
        for i = 1, math.min(5, #list) do
            sample[#sample + 1] = list[i].name
        end
    end
    return {
        success = true,
        version = version,
        namespace_count = ns_count,
        sample_namespaces = sample,
    }, nil
end

function M.list_namespaces(conn: any): (any?, error?)
    local allowed, allow_err = validate.parse_allowed_namespaces(conn.allowed_namespaces)
    if allow_err then return nil, allow_err end
    local items, err = list_paginated(conn, "/api/v1/namespaces", nil)
    if err or not items then return nil, err end
    local out: { any } = {}
    for _, item in ipairs(items) do
        local meta = type(item.metadata) == "table" and (item.metadata :: { [string]: any }) or {}
        local st = type(item.status) == "table" and (item.status :: { [string]: any }) or {}
        local name = tostring(meta.name or "")
        if name ~= "" and (not allowed or allowed[name]) then
            out[#out + 1] = {
                name = name,
                phase = tostring(st.phase or "Active"),
                created_at = meta.creationTimestamp,
            }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return { success = true, namespaces = out }, nil
end

local function check_ns(conn: any, raw_ns: any): (string?, error?)
    local fallback = (type(conn.namespace) == "string" and conn.namespace ~= "") and conn.namespace or "default"
    local ns, err = validate.dns_label((raw_ns ~= nil and raw_ns ~= "") and raw_ns or fallback, "namespace")
    if not ns then return nil, err end
    local allowed, allow_err = validate.parse_allowed_namespaces(conn.allowed_namespaces)
    if allow_err then return nil, allow_err end
    local a_err = validate.check_namespace_allowed(ns :: string, allowed)
    if a_err then return nil, a_err end
    return ns, nil
end

function M.list_pods(conn: any, args: any?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local ns, n_err = check_ns(conn, a.namespace)
    if not ns then return nil, n_err end
    local sel, s_err = validate.label_selector(a.label_selector)
    if s_err then return nil, s_err end
    local items, err = list_paginated(conn, "/api/v1/namespaces/" .. (ns :: string) .. "/pods", sel and { labelSelector = sel } or nil)
    if err or not items then return nil, err end
    local out: { any } = {}
    for _, item in ipairs(items) do
        local meta = type(item.metadata) == "table" and (item.metadata :: { [string]: any }) or {}
        local spec = type(item.spec) == "table" and (item.spec :: { [string]: any }) or {}
        local st = type(item.status) == "table" and (item.status :: { [string]: any }) or {}
        local ready_str, restarts = pod_ready_and_restarts(item)
        out[#out + 1] = {
            name = tostring(meta.name or ""),
            namespace = ns,
            phase = tostring(st.phase or "Unknown"),
            ready = ready_str,
            restarts = restarts,
            node = type(spec.nodeName) == "string" and spec.nodeName or nil,
            pod_ip = type(st.podIP) == "string" and st.podIP or nil,
            created_at = meta.creationTimestamp,
        }
    end
    return { success = true, namespace = ns, pods = out }, nil
end

function M.get_pod_logs(conn: any, args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local ns, n_err = check_ns(conn, a.namespace)
    if not ns then return nil, n_err end
    local name, r_err = validate.resource_name(a.name, "pod name")
    if not name then return nil, r_err end
    local default_tail = clamp_finite(conn.default_tail_lines, M.DEFAULT_TAIL_LINES, 1, M.MAX_TAIL_LINES)
    local tail, t_err = validate.clamp_int(a.tail_lines, default_tail, 1, M.MAX_TAIL_LINES, "tail_lines")
    if t_err then return nil, t_err end
    local since_sec: integer? = nil
    if a.since_seconds ~= nil then
        local sv, se = validate.clamp_int(a.since_seconds, 3600, 1, 86400 * 7, "since_seconds")
        if se then return nil, se end
        since_sec = sv
    end
    -- Omit Kubernetes limitBytes when tailLines is set: kube-apiserver applies
    -- limitBytes from the start of the tail slice and drops the newest lines.
    -- Instead bound the HTTP body to MAX_RESPONSE_BYTES and keep the trailing
    -- MAX_LOG_BYTES client-side so newest crash lines are preserved.
    local q: { [string]: any } = { tailLines = tail }
    if since_sec then q.sinceSeconds = since_sec end
    if a.previous == true then q.previous = "true" end
    if type(a.container) == "string" and a.container ~= "" then
        local c, c_err = validate.dns_label(a.container, "container")
        if not c then return nil, c_err end
        q.container = c
    end
    local path = "/api/v1/namespaces/" .. (ns :: string) .. "/pods/" .. (name :: string) .. "/log"
    local raw, _, err = do_request(conn, "GET", path, q, nil, "text/plain", M.MAX_RESPONSE_BYTES)
    if err then return nil, err end
    local logs = raw or ""
    local truncated = false
    if #logs > M.MAX_LOG_BYTES then
        logs = logs:sub(-M.MAX_LOG_BYTES)
        truncated = true
    end
    return {
        success = true,
        namespace = ns,
        name = name,
        tail_lines = tail,
        truncated = truncated or nil,
        logs = logs,
    }, nil
end

function M.list_deployments(conn: any, args: any?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local ns, n_err = check_ns(conn, a.namespace)
    if not ns then return nil, n_err end
    local items, err = list_paginated(conn, "/apis/apps/v1/namespaces/" .. (ns :: string) .. "/deployments", nil)
    if err or not items then return nil, err end
    local out: { any } = {}
    for _, item in ipairs(items) do
        local meta = type(item.metadata) == "table" and (item.metadata :: { [string]: any }) or {}
        local spec = type(item.spec) == "table" and (item.spec :: { [string]: any }) or {}
        local st = type(item.status) == "table" and (item.status :: { [string]: any }) or {}
        local tpl = type(spec.template) == "table" and (spec.template :: { [string]: any }) or {}
        local tspec = type(tpl.spec) == "table" and (tpl.spec :: { [string]: any }) or {}
        local images: { string } = {}
        for _, c in ipairs(type(tspec.containers) == "table" and (tspec.containers :: { any }) or {}) do
            if type(c) == "table" and type((c :: { [string]: any }).image) == "string" then
                images[#images + 1] = (c :: { [string]: any }).image :: string
            end
        end
        out[#out + 1] = {
            name = tostring(meta.name or ""),
            namespace = ns,
            replicas = math.floor(tonumber(spec.replicas) or 0),
            ready_replicas = math.floor(tonumber(st.readyReplicas) or 0),
            available_replicas = math.floor(tonumber(st.availableReplicas) or 0),
            images = images,
            created_at = meta.creationTimestamp,
        }
    end
    return { success = true, namespace = ns, deployments = out }, nil
end

function M.list_services(conn: any, args: any?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local ns, n_err = check_ns(conn, a.namespace)
    if not ns then return nil, n_err end
    local items, err = list_paginated(conn, "/api/v1/namespaces/" .. (ns :: string) .. "/services", nil)
    if err or not items then return nil, err end
    local out: { any } = {}
    for _, item in ipairs(items) do
        local meta = type(item.metadata) == "table" and (item.metadata :: { [string]: any }) or {}
        local spec = type(item.spec) == "table" and (item.spec :: { [string]: any }) or {}
        local ports: { string } = {}
        for _, p in ipairs(type(spec.ports) == "table" and (spec.ports :: { any }) or {}) do
            if type(p) == "table" then
                local pt = p :: { [string]: any }
                ports[#ports + 1] = tostring(pt.port or "") .. "/" .. tostring(pt.protocol or "TCP")
            end
        end
        out[#out + 1] = {
            name = tostring(meta.name or ""),
            namespace = ns,
            type = tostring(spec.type or "ClusterIP"),
            cluster_ip = type(spec.clusterIP) == "string" and spec.clusterIP or nil,
            ports = ports,
            external_ips = type(spec.externalIPs) == "table" and spec.externalIPs or nil,
        }
    end
    return { success = true, namespace = ns, services = out }, nil
end

function M.list_events(conn: any, args: any?): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local ns, n_err = check_ns(conn, a.namespace)
    if not ns then return nil, n_err end
    local limit, l_err = validate.clamp_int(a.limit, 50, 1, 200, "limit")
    if l_err then return nil, l_err end
    local data, err = do_json(conn, "GET", "/api/v1/namespaces/" .. (ns :: string) .. "/events", { limit = limit }, nil, nil)
    if err then return nil, err end
    local items = (type(data) == "table" and type((data :: { [string]: any }).items) == "table") and ((data :: { [string]: any }).items :: { any }) or {}
    local out: { any } = {}
    for _, item in ipairs(items) do
        local inv = type(item.involvedObject) == "table" and (item.involvedObject :: { [string]: any }) or {}
        out[#out + 1] = {
            type = tostring(item.type or "Normal"),
            reason = tostring(item.reason or ""),
            object = tostring(inv.kind or "") .. "/" .. tostring(inv.name or ""),
            message = tostring(item.message or ""),
            count = math.floor(tonumber(item.count) or 1),
            last_timestamp = item.lastTimestamp or item.eventTime,
        }
    end
    return { success = true, namespace = ns, events = out }, nil
end

local function is_sensitive_env_name(name: any): boolean
    if type(name) ~= "string" then return false end
    local u = name:upper()
    return u:find("SECRET", 1, true) ~= nil
        or u:find("TOKEN", 1, true) ~= nil
        or u:find("PASSWORD", 1, true) ~= nil
        or u:find("PASSWD", 1, true) ~= nil
        or u:find("API_KEY", 1, true) ~= nil
        or u:find("PRIVATE_KEY", 1, true) ~= nil
        or u:find("CREDENTIAL", 1, true) ~= nil
        or u:find("AUTH", 1, true) ~= nil
        or u:find("COOKIE", 1, true) ~= nil
        or u:find("DSN", 1, true) ~= nil
end

local function sanitize_annotations(raw: any): any
    if type(raw) ~= "table" then return nil end
    local out: { [string]: any } = {}
    for k, v in pairs(raw :: { [string]: any }) do
        if k ~= "kubectl.kubernetes.io/last-applied-configuration" then
            out[k] = v
        end
    end
    return out
end

local function sanitize_containers(containers: any)
    if type(containers) ~= "table" then return end
    for _, c in ipairs(containers :: { any }) do
        if type(c) == "table" and type((c :: { [string]: any }).env) == "table" then
            for _, ev in ipairs((c :: { [string]: any }).env :: { any }) do
                if type(ev) == "table" then
                    local et = ev :: { [string]: any }
                    if type(et.value) == "string" and is_sensitive_env_name(et.name) then
                        et.value = "[REDACTED]"
                    end
                end
            end
        end
    end
end

local function sanitize_spec(spec: any): any
    if type(spec) ~= "table" then return spec end
    local st = spec :: { [string]: any }
    sanitize_containers(st.containers)
    sanitize_containers(st.initContainers)
    sanitize_containers(st.ephemeralContainers)
    if type(st.template) == "table" then
        local tpl = st.template :: { [string]: any }
        if type(tpl.metadata) == "table" then
            local tmeta = tpl.metadata :: { [string]: any }
            tmeta.annotations = sanitize_annotations(tmeta.annotations)
        end
        if type(tpl.spec) == "table" then
            sanitize_spec(tpl.spec)
        end
    end
    if type(st.jobTemplate) == "table" then
        local jt = st.jobTemplate :: { [string]: any }
        if type(jt.metadata) == "table" then
            local jmeta = jt.metadata :: { [string]: any }
            jmeta.annotations = sanitize_annotations(jmeta.annotations)
        end
        if type(jt.spec) == "table" then
            sanitize_spec(jt.spec)
        end
    end
    return st
end

function M.describe_resource(conn: any, args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local kind_spec, k_err = validate.resolve_kind(a.kind)
    if not kind_spec then return nil, k_err end
    local name, r_err = validate.resource_name(a.name, "resource name")
    if not name then return nil, r_err end
    local path: string
    local ns: string? = nil
    if kind_spec.namespaced then
        local resolved_ns, n_err = check_ns(conn, a.namespace)
        if not resolved_ns then return nil, n_err end
        ns = resolved_ns
        path = kind_spec.api_prefix .. "/namespaces/" .. (resolved_ns :: string) .. "/" .. kind_spec.plural .. "/" .. (name :: string)
    else
        path = kind_spec.api_prefix .. "/" .. kind_spec.plural .. "/" .. (name :: string)
    end
    local data, err = do_json(conn, "GET", path, nil, nil, nil)
    if err then return nil, err end
    if type(data) ~= "table" then
        return { success = true, kind = kind_spec.kind, namespace = ns, name = name, resource = data }, nil
    end
    local dt = data :: { [string]: any }
    local meta = type(dt.metadata) == "table" and (dt.metadata :: { [string]: any }) or {}
    local safe_meta = {
        name = meta.name,
        namespace = meta.namespace,
        labels = meta.labels,
        annotations = sanitize_annotations(meta.annotations),
        creationTimestamp = meta.creationTimestamp,
        resourceVersion = meta.resourceVersion,
    }
    return {
        success = true,
        kind = kind_spec.kind,
        namespace = ns,
        name = name,
        metadata = safe_meta,
        spec = sanitize_spec(dt.spec),
        status = dt.status,
        data = kind_spec.kind == "configmap" and dt.data or nil,
    }, nil
end

function M.scale_deployment(conn: any, args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local ns, n_err = check_ns(conn, a.namespace)
    if not ns then return nil, n_err end
    local name, r_err = validate.resource_name(a.name, "deployment name")
    if not name then return nil, r_err end
    if a.replicas == nil then
        return nil, errors.new({ kind = errors.INVALID, message = "replicas is required (0 to 100)" })
    end
    local replicas, rep_err = validate.clamp_int(a.replicas, 0, 0, 100, "replicas")
    if rep_err then return nil, rep_err end
    local path = "/apis/apps/v1/namespaces/" .. (ns :: string) .. "/deployments/" .. (name :: string) .. "/scale"
    local data, err = do_json(conn, "PATCH", path, nil, { spec = { replicas = replicas } }, "application/merge-patch+json")
    if err then return nil, err end
    local st = type(data) == "table" and type((data :: { [string]: any }).status) == "table" and ((data :: { [string]: any }).status :: { [string]: any }) or {}
    return {
        success = true,
        namespace = ns,
        name = name,
        replicas = replicas,
        current_replicas = math.floor(tonumber(st.replicas) or replicas :: integer),
    }, nil
end

function M.restart_deployment(conn: any, args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local ns, n_err = check_ns(conn, a.namespace)
    if not ns then return nil, n_err end
    local name, r_err = validate.resource_name(a.name, "deployment name")
    if not name then return nil, r_err end
    local restarted_at = time.now():format(time.RFC3339)
    local patch = {
        spec = {
            template = {
                metadata = {
                    annotations = {
                        ["kubectl.kubernetes.io/restartedAt"] = restarted_at,
                    },
                },
            },
        },
    }
    local path = "/apis/apps/v1/namespaces/" .. (ns :: string) .. "/deployments/" .. (name :: string)
    local _, err = do_json(conn, "PATCH", path, nil, patch, "application/strategic-merge-patch+json")
    if err then return nil, err end
    return {
        success = true,
        namespace = ns,
        name = name,
        restarted_at = restarted_at,
    }, nil
end

function M.delete_pod(conn: any, args: any): (any?, error?)
    local a = type(args) == "table" and (args :: { [string]: any }) or {}
    local ns, n_err = check_ns(conn, a.namespace)
    if not ns then return nil, n_err end
    local name, r_err = validate.resource_name(a.name, "pod name")
    if not name then return nil, r_err end
    local grace, g_err = validate.clamp_int(a.grace_period_seconds, 30, 0, 300, "grace_period_seconds")
    if g_err then return nil, g_err end
    local path = "/api/v1/namespaces/" .. (ns :: string) .. "/pods/" .. (name :: string)
    local _, err = do_json(conn, "DELETE", path, { gracePeriodSeconds = grace }, nil, nil)
    if err then return nil, err end
    return {
        success = true,
        namespace = ns,
        name = name,
        grace_period_seconds = grace,
        deleted = true,
    }, nil
end

return M

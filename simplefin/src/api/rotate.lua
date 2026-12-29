-- PUT /simplefin/connections/{id}: replace a connection's credential with a new
-- setup token (or access URL). The new credential is claimed and probed before
-- the old one is discarded; a failed probe restores the previous context so the
-- caller never ends up with a half-rotated connection.

local http = require("http")
local json = require("json")
local logger = require("logger")
local component = require("component")
local transport = require("transport")

local CONNECTION_CONTRACT = "kickside.connection:connection"

local function write(res: any, status: any, payload: any)
    res:set_status(status)
    res:write_json(payload)
end

local function probe_candidate(component_id: string, access_url: string): (number?, string?)
    local candidate, build_err = transport.build(component_id, access_url)
    if build_err or not candidate then
        logger:warn("simplefin rotate candidate build failed", { component_id = component_id, error = tostring(build_err) })
        return nil, "The new credential is not a valid SimpleFIN access URL; the previous connection was kept."
    end
    local result, request_err = transport.accounts(candidate, { balances_only = true })
    if not result then
        logger:warn("simplefin rotate candidate probe transport failed", { component_id = component_id, error = tostring(request_err) })
        if request_err and errors.is(request_err, errors.TIMEOUT) then
            return nil, "The new credential failed; the previous connection was kept (request timeout)."
        end
        return nil, "The new credential could not be verified; the previous connection was kept."
    end
    if not result.success then
        logger:warn("simplefin rotate candidate probe rejected", {
            component_id = component_id,
            status_code = result.status_code,
            code = result.code,
        })
        local status_code = tonumber(result.status_code)
        if status_code and status_code > 0 then
            return nil, "The new credential failed; the previous connection was kept (SimpleFIN status " .. tostring(status_code) .. ")."
        end
        return nil, "The new credential failed; the previous connection was kept."
    end
    local set: any = result.data
    return #(set.accounts :: { any }), nil
end

-- Exchange, probe the candidate credential BEFORE touching persisted state,
-- then persist. Returns the account count on success, else a safe error message
-- and HTTP status.
local function rotate(component_id: string, credential: any, name: any): (number?, string?, any?)
    local access_url, exchange_err = transport.exchange(credential, component_id)
    if exchange_err or not access_url then
        logger:warn("simplefin rotate credential exchange failed", { component_id = component_id, error = tostring(exchange_err) })
        if exchange_err and errors.is(exchange_err, errors.INVALID) then
            return nil, tostring(exchange_err), http.STATUS.BAD_REQUEST
        end
        return nil, "The new SimpleFIN setup token could not be claimed; the previous connection was kept.", http.STATUS.BAD_REQUEST
    end
    local count, probe_err_msg = probe_candidate(component_id, access_url :: string)
    if probe_err_msg then
        return nil, probe_err_msg, http.STATUS.BAD_REQUEST
    end
    local stored, store_err = transport.persist_context(component_id, transport.claimed_context(access_url :: string))
    if not stored then
        logger:error("simplefin rotate context store failed", { component_id = component_id, error = tostring(store_err) })
        return nil, "Internal server error.", http.STATUS.INTERNAL_ERROR
    end
    if type(name) == "string" and name ~= "" then
        local meta_ok, meta_err = component.set_meta(component_id, { title = name })
        if not meta_ok then
            logger:error("simplefin rotate metadata update failed", { component_id = component_id, error = tostring(meta_err) })
            return nil, "Credential rotated but the connection name could not be updated.", http.STATUS.INTERNAL_ERROR
        end
    end
    return count, nil, nil
end

local function handler()
    local req, res = http.request(), http.response()
    if not req or not res then return nil, errors.new({ kind = errors.INTERNAL, message = "no HTTP context" }) end
    res:set_content_type(http.CONTENT.JSON)
    local component_id = req:param("id")
    if type(component_id) ~= "string" or component_id == "" then
        write(res, http.STATUS.BAD_REQUEST, { success = false, error = "component id is required" })
        return
    end
    component_id = component_id :: string
    local raw_body, body_err = req:body()
    if body_err then write(res, http.STATUS.BAD_REQUEST, { success = false, error = "invalid JSON" }); return end
    local body, decode_err = json.decode(raw_body)
    if decode_err or type(body) ~= "table" then
        write(res, http.STATUS.BAD_REQUEST, { success = false, error = "invalid JSON" })
        return
    end
    local instance, open_err = component.open(component_id, component.ACCESS.WRITE, CONNECTION_CONTRACT)
    if open_err or not instance then
        logger:warn("simplefin rotate connection open denied", { component_id = component_id, error = tostring(open_err) })
        write(res, http.STATUS.FORBIDDEN, { success = false, error = "connection unavailable" })
        return
    end
    local count, rotate_err, status = rotate(component_id, body.setup_token, body.name)
    if rotate_err then
        write(res, status or http.STATUS.INTERNAL_ERROR, { success = false, error = rotate_err })
        return
    end
    write(res, http.STATUS.OK, { success = true, component_id = component_id, account_count = count })
end

return { handler = handler, rotate = rotate }

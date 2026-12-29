-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- HubSpot attachment fetcher: Files API metadata -> signed URL -> bytes.
--
-- Uploads selects fetch_attachment from the attachment.fetcher registry entry.
-- The private-app token stays in the transport; the signed URL is a bearer
-- secret and never leaves this module, not even inside an error.
local http_client = require("http_client")
local transport = require("transport")
local types = require("types")

local M = { _transport = transport, _http = http_client }

M.MAX_BYTES = 50 * 1024 * 1024
M.DOWNLOAD_TIMEOUT_S = 120

local CONTENT_TYPES: { [string]: string } = {
    pdf = "application/pdf",
    doc = "application/msword",
    docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    xls = "application/vnd.ms-excel",
    xlsx = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    ppt = "application/vnd.ms-powerpoint",
    pptx = "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    csv = "text/csv",
    txt = "text/plain",
    png = "image/png",
    jpg = "image/jpeg",
    jpeg = "image/jpeg",
    gif = "image/gif",
    webp = "image/webp",
}

type FetchArgs = { ref: unknown?, component_id: unknown? }
type FileMeta = { name: unknown?, extension: unknown?, size: unknown?, archived: unknown? }
type SignedUrl = { url: unknown? }
type Fetched = { bytes: string, filename: string, content_type: string?, size: integer }
type Failure = { error: string }

local trim = require("text_trim").trim

local function fail(code: string, detail: string): Failure
    return { error = code .. ": " .. detail }
end

local function is_numeric_label(label: string): boolean
    return label:match("^%d+$") ~= nil or label:match("^0x[%da-f]+$") ~= nil
end

local function is_blocked_download_host(host: string): boolean
    local h = host:lower()
    if h == "" or h:sub(1, 1) == "." or h:sub(-1) == "." or h:find("..", 1, true) then
        return true
    end
    -- Require a DNS name (at least one dot) with valid hostname characters only.
    if not h:find(".", 1, true) or not h:match("^[a-z0-9%.%-]+$") then
        return true
    end
    -- Reject all IPv4 forms (dotted-quad, short-form 127.1, 169.254.43518, octal 0177.0.0.1,
    -- hex 0x7f.0.0.1, single integer 2130706433) via numeric/hex TLD check.
    local last_label = h:match("([^%.]+)$") or ""
    if is_numeric_label(last_label) then
        return true
    end
    if h == "localhost" or h:sub(-10) == ".localhost"
        or h:sub(-6) == ".local"
        or h:sub(-9) == ".internal"
        or h:sub(-10) == ".home.arpa"
        or h == "metadata.goog"
        or h:sub(-14) == ".metadata.goog"
        or h == "instance-data"
        or h:sub(-14) == ".instance-data" then
        return true
    end
    return false
end

-- validate_download_url enforces HTTPS, default port 443, no userinfo/control
-- characters/fragments, and a public DNS hostname (blocking private IPs,
-- loopback, link-local/cloud metadata, and plain HTTP).
function M.validate_download_url(raw: unknown): boolean
    if type(raw) ~= "string" then return false end
    local url = trim(raw)
    if url == "" or #url > 8192 then return false end
    if url:find("[%c%s#\\]") then return false end
    local scheme, rest = url:match("^([A-Za-z][A-Za-z0-9+.-]*)://(.*)$")
    if not scheme or not rest or scheme:lower() ~= "https" then return false end
    local authority = rest:match("^([^/%?#]+)")
    if not authority or authority == "" then return false end
    if authority:find("@", 1, true) then return false end
    -- Reject bracketed IPv6 literals.
    if authority:sub(1, 1) == "[" then return false end
    local host, port = authority:match("^([^:]+):(.*)$")
    if host then
        if port ~= "443" then return false end
    else
        host = authority
    end
    if is_blocked_download_host(host) then return false end
    return true
end

-- HubSpot HTTP statuses map onto the shared attachment error codes.
local function api_failure(what: string, status: integer): Failure
    if status == 401 or status == 403 then return fail("no_access", what .. " HTTP " .. status) end
    if status == 404 then return fail("not_found", what .. " HTTP 404") end
    return fail("download_failed", what .. " HTTP " .. status)
end

local function filename_of(meta: FileMeta, ref: string): string
    local name = trim(meta.name)
    local ext = trim(meta.extension)
    if name == "" then name = ref end
    if ext ~= "" and not name:lower():find("%." .. ext:lower() .. "$") then name = name .. "." .. ext end
    return name
end

local function header(headers: unknown, name: string): string
    if type(headers) ~= "table" then return "" end
    local h = headers :: { [string]: unknown }
    local value = h[name] or h[name:lower()]
    if type(value) == "table" then value = (value :: { unknown })[1] end
    return trim(value)
end

-- Generic types a file store answers when it does not know the file's type.
local GENERIC_TYPES: { [string]: boolean } = { ["application/octet-stream"] = true, ["binary/octet-stream"] = true }

-- content_type_of(headers, ext) -> the type HubSpot's file extension names;
-- the signed download's Content-Type only when the extension is unknown and
-- the header is not a generic octet-stream.
local function content_type_of(headers: unknown, ext: string): string?
    local by_ext = CONTENT_TYPES[ext:lower()]
    if by_ext then return by_ext end
    local declared = trim(header(headers, "Content-Type"):match("^[^;]+")):lower()
    if declared ~= "" and not GENERIC_TYPES[declared] then return declared end
    return nil
end

-- fetch_attachment({ref, component_id}) -> {bytes, filename, content_type, size}
-- or {error = "<code>: <detail>"} with codes no_access, not_found, too_large,
-- download_failed.
function M.fetch_attachment(args: unknown): Fetched | Failure
    local input: FetchArgs = type(args) == "table" and (args :: FetchArgs) or {}
    local ref = trim(input.ref)
    if not ref:match("^%d+$") or #ref > 32 then return fail("not_found", "invalid HubSpot file id") end

    local conn, conn_err = M._transport.connect(trim(input.component_id))
    if conn_err or not conn then return fail("no_access", "no HubSpot connection") end

    local meta_res, meta_err = M._transport.get_file(conn, ref)
    if meta_err or not meta_res then return fail("download_failed", "file metadata request failed") end
    if not meta_res.success then return api_failure("file metadata", meta_res.status_code or 0) end
    local meta = (type(meta_res.data) == "table" and meta_res.data or {}) :: FileMeta
    if meta.archived == true then return fail("not_found", "file is archived") end
    local declared = tonumber(meta.size)
    if declared and declared > M.MAX_BYTES then
        return fail("too_large", string.format("declared %d bytes > %d", declared, M.MAX_BYTES))
    end

    local url_res, url_err = M._transport.get_file_signed_url(conn, ref)
    if url_err or not url_res then return fail("download_failed", "signed URL request failed") end
    if not url_res.success then return api_failure("signed URL", url_res.status_code or 0) end
    local signed = (type(url_res.data) == "table" and url_res.data or {}) :: SignedUrl
    local url = trim(signed.url)
    if url == "" then return fail("download_failed", "HubSpot returned no signed URL") end
    if not M.validate_download_url(url) then
        return fail("download_failed", "rejected unsafe download URL")
    end

    local raw_response, http_err = M._http.request("GET", url, {
        timeout = M.DOWNLOAD_TIMEOUT_S,
        max_response_body = M.MAX_BYTES,
    })
    if http_err and tostring(http_err):find("response body too large", 1, true) then
        return fail("too_large", string.format("download exceeds %d bytes", M.MAX_BYTES))
    end
    local response = types.http_response(raw_response)
    if http_err or not response then return fail("download_failed", "download request failed") end
    if type(response.url) == "string" and response.url ~= "" and not M.validate_download_url(response.url) then
        return fail("download_failed", "rejected unsafe redirect URL")
    end
    if response.status_code ~= 200 then return api_failure("download", response.status_code) end
    local body = response.body
    if type(body) ~= "string" or body == "" then return fail("download_failed", "empty download") end

    local ext = trim(meta.extension)
    return ({
        bytes = body,
        filename = filename_of(meta, ref),
        content_type = content_type_of(response.headers, ext),
        size = #body,
    } :: Fetched)
end

return M

-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for Microsoft 365 Automation Sources:
-- Outlook Mail messages (delta-cursored), Outlook Calendar events, and OneDrive items.
local component = require("component")
local ctx = require("ctx")
local graph = require("graph")
local http = require("http")
local service = require("service")

local M = {}

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 100

type Deps = {
    component: any?,
    http: any?,
    base_url: string?,
    component_id: string?,
}

local function trim(value: unknown): string
    if type(value) ~= "string" then return "" end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clamp_limit(v: unknown): integer
    local n = tonumber(v) or DEFAULT_LIMIT
    n = math.floor(n)
    if n < 1 then return 1 end
    if n > MAX_LIMIT then return MAX_LIMIT end
    return n
end

local function data_error(code: string, message: string, retriable: boolean, scope: string, extra: { [string]: unknown }?): { [string]: unknown }
    local err_obj: { [string]: unknown } = {
        code = code,
        message = message,
        retriable = retriable,
        scope = scope,
    }
    if type(extra) == "table" then
        for k, v in pairs(extra) do err_obj[k] = v end
    end
    return { success = false, error = err_obj }
end

local function classify_error(err: error, token: string?): { [string]: unknown }
    local details = err:details()
    local d = type(details) == "table" and (details :: { [string]: unknown }) or {}
    local raw_code = tostring(d.code or "")
    local msg = http.redact(err:message(), token)
    local extra: { [string]: unknown } = {}
    if type(d.retry_after_ms) == "number" then extra.retry_after_ms = math.floor(d.retry_after_ms) end
    if raw_code == "needs_reauth" then
        extra.auth_expired = true
        return data_error("auth_expired", msg, false, "connection", extra)
    elseif raw_code == "denied_by_provider" or errors.is(err, errors.PERMISSION_DENIED) then
        return data_error("permission_denied", msg, false, "connection", extra)
    elseif raw_code == "rate_limited" then
        return data_error("rate_limited", msg, true, "capacity", extra)
    elseif raw_code == "cursor_expired" then
        return data_error("cursor_expired", msg, false, "flow", extra)
    elseif raw_code == "not_found" or errors.is(err, errors.NOT_FOUND) then
        return data_error("not_found", msg, false, "flow", extra)
    elseif errors.is(err, errors.INVALID) then
        return data_error("invalid_request", msg, false, "flow", extra)
    end
    return data_error("provider_unavailable", msg, err:retryable() == true, "provider", extra)
end

local function resolve_token(req: { [string]: unknown }, deps: Deps?): (string?, { [string]: unknown }?)
    local comp = (deps and deps.component) or component
    local config = type(req.config) == "table" and (req.config :: { [string]: unknown }) or {}
    -- Ambient component_id wins over config.connection_id to match kickside.data:pullable.
    local cid = trim(deps and deps.component_id)
    if cid == "" then cid = trim(ctx.get("component_id")) end
    if cid == "" then cid = trim(config.connection_id) end
    local _, token, cerr = service.resolve_connection(comp, cid ~= "" and cid or nil, false)
    if cerr or not token then
        return nil, classify_error(cerr or errors.new({ kind = errors.PERMISSION_DENIED, message = "no Microsoft 365 connection available" }), nil)
    end
    return token, nil
end

local function req_opts(deps: Deps?): { [string]: unknown }
    local deadline = ctx.get("deadline")
    return {
        deadline = type(deadline) == "string" and deadline or nil,
        base_url = deps and deps.base_url or nil,
        http = deps and deps.http or nil,
    }
end

local function sender_address(msg: { [string]: unknown }): string
    local from_obj = msg.from
    if type(from_obj) == "table" then
        local ea = (from_obj :: { emailAddress: { address: string? }? }).emailAddress
        if type(ea) == "table" and type(ea.address) == "string" then return ea.address end
    end
    return ""
end

local function sender_name(msg: { [string]: unknown }): string
    local from_obj = msg.from
    if type(from_obj) == "table" then
        local ea = (from_obj :: { emailAddress: { name: string? }? }).emailAddress
        if type(ea) == "table" and type(ea.name) == "string" then return ea.name end
    end
    return ""
end

local function first_nonempty(...: unknown): string?
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) == "string" and v ~= "" then return v end
    end
    return nil
end

local function pull_messages(req: { [string]: unknown }, token: string, opts: { [string]: unknown }, keys_only: boolean): { [string]: unknown }
    local config = type(req.config) == "table" and (req.config :: { [string]: unknown }) or {}
    local folder_id = trim(config.folder_id)
    if folder_id == "" then folder_id = "inbox" end
    local raw_cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: unknown }) or nil
    local cursor_url = raw_cursor and type(raw_cursor.url) == "string" and raw_cursor.url ~= "" and (raw_cursor.url :: string) or nil
    local limit = clamp_limit(req.limit)

    local data, err = graph.delta_messages(token, folder_id, cursor_url, limit, opts)
    if err or type(data) ~= "table" then
        return classify_error(err or errors.new({ kind = errors.UNAVAILABLE, message = "empty Graph delta response" }), token)
    end
    local body = data :: { [string]: unknown }
    local rows = type(body.value) == "table" and (body.value :: { { [string]: unknown } }) or {}
    local next_link = type(body["@odata.nextLink"]) == "string" and body["@odata.nextLink"] ~= "" and (body["@odata.nextLink"] :: string) or nil
    local delta_link = type(body["@odata.deltaLink"]) == "string" and body["@odata.deltaLink"] ~= "" and (body["@odata.deltaLink"] :: string) or nil
    local next_cursor: { [string]: unknown } = {}
    if next_link then
        next_cursor.url = next_link
    elseif delta_link then
        next_cursor.url = delta_link
    end
    local has_more = next_link ~= nil

    if keys_only then
        local keys: { { item_key: string, dedup_key: string } } = {}
        for _, row in ipairs(rows) do
            if type(row.id) == "string" and row.id ~= "" and row["@removed"] == nil then
                local key = "microsoft:message:" .. row.id
                keys[#keys + 1] = { item_key = key, dedup_key = key }
            end
        end
        local out: { [string]: unknown } = { success = true, keys = keys, next_cursor = next_cursor, has_more = has_more }
        if has_more and #keys == 0 then out.retry_after_ms = 0 end
        return out
    end

    local items: { { [string]: unknown } } = {}
    for _, row in ipairs(rows) do
        if type(row.id) == "string" and row.id ~= "" then
            local key = "microsoft:message:" .. row.id
            local modified = first_nonempty(row.lastModifiedDateTime, row.receivedDateTime)
            if row["@removed"] ~= nil then
                local removed_obj = type(row["@removed"]) == "table" and (row["@removed"] :: { reason: unknown? }) or nil
                local del_ver = first_nonempty(row.lastModifiedDateTime, removed_obj and removed_obj.reason)
                local del_item: { [string]: unknown } = {
                    item_key = key,
                    dedup_key = del_ver and (key .. ":delete:" .. del_ver) or (key .. ":delete"),
                    op = "delete",
                }
                if type(row.lastModifiedDateTime) == "string" and row.lastModifiedDateTime ~= "" then
                    del_item.source_version = row.lastModifiedDateTime
                    del_item.occurred_at = row.lastModifiedDateTime
                end
                items[#items + 1] = del_item
            else
                local received = first_nonempty(row.receivedDateTime)
                local version = modified or row.id
                local item: { [string]: unknown } = {
                    item_key = key,
                    dedup_key = key .. ":" .. version,
                    op = "upsert",
                    source_version = version,
                    payload = {
                        provider = "microsoft",
                        id = row.id,
                        conversation_id = row.conversationId,
                        folder_id = row.parentFolderId or folder_id,
                        subject = row.subject or "",
                        body_preview = row.bodyPreview or "",
                        from_address = sender_address(row),
                        from_name = sender_name(row),
                        received_at = received,
                        last_modified_at = first_nonempty(row.lastModifiedDateTime),
                        is_read = row.isRead == true,
                        is_draft = row.isDraft == true,
                        has_attachments = row.hasAttachments == true,
                        categories = type(row.categories) == "table" and row.categories or {},
                    },
                }
                local occ = first_nonempty(row.lastModifiedDateTime, received)
                if occ then item.occurred_at = occ end
                items[#items + 1] = item
            end
        end
    end
    local out: { [string]: unknown } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
    }
    if has_more and #items == 0 then out.retry_after_ms = 0 end
    return out
end

local function pull_events(req: { [string]: unknown }, token: string, opts: { [string]: unknown }, keys_only: boolean): { [string]: unknown }
    local config = type(req.config) == "table" and (req.config :: { [string]: unknown }) or {}
    local raw_cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: unknown }) or nil
    local cursor_url = raw_cursor and type(raw_cursor.url) == "string" and raw_cursor.url ~= "" and (raw_cursor.url :: string) or nil
    local params: { [string]: unknown } = {
        limit = clamp_limit(req.limit),
        calendar_id = trim(config.calendar_id),
        filter = trim(config.filter),
        cursor_url = cursor_url,
    }
    local data, err = graph.list_events(token, params, opts)
    if err or type(data) ~= "table" then
        return classify_error(err or errors.new({ kind = errors.UNAVAILABLE, message = "empty Graph events response" }), token)
    end
    local body = data :: { [string]: unknown }
    local rows = type(body.value) == "table" and (body.value :: { { [string]: unknown } }) or {}
    local next_link = type(body["@odata.nextLink"]) == "string" and body["@odata.nextLink"] ~= "" and (body["@odata.nextLink"] :: string) or nil
    local next_cursor: { [string]: unknown } = next_link and { url = next_link } or {}
    local has_more = next_link ~= nil

    if keys_only then
        local keys: { { item_key: string, dedup_key: string } } = {}
        for _, row in ipairs(rows) do
            if type(row.id) == "string" and row.id ~= "" then
                local key = "microsoft:event:" .. row.id
                keys[#keys + 1] = { item_key = key, dedup_key = key }
            end
        end
        local out: { [string]: unknown } = { success = true, keys = keys, next_cursor = next_cursor, has_more = has_more }
        if has_more and #keys == 0 then out.retry_after_ms = 0 end
        return out
    end

    local items: { { [string]: unknown } } = {}
    for _, row in ipairs(rows) do
        if type(row.id) == "string" and row.id ~= "" then
            local key = "microsoft:event:" .. row.id
            local start_obj = type(row.start) == "table" and (row.start :: { dateTime: string?, timeZone: string? }) or nil
            local end_obj = type(row["end"]) == "table" and (row["end"] :: { dateTime: string?, timeZone: string? }) or nil
            local loc_obj = type(row.location) == "table" and (row.location :: { displayName: string? }) or nil
            local modified = first_nonempty(row.lastModifiedDateTime)
            local version = first_nonempty(modified, start_obj and start_obj.dateTime, row.id) :: string
            local item: { [string]: unknown } = {
                item_key = key,
                dedup_key = key .. ":" .. version,
                op = "upsert",
                source_version = version,
                payload = {
                    provider = "microsoft",
                    id = row.id,
                    subject = row.subject or "",
                    start_time = start_obj and start_obj.dateTime or nil,
                    start_time_zone = start_obj and start_obj.timeZone or nil,
                    end_time = end_obj and end_obj.dateTime or nil,
                    end_time_zone = end_obj and end_obj.timeZone or nil,
                    location = loc_obj and loc_obj.displayName or "",
                    is_all_day = row.isAllDay == true,
                    web_link = row.webLink,
                    body_preview = row.bodyPreview or "",
                    last_modified_at = modified,
                },
            }
            if modified then item.occurred_at = modified end
            items[#items + 1] = item
        end
    end
    local out: { [string]: unknown } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
    }
    if has_more and #items == 0 then out.retry_after_ms = 0 end
    return out
end

local function pull_drive_items(req: { [string]: unknown }, token: string, opts: { [string]: unknown }, keys_only: boolean): { [string]: unknown }
    local config = type(req.config) == "table" and (req.config :: { [string]: unknown }) or {}
    local raw_cursor = type(req.cursor) == "table" and (req.cursor :: { [string]: unknown }) or nil
    local cursor_url = raw_cursor and type(raw_cursor.url) == "string" and raw_cursor.url ~= "" and (raw_cursor.url :: string) or nil
    local params: { [string]: unknown } = {
        limit = clamp_limit(req.limit),
        folder_id = trim(config.folder_id),
        cursor_url = cursor_url,
    }
    local data, err = graph.list_drive_items(token, params, opts)
    if err or type(data) ~= "table" then
        return classify_error(err or errors.new({ kind = errors.UNAVAILABLE, message = "empty Graph drive response" }), token)
    end
    local body = data :: { [string]: unknown }
    local rows = type(body.value) == "table" and (body.value :: { { [string]: unknown } }) or {}
    local next_link = type(body["@odata.nextLink"]) == "string" and body["@odata.nextLink"] ~= "" and (body["@odata.nextLink"] :: string) or nil
    local next_cursor: { [string]: unknown } = next_link and { url = next_link } or {}
    local has_more = next_link ~= nil

    if keys_only then
        local keys: { { item_key: string, dedup_key: string } } = {}
        for _, row in ipairs(rows) do
            if type(row.id) == "string" and row.id ~= "" then
                local key = "microsoft:drive_item:" .. row.id
                keys[#keys + 1] = { item_key = key, dedup_key = key }
            end
        end
        local out: { [string]: unknown } = { success = true, keys = keys, next_cursor = next_cursor, has_more = has_more }
        if has_more and #keys == 0 then out.retry_after_ms = 0 end
        return out
    end

    local items: { { [string]: unknown } } = {}
    for _, row in ipairs(rows) do
        if type(row.id) == "string" and row.id ~= "" then
            local key = "microsoft:drive_item:" .. row.id
            local modified = first_nonempty(row.lastModifiedDateTime)
            local version = first_nonempty(modified, row.id) :: string
            local file_obj = type(row.file) == "table" and (row.file :: { mimeType: string? }) or nil
            local item: { [string]: unknown } = {
                item_key = key,
                dedup_key = key .. ":" .. version,
                op = "upsert",
                source_version = version,
                payload = {
                    provider = "microsoft",
                    id = row.id,
                    name = row.name or "",
                    size = tonumber(row.size) or 0,
                    is_folder = type(row.folder) == "table",
                    mime_type = file_obj and file_obj.mimeType or nil,
                    web_url = row.webUrl,
                    last_modified_at = modified,
                },
            }
            if modified then item.occurred_at = modified end
            items[#items + 1] = item
        end
    end
    local out: { [string]: unknown } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
    }
    if has_more and #items == 0 then out.retry_after_ms = 0 end
    return out
end

function M.pull(kind: string, req: unknown, deps: Deps?): { [string]: unknown }
    local r = type(req) == "table" and (req :: { [string]: unknown }) or {}
    local token, terr = resolve_token(r, deps)
    if not token then return terr :: { [string]: unknown } end
    local opts = req_opts(deps)
    if kind == "messages" then return pull_messages(r, token, opts, false) end
    if kind == "events" then return pull_events(r, token, opts, false) end
    if kind == "drive_items" then return pull_drive_items(r, token, opts, false) end
    return data_error("invalid_config", "unknown Microsoft 365 source kind: " .. tostring(kind), false, "flow", nil)
end

function M.pull_keys(kind: string, req: unknown, deps: Deps?): { [string]: unknown }
    local r = type(req) == "table" and (req :: { [string]: unknown }) or {}
    local token, terr = resolve_token(r, deps)
    if not token then return terr :: { [string]: unknown } end
    local opts = req_opts(deps)
    if kind == "messages" then return pull_messages(r, token, opts, true) end
    if kind == "events" then return pull_events(r, token, opts, true) end
    if kind == "drive_items" then return pull_drive_items(r, token, opts, true) end
    return data_error("invalid_config", "unknown Microsoft 365 source kind: " .. tostring(kind), false, "flow", nil)
end

return M

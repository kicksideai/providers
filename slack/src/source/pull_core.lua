-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Shared kickside.data:pullable implementation for the Slack channel-messages source.
-- Stateless: the engine owns cursor, schedule, dedup, and sink routing.
--
-- conversations.history returns messages newest-first across pages:
--   cursor.oldest         = committed lower-bound watermark from prior completed pass
--   cursor.api_cursor     = Slack response_metadata.next_cursor while draining a pass
--   cursor.pending_oldest = highest ts observed so far across pages of the active pass
-- While has_more == true, oldest stays fixed so Slack paginates the same snapshot,
-- and pending_oldest tracks max(pending_oldest, page max_ts). When has_more == false,
-- oldest promotes to max(oldest, pending_oldest) so Page 1's newest ts is never lost
-- even when trailing pages contain older messages or zero new messages.
local ctx = require("ctx")
local transport = require("transport")

local M = {}

local DEFAULT_LIMIT = 50
local MAX_LIMIT = 200

type Deps = {
    transport: any?,
    component_id: string?,
}

local function trim(value: unknown): string
    if type(value) ~= "string" then return "" end
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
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

local function classify_slack_failure(res: any, context_label: string): { [string]: unknown }
    if type(res) ~= "table" then
        return data_error("provider_unavailable", "Slack " .. context_label .. " failed", true, "provider", nil)
    end
    local err_code = tostring(res.error or "request_failed")
    local status = tonumber(res.status_code) or 0
    if err_code == "invalid_auth" or err_code == "token_revoked" or err_code == "account_inactive" or status == 401 then
        return data_error("auth_expired", err_code, false, "connection", { auth_expired = true, provider_code = err_code })
    elseif err_code == "not_in_channel" or err_code == "missing_scope" or err_code == "channel_not_found" or status == 403 then
        return data_error(err_code == "channel_not_found" and "not_found" or "permission_denied", err_code, false, "flow", { provider_code = err_code })
    elseif err_code == "ratelimited" or status == 429 then
        return data_error("rate_limited", err_code, true, "capacity", { provider_code = err_code })
    elseif status >= 500 then
        return data_error("provider_unavailable", err_code, true, "provider", { provider_code = err_code })
    end
    return data_error("provider_error", err_code, false, "flow", { provider_code = err_code })
end

-- Compare Slack decimal timestamp strings ("1700000000.000100") numerically,
-- padding fractional digits on the right so "1.2" > "1.10".
local function ts_lt(a: string, b: string): boolean
    local a_sec, a_sub = a:match("^(%d+)%.?(%d*)$")
    local b_sec, b_sub = b:match("^(%d+)%.?(%d*)$")
    if not a_sec or not b_sec then return a < b end
    if #a_sec ~= #b_sec then return #a_sec < #b_sec end
    if a_sec ~= b_sec then return a_sec < b_sec end
    local fa, fb = a_sub or "", b_sub or ""
    local n = math.max(#fa, #fb)
    if #fa < n then fa = fa .. string.rep("0", n - #fa) end
    if #fb < n then fb = fb .. string.rep("0", n - #fb) end
    return fa < fb
end
M.ts_lt = ts_lt

local function ts_max(a: string, b: string): string
    if a == "" then return b end
    if b == "" then return a end
    return ts_lt(a, b) and b or a
end

local function ts_to_iso(ts: string): string?
    local sec = tonumber(ts:match("^(%d+)"))
    if not sec then return nil end
    local formatted = os.date("!%Y-%m-%dT%H:%M:%SZ", math.floor(sec))
    return type(formatted) == "string" and (formatted :: string) or nil
end

local function message_key(channel_id: string, ts: string): string
    return "slack:message:" .. channel_id .. ":" .. ts
end

local function to_item(channel_id: string, msg: any): { [string]: unknown }
    local ts = tostring(msg.ts or "")
    local key = message_key(channel_id, ts)
    local edited_ts = type(msg.edited) == "table" and type(msg.edited.ts) == "string" and msg.edited.ts ~= "" and (msg.edited.ts :: string) or nil
    local version = edited_ts or ts
    local item: { [string]: unknown } = {
        item_key = key,
        dedup_key = key .. ":" .. version,
        op = "upsert",
        source_version = version,
        payload = {
            provider = "slack",
            id = ts,
            channel_id = channel_id,
            ts = ts,
            user = msg.user,
            bot_id = msg.bot_id,
            text = msg.text or "",
            thread_ts = msg.thread_ts,
            reply_count = tonumber(msg.reply_count) or 0,
            subtype = msg.subtype,
            edited_ts = edited_ts,
        },
    }
    local iso = ts_to_iso(ts)
    if iso then item.occurred_at = iso end
    return item
end

local function prepare(req: any, deps: Deps?): (any?, { [string]: unknown }?)
    local config = type(req.config) == "table" and req.config or {}
    local channel_id = trim(config.channel_id)
    if channel_id == "" then
        return nil, data_error("invalid_config", "source config.channel_id is required", false, "flow", nil)
    end
    local raw_cursor = type(req.cursor) == "table" and req.cursor or nil
    local oldest = raw_cursor and trim(raw_cursor.oldest) or ""
    local api_cursor = raw_cursor and trim(raw_cursor.api_cursor) or ""
    local pending_oldest = raw_cursor and trim(raw_cursor.pending_oldest) or ""

    local limit = tonumber(req.limit) or DEFAULT_LIMIT
    limit = math.floor(limit)
    if limit < 1 then limit = 1 end
    if limit > MAX_LIMIT then limit = MAX_LIMIT end

    local tp = (deps and deps.transport) or transport
    -- Ambient component_id wins over config.connection_id to match kickside.data:pullable.
    local cid = trim(deps and deps.component_id)
    if cid == "" then cid = trim(ctx.get("component_id")) end
    if cid == "" then cid = trim(config.connection_id) end
    local conn, cerr = tp.connect(cid ~= "" and cid or nil, false)
    if cerr and errors.is(cerr, errors.PERMISSION_DENIED) then
        return nil, data_error("permission_denied", tostring(cerr), false, "connection", nil)
    end
    if cerr or not conn then
        return nil, data_error("provider_unavailable", tostring(cerr or "no Slack connection"), false, "connection", nil)
    end
    return {
        channel_id = channel_id,
        oldest = oldest,
        api_cursor = api_cursor,
        pending_oldest = pending_oldest,
        limit = limit,
        conn = conn,
        tp = tp,
    }, nil
end

local function fetch_page(r: any): ({ any }?, string?, { [string]: unknown }?, boolean?)
    local opts: { [string]: any } = { limit = r.limit }
    if r.oldest ~= "" then
        opts.oldest = r.oldest
        opts.inclusive = false
    end
    if r.api_cursor ~= "" then
        opts.cursor = r.api_cursor
    end
    local res, req_err = r.tp.conversation_history(r.conn, r.channel_id, opts)
    if req_err then
        return nil, nil, data_error("provider_unavailable", tostring(req_err), true, "provider", nil)
    end
    if type(res) ~= "table" or res.success ~= true then
        return nil, nil, classify_slack_failure(res, "conversations.history")
    end
    local data = type(res.data) == "table" and res.data or {}
    local raw_list = type(data.messages) == "table" and data.messages or {}
    local list: { any } = {}
    for _, msg in ipairs(raw_list) do
        if type(msg) == "table" and type(msg.ts) == "string" and msg.ts ~= "" then
            if r.oldest == "" or ts_lt(r.oldest, msg.ts) then
                list[#list + 1] = msg
            end
        end
    end
    table.sort(list, function(a: any, b: any): boolean return ts_lt(tostring(a.ts), tostring(b.ts)) end)
    local meta = type(data.response_metadata) == "table" and data.response_metadata or {}
    local next_api_cursor = type(meta.next_cursor) == "string" and meta.next_cursor ~= "" and meta.next_cursor or nil
    return list, next_api_cursor, nil, data.is_limited == true
end

local function build_next_cursor(r: any, page_max_ts: string, next_api_cursor: string?): ({ [string]: unknown }, boolean)
    local high_ts = ts_max(r.pending_oldest, page_max_ts)
    local has_more = next_api_cursor ~= nil
    local next_cursor: { [string]: unknown } = {}
    if has_more then
        -- Keep oldest pinned while draining pagination; carry pending_oldest forward.
        if r.oldest ~= "" then next_cursor.oldest = r.oldest end
        if high_ts ~= "" then next_cursor.pending_oldest = high_ts end
        next_cursor.api_cursor = next_api_cursor
    else
        local promoted = ts_max(r.oldest, high_ts)
        if promoted ~= "" then next_cursor.oldest = promoted end
    end
    return next_cursor, has_more
end

function M.pull(req: any, deps: Deps?): { [string]: unknown }
    req = type(req) == "table" and req or {}
    local r, perr = prepare(req, deps)
    if perr or not r then return perr :: { [string]: unknown } end

    local list, next_api_cursor, ferr = fetch_page(r)
    if ferr or not list then return ferr :: { [string]: unknown } end

    local items: { { [string]: unknown } } = {}
    local page_max_ts = ""
    for _, msg in ipairs(list) do
        items[#items + 1] = to_item(r.channel_id, msg)
        page_max_ts = ts_max(page_max_ts, tostring(msg.ts))
    end

    local next_cursor, has_more = build_next_cursor(r, page_max_ts, next_api_cursor)
    local out: { [string]: unknown } = {
        success = true,
        items = items,
        next_cursor = next_cursor,
        has_more = has_more,
    }
    if has_more and #items == 0 then out.retry_after_ms = 0 end
    return out
end

function M.pull_keys(req: any, deps: Deps?): { [string]: unknown }
    req = type(req) == "table" and req or {}
    local r, perr = prepare(req, deps)
    if perr or not r then return perr :: { [string]: unknown } end

    local list, next_api_cursor, ferr, is_limited = fetch_page(r)
    if ferr or not list then return ferr :: { [string]: unknown } end
    if is_limited then
        return data_error("history_unavailable",
            "the Slack workspace plan hides older messages, so the channel cannot be listed in full", false, "flow", nil)
    end

    local keys: { { item_key: string, dedup_key: string } } = {}
    local page_max_ts = ""
    for _, msg in ipairs(list) do
        local ts = tostring(msg.ts)
        local key = message_key(r.channel_id, ts)
        keys[#keys + 1] = { item_key = key, dedup_key = key }
        page_max_ts = ts_max(page_max_ts, ts)
    end

    local next_cursor, has_more = build_next_cursor(r, page_max_ts, next_api_cursor)
    local out: { [string]: unknown } = {
        success = true,
        keys = keys,
        next_cursor = next_cursor,
        has_more = has_more,
    }
    if has_more and #keys == 0 then out.retry_after_ms = 0 end
    return out
end

return M

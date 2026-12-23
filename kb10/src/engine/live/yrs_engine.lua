-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Lua SDK wrapping the Rust yrs WebAssembly component (kickside.kb10.engine.live:yrs_*).
-- Enforces strict byte and block limits on the O(|delta|) hot path and cold paths.

local funcs = require("funcs")

local M = {}

local FN_VALIDATE = "kickside.kb10.engine.live:yrs_validate_update"
local FN_MERGE = "kickside.kb10.engine.live:yrs_merge_updates"
local FN_STATE_VECTOR = "kickside.kb10.engine.live:yrs_state_vector"
local FN_DIFF = "kickside.kb10.engine.live:yrs_diff_state"
local FN_SEED_TEXT = "kickside.kb10.engine.live:yrs_seed_text"
local FN_APPLY_TEXT_EDIT = "kickside.kb10.engine.live:yrs_apply_text_edit"
local FN_READ_TEXT = "kickside.kb10.engine.live:yrs_read_text"
local FN_READ_MARKDOWN = "kickside.kb10.engine.live:yrs_read_markdown"

local DEFAULT_MAX_DELTA_BYTES = 65536
local DEFAULT_MAX_BLOCKS = 65536
local DEFAULT_MAX_SNAPSHOT_BYTES = 2 * 1024 * 1024

M.MAX_DELTA_BYTES = DEFAULT_MAX_DELTA_BYTES
M.MAX_BLOCKS = DEFAULT_MAX_BLOCKS
M.MAX_SNAPSHOT_BYTES = DEFAULT_MAX_SNAPSHOT_BYTES

local function to_native_error(wasm_err: any, fallback: string): error
    if type(wasm_err) == "userdata" then return wasm_err :: error end
    if type(wasm_err) == "table" then
        local code = tonumber(wasm_err.code) or 3
        local msg = type(wasm_err.message) == "string" and wasm_err.message or fallback
        if code == 2 then
            return errors.new({
                kind = errors.INVALID,
                retryable = false,
                message = msg,
                details = { code = "payload_too_large" },
            })
        end
        if code == 1 then
            return errors.new({
                kind = errors.INVALID,
                retryable = false,
                message = msg,
                details = { code = "invalid_crdt_update" },
            })
        end
        return errors.new({ kind = errors.INTERNAL, retryable = false, message = msg })
    end
    return errors.new({ kind = errors.INTERNAL, retryable = false, message = tostring(wasm_err or fallback) })
end

-- Unwrap a WIT result<T, yrs-error> returned by Wippy's function.wasm call.
local function unwrap_result(res: any, call_err: any, fallback: string): (any?, error?)
    if call_err then return nil, to_native_error(call_err, fallback) end
    if type(res) == "table" then
        if res.err ~= nil then return nil, to_native_error(res.err, fallback) end
        if res.ok ~= nil then return res.ok, nil end
    end
    return res, nil
end

function M.new(runtime: any?)
    local caller = (type(runtime) == "table" and runtime.funcs) or funcs
    local api = {}

    -- O(|delta|) hot path: validate ONLY the incoming delta bytes (never full state).
    function api.validate_update(delta: string, max_bytes: integer?, max_blocks: integer?): (any?, error?)
        if type(delta) ~= "string" or #delta == 0 then
            return nil, errors.new({ kind = errors.INVALID, message = "CRDT delta must be non-empty bytes" })
        end
        local mb = max_bytes or DEFAULT_MAX_DELTA_BYTES
        local mblk = max_blocks or DEFAULT_MAX_BLOCKS
        if #delta > mb then
            return nil, errors.new({
                kind = errors.INVALID,
                message = "CRDT delta exceeds limit of " .. tostring(mb) .. " bytes",
                details = { code = "payload_too_large", max_bytes = mb },
            })
        end
        local res, err = caller.call(FN_VALIDATE, delta, {
            ["max-bytes"] = mb,
            ["max-blocks"] = mblk,
        })
        local raw, u_err = unwrap_result(res, err, "yrs validate_update failed")
        if u_err or type(raw) ~= "table" then return nil, u_err end
        return {
            bytes = raw.bytes,
            block_count = raw["block-count"] or raw.block_count or 0,
            delete_count = raw["delete-count"] or raw.delete_count or 0,
        }, nil
    end

    -- Pack an array of binary Yjs updates into [u32_le len][bytes]... frames
    -- for single-copy top-level list<u8> WIT transfer into yrs_merge_updates.
    local function pack_updates(updates: { string }): string
        local parts: { string } = {}
        for i = 1, #updates do
            local chunk = updates[i]
            if type(chunk) == "string" and #chunk > 0 then
                local n = #chunk
                local b0 = n % 256
                local b1 = math.floor(n / 256) % 256
                local b2 = math.floor(n / 65536) % 256
                local b3 = math.floor(n / 16777216) % 256
                parts[#parts + 1] = string.char(b0, b1, b2, b3)
                parts[#parts + 1] = chunk
            end
        end
        return table.concat(parts)
    end

    -- Cold path: compact [snapshot, delta1, delta2, ...] into one binary state.
    function api.merge_updates(updates: { string }, max_output_bytes: integer?): (string?, error?)
        if type(updates) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "updates list is required" })
        end
        local packed = pack_updates(updates)
        if #packed == 0 then return "", nil end
        local limit = max_output_bytes or DEFAULT_MAX_SNAPSHOT_BYTES
        local res, err = caller.call(FN_MERGE, packed, limit)
        return unwrap_result(res, err, "yrs merge_updates failed")
    end

    -- Cold path: extract state vector from binary state.
    function api.state_vector(state: string): (string?, error?)
        local res, err = caller.call(FN_STATE_VECTOR, state or "")
        return unwrap_result(res, err, "yrs state_vector failed")
    end

    -- Cold path: compute minimal missing Yjs v1 diff relative to client_sv.
    function api.diff_state(state: string, client_sv: string): (string?, error?)
        local res, err = caller.call(FN_DIFF, state or "", client_sv or "")
        return unwrap_result(res, err, "yrs diff_state failed")
    end

    -- Cold path: seed initial Y.Text("content") state from UTF-8 Markdown.
    function api.seed_text(text: string, client_id: integer?): (string?, error?)
        local res, err = caller.call(FN_SEED_TEXT, text or "", client_id or 1)
        return unwrap_result(res, err, "yrs seed_text failed")
    end

    -- Cold path: compute minimal CRDT delta for an agent text replacement.
    function api.apply_text_edit(state: string, new_text: string, client_id: integer?): (string?, error?)
        local res, err = caller.call(FN_APPLY_TEXT_EDIT, state or "", new_text or "", client_id or 2)
        return unwrap_result(res, err, "yrs apply_text_edit failed")
    end

    -- Cold path: read UTF-8 Markdown text out of binary CRDT state (legacy Y.Text).
    function api.read_text(state: string): (string?, error?)
        local res, err = caller.call(FN_READ_TEXT, state or "")
        return unwrap_result(res, err, "yrs read_text failed")
    end

    -- Cold path: serialize Markdown from Tiptap Y.XmlFragment("default") or
    -- fall back to legacy Y.Text("content").
    function api.read_markdown(state: string): (string?, error?)
        local res, err = caller.call(FN_READ_MARKDOWN, state or "")
        return unwrap_result(res, err, "yrs read_markdown failed")
    end

    return api
end

local default = M.new()
M.validate_update = default.validate_update
M.merge_updates = default.merge_updates
M.state_vector = default.state_vector
M.diff_state = default.diff_state
M.seed_text = default.seed_text
M.apply_text_edit = default.apply_text_edit
M.read_text = default.read_text
M.read_markdown = default.read_markdown
return M

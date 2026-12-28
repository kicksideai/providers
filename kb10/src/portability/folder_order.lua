-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Order folder rows strictly parent-first (roots before children, deterministic id
-- tie-break) so importers satisfy kb10_folders.parent_id FKs in a single pass.
-- Defensive fallback preserves every row even if corrupt cyclic parent links exist.

local M = {}

function M.sort_parent_first(rows: { any }): { any }
    if #rows == 0 then return rows end
    local by_id: { [string]: any } = {}
    local unique: { any } = {}
    for _, row in ipairs(rows) do
        local id = tostring(row.id or "")
        if id ~= "" and not by_id[id] then
            by_id[id] = row
            unique[#unique + 1] = row
        end
    end
    if #unique <= 1 then return unique end

    local children: { [string]: { any } } = {}
    local roots: { any } = {}
    for _, row in ipairs(unique) do
        local pid = (type(row.parent_id) == "string" and row.parent_id ~= "") and row.parent_id or nil
        if pid and by_id[pid] and pid ~= row.id then
            local list = children[pid]
            if not list then
                list = {}
                children[pid] = list
            end
            list[#list + 1] = row
        else
            roots[#roots + 1] = row
        end
    end

    local function by_id_asc(a: any, b: any): boolean
        return tostring(a.id or "") < tostring(b.id or "")
    end
    table.sort(roots, by_id_asc)
    for _, list in pairs(children) do table.sort(list, by_id_asc) end

    local ordered: { any } = {}
    local emitted: { [string]: boolean } = {}
    local queue: { any } = {}
    local head = 1
    for _, r in ipairs(roots) do queue[#queue + 1] = r end
    while head <= #queue do
        local cur = queue[head]
        head = head + 1
        local id = tostring(cur.id or "")
        if id ~= "" and not emitted[id] then
            emitted[id] = true
            ordered[#ordered + 1] = cur
            local kids = children[id]
            if kids then
                for _, child in ipairs(kids) do queue[#queue + 1] = child end
            end
        end
    end

    if #ordered < #unique then
        local remaining: { any } = {}
        for _, row in ipairs(unique) do
            local id = tostring(row.id or "")
            if id ~= "" and not emitted[id] then
                emitted[id] = true
                remaining[#remaining + 1] = row
            end
        end
        table.sort(remaining, by_id_asc)
        for _, row in ipairs(remaining) do ordered[#ordered + 1] = row end
    end
    return ordered
end

return M

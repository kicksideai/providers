-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- ISO-8601 / RFC3339 timestamp parser for Asana REST API v1.0 emitting
-- fixed-width UTC RFC3339NANO strings ("2006-01-02T15:04:05.000000000Z") so
-- lexicographic watermark and source_version comparisons are exact.

local time = require("time")

local M = {}

local FIXED_RFC3339NANO = "2006-01-02T15:04:05.000000000Z"

type ParsedTimestamp = {
    sec: integer,
    nsec: integer,
    rfc3339: string,
    rfc3339nano: string,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.from_unix(sec: integer, nsec: integer?): ParsedTimestamp
    local s = math.floor(sec) :: integer
    local ns = math.max(0, math.min(999999999, math.floor(nsec or 0))) :: integer
    local t = time.unix(s, ns):utc()
    return {
        sec = s,
        nsec = ns,
        rfc3339 = t:format(time.RFC3339),
        rfc3339nano = t:format(FIXED_RFC3339NANO),
    }
end

function M.parse(raw: any): ParsedTimestamp?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return nil end

    -- Try RFC3339NANO first (handles fractional seconds + Z or offset).
    local parsed, err = time.parse(time.RFC3339NANO, s)
    if not err and parsed then
        local utc = parsed:utc()
        local sec = math.floor(utc:unix()) :: integer
        local nsec = math.floor(utc:nanosecond()) :: integer
        return {
            sec = sec,
            nsec = nsec,
            rfc3339 = utc:format(time.RFC3339),
            rfc3339nano = utc:format(FIXED_RFC3339NANO),
        }
    end

    -- Fallback: RFC3339 without fractional seconds.
    local p2, err2 = time.parse(time.RFC3339, s)
    if not err2 and p2 then
        local utc = p2:utc()
        local sec = math.floor(utc:unix()) :: integer
        return {
            sec = sec,
            nsec = 0,
            rfc3339 = utc:format(time.RFC3339),
            rfc3339nano = utc:format(FIXED_RFC3339NANO),
        }
    end

    return nil
end

return M

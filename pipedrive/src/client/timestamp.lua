-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pipedrive RFC3339 and legacy SQL UTC timestamp parser emitting fixed-width
-- UTC RFC3339NANO strings (for deterministic source_version / dest_version)
-- and fractional-second-free RFC3339 strings (for Pipedrive v2 updated_since).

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

local function from_unix(sec: integer, nsec: integer): ParsedTimestamp
    local t = time.unix(sec, nsec):utc()
    return {
        sec = sec,
        nsec = nsec,
        rfc3339 = t:format(time.RFC3339),
        rfc3339nano = t:format(FIXED_RFC3339NANO),
    }
end

function M.from_unix_sec(sec: number): ParsedTimestamp
    return from_unix(math.floor(sec) :: integer, 0)
end

-- Parses:
--   * RFC3339 / RFC3339NANO: "2026-03-15T10:20:30Z", "2026-03-15T10:20:30.123456Z", "2026-03-15T12:20:30+02:00"
--   * Pipedrive legacy SQL UTC timestamp: "2026-03-15 10:20:30" or "2026-03-15T10:20:30"
function M.parse(raw: any): ParsedTimestamp?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return nil end

    -- Normalize "YYYY-MM-DD HH:MM:SS" to "YYYY-MM-DDTHH:MM:SSZ"
    if s:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$") then
        s = s:gsub(" ", "T", 1) .. "Z"
    elseif s:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d$") then
        s = s .. "Z"
    end

    local parsed, err = time.parse(time.RFC3339NANO, s)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, s)
        if err or not parsed then return nil end
    end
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

return M

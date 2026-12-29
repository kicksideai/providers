-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Xero timestamp parser and formatter supporting both Microsoft JSON Date
-- (/Date(1700000000123+0000)/) and ISO-8601 / RFC3339 timestamps, emitting
-- fixed-width UTC RFC3339NANO strings (YYYY-MM-DDTHH:MM:SS.nnnnnnnnnZ) for
-- strictly bytewise-monotonic source_version comparisons.

local time = require("time")

local M = {}

type ParsedTimestamp = {
    sec: integer,
    nsec: integer,
    rfc3339nano: string,
    rfc3339: string,
}

local function trim(v: any): string
    if type(v) ~= "string" then return "" end
    return (v:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function format_fixed_utc(sec: integer, nsec: integer): (string, string)
    local clamped_nsec = nsec
    if clamped_nsec < 0 then clamped_nsec = 0 end
    if clamped_nsec > 999999999 then clamped_nsec = 999999999 end
    local t = time.unix(sec, 0):utc()
    local base = t:format("2006-01-02T15:04:05")
    local nano = string.format("%s.%09dZ", base, clamped_nsec)
    local rfc = base .. "Z"
    return nano, rfc
end

local function parse_xero_ms_date(raw: string): (integer?, integer?)
    -- Matches /Date(1700000000123+0000)/, /Date(1700000000123-0500)/, /Date(1700000000123)/
    local ms_str = raw:match("^/Date%((%-?%d+)%)/$")
        or raw:match("^/Date%((%-?%d+)[%+%-]%d%d%d%d%)/$")
    if not ms_str then return nil, nil end
    local ms = tonumber(ms_str)
    if not ms or ms ~= ms or ms == math.huge or ms == -math.huge then
        return nil, nil
    end
    local sec = math.floor(ms / 1000)
    local rem_ms = ms - (sec * 1000)
    local nsec = math.floor(rem_ms * 1000000)
    return sec :: integer, nsec :: integer
end

local function parse_iso_date_time(raw: string): (integer?, integer?)
    -- Normalize bare ISO-8601 without timezone suffix (Xero UpdatedDateUTC is UTC)
    local candidate = raw
    if candidate:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d$")
        or candidate:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d%.%d+$") then
        candidate = candidate .. "Z"
    end
    -- Normalize +0000 / -0500 offset without colon to +00:00 / -05:00
    candidate = candidate:gsub("([%+%-]%d%d)(%d%d)$", "%1:%2")

    local parsed, err = time.parse(time.RFC3339NANO, candidate)
    if err or not parsed then
        parsed, err = time.parse(time.RFC3339, candidate)
    end
    if err or not parsed then
        return nil, nil
    end
    local sec = parsed:unix()
    local total_ns = parsed:unix_nano()
    local nsec = total_ns - (sec * 1000000000)
    if nsec < 0 then nsec = 0 end
    if nsec > 999999999 then nsec = 999999999 end
    return sec :: integer, nsec :: integer
end

function M.parse(raw: any): ParsedTimestamp?
    if type(raw) ~= "string" then return nil end
    local s = trim(raw)
    if s == "" then return nil end

    local sec, nsec = parse_xero_ms_date(s)
    if sec == nil then
        sec, nsec = parse_iso_date_time(s)
    end
    if sec == nil or nsec == nil then return nil end

    local nano, rfc = format_fixed_utc(sec :: integer, nsec :: integer)
    return {
        sec = sec :: integer,
        nsec = nsec :: integer,
        rfc3339nano = nano,
        rfc3339 = rfc,
    }
end

function M.from_unix_sec(sec: number): ParsedTimestamp
    local s = math.floor(sec) :: integer
    local nano, rfc = format_fixed_utc(s, 0)
    return {
        sec = s,
        nsec = 0,
        rfc3339nano = nano,
        rfc3339 = rfc,
    }
end

-- Formats Unix epoch seconds into HTTP RFC1123 GMT for Xero's If-Modified-Since header.
function M.format_if_modified_since(sec: number): string
    local s = math.floor(sec) :: integer
    return time.unix(s, 0):utc():format("Mon, 02 Jan 2006 15:04:05 GMT")
end

return M

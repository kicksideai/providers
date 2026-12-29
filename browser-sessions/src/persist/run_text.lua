-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The encrypted parts of a run. Each one is bound to its person, its page and its place.
local json = require("json")
local crypto = require("crypto")
local seal = require("seal")

local M = {}

local function run_name(page_id: string): string return "run:" .. page_id end

function M.seal(text: string, key: string, actor: string, page_id: string, place: string): (string?, error?)
    return seal.seal(text, key, actor, run_name(page_id), place)
end

function M.open(sealed: string, key: string, actor: string, page_id: string, place: string): (string?, error?)
    return seal.open(sealed, key, actor, run_name(page_id), place)
end

-- seal_picture and open_picture work on the bytes of a file, which is bound to its id.
function M.seal_picture(bytes: string, key: string, actor: string, page_id: string, id: string): (string?, error?)
    return seal.seal_bytes(bytes, key, actor, run_name(page_id), "picture:" .. id)
end

function M.open_picture(bytes: string, key: string, actor: string, page_id: string, id: string): (string?, error?)
    return seal.open_bytes(bytes, key, actor, run_name(page_id), "picture:" .. id)
end

-- tag is the same for the same picture of a run, and tells nothing about the picture without the key.
function M.tag(bytes: string, key: string, actor: string, page_id: string): (string?, error?)
    return crypto.hmac.sha256(key, actor .. ":" .. page_id .. ":" .. bytes)
end

-- step opens the text of a step. It is empty when the text does not open.
function M.step(sealed: any, key: string, actor: string, page_id: string, step: integer): any
    local text = type(sealed) == "string" and M.open(sealed, key, actor, page_id, "text:" .. tostring(step)) or nil
    local value = text ~= nil and json.decode(text) or nil
    return type(value) == "table" and value or {}
end

return M

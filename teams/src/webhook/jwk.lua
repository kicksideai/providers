-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Microsoft Bot Framework JWKS fetcher, JWK-to-SPKI PEM converter, and RS256/ES256
-- JWT cryptographic signature verifier with bounded in-memory key caching.

local base64 = require("base64")
local crypto = require("crypto")
local http_client = require("http_client")
local json = require("json")
local time = require("time")

local M = {}
M._http = http_client

local KEY_CACHE_TTL_SEC = 900
local REFRESH_COOLDOWN_SEC = 60
local MAX_JWKS_BYTES = 256 * 1024

-- AlgorithmIdentifier SEQUENCE for rsaEncryption (OID 1.2.840.113549.1.1.1, NULL).
local RSA_ALG_ID = string.char(
    0x30, 0x0d,
    0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01,
    0x05, 0x00
)

-- AlgorithmIdentifier SEQUENCE for id-ecPublicKey (1.2.840.10045.2.1) + prime256v1 (1.2.840.10045.3.1.7).
local EC_P256_ALG_ID = string.char(
    0x30, 0x13,
    0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01,
    0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07
)

local P256_COORD_LEN = 32

local ALLOWED_ALGS: { [string]: boolean } = {
    RS256 = true,
    ES256 = true,
}

local ALG_BY_KEY_TYPE: { [string]: string } = {
    RSA = "RS256",
    EC = "ES256",
}

type CacheEntry = {
    keys: { any },
    fetched_at: number,
    expires_at: number,
}

local jwks_cache: { [string]: CacheEntry } = {}

function M.clear_cache()
    jwks_cache = {}
end

function M.decode_base64url(seg: string): string?
    if type(seg) ~= "string" or seg == "" then return nil end
    local s = seg:gsub("%-", "+"):gsub("_", "/")
    local pad = #s % 4
    if pad == 2 then s = s .. "==" elseif pad == 3 then s = s .. "=" elseif pad == 1 then return nil end
    local out, err = base64.decode(s)
    if err or type(out) ~= "string" then return nil end
    return out
end

local function der_length(n: number): string
    if n < 0x80 then
        return string.char(n)
    end
    local bytes: { string } = {}
    local rem = n
    while rem > 0 do
        table.insert(bytes, 1, string.char(rem % 256))
        rem = math.floor(rem / 256)
    end
    return string.char(0x80 + #bytes) .. table.concat(bytes)
end

local function der_tlv(tag: number, content: string): string
    return string.char(tag) .. der_length(#content) .. content
end

local function der_uint(bytes: string): string
    local i = 1
    while i < #bytes and bytes:byte(i) == 0 do i = i + 1 end
    local trimmed = bytes:sub(i)
    if #trimmed > 0 and trimmed:byte(1) >= 0x80 then
        trimmed = string.char(0) .. trimmed
    end
    return der_tlv(0x02, trimmed)
end

local function rsa_spki(jwk: { [string]: any }): (string?, string?)
    if type(jwk.n) ~= "string" or type(jwk.e) ~= "string" then
        return nil, "jwk missing n/e"
    end
    local n = M.decode_base64url(jwk.n)
    local e = M.decode_base64url(jwk.e)
    if not n or not e or n == "" or e == "" then
        return nil, "invalid jwk n/e"
    end
    local rsa_pubkey = der_tlv(0x30, der_uint(n) .. der_uint(e))
    local bit_string = der_tlv(0x03, string.char(0) .. rsa_pubkey)
    return der_tlv(0x30, RSA_ALG_ID .. bit_string), nil
end

local function ec_spki(jwk: { [string]: any }): (string?, string?)
    if jwk.crv ~= "P-256" then
        return nil, "unsupported jwk crv"
    end
    if type(jwk.x) ~= "string" or type(jwk.y) ~= "string" then
        return nil, "jwk missing x/y"
    end
    local x = M.decode_base64url(jwk.x)
    local y = M.decode_base64url(jwk.y)
    if not x or not y or #x ~= P256_COORD_LEN or #y ~= P256_COORD_LEN then
        return nil, "invalid jwk x/y"
    end
    local uncompressed_point = string.char(0x04) .. x .. y
    local bit_string = der_tlv(0x03, string.char(0) .. uncompressed_point)
    return der_tlv(0x30, EC_P256_ALG_ID .. bit_string), nil
end

-- Converts an RSA ({ kty = "RSA", n, e }) or EC P-256 ({ kty = "EC", crv = "P-256", x, y })
-- JWK into a SPKI "PUBLIC KEY" PEM accepted by crypto.jwt.verify.
function M.to_pem(jwk: any): (string?, string?)
    if type(jwk) ~= "table" then
        return nil, "jwk must be a table"
    end
    local t = jwk :: { [string]: any }
    local spki: string?, serr: string?
    if t.kty == "EC" then
        spki, serr = ec_spki(t)
    elseif t.kty == "RSA" then
        spki, serr = rsa_spki(t)
    else
        return nil, "unsupported jwk kty"
    end
    if not spki then return nil, serr end

    local b64, err = base64.encode(spki)
    if err or type(b64) ~= "string" then
        return nil, "failed to encode public key"
    end
    local lines: { string } = {}
    for i = 1, #b64, 64 do
        lines[#lines + 1] = b64:sub(i, i + 63)
    end
    return "-----BEGIN PUBLIC KEY-----\n" .. table.concat(lines, "\n") .. "\n-----END PUBLIC KEY-----\n", nil
end

function M.decode_segment(segment: string): (any?, string?)
    local raw = M.decode_base64url(segment)
    if not raw then return nil, "malformed JWT segment" end
    local obj, err = json.decode(raw)
    if err or type(obj) ~= "table" then return nil, "malformed JWT JSON" end
    return obj, nil
end

function M.header(jwt: string): (any?, string?)
    local dot = jwt:find(".", 1, true)
    if not dot then return nil, "malformed JWT" end
    return M.decode_segment(jwt:sub(1, dot - 1))
end

local function fetch_jwks(jwks_uri: string, now: number, force: boolean): ({ any }?, error?)
    local cached = jwks_cache[jwks_uri]
    if cached and not force and cached.expires_at > now then
        return cached.keys, nil
    end
    if cached and force and (now - cached.fetched_at) < REFRESH_COOLDOWN_SEC then
        return cached.keys, nil
    end

    local reply, req_err = M._http.request("GET", jwks_uri, {
        headers = {
            ["Accept"] = "application/json",
            ["User-Agent"] = "kickside-teams-provider",
        },
        timeout = "10s",
        max_response_body = MAX_JWKS_BYTES,
    })
    if req_err then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams JWKS fetch failed" })
    end
    if not reply then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams JWKS returned no response" })
    end
    local status = tonumber(reply.status_code) or 0
    if status < 200 or status >= 300 then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams JWKS returned HTTP " .. tostring(status) })
    end
    local decoded, dec_err = json.decode(type(reply.body) == "string" and (reply.body :: string) or "")
    if dec_err or type(decoded) ~= "table" then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams JWKS returned invalid JSON" })
    end
    local keys = (decoded :: { [string]: any }).keys
    if type(keys) ~= "table" then
        return nil, errors.new({ kind = errors.UNAVAILABLE, message = "Teams JWKS payload missing keys" })
    end
    jwks_cache[jwks_uri] = {
        keys = keys :: { any },
        fetched_at = now,
        expires_at = now + KEY_CACHE_TTL_SEC,
    }
    return keys :: { any }, nil
end

local function select_jwk(keys: { any }, kid: string, token_alg: string): (any?, string?)
    if kid == "" then return nil, nil end
    local selected: any = nil
    local selected_alg: string? = nil
    for _, k in ipairs(keys) do
        if type(k) == "table" then
            local kt = k :: { [string]: any }
            local alg = type(kt.kty) == "string" and ALG_BY_KEY_TYPE[kt.kty] or nil
            local supported = alg ~= nil and (kt.kty ~= "EC" or kt.crv == "P-256")
            if supported and type(kt.kid) == "string" and kt.kid == kid then
                if alg == token_alg then
                    return kt, alg
                end
                if not selected then
                    selected, selected_alg = kt, alg
                end
            end
        end
    end
    return selected, selected_alg
end

local function unauthenticated(msg: string): error
    return errors.new({ kind = errors.INVALID, details = { code = "unauthenticated" }, message = msg })
end

-- Verifies a Bot Framework JWT cryptographically against the JWKS at jwks_uri
-- using crypto.jwt.verify (RS256 or ES256). Rejects unsigned, alg=none, HS256,
-- tampered, and unknown-kid tokens unconditionally.
function M.verify_jwt(token: string, jwks_uri: string, now_unix: number?): (any?, error?)
    if type(token) ~= "string" or token == "" then
        return nil, unauthenticated("Missing JWT token")
    end
    if type(jwks_uri) ~= "string" or jwks_uri == "" then
        return nil, unauthenticated("Teams JWKS URI is not configured")
    end
    local p1, p2, p3 = token:match("^([^%.]+)%.([^%.]+)%.([^%.]+)$")
    if not p1 or not p2 or not p3 or p3 == "" then
        return nil, unauthenticated("Malformed JWT structure")
    end

    local hdr, herr = M.decode_segment(p1 :: string)
    if herr or type(hdr) ~= "table" then
        return nil, unauthenticated("Invalid JWT header")
    end
    local ht = hdr :: { [string]: any }
    local alg = type(ht.alg) == "string" and ht.alg or ""
    if not ALLOWED_ALGS[alg] then
        return nil, unauthenticated("Unsupported JWT signing algorithm")
    end
    local kid = type(ht.kid) == "string" and ht.kid or ""
    if kid == "" then
        return nil, unauthenticated("Missing JWT kid header")
    end

    local now = now_unix or time.now():unix()
    local keys, k_err = fetch_jwks(jwks_uri, now, false)
    if k_err or not keys then
        return nil, k_err or errors.new({ kind = errors.UNAVAILABLE, message = "Teams JWKS unavailable" })
    end

    local key, key_alg = select_jwk(keys, kid, alg)
    if not key then
        local refreshed, r_err = fetch_jwks(jwks_uri, now, true)
        if not r_err and refreshed then
            key, key_alg = select_jwk(refreshed, kid, alg)
        end
    end
    if not key or key_alg ~= alg then
        return nil, unauthenticated("No matching signing key in Teams JWKS")
    end

    local pem, pem_err = M.to_pem(key)
    if not pem then
        return nil, unauthenticated("Invalid signing key in Teams JWKS: " .. tostring(pem_err))
    end

    -- Verify signature cryptographically (validate_claims = false because callers
    -- enforce strict iss/aud/exp/nbf/serviceurl checks with injectable now_unix).
    local claims, verr = crypto.jwt.verify(token, pem, alg, false)
    if verr or type(claims) ~= "table" then
        return nil, unauthenticated("Invalid Bot Framework JWT signature")
    end
    return claims, nil
end

return M

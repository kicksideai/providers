-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure secret-free webhook payload normalizer for kickside.whatsapp:client
-- (checks ACCESS.READ via component metadata only; zero secret decryption,
-- zero service/API imports, zero secret/HTTP policies).

local base = require("base")
local webhook = require("webhook")

local function normalize_webhook_payload(args: any): (any?, error?)
    local id, id_err = base.component_id()
    if not id then return nil, id_err end
    local _, meta_err = base.public_meta(id :: string)
    if meta_err then
        if errors.is(meta_err, errors.NOT_FOUND) or errors.is(meta_err, errors.PERMISSION_DENIED) then
            return nil, errors.new({ kind = errors.NOT_FOUND, message = "WhatsApp connection not found or inaccessible" })
        end
        return nil, meta_err
    end
    local payload: any = args
    if type(args) == "table" and (args :: { [string]: any }).payload ~= nil then
        payload = (args :: { [string]: any }).payload
    end
    return webhook.normalize_webhook_payload(payload), nil
end

return {
    normalize_webhook_payload = normalize_webhook_payload,
}

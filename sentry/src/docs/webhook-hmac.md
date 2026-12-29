<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Sentry Webhook HMAC-SHA256 Verification

Sentry signs every Internal Integration webhook delivery with an HMAC-SHA256 digest of the raw UTF-8 HTTP request body using your integration's **Client Secret**, sent in the `Sentry-Hook-Signature` HTTP header.

## Storing the Webhook Secret

1. Copy the **Client Secret** from your Sentry Internal Integration settings.
2. Open your Sentry connection in KickSide, expand **Advanced**, and paste it into **Webhook client secret (`webhook_secret`)**.
3. `webhook_secret` is declared in `secret_fields` and stored encrypted in private component context. Callers never read the raw secret.

## Verifying Deliveries via `kickside.sentry:client`

Downstream webhook receivers verify signatures through the typed `kickside.sentry:client` contract:

```lua
local component = require("component")

local client, err = component.open(connection_id, component.ACCESS.READ, "kickside.sentry:client")
if not client then return nil, err end

local res, v_err = client:verify_webhook_signature({
    raw_body = raw_http_body,
    signature = req:header("Sentry-Hook-Signature"),
})
if v_err or not res or res.verified ~= true then
    -- Reject delivery with HTTP 401 Unauthorized
end
```

## Security Properties

- **Raw body integrity**: Always pass the exact raw UTF-8 request body string before JSON parsing/re-encoding so whitespace and key ordering match Sentry's signature byte-for-byte.
- **Constant-time comparison**: `verify_webhook_signature` compares the 64-character hex digest byte-by-byte across the full length to prevent timing side-channels.
- **Zero secret exposure**: Neither `webhook_secret` nor the expected HMAC digest is ever returned in results or error messages.

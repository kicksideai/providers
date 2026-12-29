<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Twilio Safety Model, Allowlists, and Webhook Verification

`kickside/twilio` is designed with defense-in-depth guardrails so agents and automations can inspect messaging/voice telemetry safely while preventing accidental outbound SMS spend, credential leakage, or SSRF.

## Access control and read-only defaults

- **Read-only by default:** Every new Twilio connection defaults to `access_mode = "read_only"`. All write operations (`send_sms`, `start_verification`, `check_verification`, `cancel_call`, and `twilio_sms` sink writes) fail closed with `PERMISSION_DENIED` until an administrator explicitly enables `read_write`.
- **Component ACL isolation:** Read operations require `component.ACCESS.READ`; write operations require `component.ACCESS.WRITE`. Unknown or unauthorized connections are hidden uniformly as `NOT_FOUND`.
- **Human approval and confirmation:** Every mutating agent/MCP tool declares `approval: { required: true, approve_all: true }` and requires `confirm: true` in both the tool handler and service layer.
- **Split exact-ID policies:** `module_access` and `module_runtime` enumerate contract and automation IDs explicitly without wildcards and never shadow traits or tools. Tool access is split into `reader_tools`, `messenger_tools`, and `operator_tools` (`intent: tool_access`).

## Recipient allowlists and input validation

- **E.164 recipient allowlist (`allowed_recipient_prefixes`):** When configured, every outbound `twilio_send_sms`, `twilio_start_verification`, `twilio_check_verification`, and `twilio_sms` sink delivery must match one of the configured E.164 prefixes (such as `+1415` or `+4420`). When an E.164 prefix allowlist is active, email Verify requests fail closed rather than bypassing phone restrictions.
- **Strict format checks:** Account SIDs (`AC...`), Message SIDs (`SM...`/`MM...`), Call SIDs (`CA...`), Messaging Service SIDs (`MG...`), Verify Service SIDs (`VA...`), API Key SIDs (`SK...`), and E.164 numbers (`^\+[1-9]\d{6,14}$`) are validated before any HTTP call is constructed.
- **Bounded SMS bodies and safe callbacks:** Outbound SMS bodies are bounded to 1–1600 characters. Optional `status_callback` URLs must be public `https://` URLs with no private IPs, metadata hosts, octal/shorthand/hex IPv4, private RFC 4291 IPv6, trailing dots, userinfo, fragments, or path traversal.

## Origin pinning, SSRF protection, and secret redaction

- **Pinned egress policy:** Every outbound HTTP function attaches `secret_context_dispatch`, `secret_context_read`, `provider_http_egress_policy`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`. `provider_http_egress_policy` permits requests strictly to `https://api.twilio.com(:443)?/2010-04-01/` and `https://verify.twilio.com(:443)?/v2/`.
- **Redirect and 5xx suppression:** Transport verifies `response.url` same-origin parity, rejects all 3xx redirects, rejects empty or malformed 2xx JSON responses, and suppresses raw 5xx upstream bodies completely.
- **Secret and OTP redaction:** Auth Tokens, API Key Secrets, HTTP Basic base64 strings, `Authorization:` headers, and Verify OTP `code` values are redacted from all error strings before returning to callers.

## Verifying inbound Twilio webhooks (`X-Twilio-Signature`)

Downstream workflows and HTTP handlers should verify inbound Twilio SMS and Voice webhooks through the secret-isolated `verify_webhook_signature` method on `kickside.twilio:client` rather than reading raw credentials from component context:

```lua
local contract = require("contract")

local def = assert(contract.get("kickside.twilio:client"))
local client = assert(def:open("kickside.twilio.connection:connection", {
    component_id = connection_id,
}))
local res, err = client:verify_webhook_signature({
    url = request_url,
    params = form_params,
    signature = headers["X-Twilio-Signature"],
})
-- res = { success = true, valid = true|false, algorithm = "hmac-sha1" }
```

Twilio signs webhooks exclusively with your **Account Auth Token** (never with an API Key Secret). If your connection authenticates REST calls with an API Key (`api_key_sid` + `api_key_secret`) and you also need inbound webhook verification, store the Account Auth Token in `auth_token` on the connection; otherwise `verify_webhook_signature` fails closed with an explicit `INVALID` error. Internally, verification sorts form parameter keys lexicographically, appends `key .. value` to the exact request URL, computes raw 20-byte HMAC-SHA1 via `hash.hmac_sha1`, base64-encodes the digest, and compares using `crypto.constant_time_compare` without ever returning the raw token or expected signature.

<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/whatsapp

WhatsApp Business Cloud API connector for KickSide targeting Meta's Graph API (`https://graph.facebook.com/{api_version}/`).

This module installs independently into a [KickSide](https://kickside.ai) host and provides:

- **Typed Service Contract (`kickside.whatsapp:client`)** — 5 read operations, 4 write operations gated by `ACCESS.WRITE`, `access_mode == "read_write"`, explicit confirmation, and optional `allowed_recipient_prefixes` E.164 allowlists, plus 3 secret-free webhook methods (`verify_webhook_signature`, `verify_webhook_challenge`, `normalize_webhook_payload`) without ever exposing the raw System User access token, app secret, or webhook verify token.
- **Agent Capabilities & MCP Presets** — `whatsapp_reader`, `whatsapp_messenger`, and `whatsapp_operator` traits plus `preset.reader`, `preset.messenger`, and `preset.operator` MCP presets.
- **Webhook Verification & Normalization Library (`kickside.whatsapp.client:webhook`)** — Constant-time `X-Hub-Signature-256` HMAC-SHA256 verification, Meta `GET` challenge verification, and defensive normalization of inbound message events and delivery status updates.
- **Pullable Automation Source (`kickside.data:pullable`)** — `whatsapp_templates` streams WhatsApp Business message templates with Graph cursor pagination (`paging.cursors.after`), deterministic `source_version`, and `reconcile.pull_keys`.
- **Writable Automation Sink (`kickside.data:writable`)** — `whatsapp_message` delivers text and template messages with `at_most_once` semantics, `access_mode == "read_write"`, and `allowed_recipient_prefixes` enforcement.
- **Embedded Documentation** — `wippy.documentation.page` guides for setup, safety model, and messaging/webhooks.

## Quick start

1. Create or select a Meta App with the **WhatsApp** product enabled, create a **System User** in Meta Business Settings, assign your WhatsApp Business Account (WABA), and generate a permanent System User access token with `whatsapp_business_management` and `whatsapp_business_messaging` permissions.
2. In **Connections → WhatsApp Business**, configure:
   - **Phone Number ID** (`phone_number_id`): Numeric Phone Number ID from WhatsApp Manager (digits only).
   - **WABA ID** (`waba_id`): Numeric WhatsApp Business Account ID (digits only).
   - **Access Token** (`access_token`): Permanent System User token stored encrypted in private component context and sent strictly as `Authorization: Bearer`.
   - **App Secret** (`app_secret`, optional): Meta App Secret stored encrypted for `X-Hub-Signature-256` webhook HMAC verification.
   - **Webhook Verify Token** (`webhook_verify_token`, optional): Shared token stored encrypted for Meta `GET` webhook handshake verification.
   - **Access Mode** (`access_mode`): `read_only` (default, recommended for template sync and inspection) or `read_write` (permits approval-gated outbound sends, read receipts, and writable sink delivery).
   - **Allowed Recipient Prefixes** (`allowed_recipient_prefixes`, optional): Comma-separated E.164 digits or country/number prefixes restricting outbound recipients (for example `1415, 447700900`).
   - **Advanced**:
     - `api_version`: Meta Graph API version matching `^v[0-9]+\.[0-9]+$` (default `v22.0`).
     - `timeout_seconds`: HTTP request timeout in seconds (`5`–`120`, default `30`).

## Agent capabilities and MCP presets

- **WhatsApp Reader (`whatsapp_reader` / `preset.reader`)**: `whatsapp_get_phone_profile`, `whatsapp_list_phone_numbers`, `whatsapp_list_templates`, `whatsapp_get_template`, `whatsapp_get_media_metadata` (`state.read`, read-only).
- **WhatsApp Messenger (`whatsapp_messenger` / `preset.messenger`)**: All 5 read tools plus `whatsapp_send_text`, `whatsapp_send_template`, and `whatsapp_mark_read` (`state.read`, `state.write`; `approval.required: true`, `confirm: true`, `access_mode == "read_write"`, and `allowed_recipient_prefixes` compliance).
- **WhatsApp Operator (`whatsapp_operator` / `preset.operator`)**: Full superset of all 5 read tools and all 4 write tools, adding `whatsapp_send_media` (`approval.required: true`, `confirm: true`, and strict public HTTPS media link validation).

## Security guarantees

- **Strict HTTPS:443 origin & versioned path pinning:** Outbound HTTP functions enforce `provider_http_egress_policy` (`^https://graph\.facebook\.com(:443)?/v[0-9]+\.[0-9]+/`), `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`. `url_guard` blocks metadata hosts, private IPs, non-canonical numeric IPv4 (octal, hex, shorthand, integer), malformed/private RFC 4291 IPv6, trailing-dot domains, redirects, and path traversal.
- **Secret & 5xx redaction:** Access tokens, app secrets, webhook verify tokens, `Authorization: Bearer` headers, Meta `EAA...` tokens, and raw upstream 5xx bodies are redacted before returning errors. `whatsapp_get_media_metadata` never exposes temporary media download URLs.
- **Least-privilege exact-ID policies:** `module_access`, `module_runtime`, `reader_tools`, `messenger_tools`, and `operator_tools` enumerate every entry ID explicitly with zero `*` wildcards and zero tool shadowing.

## Development

```sh
make -C whatsapp lockrefresh
make -C whatsapp lint test
make -C whatsapp test-pg
```

See [src/README.md](src/README.md) for registry namespaces, contracts, automation ports, and security policies.

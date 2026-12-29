<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/whatsapp

Connect Meta WhatsApp Business Cloud API (`https://graph.facebook.com/{api_version}/`) to KickSide for template discovery, profile inspection, approval-gated outbound messaging, webhook verification, and automation workflows.

## What this module provides

- **Connection (`kickside.whatsapp.connection:connection`)** — Credential-backed Messaging connection with numeric `phone_number_id` and `waba_id` validation, encrypted `access_token`, optional `app_secret` and `webhook_verify_token`, `read_only` default mode, optional E.164 `allowed_recipient_prefixes` allowlist, live `test_connection` verification against `GET /{api_version}/{phone_number_id}`, and paginated `discover_resources` across approved message templates and WABA phone numbers.
- **Typed Client Contract (`kickside.whatsapp:client`)** — 5 read operations (`get_phone_profile`, `list_phone_numbers`, `list_templates`, `get_template`, `get_media_metadata`), 4 write operations (`send_text`, `send_template`, `send_media`, `mark_read`), and 3 secret-free webhook methods (`verify_webhook_signature`, `verify_webhook_challenge`, `normalize_webhook_payload`).
- **Webhook Verification & Parser (`kickside.whatsapp.client:webhook`)** — Constant-time `X-Hub-Signature-256` HMAC-SHA256 verification, Meta `GET` subscribe challenge validation, and safe normalization of inbound message events and delivery status updates.
- **Agent Traits & MCP Presets (`kickside.whatsapp.traits`)** — `whatsapp_reader`, `whatsapp_messenger`, and `whatsapp_operator` traits plus `preset.reader`, `preset.messenger`, and `preset.operator` MCP presets, with `approval.required: true` and `confirm: true` on every write tool.
- **Pullable Template Source (`kickside.whatsapp.source`)** — `kickside.data:pullable` source and `kickside.automation.port` (`whatsapp_templates`) with Meta Graph cursor pagination (`paging.cursors.after`), deterministic `source_version`, and `reconcile.pull_keys`.
- **Writable Message Sink (`kickside.whatsapp.sink`)** — `kickside.data:writable` sink and `kickside.automation.port` (`whatsapp_message`) with `at_most_once` delivery supporting text and template messages under `read_write` and `allowed_recipient_prefixes` enforcement.
- **Documentation (`kickside.whatsapp.docs`)** — Embedded `wippy.documentation.page` guides for setup, safety model, and messaging and webhooks.

## Registry namespaces

- `kickside.whatsapp` — `ns.definition`, dependencies, `endpoint_api` requirement, and `kickside.whatsapp:client` contract.
- `kickside.whatsapp.client` — `url_guard`, `api`, `service`, and `webhook`.
- `kickside.whatsapp.connection` — `connection` contract binding, pure `lifecycle` (`get_status`, `delete`), and typed client handlers.
- `kickside.whatsapp.traits` — 9 tools, 3 agent traits, and 3 MCP presets.
- `kickside.whatsapp.source` — `whatsapp_templates` pullable source, reconcile key scanner, and automation port.
- `kickside.whatsapp.sink` — `whatsapp_message` writable sink and automation port.
- `kickside.whatsapp.docs` — Embedded operational guides.
- `kickside.whatsapp.security` — Exact-ID `module_access`, `module_runtime`, split `reader_tools` / `messenger_tools` / `operator_tools` (`intent: tool_access`), `provider_http_egress_policy`, `secret_context_dispatch`, `secret_context_read`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.

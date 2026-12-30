<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# WhatsApp Messaging, Template Sync, Writable Sinks, and Webhooks

This guide covers agent tools, the pullable message template source, the writable message sink, and webhook verification helpers provided by `kickside/whatsapp`.

## Curated Agent and MCP Tools

### Read Tools (`whatsapp_reader` / `preset.reader`)

- `whatsapp_get_phone_profile`: Fetches phone number metadata (`display_phone_number`, `verified_name`, `quality_rating`) and WhatsApp Business profile details.
- `whatsapp_list_phone_numbers`: Lists WABA phone numbers with Graph cursor pagination (`limit`, `after`).
- `whatsapp_list_templates`: Lists WABA message templates with `status`, `category`, `language`, `name`, `limit`, and `after` cursor pagination.
- `whatsapp_get_template`: Looks up a single template by numeric `template_id` or by `name` (with optional `language`).
- `whatsapp_get_media_metadata`: Returns sanitized media metadata (`mime_type`, `sha256`, `file_size`) without exposing temporary download URLs.

### Approval-Gated Write Tools (`whatsapp_messenger` and `whatsapp_operator`)

- `whatsapp_send_text`: Sends a text message up to 4096 characters to an allowed E.164 recipient with optional `preview_url` and `reply_to_wamid`.
- `whatsapp_send_template`: Sends an approved template message with optional validated header, body, and button `components`.
- `whatsapp_send_media` (`whatsapp_operator` only): Sends an `image`, `document`, `audio`, or `video` message using either a numeric `media_id` or a validated public HTTPS `link`, with optional `caption` and `filename`.
- `whatsapp_mark_read`: Marks an inbound `wamid` as read.

## Pullable Automation Source (`whatsapp_templates`)

`kickside.whatsapp.source:whatsapp_templates` implements `kickside.data:pullable` with `reconcile.pull_keys`:

- Paginates WABA message templates using Meta Graph `paging.cursors.after` and guards against non-advancing cursors.
- Emits payload-only template records conforming to `output_schema`, with a deterministic `source_version` formatted as `<lifecycle_rank>:<content_digest>` (derived from template status rank and canonical content HMAC-SHA256 digest for `'v:' || source_version` change detection). Because Meta's Graph API `MessageTemplate` node does not expose a reliable `last_updated_time` across all templates and versions, `source_version` is deterministic for change detection rather than strictly monotonic across reversible status transitions such as `REJECTED -> IN_APPEAL -> APPROVED` or `PAUSED -> APPROVED`.
- Passes capacity-scoped `errors.RATE_LIMITED` through as a typed RPC error so automation rounds honor connection capacity floors accurately.

## Writable Automation Sink (`whatsapp_message`)

`kickside.whatsapp.sink:whatsapp_message` implements `kickside.data:writable` with `delivery: at_most_once`, `input_shape: record`, and `operations: { upsert: {} }`:

- Supports both `text` and `template` message deliveries and honors optional `default_recipient` and `default_language_code` port configuration.
- Enforces `writable_sink.origin(req)`, `ACCESS.WRITE`, `access_mode == "read_write"`, and `allowed_recipient_prefixes`.
- Returns `result: "created"` with `dest_ref` containing `phone_number_id`, `wamid`, `to`, and `message_type` on first delivery. Because WhatsApp Cloud API cannot edit sent messages, re-upserting an already-delivered record that carries a non-empty `dest_ref` returns `result: "noop"` with the existing `dest_ref` and sends no duplicate message.

## Secret-Free Webhook Verification and Normalization

Callers can verify Meta webhooks through the connection contract (`kickside.whatsapp:client`) without ever reading `app_secret` or `webhook_verify_token`:

- `verify_webhook_signature({ raw_body, signature })`: Reads `app_secret` internally under `ACCESS.READ` and verifies Meta's `X-Hub-Signature-256: sha256=<hex>` header in constant time using `crypto.hmac.sha256`.
- `verify_webhook_challenge({ mode, token, challenge })`: Reads `webhook_verify_token` internally under `ACCESS.READ` and validates Meta's `GET` webhook subscription handshake (`hub.mode == "subscribe"`) in constant time with no length-return leakage.
- `normalize_webhook_payload({ payload })`: Verifies `ACCESS.READ` via component metadata only (zero secret decryption, zero secret/HTTP policies) and defensively extracts normalized inbound `messages` (`wamid`, `from`, `from_user_id`, `phone_number_id`, `timestamp`, `type`, `text`, `caption`, `media_id`, `reply_to_wamid`) and delivery `statuses` (`sent`, `delivered`, `read`, `failed`).

The underlying pure library `kickside.whatsapp.client:webhook` also exports `verify_signature`, `verify_challenge`, and `normalize_webhook_payload` for direct use.

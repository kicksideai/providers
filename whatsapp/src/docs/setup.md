<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# WhatsApp Business Setup and Cloud API Credentials

The `kickside/whatsapp` connector integrates Meta's WhatsApp Business Cloud API over `https://graph.facebook.com/{api_version}/` without exposing System User tokens or Meta App Secrets to agents or downstream callers.

## Prerequisites in Meta Business Manager

1. Create or open a Meta App with the **WhatsApp** product enabled.
2. In **Meta Business Settings → Users → System Users**, create an admin or employee System User and assign your WhatsApp Business Account (WABA) asset with full control or messaging access.
3. Generate a permanent System User access token with `whatsapp_business_management` and `whatsapp_business_messaging` permissions.
4. Copy the numeric **Phone Number ID** and **WhatsApp Business Account (WABA) ID** from **WhatsApp → API Setup**.
5. If you verify inbound Meta webhooks, also copy your Meta **App Secret** and choose a random **Webhook Verify Token**.

## Connection Configuration Fields

All fields in **Connections → WhatsApp Business** are string-typed and validated strictly at connection save and runtime:

- **Phone Number ID** (`phone_number_id`, required): Digits-only Meta phone number identifier used for profile lookups, sending messages, and marking inbound messages read.
- **WABA ID** (`waba_id`, required): Digits-only WhatsApp Business Account identifier used for listing templates and phone numbers.
- **System User Access Token** (`access_token`, required, secret): Stored encrypted in private component context and sent strictly in the `Authorization: Bearer` header.
- **Meta App Secret** (`app_secret`, optional, secret): Stored encrypted for constant-time `X-Hub-Signature-256` HMAC-SHA256 webhook signature verification.
- **Webhook Verify Token** (`webhook_verify_token`, optional, secret): Stored encrypted for Meta's `GET` webhook handshake (`hub.mode=subscribe`).
- **Access Mode** (`access_mode`, default `read_only`): Choose `read_only` for template discovery and read-only syncs, or `read_write` to enable approval-gated outbound messaging and writable message sink delivery.
- **Allowed Recipient E.164 Prefixes** (`allowed_recipient_prefixes`, optional): Comma-separated E.164 digits or country/number prefixes (for example `1415, 447700900, +15551234567`) restricting all outbound recipients.
- **Graph API Version** (`api_version`, advanced, default `v22.0`): Strictly validated against `^v[0-9]+\.[0-9]+$`.
- **Request Timeout** (`timeout_seconds`, advanced, default `30`): Integer timeout in seconds clamped between `5` and `120`.

## Connection Testing and Resource Discovery

- **Test Connection** probes `GET /{api_version}/{phone_number_id}?fields=id,display_phone_number,verified_name,quality_rating` and verifies that the returned `id` matches the configured `phone_number_id`.
- **Discover Resources** enumerates approved message templates (`GET /{api_version}/{waba_id}/message_templates` with cursor pagination) and phone numbers under the WABA (`GET /{api_version}/{waba_id}/phone_numbers`), returning selectable picker entries for both.
